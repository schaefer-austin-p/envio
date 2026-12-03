//! The Drafts list's rows for local drafts that have no server copy.
//! Pure: the worker reads the files, the cache and the journal, and these
//! functions decide what shows.

use std::collections::{HashMap, HashSet};

use envio_mime::Address;
use envio_store::{Action, Cursor, Draft, Flags, Folder, FolderId, MessageRowId};

use super::rows::{sender_label, subject};
use crate::api::view::MessageRow;
use crate::text;
use crate::text::draft_chip::chip_text;

/// The negative row id of each local draft, for this session. Cached rows
/// have positive SQLite rowids, so the two never collide.
pub(super) struct LocalIds {
    by_draft: HashMap<String, i64>,
    by_id: HashMap<i64, String>,
    /// Drafts the user deleted that wait out their Undo window: hidden,
    /// their files still there.
    held: HashSet<String>,
    next: i64,
}

impl Default for LocalIds {
    fn default() -> Self {
        Self {
            by_draft: HashMap::new(),
            by_id: HashMap::new(),
            held: HashSet::new(),
            next: -1,
        }
    }
}

impl LocalIds {
    /// The draft's row id: the same one every time, never one used before.
    pub fn id_of(&mut self, draft_id: &str) -> MessageRowId {
        if let Some(id) = self.by_draft.get(draft_id) {
            return MessageRowId(*id);
        }
        let id = self.next;
        self.next -= 1;
        self.by_draft.insert(draft_id.to_owned(), id);
        self.by_id.insert(id, draft_id.to_owned());
        MessageRowId(id)
    }

    /// The draft a pseudo-row id stands for.
    pub fn draft_of(&self, id: MessageRowId) -> Option<&str> {
        self.by_id.get(&id.0).map(String::as_str)
    }

    /// Hides the draft from the list until `release`.
    pub fn hold(&mut self, draft_id: &str) {
        self.held.insert(draft_id.to_owned());
    }

    pub fn is_held(&self, draft_id: &str) -> bool {
        self.held.contains(draft_id)
    }

    pub fn release(&mut self, draft_id: &str) {
        self.held.remove(draft_id);
    }
}

/// Local drafts of `account` with no current server copy (Decision 2), as
/// rows. `on_server` holds the Message-IDs in the account's Drafts folder
/// and `leaving` those of copies a pending Delete or Move to Trash is
/// removing; both are trimmed. A draft is hidden as leaving only when it has
/// no save the copy lacks: the others are kept and uploaded again, so
/// hiding them would hide unsent work. A draft whose compose is open (`open`)
/// stays too, as #299 keeps its server copy.
pub(super) fn local_rows(
    drafts: &[(String, Draft)],
    (account, folder): (&str, FolderId),
    (on_server, leaving, open): (&HashSet<String>, &HashSet<String>, &HashSet<String>),
    ids: &mut LocalIds,
) -> Vec<MessageRow> {
    let mut rows = Vec::new();
    for (draft_id, draft) in drafts {
        if draft.account != account {
            continue;
        }
        if ids.held.contains(draft_id) {
            continue;
        }
        let server = &draft.server;
        if server.incomplete {
            // A half-done import: its server row is the real one.
            continue;
        }
        let message_id = server.message_id.as_deref().map(str::trim);
        let pending_id = server.pending_id.as_deref().map(str::trim);
        // Every id the draft has or had on the server, not the import
        // original (`imported_from`): a detached copy leaves it in place.
        let had = || {
            message_id
                .into_iter()
                .chain(server.earlier.iter().map(|e| e.trim()))
        };
        let copied = had().chain(pending_id).any(|id| on_server.contains(id));
        let going = had().any(|id| leaving.contains(id))
            && server.uploaded_ms == draft.updated_at_ms
            && !open.contains(draft_id);
        if copied || going {
            continue;
        }
        rows.push(draft_row(draft_id, draft, (account, folder), ids));
    }
    rows
}

