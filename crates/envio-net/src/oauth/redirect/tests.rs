use super::*;

#[test]
fn an_unsafe_error_value_is_not_echoed() {
    for e in ["a%40x", "for%20user%40example.org", &"a".repeat(65), ""] {
        let url = format!("enviooauth://callback?error={e}&state=s");
        let got = parse_redirect(&url, "s", "enviooauth://callback").err();
        assert_eq!(
            got,
            Some(RedirectError::Server("unknown".to_owned())),
            "{e}"
        );
    }
}

#[test]
fn an_error_with_a_wrong_or_missing_state_is_a_mismatch() {
    // A forged link must not cancel a pending sign-in.
    for url in [
        "enviooauth://callback?error=access_denied&state=other",
        "enviooauth://callback?error=access_denied",
        "enviooauth://callback?error=server_error&state=other",
        "enviooauth://callback?error=server_error",
    ] {
        let got = parse_redirect(url, "s", "enviooauth://callback").err();
        assert_eq!(got, Some(RedirectError::Mismatch), "{url}");
    }
}

#[test]
fn a_fragment_is_ignored() {
    let uri = "enviooauth://callback";
    let r = parse_redirect("enviooauth://callback?code=c&state=s#state=evil", "s", uri).unwrap();
    assert_eq!(secrecy::ExposeSecret::expose_secret(&r.code), "c");
    let got = parse_redirect("enviooauth://callback?state=s#code=c", "s", uri).err();
    assert_eq!(got, Some(RedirectError::Malformed));
}
use secrecy::ExposeSecret;

const URI: &str = "enviooauth://callback";

fn provider() -> Provider {
    Provider::microsoft_template().with_client_id("cid-1")
}

fn query_of(url: &str) -> (String, Vec<(String, String)>) {
    let (base, q) = url.split_once('?').unwrap();
    let pairs = q
        .split('&')
        .map(|kv| {
            let (k, v) = kv.split_once('=').unwrap();
            (k.to_owned(), v.to_owned())
        })
        .collect();
    (base.to_owned(), pairs)
}

fn get<'a>(pairs: &'a [(String, String)], key: &str) -> &'a str {
    let hits: Vec<_> = pairs.iter().filter(|(k, _)| k == key).collect();
    assert_eq!(hits.len(), 1, "{key}");
    &hits[0].1
}

fn err(url: &str, state: &str) -> Option<RedirectError> {
    parse_redirect(url, state, URI).err()
}

#[test]
fn authorize_url_has_every_parameter_encoded() {
    let pkce = Pkce::from_parts("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", "st4te");
    let url = authorize_url(&provider(), &pkce, "a+b@example.org");
    let (base, q) = query_of(&url);
    assert_eq!(
        base,
        "https://login.microsoftonline.com/common/oauth2/v2.0/authorize"
    );
    assert_eq!(q.len(), 8);
    assert_eq!(get(&q, "response_type"), "code");
    assert_eq!(get(&q, "client_id"), "cid-1");
    assert_eq!(get(&q, "redirect_uri"), "enviooauth%3A%2F%2Fcallback");
    let scope = get(&q, "scope");
    assert!(scope.starts_with("https%3A%2F%2Foutlook.office.com%2FIMAP.AccessAsUser.All%20"));
    assert!(!scope.contains(' '));
    assert_eq!(get(&q, "state"), "st4te");
    assert_eq!(
        get(&q, "code_challenge"),
        "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
    );
    assert_eq!(get(&q, "code_challenge_method"), "S256");
    assert_eq!(get(&q, "login_hint"), "a%2Bb%40example.org");
}

#[test]
fn a_hint_cannot_inject_parameters() {
    let pkce = Pkce::from_parts("v", "s");
    let url = authorize_url(&provider(), &pkce, "x&state=evil#frag y");
    let (_, q) = query_of(&url);
    assert_eq!(get(&q, "state"), "s");
    assert_eq!(get(&q, "login_hint"), "x%26state%3Devil%23frag%20y");
    assert!(!url.contains('#'));
}

#[test]
fn a_good_redirect_parses() {
    let r = parse_redirect("enviooauth://callback?code=ab%20c&state=xyz", "xyz", URI).unwrap();
    assert_eq!(r.code.expose_secret(), "ab c");
    assert_eq!(r.state, "xyz");
}

#[test]
fn a_wrong_state_is_a_mismatch() {
    for url in [
        "enviooauth://callback?code=c&state=xyZ",
        "enviooauth://callback?code=c&state=xy",
        "enviooauth://callback?code=c&state=xyzz",
        "enviooauth://callback?code=c",
    ] {
        assert_eq!(err(url, "xyz"), Some(RedirectError::Mismatch), "{url}");
    }
}

#[test]
fn a_wrong_scheme_or_host_is_malformed() {
    for url in [
        "enviooauth://evil?code=c&state=s",
        "enviooauth://callback.evil?code=c&state=s",
        "enviooauth://callbackx?code=c&state=s",
        "other://callback?code=c&state=s",
        "https://callback?code=c&state=s",
        "enviooauth://callback/path?code=c&state=s",
        "mailto:a@example.org",
        "",
    ] {
        assert_eq!(err(url, "s"), Some(RedirectError::Malformed), "{url}");
    }
}

