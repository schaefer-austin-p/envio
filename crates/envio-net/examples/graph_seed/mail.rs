//! The synthetic messages: deterministic per index, so a stopped run resumes
//! with the same mail. Every name, address, subject and body is invented
//! (`example.org` senders); only the recipient is the signed-in account.

use base64::Engine;
use serde_json::{Value, json};

/// The category every seeded message carries; `clean` deletes by it.
pub const CATEGORY: &str = "envio-seed";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Folder {
    Inbox,
    Archive,
    Projects,
    /// A child folder of `Projects`.
    Lark,
}

impl Folder {
    #[cfg(test)]
    pub const ALL: [Folder; 4] = [
        Folder::Inbox,
        Folder::Archive,
        Folder::Projects,
        Folder::Lark,
    ];
}

pub struct Seed {
    pub folder: Folder,
    /// Graph's message JSON for `POST /me/mailFolders/{id}/messages`.
    pub body: Value,
    /// Has an attachment: sent alone, not in a `$batch`.
    pub alone: bool,
    pub read: bool,
    /// Seconds since 1970, the received time.
    pub when: u64,
}

/// xorshift64*, seeded per index.
struct Rng(u64);

impl Rng {
    fn new(seed: u64) -> Self {
        Self(seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1)
    }

    fn next(&mut self) -> u64 {
        self.0 ^= self.0 >> 12;
        self.0 ^= self.0 << 25;
        self.0 ^= self.0 >> 27;
        self.0.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn below(&mut self, n: u64) -> u64 {
        self.next() % n.max(1)
    }

    fn pick<'a>(&mut self, items: &'a [&'a str]) -> &'a str {
        items[usize::try_from(self.below(items.len() as u64)).unwrap_or(0)]
    }

    /// True with `pct` percent.
    fn pct(&mut self, pct: u64) -> bool {
        self.below(100) < pct
    }
}

const PEOPLE: &[(&str, &str)] = &[
    ("Alice Marsh", "alice"),
    ("Bob Tanaka", "bob"),
    ("Carmen Ruiz", "carmen"),
    ("Dmitri Volkov", "dmitri"),
    ("Erin O'Neill", "erin"),
    ("Farid Haddad", "farid"),
    ("Greta Lund", "greta"),
    ("Hiro Sato", "hiro"),
    ("Ines Moreau", "ines"),
    ("Jonas Weber", "jonas"),
    ("Kemi Adeyemi", "kemi"),
    ("Lena Novak", "lena"),
];

const LISTS: &[(&str, &str)] = &[
    ("Lark Weekly", "news@lark.example.org"),
    ("Riverside Library", "notices@library.example.org"),
    ("Northwind Billing", "billing@northwind.example.org"),
];

const TOPICS: &[&str] = &[
    "timeline for the Lark launch",
    "notes from Thursday",
    "budget for next quarter",
    "the venue on the 14th",
    "draft of the handbook",
    "photos from the trip",
    "the shared calendar",
    "review of chapter 3",
    "dinner on Saturday",
    "server move this weekend",
    "invoice question",
    "the garden plot",
];

const OPENERS: &[&str] = &[
    "Thanks for sending this over.",
    "Quick follow-up on what we said earlier.",
    "I had another look at this last night.",
    "Here is where things stand.",
    "Sorry for the slow reply.",
];

const LINES: &[&str] = &[
    "The second option still looks best to me, mostly because it keeps the schedule simple.",
    "Could you check the numbers in the last table before Friday?",
    "I moved the meeting to 10:30 so everyone can make it.",
    "Let me know if anything in the list is missing.",
    "The printer on the second floor is fixed again.",
    "We agreed to keep the old layout for now and revisit it in spring.",
    "Attached is the version with your comments folded in.",
    "No rush on this one; next week is fine.",
];

fn person(rng: &mut Rng) -> (String, String) {
    let (name, local) = PEOPLE[usize::try_from(rng.below(PEOPLE.len() as u64)).unwrap_or(0)];
    (name.to_owned(), format!("{local}@example.org"))
}

/// Seconds since 1970 to `YYYY-MM-DDTHH:MM:SSZ`.
pub fn iso(secs: u64) -> String {
    let z = i64::try_from(secs / 86_400).unwrap_or(0) + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    let t = secs % 86_400;
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}Z",
        t / 3600,
        t % 3600 / 60,
        t % 60
    )
}

/// A CSV of about `bytes` bytes.
fn csv(rng: &mut Rng, bytes: usize) -> Vec<u8> {
    let mut out = String::from("date,item,qty,amount\n");
    let mut row = 0u64;
    while out.len() < bytes {
        row += 1;
        let item = rng.pick(&["paper", "toner", "cables", "chairs", "lamps", "tea"]);
        out.push_str(&format!(
            "2026-{:02}-{:02},{item},{},{}.{:02}\n",
            row % 12 + 1,
            row % 28 + 1,
            rng.below(40) + 1,
            rng.below(900) + 10,
            rng.below(100)
        ));
    }
    out.into_bytes()
}

fn folder_of(rng: &mut Rng) -> Folder {
    match rng.below(100) {
        0..82 => Folder::Inbox,
        82..88 => Folder::Archive,
        88..96 => Folder::Projects,
        _ => Folder::Lark,
    }
}

/// How many messages, over how many days back from `now` (seconds since 1970).
#[derive(Debug, Clone, Copy)]
pub struct Span {
    pub count: u64,
    pub days: u64,
    pub now: u64,
}

