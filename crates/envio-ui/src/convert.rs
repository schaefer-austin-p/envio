//! Core views to rows, and one-shot core events to signals.

use envio_core::{
    AccountInfo, AccountStatus, Event, FolderRole, FolderRow, OutboxRow, OutboxStatus, Service,
    Suggestion,
};

use crate::rows::{AccountRow, FolderRowUi, NameRow, OutboxRowUi, Row, SuggestionRow};
use crate::signals::Signal;

/// The state word QML switches on.
pub fn state_word(status: &AccountStatus) -> &'static str {
    match status {
        AccountStatus::Ready | AccountStatus::Syncing | AccountStatus::Removing => "ok",
        AccountStatus::Offline { .. } => "offline",
        AccountStatus::LocalError { .. } => "local",
        AccountStatus::SignInFailed => "auth",
        AccountStatus::Certificate(_) => "pin",
        AccountStatus::DiskFull => "diskfull",
        AccountStatus::Broken(_) => "broken",
    }
}

/// `state_word` for an account: a Microsoft account whose sign-in this build
/// does not offer (#381) is "unsupported", not "auth" (Sign in again would be
/// a dead end; the sheet then offers only Remove).
pub fn state_of(status: &AccountStatus, oauth: bool) -> &'static str {
    state_with(status, oauth, envio_core::microsoft_sign_in_offered())
}

/// `state_of` with whether this build offers Microsoft sign-in (`offered`)
/// passed in, so both kinds of build can be tested.
fn state_with(status: &AccountStatus, oauth: bool, offered: bool) -> &'static str {
    if oauth && matches!(status, AccountStatus::SignInFailed) && !offered {
        return "unsupported";
    }
    state_word(status)
}

/// Sync is stopped until the user acts: the states that lead to Accounts.
pub fn needs_attention(state: &str) -> bool {
    matches!(state, "auth" | "pin" | "unsupported")
}

/// The unread count for display: the digits, or nothing for zero.
pub fn unread_text(n: u32) -> String {
    if n == 0 { String::new() } else { n.to_string() }
}

pub fn account_row(info: &AccountInfo, status_text: &str) -> AccountRow {
    let state = if info.broken {
        "broken"
    } else {
        state_of(&info.status, info.oauth)
    };
    AccountRow {
        key: info.key.clone(),
        name: info.name.clone(),
        names: Box::new(NameRow {
            label: info.label.clone(),
            display: crate::heading::display_name(&info.label, &info.name, &info.email),
        }),
        email: info.email.clone(),
        heading: crate::heading::account_heading(
            if info.label.trim().is_empty() {
                &info.name
            } else {
                &info.label
            },
            &info.email,
        ),
        status: status_text.to_owned(),
        state: state.to_owned(),
        unread: info.unread,
        unread_text: unread_text(info.unread),
        attention: needs_attention(state),
        notify: true,
        oauth: info.oauth,
        update_sign_in: info.update_sign_in,
        moving: Box::default(),
        pin: Box::default(),
    }
}

/// The certificate fields of an account row for a status: filled for a
/// certificate problem with details, empty otherwise.
pub fn set_pin(row: &mut AccountRow, status: &AccountStatus, text: &str) {
    let (service, host, title, fingerprint, hex, text) = match status {
        AccountStatus::Certificate(Some(d)) => (
            match d.service {
                Service::Imap => "imap",
                Service::Smtp => "smtp",
            },
            d.host.clone(),
            envio_core::trust_title(d.service),
            d.presented.display(),
            d.presented.to_hex(),
            text,
        ),
        _ => (
            "",
            String::new(),
            String::new(),
            String::new(),
            String::new(),
            "",
        ),
    };
    service.clone_into(&mut row.pin.service);
    row.pin.host = host;
    row.pin.title = title;
    row.pin.fingerprint = fingerprint;
    row.pin.hex = hex;
    text.clone_into(&mut row.pin.text);
}

pub fn role_word(role: FolderRole) -> &'static str {
    match role {
        FolderRole::Inbox => "inbox",
        FolderRole::Sent => "sent",
        FolderRole::Drafts => "drafts",
        FolderRole::Trash => "trash",
        FolderRole::Archive => "archive",
        FolderRole::Junk => "junk",
        FolderRole::Other => "",
    }
}

