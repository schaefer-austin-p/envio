//! Folder names for people.

use envio_store::FolderRole;

use crate::i18n::tr;

/// The translated name a folder with a role is shown under, `None` for one
/// without. The same words as `qml/components/FolderLabel.qml`, so the
/// worker can tell when a plain folder would look the same.
pub fn role_name(role: FolderRole) -> Option<String> {
    let msgid = match role {
        FolderRole::Inbox => "Inbox",
        FolderRole::Sent => "Sent",
        FolderRole::Drafts => "Drafts",
        FolderRole::Trash => "Trash",
        FolderRole::Archive => "Archive",
        FolderRole::Junk => "Junk",
        FolderRole::Other => return None,
    };
    Some(tr(msgid))
}
