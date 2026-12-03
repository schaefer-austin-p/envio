//! The new-mail rule: which of the messages an Inbox sync stored should
//! notify. Pure: the driver passes in what it stored and what it knew
//! before. The first sync of an account and a UIDVALIDITY reset never
//! notify, nor does mail Envio itself moved back into the Inbox.

use std::collections::{BTreeMap, BTreeSet};

use envio_mime::Address;
use envio_store::FolderId;

/// One message an Inbox sync stored.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewRow {
    pub uid: u32,
    pub seen: bool,
    /// The first From address (its name is the sender's display name).
    pub from: Address,
    pub subject: String,
    /// Envio moved it into the Inbox itself (see [`Restored`]).
    pub restored: bool,
}

/// Message-IDs a replayed Move put into an Inbox, per Inbox folder, until
/// that Inbox's next finished sync (#237). Such a message gets a new UID
/// and may be unseen, but it is not new to the user. In memory only: after
/// a restart before that sync, it may notify once.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct Restored(BTreeMap<FolderId, BTreeSet<String>>);

impl Restored {
    pub fn add(&mut self, inbox: FolderId, message_id: &str) {
        self.0
            .entry(inbox)
            .or_default()
            .insert(message_id.to_owned());
    }

    pub fn contains(&self, inbox: FolderId, message_id: Option<&str>) -> bool {
        message_id.is_some_and(|id| self.0.get(&inbox).is_some_and(|ids| ids.contains(id)))
    }

    /// The Inbox's sync finished: its rows are below the new UIDNEXT now.
    pub fn clear(&mut self, inbox: FolderId) {
        self.0.remove(&inbox);
    }
}

/// What an Inbox sync found that is new to the user.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct NewMail {
    pub count: u32,
    /// (sender display name or address, subject); set only when
    /// `count == 1`.
    pub first: Option<(String, String)>,
}

/// New mail among `stored`: UIDs at or above `prev_uidnext`, not `\Seen`,
/// not from one of `own`, not restored. `prev_uidnext` is `None` before the folder's
/// first finished sync.
pub fn count(
    prev_uidnext: Option<u32>,
    uidvalidity_changed: bool,
    stored: &[NewRow],
    own: &[Address],
) -> NewMail {
    let Some(prev) = prev_uidnext.filter(|_| !uidvalidity_changed) else {
        return NewMail::default();
    };
    let fresh: Vec<&NewRow> = stored
        .iter()
        .filter(|row| row.uid >= prev && !row.seen && !row.restored && !is_own(&row.from, own))
        .collect();
    // No sender to show (no name, no address): no `first`, so the card
    // falls back to the account name and the count.
    let first = match fresh[..] {
        [row] => row
            .from
            .name
            .clone()
            .filter(|name| !name.trim().is_empty())
            .or_else(|| Some(row.from.email.clone()).filter(|email| !email.trim().is_empty()))
            .map(|who| (who, row.subject.clone())),
        _ => None,
    };
    NewMail {
        count: u32::try_from(fresh.len()).unwrap_or(u32::MAX),
        first,
    }
}

fn is_own(from: &Address, own: &[Address]) -> bool {
    own.iter()
        .any(|mine| mine.email.eq_ignore_ascii_case(&from.email))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn addr(name: Option<&str>, email: &str) -> Address {
        Address {
            name: name.map(str::to_owned),
            email: email.to_owned(),
        }
    }

    fn row(uid: u32, seen: bool, email: &str) -> NewRow {
        NewRow {
            uid,
            seen,
            from: addr(Some("Ada"), email),
            subject: format!("subject {uid}"),
            restored: false,
        }
    }

    #[test]
    fn mail_envio_moved_back_is_not_new() {
        let mut back = row(5, false, "a@x.org");
        back.restored = true;
        let got = count(Some(1), false, &[back, row(6, false, "b@x.org")], &[]);
        assert_eq!(got.count, 1);
        assert_eq!(got.first, Some(("Ada".into(), "subject 6".into())));
    }

    #[test]
    fn restored_ids_are_per_inbox_until_cleared() {
        let (one, two) = (FolderId(1), FolderId(2));
        let mut restored = Restored::default();
        restored.add(one, "<a@x>");
        assert!(restored.contains(one, Some("<a@x>")));
        assert!(!restored.contains(two, Some("<a@x>")));
        assert!(!restored.contains(one, None));
        restored.clear(one);
        assert!(!restored.contains(one, Some("<a@x>")));
    }

    #[test]
    fn no_previous_uidnext_never_notifies() {
        let got = count(None, false, &[row(1, false, "a@x.org")], &[]);
        assert_eq!(got, NewMail::default());
    }

    #[test]
    fn a_uidvalidity_reset_never_notifies() {
        let got = count(Some(1), true, &[row(5, false, "a@x.org")], &[]);
        assert_eq!(got, NewMail::default());
    }

    #[test]
    fn seen_mail_is_not_new() {
        let got = count(Some(1), false, &[row(5, true, "a@x.org")], &[]);
        assert_eq!(got.count, 0);
    }

    #[test]
    fn mail_from_my_own_address_is_not_new() {
        let own = [addr(None, "Me@Example.org")];
        let got = count(Some(1), false, &[row(5, false, "me@example.org")], &own);
        assert_eq!(got.count, 0);
    }

    #[test]
    fn uids_below_the_old_uidnext_are_not_new() {
        let stored = [row(4, false, "a@x.org"), row(5, false, "a@x.org")];
        let got = count(Some(5), false, &stored, &[]);
        assert_eq!(got.count, 1);
    }

    #[test]
    fn one_new_message_carries_sender_and_subject() {
        let got = count(Some(1), false, &[row(5, false, "a@x.org")], &[]);
        assert_eq!(got.count, 1);
        assert_eq!(got.first, Some(("Ada".into(), "subject 5".into())));
    }

    #[test]
    fn an_empty_name_falls_back_to_the_address() {
        let mut one = row(5, false, "a@x.org");
        one.from = addr(Some(""), "a@x.org");
        let got = count(Some(1), false, &[one], &[]);
        assert_eq!(got.first, Some(("a@x.org".into(), "subject 5".into())));
    }

    #[test]
    fn a_sender_without_name_or_address_gives_no_first() {
        let mut one = row(5, false, "");
        one.from = Address::default();
        let got = count(Some(1), false, &[one], &[]);
        assert_eq!(got.count, 1);
        assert_eq!(got.first, None);
    }

    #[test]
    fn three_new_messages_carry_no_text() {
        let stored = [
            row(5, false, "a@x.org"),
            row(6, false, "b@x.org"),
            row(7, false, "c@x.org"),
        ];
        let got = count(Some(1), false, &stored, &[]);
        assert_eq!(got.count, 3);
        assert_eq!(got.first, None);
    }
}
