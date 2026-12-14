//! Keeps two folders of an account from showing the same name (#536).

use envio_store::FolderRole;

use crate::api::view::FolderRow;

/// A folder with a role shows its role name ("Junk"), a plain one its last
/// path segment. When a plain folder's name matches a role name, ignoring
/// case, the role folder also shows its server path ("Junk (unsolbox)"). If
/// that path is the role name itself, the clashing plain folders show their
/// full path instead. `role_name` gives the shown name of a role.
pub(super) fn qualify(rows: &mut [FolderRow], role_name: impl Fn(FolderRole) -> Option<String>) {
    let plain_name = |r: &FolderRow| (r.role == FolderRole::Other).then(|| r.name.to_lowercase());
    for i in 0..rows.len() {
        let Some(shown) = role_name(rows[i].role).map(|s| s.to_lowercase()) else {
            continue;
        };
        let clashing: Vec<usize> = (0..rows.len())
            .filter(|&j| plain_name(&rows[j]).as_deref() == Some(shown.as_str()))
            .collect();
        if clashing.is_empty() {
            continue;
        }
        if rows[i].path.to_lowercase() == shown {
            for j in clashing {
                rows[j].qualifier = rows[j].path.clone();
            }
        } else {
            rows[i].qualifier = rows[i].path.clone();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use envio_store::FolderId;

    fn row(id: i64, path: &str, role: FolderRole) -> FolderRow {
        FolderRow {
            id: FolderId(id),
            path: path.into(),
            name: path.rsplit(['/', '.']).next().unwrap_or(path).into(),
            role,
            unread: 0,
            qualifier: String::new(),
        }
    }

    fn english(role: FolderRole) -> Option<String> {
        Some(
            match role {
                FolderRole::Inbox => "Inbox",
                FolderRole::Junk => "Junk",
                FolderRole::Sent => "Sent",
                FolderRole::Other => return None,
                _ => "Elsewhere",
            }
            .to_owned(),
        )
    }

    fn qualifiers(mut rows: Vec<FolderRow>) -> Vec<String> {
        qualify(&mut rows, english);
        rows.into_iter().map(|r| r.qualifier).collect()
    }

    #[test]
    fn no_clash_shows_no_server_names() {
        let rows = vec![
            row(1, "INBOX", FolderRole::Inbox),
            row(2, "Spam", FolderRole::Junk),
            row(3, "Work", FolderRole::Other),
        ];
        assert_eq!(qualifiers(rows), ["", "", ""]);
    }

    #[test]
    fn a_plain_folder_named_like_a_role_names_the_role_folder() {
        let rows = vec![
            row(1, "unsolbox", FolderRole::Junk),
            row(2, "Junk", FolderRole::Other),
        ];
        assert_eq!(qualifiers(rows), ["unsolbox", ""]);
    }

    #[test]
    fn the_clash_ignores_case_and_depth() {
        let rows = vec![
            row(1, "[Gmail]/Spam", FolderRole::Junk),
            row(2, "Archive/JUNK", FolderRole::Other),
        ];
        assert_eq!(qualifiers(rows), ["[Gmail]/Spam", ""]);
    }

    #[test]
    fn a_role_folder_at_its_role_name_leaves_the_plain_ones_their_path() {
        let rows = vec![
            row(1, "Junk", FolderRole::Junk),
            row(2, "INBOX/Junk", FolderRole::Other),
            row(3, "Old.junk", FolderRole::Other),
            row(4, "Work", FolderRole::Other),
        ];
        assert_eq!(qualifiers(rows), ["", "INBOX/Junk", "Old.junk", ""]);
    }

    #[test]
    fn the_translated_name_is_what_counts() {
        let german = |role| (role == FolderRole::Junk).then(|| "Spam".to_owned());
        let mut rows = vec![
            row(1, "Junk", FolderRole::Junk),
            row(2, "Spam", FolderRole::Other),
        ];
        qualify(&mut rows, german);
        assert_eq!(rows[0].qualifier, "Junk");
        assert_eq!(rows[1].qualifier, "");
    }

    #[test]
    fn the_worker_lists_the_role_folder_with_its_path() {
        use crate::api::event::Event;
        use crate::worker::testing::{Sink, open, seed};

        let dir = tempfile::tempdir().unwrap();
        let (config, seeded) = seed(dir.path());
        let sink = Sink::default();
        let w = open(&config, &sink);
        for (path, role) in [("unsolbox", FolderRole::Junk), ("Junk", FolderRole::Other)] {
            w.store
                .db
                .upsert_folder(&seeded.account, path, role)
                .unwrap();
        }
        w.list_folders(&seeded.account);
        let rows = sink
            .events()
            .into_iter()
            .rev()
            .find_map(|e| match e {
                Event::Folders { folders, .. } => Some(folders),
                _ => None,
            })
            .expect("a Folders event");
        let shown = |path: &str| {
            let row = rows.iter().find(|r| r.path == path).unwrap();
            (row.role, row.qualifier.clone())
        };
        assert_eq!(shown("unsolbox"), (FolderRole::Junk, "unsolbox".to_owned()));
        assert_eq!(shown("Junk"), (FolderRole::Other, String::new()));
    }

    /// The worker compares with the words FolderLabel.qml shows.
    #[test]
    fn role_names_match_the_folder_label() {
        let qml = include_str!("../../../../qml/components/FolderLabel.qml");
        for role in [
            FolderRole::Inbox,
            FolderRole::Sent,
            FolderRole::Drafts,
            FolderRole::Trash,
            FolderRole::Archive,
            FolderRole::Junk,
        ] {
            let name = crate::text::folder::role_name(role).unwrap();
            assert!(qml.contains(&format!("qsTr(\"{name}\")")), "{name}");
        }
        assert_eq!(crate::text::folder::role_name(FolderRole::Other), None);
    }
}