fn draft_row(
    draft_id: &str,
    draft: &Draft,
    (account, folder): (&str, FolderId),
    ids: &mut LocalIds,
) -> MessageRow {
    let id = ids.id_of(draft_id);
    let date = draft.updated_at_ms / 1000;
    MessageRow {
        id,
        folder,
        account: account.to_owned(),
        cursor: Cursor { date, id },
        has_attachments: !draft.attachments.is_empty(),
        from: to_line(&draft.to),
        from_address: first_address(&draft.to),
        subject: subject(draft.subject.clone()),
        preview: preview(&draft.body),
        date: Some(date),
        flags: Flags::empty(),
        local_draft: Some(draft_id.to_owned()),
        not_uploaded_text: chip_text(&draft.server, draft.updated_at_ms),
    }
}

/// Drafts that have a server copy the latest save has not reached (not
/// uploaded yet, offline, or its window still open), by each Message-ID the
/// copy goes by. The Drafts list shows the cached server row, so these say
/// what its text is meanwhile (#495).
pub(super) fn newer_than_server(
    drafts: &[(String, Draft)],
    (account, folder): (&str, FolderId),
    on_server: &HashSet<String>,
    ids: &mut LocalIds,
) -> HashMap<String, MessageRow> {
    let mut out = HashMap::new();
    let mut newest: HashMap<String, i64> = HashMap::new();
    for (draft_id, draft) in drafts {
        let server = &draft.server;
        if draft.account != account
            || server.incomplete
            || ids.held.contains(draft_id)
            || server.uploaded_ms == draft.updated_at_ms
        {
            continue;
        }
        let names = server
            .message_id
            .iter()
            .chain(server.earlier.iter())
            .chain(server.pending_id.iter())
            .map(|id| id.trim())
            .filter(|id| on_server.contains(*id));
        for name in names {
            // Two drafts naming one copy: the newer save shows.
            if newest.get(name).is_none_or(|at| draft.updated_at_ms >= *at) {
                newest.insert(name.to_owned(), draft.updated_at_ms);
                out.insert(
                    name.to_owned(),
                    draft_row(draft_id, draft, (account, folder), ids),
                );
            }
        }
    }
    out
}

/// The cached row `row` with the text of the newer local draft `newer`: the
/// row keeps its id and place (it is still the server message).
pub(super) fn with_newer_text(row: MessageRow, newer: &MessageRow) -> MessageRow {
    MessageRow {
        from: newer.from.clone(),
        from_address: newer.from_address.clone(),
        subject: newer.subject.clone(),
        preview: newer.preview.clone(),
        has_attachments: newer.has_attachments,
        not_uploaded_text: newer.not_uploaded_text.clone(),
        ..row
    }
}

/// The first non-empty line of the body, trimmed, about 100 characters.
fn preview(body: &str) -> String {
    let line = body.lines().map(str::trim).find(|l| !l.is_empty());
    line.unwrap_or_default().chars().take(100).collect()
}

/// The cached page with the local rows in its range merged in, newest first
/// (Decision 7). The range is `(after, last cached key]`, or everything
/// older than `after` when `end`, so pages never overlap and the last key of
/// a page that is not the end is always a cached row.
pub(super) fn merge_page(
    page: Vec<MessageRow>,
    local: Vec<MessageRow>,
    after: Option<Cursor>,
    end: bool,
) -> Vec<MessageRow> {
    let key = |c: Cursor| (c.date, c.id);
    let floor = if end {
        None
    } else {
        page.last().map(|row| key(row.cursor))
    };
    let mut rows = page;
    rows.extend(local.into_iter().filter(|row| {
        let k = key(row.cursor);
        after.is_none_or(|a| k < key(a)) && floor.is_none_or(|f| k > f)
    }));
    rows.sort_by_key(|row| std::cmp::Reverse(key(row.cursor)));
    rows
}

