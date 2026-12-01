//! `Alert::to_postal_json` through the push helper's card builder: what
//! Postal does with a local `Post`. The helper is a bin crate with no
//! library, so its pure `card.rs` is compiled in here (it needs only
//! serde_json); core and the helper never depend on each other.

#[path = "../../envio-push-helper/src/card.rs"]
mod card;

use envio_core::Alert;
use serde_json::{Value, json};

fn generic() -> card::Text {
    card::Text {
        summary: "Envio".into(),
        new_mail: "New mail".into(),
        counted: |n| format!("{n} new"),
    }
}

fn through_helper(alert: &Alert) -> Value {
    let out = card::convert(alert.to_postal_json().as_bytes(), &generic());
    serde_json::from_str(&out).unwrap()
}

fn alert(summary: &str, body: &str) -> Alert {
    Alert {
        tag: "new-1700".into(),
        summary: summary.into(),
        body: body.into(),
        account: "1700".into(),
    }
}

#[test]
fn the_helper_keeps_the_text_of_a_local_alert() {
    let out = through_helper(&alert("Ana", "Lunch?"));
    let n = &out["notification"];
    assert_eq!(n["card"]["summary"], "Ana");
    assert_eq!(n["card"]["body"], "Lunch?");
    assert_eq!(n["card"]["popup"], true);
    assert_eq!(n["card"]["persist"], true);
    assert_eq!(n["card"]["actions"], json!(["envio://inbox/1700"]));
    assert_eq!(n["tag"], "new-1700");
    assert!(out.get("message").is_some());
}

#[test]
fn the_helper_keeps_long_text_to_its_limit_without_falling_back() {
    let long = "x".repeat(500);
    let out = through_helper(&alert(&long, &long));
    let card = &out["notification"]["card"];
    assert_eq!(card["summary"].as_str().unwrap().len(), 200);
    assert_ne!(card["summary"], "Envio");
}

/// The key shape is written three times: `envio-store` (what a key is),
/// `envio-core::route` (what a link may name) and the helper's `card.rs`
/// (what a card may link to). They must agree on every key.
#[test]
fn the_three_key_checks_agree() {
    let long = "1".repeat(40);
    let too_long = "1".repeat(41);
    let keys = [
        "1",
        "1700",
        "1700-2",
        "-",
        "",
        long.as_str(),
        too_long.as_str(),
        "ab",
        "A1",
        "1\n",
        "\n1",
        " 1",
        "1 ",
        "1/2",
        "..",
        "1?x",
        "\u{0661}\u{0662}",
        "\u{ff11}",
        "é",
    ];
    for key in keys {
        let link = format!("envio://inbox/{key}");
        let input = json!({"envio_local": true, "notification": {"card": {
            "summary": "a", "body": "b", "actions": [link]}}});
        let out: Value =
            serde_json::from_str(&card::convert(input.to_string().as_bytes(), &generic())).unwrap();
        let helper = out["notification"]["card"]["actions"] == json!([link]);
        let store = envio_store::is_account_key(key);
        let route = envio_core::route::parse_link(&link).is_some();
        let made = envio_core::route::inbox_link(key).is_some();
        // A link is capped at 40 characters; the store's check has no cap.
        let linkable = store && key.len() <= 40;
        assert_eq!(helper, linkable, "helper vs store for {key:?}");
        assert_eq!(route, linkable, "route vs store for {key:?}");
        assert_eq!(made, linkable, "inbox_link vs store for {key:?}");
    }
}