pub fn folder_row(account: &str, f: &FolderRow) -> Row {
    let depth = f.path.split(['/', '.']).count().saturating_sub(1);
    Row::Folder(FolderRowUi {
        id: f.id.0,
        account: account.to_owned(),
        name: f.name.clone(),
        role: role_word(f.role).to_owned(),
        unread: f.unread,
        depth: u32::try_from(depth).unwrap_or(u32::MAX),
        qualifier: f.qualifier.clone(),
    })
}

/// The state word QML switches on. Only `waiting` (and `sending`, on its
/// way) counts as waiting to send; `sentnotfiled` is done and has no actions.
pub fn outbox_state(status: &OutboxStatus) -> &'static str {
    match status {
        OutboxStatus::Queued => "waiting",
        OutboxStatus::Sending => "sending",
        OutboxStatus::SentNotFiled => "sentnotfiled",
        OutboxStatus::MayHaveBeenSent { .. } => "maybesent",
        OutboxStatus::Failed { .. } | OutboxStatus::Damaged => "failed",
    }
}

/// Why a waiting message sits in the Outbox and the button that leads on:
/// (the account's own words, the button's label, and whether it is an OAuth
/// account that must sign in again). Empty when nothing holds it. Two problems do: a changed certificate of the outgoing server,
/// and a failed sign-in (the status does not say which server, and the
/// password has to be fixed either way). A changed certificate of the
/// incoming server alone does not stop sending, so it gives no reason.
pub fn outbox_reason(accounts: &[AccountRow], r: &OutboxRow) -> (String, String, bool) {
    if !matches!(r.status, OutboxStatus::Queued) {
        return Default::default();
    }
    let Some(a) = accounts.iter().find(|a| a.key == r.account) else {
        return Default::default();
    };
    match a.state.as_str() {
        "pin" if a.pin.service == "smtp" => (
            a.status.clone(),
            envio_core::check_certificate_label(),
            false,
        ),
        "auth" => (a.status.clone(), envio_core::open_accounts_label(), a.oauth),
        // No sign-in to offer: the reason says to remove the account.
        "unsupported" => (a.status.clone(), envio_core::open_accounts_label(), false),
        _ => Default::default(),
    }
}

/// Edit is offered: the row is refused (`Failed`; not a damaged one, whose
/// message cannot be read back into a draft), or it is held for a sign-in (Queued, the account's state "auth" or
/// "unsupported": a bad password, or a Microsoft sign-in this build does not
/// offer). Not for a certificate ("pin") hold or a plain waiting row. This
/// must agree with `Worker::editable` in envio-core `worker/outbox.rs`,
/// which decides what Edit actually takes (Failed, or Queued while the
/// account's status is `SignInFailed`).
pub fn outbox_editable(accounts: &[AccountRow], r: &OutboxRow) -> bool {
    match r.status {
        OutboxStatus::Failed { .. } => true,
        OutboxStatus::Queued => accounts
            .iter()
            .find(|a| a.key == r.account)
            .is_some_and(|a| matches!(a.state.as_str(), "auth" | "unsupported")),
        _ => false,
    }
}

pub fn outbox_row(r: &OutboxRow, accounts: &[AccountRow]) -> Row {
    let (reason, reason_action, signin_again) = outbox_reason(accounts, r);
    let editable = outbox_editable(accounts, r);
    let status = outbox_state(&r.status);
    Row::Outbox(OutboxRowUi {
        id: r.id.clone(),
        account: r.account.clone(),
        subject: r.subject.clone(),
        to: r.recipients.join(", "),
        status: status.to_owned(),
        text: r.text.clone(),
        reason,
        reason_action,
        signin_again,
        editable,
        can_file: !matches!(
            r.status,
            OutboxStatus::MayHaveBeenSent {
                can_file: false,
                ..
            }
        ),
    })
}

pub fn suggestion_row(s: &Suggestion, query: &str) -> Row {
    Row::Suggestion(SuggestionRow {
        name: s.name.clone(),
        address: s.address.clone(),
        from_contacts: s.from_contacts,
        last_seen: s.last_seen.unwrap_or(0),
        query: query.to_owned(),
    })
}