/// One address of the cached list. A quoted name (see `split_list`) is read
/// up to its closing unescaped quote, and `\"` and `\\` in it are undone;
/// `Address::parse` only trims the quotes and would keep the escapes.
fn cached_address(text: &str) -> Option<Address> {
    let text = text.trim();
    let Some(quoted) = text.strip_prefix('"') else {
        return Address::parse(text);
    };
    let (mut name, mut escaped) = (String::new(), false);
    for (i, c) in quoted.char_indices() {
        match c {
            _ if escaped => {
                name.push(c);
                escaped = false;
            }
            '\\' => escaped = true,
            '"' => {
                let email = Address::parse(&quoted[i + 1..])?.email;
                return Some(Address::new(Some(&name), &email));
            }
            _ => name.push(c),
        }
    }
    Address::parse(text)
}

/// "To: Bob, cy@example.org": the recipients' names or addresses.
pub(super) fn to_line(to: &[String]) -> String {
    let names: Vec<String> = to
        .iter()
        .map(|t| match cached_address(t) {
            Some(a) => sender_label(a.name.as_deref(), &a.email),
            None => t.trim().to_owned(),
        })
        .collect();
    if names.is_empty() {
        text::read::to_recipients(&text::read::no_recipients_listed())
    } else {
        text::read::to_recipients(&names.join(", "))
    }
}

/// The addresses of a cached recipient list ("Name <a@b>, c@d"), split at
/// the commas that end an address. The cache quotes a name that holds a
/// special (`"Doe, Jo" <a@b>`, escapes with `\`): nothing splits inside
/// those quotes. Older rows hold such names unquoted, so outside quotes a
/// comma splits only after a closing `>` or a bare address. A quote that
/// does not open the address is part of a name.
pub(super) fn split_list(list: &str) -> Vec<String> {
    let (mut out, mut at, mut angle) = (Vec::new(), 0, false);
    let (mut quoted, mut escaped) = (false, false);
    for (i, c) in list.char_indices() {
        if quoted {
            match c {
                _ if escaped => escaped = false,
                '\\' => escaped = true,
                '"' => quoted = false,
                _ => {}
            }
            continue;
        }
        match c {
            '"' if list[at..i].trim().is_empty() => quoted = true,
            '<' => angle = true,
            '>' => angle = false,
            ',' if !angle && ends_address(list[at..i].trim()) => {
                out.push(&list[at..i]);
                at = i + 1;
            }
            _ => {}
        }
    }
    out.push(&list[at..]);
    out.into_iter()
        .map(str::trim)
        .filter(|a| !a.is_empty())
        .map(str::to_owned)
        .collect()
}

/// Whether the text so far is a whole address: it ends in `>` or is a bare
/// address (an `@`, no space).
fn ends_address(text: &str) -> bool {
    text.ends_with('>') || (text.contains('@') && !text.contains(char::is_whitespace))
}

/// What a Drafts row shows for a cached message's recipients: the To line
/// and the key its stamp is tinted by (the first recipient's address).
pub(super) fn recipients_of(to: &str) -> (String, String) {
    let to = split_list(to);
    (to_line(&to), first_address(&to))
}

fn first_address(to: &[String]) -> String {
    let first = to.first().map(String::as_str).unwrap_or_default();
    Address::parse(first).map_or_else(|| first.to_owned(), |a| a.email)
}

/// The trimmed Message-IDs of the Drafts copies that a pending action of
/// `account` is removing for good. Goes through the same `leaves_drafts` as
/// #299's `drafts_to_forget`, so the two cannot drift.
pub(super) fn leaving<'a>(
    pending: impl Iterator<Item = &'a Action>,
    account: &str,
    folders: &[Folder],
) -> HashSet<String> {
    pending
        .filter(|action| action.target.account == account)
        .filter_map(|action| envio_sync::plan::drafts::leaves_drafts(action, folders))
        .map(|id| id.trim().to_owned())
        .collect()
}

#[cfg(test)]
mod tests;
