//! Links into the app: what a tap on a new-mail card sends. The card's
//! action is `envio://inbox/<account key>`; Lomiri's URL dispatcher starts
//! Envio with it, or hands it to the running one. Pure: anything that is not
//! exactly such a link parses to `None` and is ignored.
//!
//! The push helper (`envio-push-helper`, which depends on no workspace
//! crate) checks the same shape before it lets a card carry such an action;
//! keep the two in step.

/// Where a link goes.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Route {
    /// That account's Inbox.
    Inbox { account: String },
}

const SCHEME: &str = "envio://";
const INBOX: &str = "inbox/";
/// Longer than any key `fresh_key` makes (a millisecond stamp and a counter).
const MAX_KEY: usize = 40;

/// Whether `key` has the shape of an account key: digits and `-`. The same
/// shape `envio-store` makes, checked again here because a link comes from
/// outside. Anything else (a path, `..`, a query) never gets through.
fn is_key(key: &str) -> bool {
    !key.is_empty()
        && key.len() <= MAX_KEY
        && key
            .bytes()
            .all(|byte| byte.is_ascii_digit() || byte == b'-')
}

/// The route of `link`, or `None` for another scheme, another path, a
/// malformed key or anything trailing the key (query, fragment, slash).
/// The scheme and the `inbox` word match in any case, the key does not.
pub fn parse_link(link: &str) -> Option<Route> {
    let rest = strip_prefix_ignore_case(link.trim(), SCHEME)?;
    let key = strip_prefix_ignore_case(rest, INBOX)?;
    is_key(key).then(|| Route::Inbox {
        account: key.to_owned(),
    })
}

/// The link for `account`'s Inbox; `None` when the key is not a valid one.
pub fn inbox_link(account: &str) -> Option<String> {
    is_key(account).then(|| format!("{SCHEME}{INBOX}{account}"))
}

fn strip_prefix_ignore_case<'a>(text: &'a str, prefix: &str) -> Option<&'a str> {
    let head = text.get(..prefix.len())?;
    head.eq_ignore_ascii_case(prefix)
        .then(|| &text[prefix.len()..])
}

#[cfg(test)]
mod tests {
    use super::*;

    fn inbox(account: &str) -> Option<Route> {
        Some(Route::Inbox {
            account: account.into(),
        })
    }

    #[test]
    fn an_inbox_link_names_its_account() {
        assert_eq!(parse_link("envio://inbox/1700"), inbox("1700"));
        assert_eq!(parse_link("envio://inbox/1700-2"), inbox("1700-2"));
        assert_eq!(parse_link("ENVIO://Inbox/1700"), inbox("1700"));
        assert_eq!(parse_link("  envio://inbox/1700\n"), inbox("1700"));
    }

    #[test]
    fn a_link_made_for_an_account_parses_back() {
        let link = inbox_link("1700-3").unwrap();
        assert_eq!(link, "envio://inbox/1700-3");
        assert_eq!(parse_link(&link), inbox("1700-3"));
    }

    #[test]
    fn garbage_is_ignored() {
        for link in [
            "",
            "envio:",
            "envio://",
            "envio://inbox",
            "envio://inbox/",
            "envio://inbox//1700",
            "envio://inbox/1700/",
            "envio://inbox/1700?x=1",
            "envio://inbox/1700#top",
            "envio://inbox/../etc",
            "envio://inbox/17 00",
            "envio://inbox/abc",
            "envio://inbox/%31%37",
            "envio://settings/1700",
            "envio://other/1700",
            "envio:/inbox/1700",
            "enviooauth://inbox/1700",
            "mailto:a@example.org",
            "https://inbox/1700",
            "appid://envio.aps/envio/current-user-version",
            "inbox/1700",
            "é",
            "envio://inbox/é",
            "envi\u{e9}://",
        ] {
            assert_eq!(parse_link(link), None, "{link:?}");
        }
    }

    #[test]
    fn a_key_that_is_too_long_is_ignored() {
        let long = "1".repeat(MAX_KEY + 1);
        assert_eq!(parse_link(&format!("envio://inbox/{long}")), None);
        assert_eq!(inbox_link(&long), None);
        let fits = "1".repeat(MAX_KEY);
        assert_eq!(parse_link(&format!("envio://inbox/{fits}")), inbox(&fits));
    }

    #[test]
    fn no_link_is_made_for_a_bad_key() {
        assert_eq!(inbox_link(""), None);
        assert_eq!(inbox_link("a/b"), None);
        assert_eq!(inbox_link("1700?x"), None);
    }
}