#[test]
fn access_denied_is_denied() {
    let url =
        "enviooauth://callback?error=access_denied&error_description=user%40example.org&state=s";
    assert_eq!(
        err(url, "s"),
        Some(RedirectError::Denied(Denial::default()))
    );
}

#[test]
fn a_denial_keeps_the_subcode_and_the_aadsts_number_only() {
    let url = "enviooauth://callback?error=access_denied&error_subcode=cancel\
               &error_description=AADSTS65004%3A+User+user%40example.org+declined.&state=s";
    let e = err(url, "s").unwrap();
    let want = Denial {
        subcode: Some("cancel".to_owned()),
        aadsts: Some(65004),
    };
    assert_eq!(e, RedirectError::Denied(want));
    assert!(!format!("{e:?}").contains("example.org"));
}

#[test]
fn a_denial_drops_an_unsafe_subcode_and_a_description_without_a_code() {
    for (sub, desc, want_sub) in [
        ("a%40x", "AADSTSx", Some("unknown")),
        ("cancel", "user%40example.org", Some("cancel")),
        ("cancel", "AADSTS1234567890", Some("cancel")),
    ] {
        let url = format!(
            "enviooauth://callback?error=access_denied&error_subcode={sub}\
             &error_description={desc}&state=s"
        );
        let want = Denial {
            subcode: want_sub.map(str::to_owned),
            aadsts: None,
        };
        assert_eq!(err(&url, "s"), Some(RedirectError::Denied(want)), "{desc}");
    }
}

#[test]
fn another_error_keeps_only_the_code() {
    let url = "enviooauth://callback?error=server_error&error_description=for%20user%40example.org&state=s";
    let e = err(url, "s").unwrap();
    assert_eq!(e, RedirectError::Server("server_error".to_owned()));
    assert!(!format!("{e:?}").contains("example.org"));
}

#[test]
fn a_missing_code_is_malformed() {
    for url in [
        "enviooauth://callback?state=s",
        "enviooauth://callback?code=&state=s",
        "enviooauth://callback",
    ] {
        assert_eq!(err(url, "s"), Some(RedirectError::Malformed), "{url}");
    }
}

#[test]
fn repeated_parameters_are_malformed() {
    for url in [
        "enviooauth://callback?code=a&code=b&state=s",
        "enviooauth://callback?code=a&state=s&state=s",
    ] {
        assert_eq!(err(url, "s"), Some(RedirectError::Malformed), "{url}");
    }
}

#[test]
fn a_huge_query_is_malformed() {
    let url = format!("enviooauth://callback?code={}&state=s", "a".repeat(20_000));
    assert_eq!(err(&url, "s"), Some(RedirectError::Malformed));
}

#[test]
fn debug_hides_the_code() {
    let r = parse_redirect("enviooauth://callback?code=CODE-MARKER&state=s", "s", URI).unwrap();
    assert!(!format!("{r:?}").contains("CODE-MARKER"));
}

#[test]
fn a_trailing_slash_before_the_query_is_accepted() {
    // morph-browser dispatches `enviooauth://callback/?...`.
    let r = parse_redirect("enviooauth://callback/?code=c&state=xyz", "xyz", URI).unwrap();
    assert_eq!(r.code.expose_secret(), "c");
    let url = "enviooauth://callback/?code=c&state=bad";
    assert_eq!(err(url, "xyz"), Some(RedirectError::Mismatch));
}

#[test]
fn only_one_empty_path_segment_is_accepted() {
    for url in [
        "enviooauth://callback//?code=c&state=xyz",
        "enviooauth://callback/x?code=c&state=xyz",
        "enviooauth://callbackx?code=c&state=xyz",
        "enviooauth://other/?code=c&state=xyz",
    ] {
        assert_eq!(err(url, "xyz"), Some(RedirectError::Malformed), "{url}");
    }
}

#[test]
fn a_bad_or_repeated_detail_does_not_spoil_the_denial() {
    for url in [
        "enviooauth://callback?error=access_denied&error_description=%ZZ&state=s",
        "enviooauth://callback?error=access_denied&error_subcode=%FF&state=s",
        "enviooauth://callback?error=access_denied&error_subcode=cancel\
         &error_subcode=other&error_description=AADSTS65004&error_description=x&state=s",
    ] {
        assert!(
            matches!(err(url, "s"), Some(RedirectError::Denied(_))),
            "{url}"
        );
    }
    let url = "enviooauth://callback?error=access_denied&error_subcode=cancel\
               &error_subcode=other&error_description=AADSTS65004&state=s";
    let want = Denial {
        subcode: Some("cancel".to_owned()),
        aadsts: Some(65004),
    };
    assert_eq!(err(url, "s"), Some(RedirectError::Denied(want)));
}
