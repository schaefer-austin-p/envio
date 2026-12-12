//! The envelope from Graph's message properties, for a message whose
//! `internetMessageHeaders` are missing or partial (one made through the
//! API, or sent from Outlook itself). A header that is present wins; a
//! property only fills a gap. The result is header lines, so the rest of the
//! pipeline reads one shape.
//!
//! Graph has no property for `In-Reply-To` or `References`; those stay
//! absent unless the headers carried them.

use serde_json::Value;

use super::super::time::{rfc2822, rfc3339_ms};

type Headers = Vec<(String, String)>;

fn has(headers: &Headers, name: &str) -> bool {
    headers.iter().any(|(n, _)| n.eq_ignore_ascii_case(name))
}

/// One line: a CR or LF inside a value must not start another header.
fn one_line(s: &str) -> String {
    s.replace(['\r', '\n'], " ").trim().to_owned()
}

/// `"Name" <addr>` from a Graph recipient or sender holder, or `None`
/// without a usable address.
fn mailbox(holder: &Value) -> Option<String> {
    let addr = one_line(holder["emailAddress"]["address"].as_str()?);
    if !addr.contains('@') || addr.contains(['<', '>', ' ', ',']) {
        return None;
    }
    let name = one_line(holder["emailAddress"]["name"].as_str().unwrap_or_default());
    if name.is_empty() || name == addr {
        return Some(addr);
    }
    let quoted = name.replace('\\', "\\\\").replace('"', "\\\"");
    Some(format!("\"{quoted}\" <{addr}>"))
}

fn mailboxes(list: &Value) -> Option<String> {
    let joined = list
        .as_array()?
        .iter()
        .filter_map(mailbox)
        .collect::<Vec<_>>()
        .join(", ");
    (!joined.is_empty()).then_some(joined)
}

/// Adds each envelope header that `headers` lacks and the properties of `v`
/// can give. `received_ms` stands in for a missing `sentDateTime`.
pub fn fill(headers: &mut Headers, v: &Value, received_ms: i64) {
    let mut put = |name: &str, value: Option<String>| {
        if let Some(value) = value.filter(|s| !s.is_empty())
            && !has(headers, name)
        {
            headers.push((name.to_owned(), value));
        }
    };
    put(
        "From",
        mailbox(&v["from"]).or_else(|| mailbox(&v["sender"])),
    );
    put("To", mailboxes(&v["toRecipients"]));
    put("Cc", mailboxes(&v["ccRecipients"]));
    put("Subject", v["subject"].as_str().map(one_line));
    let sent = v["sentDateTime"].as_str().and_then(rfc3339_ms);
    put("Date", Some(rfc2822(sent.unwrap_or(received_ms))));
    put("Message-ID", v["internetMessageId"].as_str().map(one_line));
}

#[cfg(test)]
mod tests;