/// The signal a one-shot event stands for; `None` for events that change
/// models or need the Ui's state.
pub fn signal_of(event: &Event) -> Option<Signal> {
    Some(match event.clone() {
        Event::Notice { text } => Signal::Notice(text),
        Event::StoreProblem { text } => Signal::StoreProblem(text),
        Event::WorkerRestarted { text } => Signal::WorkerRestarted(text),
        Event::Detected {
            email,
            setup,
            text,
            servers,
            oauth,
            app_password,
        } => Signal::Detected {
            email,
            text,
            needs_confirm: setup.needs_confirm,
            setup,
            servers,
            oauth,
            app_password,
        },
        Event::SetupProblem { email, text } => Signal::SetupProblem { email, text },
        Event::SetupRefused {
            email,
            title,
            text,
            manual_ok,
        } => Signal::SetupRefused {
            email,
            title,
            text,
            manual_ok,
        },
        Event::MailOnMicrosoft { email, title, text } => {
            Signal::MailOnMicrosoft { email, title, text }
        }
        Event::OAuthBrowser {
            email,
            url,
            user_code,
        } => Signal::OAuthBrowser {
            email,
            url,
            user_code,
        },
        Event::OAuthConfirm {
            email,
            signed_in_as,
            text,
        } => Signal::OAuthConfirm {
            email,
            signed_in_as,
            text,
        },
        Event::OAuthMismatch { email, title, text } => Signal::OAuthMismatch { email, title, text },
        Event::OAuthDone { email, outcome } => Signal::OAuthDone { email, outcome },
        Event::TrustPrompt {
            email,
            service,
            host,
            title,
            fingerprint,
            hex,
            text,
        } => Signal::TrustPrompt {
            email,
            service,
            host,
            title,
            fingerprint,
            hex,
            text,
        },
        Event::ConfirmRemove { account, text, .. } => Signal::ConfirmRemove { account, text },
        Event::MessageOpened { id, view } => Signal::MessageOpened {
            id: id.0,
            view: Box::new(view),
        },
        Event::MessageUnavailable { id, text } => Signal::MessageUnavailable { id: id.0, text },
        Event::AttachmentSaved { path, .. } => Signal::AttachmentSaved { path },
        Event::AttachmentFailed { id, .. } => Signal::AttachmentFailed { id: id.0 },
        Event::InviteExported { id, path } => Signal::InviteExported { id: id.0, path },
        Event::InviteExportFailed { id } => Signal::InviteExportFailed { id: id.0 },
        Event::UndoOffer {
            undo, text, scope, ..
        } => Signal::UndoOffer { undo, text, scope },
        Event::UndoClosed { undo, .. } => Signal::UndoClosed { undo },
        Event::ComposeReady {
            compose,
            draft,
            quoted,
            note,
        } => Signal::ComposeReady {
            compose,
            draft,
            quoted,
            note,
        },
        Event::DraftSaved { compose, .. } => Signal::DraftSaved { compose },
        Event::DraftStored { compose, at_ms } => Signal::DraftStored { compose, at_ms },
        Event::ComposeRefused { compose, text } => Signal::ComposeRefused { compose, text },
        Event::Queued { compose, text, .. } => Signal::Queued { compose, text },
        Event::Attached {
            compose,
            path,
            name,
            size,
        } => Signal::Attached {
            compose,
            path,
            name,
            size,
        },
        Event::AttachFailed { compose, text } => Signal::AttachFailed { compose, text },
        Event::Settings(settings) => Signal::Settings(settings),
        Event::Refreshed { ticket } => Signal::Refreshed { ticket },
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_microsoft_account_that_failed_to_sign_in_is_offered_sign_in_again() {
        // #382: sign-in is on, so a failed Microsoft sign-in is "auth", which
        // offers Sign in again ("unsupported" is only for a build with it off).
        assert_eq!(state_of(&AccountStatus::SignInFailed, true), "auth");
        // A build with it off (#381) would lead to a dead end, so it says so.
        assert_eq!(
            state_with(&AccountStatus::SignInFailed, true, false),
            "unsupported"
        );
        assert_eq!(
            state_with(&AccountStatus::SignInFailed, false, false),
            "auth"
        );
        assert!(needs_attention("unsupported"));
        // A password account, or another status, keeps its word.
        assert_eq!(state_of(&AccountStatus::SignInFailed, false), "auth");
        assert_eq!(state_of(&AccountStatus::Ready, true), "ok");
    }

    #[test]
    fn a_held_message_of_an_oauth_account_that_can_sign_in_gets_the_sign_in_button() {
        let mut info = envio_core::AccountInfo {
            key: "g".into(),
            name: "G".into(),
            label: String::new(),
            email: "g@outlook.com".into(),
            status: AccountStatus::Ready,
            unread: 0,
            broken: false,
            oauth: true,
            update_sign_in: false,
        };
        let mut row = account_row(&info, "Sign in again");
        row.state = "auth".into();
        info.oauth = false;
        let outbox = OutboxRow {
            id: "1".into(),
            account: "g".into(),
            subject: String::new(),
            recipients: vec![],
            status: OutboxStatus::Queued,
            text: String::new(),
            queued_at_ms: 0,
        };
        let (_, _, signin_again) = outbox_reason(&[row.clone()], &outbox);
        assert!(signin_again);
        row.state = "unsupported".into();
        let (reason, _, signin_again) = outbox_reason(&[row], &outbox);
        assert!(!signin_again);
        assert_eq!(reason, "Sign in again");
    }

    #[test]
    fn edit_is_offered_for_failed_rows_and_rows_held_for_a_sign_in() {
        let info = |oauth: bool| AccountInfo {
            key: "g".into(),
            name: "G".into(),
            label: String::new(),
            email: "g@outlook.com".into(),
            status: AccountStatus::Ready,
            unread: 0,
            broken: false,
            oauth,
            update_sign_in: false,
        };
        let account = |oauth: bool, state: &str| {
            let mut a = account_row(&info(oauth), "x");
            a.state = state.into();
            a
        };
        let row = |status: OutboxStatus| OutboxRow {
            id: "1".into(),
            account: "g".into(),
            subject: String::new(),
            recipients: vec![],
            status,
            text: String::new(),
            queued_at_ms: 0,
        };
        let queued = row(OutboxStatus::Queued);
        let held = |a: AccountRow| outbox_editable(&[a], &queued);
        assert!(held(account(true, "auth")));
        assert!(held(account(false, "auth")));
        assert!(held(account(true, "unsupported")));
        assert!(!held(account(false, "pin")));
        assert!(!held(account(false, "")));
        assert!(!outbox_editable(&[], &queued));
        let failed = row(OutboxStatus::Failed { reason: "r".into() });
        assert!(outbox_editable(&[], &failed));
        assert!(!outbox_editable(&[], &row(OutboxStatus::Damaged)));
        assert!(!outbox_editable(&[], &row(OutboxStatus::Sending)));
        assert!(!outbox_editable(&[], &row(OutboxStatus::SentNotFiled)));
        let Row::Outbox(ui) = outbox_row(&queued, &[account(false, "auth")]) else {
            panic!("an Outbox row");
        };
        assert!(ui.editable);
    }

    #[test]
    fn outbox_states_keep_sending_and_sent_apart_from_waiting() {
        assert_eq!(outbox_state(&OutboxStatus::Queued), "waiting");
        assert_eq!(outbox_state(&OutboxStatus::Sending), "sending");
        assert_eq!(outbox_state(&OutboxStatus::SentNotFiled), "sentnotfiled");
        assert_eq!(
            outbox_state(&OutboxStatus::MayHaveBeenSent {
                asked: true,
                can_file: true
            }),
            "maybesent"
        );
        assert_eq!(outbox_state(&OutboxStatus::Damaged), "failed");
    }

    #[test]
    fn the_row_offers_move_to_sent_unless_the_core_says_it_cannot_file() {
        let row = |status| OutboxRow {
            id: "1".into(),
            account: "g".into(),
            subject: String::new(),
            recipients: vec![],
            status,
            text: String::new(),
            queued_at_ms: 0,
        };
        let can_file = |status| {
            let Row::Outbox(ui) = outbox_row(&row(status), &[]) else {
                panic!("an Outbox row");
            };
            ui.can_file
        };
        let maybe = |can_file| OutboxStatus::MayHaveBeenSent {
            asked: true,
            can_file,
        };
        assert!(can_file(maybe(true)));
        assert!(!can_file(maybe(false)));
        // Other states keep the default: only QML's `maybesent` branch reads it.
        assert!(can_file(OutboxStatus::Queued));
        let ui = outbox_row(&row(maybe(false)), &[]);
        assert_eq!(
            ui.value("canFile"),
            Some(crate::rows::RowValue::Bool(false))
        );
    }

    #[test]
    fn mail_on_microsoft_becomes_its_signal_with_all_three_fields() {
        let event = Event::MailOnMicrosoft {
            email: "ann@contoso.example".into(),
            title: "T".into(),
            text: "X".into(),
        };
        let Some(Signal::MailOnMicrosoft { email, title, text }) = signal_of(&event) else {
            panic!("no MailOnMicrosoft signal");
        };
        assert_eq!(
            (email.as_str(), title.as_str(), text.as_str()),
            ("ann@contoso.example", "T", "X")
        );
    }
}