/// Message `i` of the span, newest first. `to` is the account's own address.
pub fn seed(i: u64, span: Span, to: &str) -> Seed {
    let Span { count, days, now } = span;
    let mut rng = Rng::new(i + 1);
    let step = days * 86_400 / count.max(1);
    let when = now.saturating_sub(i * step + rng.below(step.max(1)));
    let age_days = (now - when) / 86_400;
    let folder = folder_of(&mut rng);

    let list = rng.pct(15);
    let (name, from) = if list {
        let (n, a) = LISTS[usize::try_from(rng.below(LISTS.len() as u64)).unwrap_or(0)];
        (n.to_owned(), a.to_owned())
    } else {
        person(&mut rng)
    };
    let topic = rng.pick(TOPICS);
    let subject = if list {
        format!("{name}: issue {}", 400 - i % 400)
    } else if rng.pct(40) {
        format!("Re: {topic} (#{i})")
    } else {
        let t = topic[..1].to_uppercase() + &topic[1..];
        format!("{t} (#{i})")
    };

    let mut text = format!("{}\n\n", rng.pick(OPENERS));
    for _ in 0..rng.below(4) + 1 {
        text.push_str(rng.pick(LINES));
        text.push('\n');
    }
    text.push_str(&format!("\n{}\n", name.split(' ').next().unwrap_or("")));
    let html = rng.pct(35);
    let content = if html {
        let paras: String = text
            .split("\n\n")
            .map(|p| format!("<p>{}</p>", p.trim().replace('\n', "<br>")))
            .collect();
        format!("<html><body>{paras}</body></html>")
    } else {
        text
    };

    // Recent mail is more often unread, as in a real Inbox.
    let read = if age_days < 14 {
        rng.pct(55)
    } else {
        rng.pct(97)
    };
    let flagged = rng.pct(3);

    let mut body = json!({
        "subject": subject,
        "body": {"contentType": if html { "html" } else { "text" }, "content": content},
        "from": {"emailAddress": {"name": name, "address": from}},
        "sender": {"emailAddress": {"name": name, "address": from}},
        "toRecipients": [{"emailAddress": {"address": to}}],
        "categories": [CATEGORY],
        "internetMessageId": format!("<seed.{i}@envio.example.org>"),
        "singleValueExtendedProperties": [
            // PR_MESSAGE_FLAGS without MSGFLAG_UNSENT: a received message,
            // not a draft. 1 is MSGFLAG_READ.
            {"id": "Integer 0x0E07", "value": if read { "1" } else { "0" }},
            // PR_MESSAGE_DELIVERY_TIME (received) and PR_CLIENT_SUBMIT_TIME (sent).
            {"id": "SystemTime 0x0E06", "value": iso(when)},
            {"id": "SystemTime 0x0039", "value": iso(when.saturating_sub(40))},
        ],
    });
    if flagged {
        body["flag"] = json!({"flagStatus": "flagged"});
    }
    if !list && rng.pct(10) {
        let (cc_name, cc) = person(&mut rng);
        body["ccRecipients"] = json!([{"emailAddress": {"name": cc_name, "address": cc}}]);
    }
    // About 1 in 25 has an attachment; about 1 in 250 a large one (~1.5 MB).
    let attach = if i % 250 == 7 {
        Some(1_500_000)
    } else if rng.pct(4) {
        Some(usize::try_from(rng.below(150_000)).unwrap_or(0) + 2_000)
    } else {
        None
    };
    if let Some(size) = attach {
        let bytes = csv(&mut rng, size);
        body["attachments"] = json!([{
            "@odata.type": "#microsoft.graph.fileAttachment",
            "name": format!("report-{i}.csv"),
            "contentType": "text/csv",
            "contentBytes": base64::engine::general_purpose::STANDARD.encode(bytes),
        }]);
    }
    Seed {
        folder,
        body,
        alone: attach.is_some(),
        read,
        when,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: u64 = 1_797_000_000;
    const S: Span = Span {
        count: 3000,
        days: 730,
        now: NOW,
    };

    #[test]
    fn iso_formats_utc() {
        assert_eq!(iso(0), "1970-01-01T00:00:00Z");
        assert_eq!(iso(1_700_000_000), "2023-11-14T22:13:20Z");
    }

    #[test]
    fn the_same_index_gives_the_same_message() {
        let a = seed(42, S, "me@example.org");
        let b = seed(42, S, "me@example.org");
        assert_eq!(a.body, b.body);
    }

    #[test]
    fn messages_are_spread_newest_first_within_the_span() {
        let first = seed(0, S, "me@example.org");
        let last = seed(2999, S, "me@example.org");
        assert!(first.when > last.when);
        assert!(NOW - last.when <= 730 * 86_400);
    }

    #[test]
    fn every_folder_and_some_attachments_and_unread_appear() {
        let all: Vec<Seed> = (0..3000).map(|i| seed(i, S, "me@example.org")).collect();
        for f in Folder::ALL {
            assert!(all.iter().any(|s| s.folder == f), "{f:?}");
        }
        let alone = all.iter().filter(|s| s.alone).count();
        assert!((60..250).contains(&alone), "{alone}");
        assert!(all.iter().any(|s| !s.read));
        assert!(
            all.iter()
                .filter(|s| s.alone)
                .all(|s| s.body["attachments"].is_array())
        );
    }

    #[test]
    fn only_the_recipient_is_not_an_example_address() {
        let s = seed(5, S, "me@outlook.test");
        let text = s.body.to_string();
        assert_eq!(text.matches("me@outlook.test").count(), 1);
        assert!(
            s.body["from"]["emailAddress"]["address"]
                .as_str()
                .is_some_and(|a| a.ends_with("example.org"))
        );
    }
}
