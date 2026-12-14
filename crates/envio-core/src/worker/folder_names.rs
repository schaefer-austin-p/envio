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
}
