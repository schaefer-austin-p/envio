use super::super::summary;
use crate::graph::model::GSummary;

fn header<'a>(s: &'a GSummary, name: &str) -> Option<&'a str> {
    s.headers
        .iter()
        .find(|(n, _)| n == name)
        .map(|(_, v)| v.as_str())
}

const PROPS: &str = r#""subject":"Re: Plan",
    "from":{"emailAddress":{"name":"Ann \"A\" Example","address":"ann@example.org"}},
    "sender":{"emailAddress":{"name":"Sec","address":"sec@example.org"}},
    "toRecipients":[{"emailAddress":{"name":"Bob","address":"bob@example.org"}},
        {"emailAddress":{"name":"","address":"carol@example.org"}}],
    "ccRecipients":[{"emailAddress":{"name":"Dan","address":"dan@example.org"}}],
    "sentDateTime":"2026-11-21T22:39:40.0000000Z",
    "internetMessageId":"<r1@example.org>""#;

fn with_props(extra: &str) -> GSummary {
    let body = format!(r#"{{"id":"m","receivedDateTime":"2026-11-21T22:39:44Z",{PROPS}{extra}}}"#);
    summary(body.as_bytes()).unwrap()
}

const ANN: &str = r#""Ann \"A\" Example" <ann@example.org>"#;

#[test]
fn a_reply_without_headers_gets_its_envelope_from_properties() {
    let s = with_props("");
    assert_eq!(header(&s, "From"), Some(ANN));
    assert_eq!(
        header(&s, "To"),
        Some(r#""Bob" <bob@example.org>, carol@example.org"#)
    );
    assert_eq!(header(&s, "Cc"), Some(r#""Dan" <dan@example.org>"#));
    assert_eq!(header(&s, "Subject"), Some("Re: Plan"));
    assert_eq!(header(&s, "Message-ID"), Some("<r1@example.org>"));
    assert_eq!(header(&s, "Date"), Some("Sat, 21 Nov 2026 22:39:40 +0000"));
    assert_eq!(s.received_ms, 1_795_300_784_000);
}

#[test]
fn the_sender_stands_in_for_a_missing_from_and_received_for_a_missing_sent_date() {
    let body = br#"{"id":"m","receivedDateTime":"2026-11-21T22:39:44Z",
        "sender":{"emailAddress":{"name":"Sec","address":"sec@example.org"}}}"#;
    let s = summary(body).unwrap();
    assert_eq!(header(&s, "From"), Some(r#""Sec" <sec@example.org>"#));
    assert_eq!(header(&s, "Date"), Some("Sat, 21 Nov 2026 22:39:44 +0000"));
    assert_eq!(header(&s, "Subject"), None);
    assert_eq!(header(&s, "To"), None);
}

#[test]
fn headers_win_over_properties() {
    let s = with_props(
        r#","internetMessageHeaders":[
        {"name":"From","value":"Real <real@example.org>"},
        {"name":"To","value":"you@example.org"},
        {"name":"cc","value":"cc@example.org"},
        {"name":"Subject","value":"Header subject"},
        {"name":"Date","value":"Sat, 21 Nov 2026 00:00:00 +0000"},
        {"name":"Message-ID","value":"<h@example.org>"}]"#,
    );
    assert_eq!(s.headers.len(), 6);
    assert_eq!(header(&s, "From"), Some("Real <real@example.org>"));
    assert_eq!(header(&s, "Subject"), Some("Header subject"));
    assert_eq!(header(&s, "Message-ID"), Some("<h@example.org>"));
    assert_eq!(header(&s, "Date"), Some("Sat, 21 Nov 2026 00:00:00 +0000"));
}

#[test]
fn partial_headers_fill_only_the_gaps() {
    let s = with_props(
        r#","internetMessageHeaders":[
        {"name":"Subject","value":"Header subject"},
        {"name":"In-Reply-To","value":"<p@example.org>"}]"#,
    );
    assert_eq!(header(&s, "Subject"), Some("Header subject"));
    assert_eq!(header(&s, "In-Reply-To"), Some("<p@example.org>"));
    assert_eq!(header(&s, "Message-ID"), Some("<r1@example.org>"));
    assert_eq!(header(&s, "From"), Some(ANN));
    assert_eq!(s.headers.iter().filter(|(n, _)| n == "Subject").count(), 1);
}

#[test]
fn a_property_cannot_start_another_header() {
    let body = br#"{"id":"m","receivedDateTime":"2026-11-21T22:39:44Z",
        "subject":"a\r\nBcc: x@example.org",
        "from":{"emailAddress":{"name":"N\r\nX: y","address":"a@example.org"}}}"#;
    let s = summary(body).unwrap();
    assert!(header(&s, "Subject").is_some_and(|v| !v.contains(['\r', '\n'])));
    assert!(header(&s, "From").is_some_and(|v| !v.contains(['\r', '\n'])));
}

#[test]
fn an_address_that_is_not_an_address_is_skipped() {
    let body = br#"{"id":"m","receivedDateTime":"2026-11-21T22:39:44Z",
        "from":{"emailAddress":{"name":"X","address":"/O=EXAMPLE/CN=X"}},
        "toRecipients":[{"emailAddress":{"name":"","address":""}}]}"#;
    let s = summary(body).unwrap();
    assert_eq!(header(&s, "From"), None);
    assert_eq!(header(&s, "To"), None);
}
