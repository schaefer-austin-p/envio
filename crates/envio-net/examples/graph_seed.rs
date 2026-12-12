//! Fills a throwaway Outlook.com test account with synthetic mail through
//! Microsoft Graph, for the Graph backend's manual gate (#382 T20: the timed
//! big-mailbox first sync). A dev tool, not part of the app. Two steps, so a
//! person can sign in between them:
//!
//! ```text
//! cargo run -p envio-net --example graph_seed -- url
//! cargo run -p envio-net --example graph_seed -- seed '<redirect url>' [--count 3000] [--days 730]
//! cargo run -p envio-net --example graph_seed -- clean '<redirect url>'
//! ```
//!
//! `url` prints the sign-in URL (the app's own client ID and Graph scopes)
//! and saves the PKCE verifier and state to a file (mode 0600) under
//! `$XDG_RUNTIME_DIR`. After signing in, the browser fails to open
//! `enviooauth://callback?...`; pass that whole address to `seed` or `clean`.
//!
//! `seed` first runs a probe: it creates two messages, reads them back and
//! checks Graph stored them as received mail (not drafts) with the given
//! dates, read state and attachment, then deletes them. Only then does it
//! create the messages, about 82% in Inbox, the rest in Archive, "Seed
//! Projects" and its child "Lark". Creating a message sends nothing. Each
//! carries the category `envio-seed`. Progress is saved after every chunk
//! (`target/envio-graph-seed.json`), so a rerun of `url` + `seed` resumes
//! with the same messages and dates.
//!
//! `clean` deletes every message with that category for good, the two seed
//! folders, and the progress file.
//!
//! Only counts, step names, HTTP status and Graph error codes are printed:
//! never a token, address, subject or id.

#[path = "graph_record/api.rs"]
#[allow(dead_code)]
mod api;
#[path = "graph_seed/mail.rs"]
mod mail;

use std::io::Write;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::PathBuf;
use std::time::Duration;

use api::{Api, Q, enc, path_of};
use envio_net::graph::http::Http;
use envio_net::oauth::{
    CONSUMER_TENANT, Pkce, Provider, authorize_url, exchange_code, parse_redirect, refresh,
};
use envio_net::tls::Roots;
use mail::{CATEGORY, Folder};
use secrecy::{ExposeSecret, SecretString};
use serde_json::{Value, json};

const PROJECTS: &str = "Seed Projects";
const LARK: &str = "Lark";
/// `$batch` takes at most 20 requests.
const CHUNK: u64 = 20;

fn provider() -> Result<Provider, String> {
    Provider::microsoft_graph().ok_or_else(|| "this build has no Microsoft client ID".into())
}

fn runtime_dir() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .filter(|d| d.is_dir())
        .unwrap_or_else(target_dir)
}

fn target_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../target")
}

fn verifier_path() -> PathBuf {
    runtime_dir().join("envio-graph-seed-signin.json")
}

fn progress_path() -> PathBuf {
    target_dir().join("envio-graph-seed.json")
}

fn print_url() -> Result<(), String> {
    let p = provider()?;
    let pkce = Pkce::new();
    let path = verifier_path();
    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&path)
        .map_err(|e| format!("cannot create the verifier file: {e}"))?;
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600))
        .map_err(|e| e.to_string())?;
    let text = json!({"verifier": pkce.verifier.expose_secret(), "state": pkce.state});
    file.write_all(text.to_string().as_bytes())
        .map_err(|e| e.to_string())?;
    let url = authorize_url(&p, &pkce, "");
    println!("{}", url.strip_suffix("&login_hint=").unwrap_or(&url));
    Ok(())
}

/// The signed-in client, the refresh token and the account's own address.
struct Session {
    api: Api,
    refresh: Option<SecretString>,
    own: String,
}

impl Session {
    async fn sign_in(redirect: &str) -> Result<Self, String> {
        let p = provider()?;
        let path = verifier_path();
        let text =
            std::fs::read_to_string(&path).map_err(|_| "no saved sign-in: run `url` first")?;
        let _ = std::fs::remove_file(&path);
        let saved: Value =
            serde_json::from_str(&text).map_err(|_| "the saved sign-in is damaged".to_owned())?;
        let get = |k: &str| saved[k].as_str().unwrap_or_default().to_owned();
        let parsed = parse_redirect(redirect, &get("state"), &p.redirect_uri)
            .map_err(|e| format!("the redirect was not accepted: {e:?}"))?;
        let roots = Roots::system_or_bundled();
        let tokens = exchange_code(
            &p,
            &roots,
            &parsed.code,
            &SecretString::from(get("verifier")),
        )
        .await
        .map_err(|e| format!("sign-in failed: {e:?}"))?;
        let id = tokens.identity.ok_or("sign-in gave no identity")?;
        if id.tid.as_deref() != Some(CONSUMER_TENANT) {
            return Err("the account is not a personal Microsoft account (tid)".into());
        }
        let own = id
            .email
            .or(id.preferred_username)
            .ok_or("sign-in gave no address")?;
        eprintln!("signed in (personal Microsoft account)");
        Ok(Self {
            api: Api {
                http: Http::new("graph.microsoft.com", 443, roots),
                token: tokens.access,
            },
            refresh: tokens.refresh,
            own,
        })
    }

    /// A fresh access token after a 401.
    async fn renew(&mut self) -> Result<(), String> {
        let rt = self
            .refresh
            .clone()
            .ok_or("the token expired and there is no refresh token: run url + seed again")?;
        let tokens = refresh(&provider()?, &Roots::system_or_bundled(), &rt)
            .await
            .map_err(|e| format!("token refresh failed: {e:?}; run url + seed again"))?;
        self.api.token = tokens.access;
        if tokens.refresh.is_some() {
            self.refresh = tokens.refresh;
        }
        eprintln!("token renewed");
        Ok(())
    }

    /// A call that must succeed; renews the token once on a 401 and waits
    /// out a 429 or 503 a few times.
    #[allow(clippy::too_many_arguments)]
    async fn ok(
        &mut self,
        step: &str,
        method: &'static str,
        path: &str,
        body: Option<Value>,
    ) -> Result<Value, String> {
        let mut renewed = false;
        for attempt in 0..6 {
            let mut q = Q::new(step, method, path);
            if let Some(b) = &body {
                q = q.body(b.clone());
            }
            let (status, v) = self.api.call(q).await?;
            match status {
                200..300 => return Ok(v),
                401 if !renewed => {
                    self.renew().await?;
                    renewed = true;
                }
                429 | 503 | 504 => {
                    let wait = 5 * (attempt + 1);
                    eprintln!("{step}: HTTP {status}, waiting {wait} s");
                    tokio::time::sleep(Duration::from_secs(wait)).await;
                }
                _ => {
                    let code = v["error"]["code"].as_str().unwrap_or("-");
                    return Err(format!("{step}: HTTP {status}, Graph code {code}"));
                }
            }
        }
        Err(format!("{step}: still refused after retries"))
    }
}

/// Folder ids: Inbox, Archive, and the two seed folders (created if missing).
struct Folders {
    inbox: String,
    archive: String,
    projects: String,
    lark: String,
}

impl Folders {
    fn id(&self, f: Folder) -> &str {
        match f {
            Folder::Inbox => &self.inbox,
            Folder::Archive => &self.archive,
            Folder::Projects => &self.projects,
            Folder::Lark => &self.lark,
        }
    }
}

fn id_of(v: &Value) -> Result<String, String> {
    v["id"]
        .as_str()
        .map(str::to_owned)
        .ok_or_else(|| "a reply had no id".to_owned())
}

/// The id of the folder named `name` in the list at `path`, if any.
async fn find_folder(s: &mut Session, path: &str, name: &str) -> Result<Option<String>, String> {
    let list = s.ok("list folders", "GET", path, None).await?;
    Ok(list["value"]
        .as_array()
        .into_iter()
        .flatten()
        .find(|f| f["displayName"] == name)
        .and_then(|f| f["id"].as_str().map(str::to_owned)))
}

async fn ensure_folder(s: &mut Session, parent: &str, name: &str) -> Result<String, String> {
    let list = format!("{parent}?$top=100");
    if let Some(id) = find_folder(s, &list, name).await? {
        return Ok(id);
    }
    let made = s
        .ok(
            "create folder",
            "POST",
            parent,
            Some(json!({"displayName": name})),
        )
        .await?;
    eprintln!("created folder \"{name}\"");
    id_of(&made)
}

async fn folders(s: &mut Session) -> Result<Folders, String> {
    let inbox = id_of(
        &s.ok("Inbox", "GET", "/v1.0/me/mailFolders/inbox", None)
            .await?,
    )?;
    let archive = id_of(
        &s.ok("Archive", "GET", "/v1.0/me/mailFolders/archive", None)
            .await?,
    )?;
    let projects = ensure_folder(s, "/v1.0/me/mailFolders", PROJECTS).await?;
    let children = format!("/v1.0/me/mailFolders/{}/childFolders", enc(&projects));
    let lark = ensure_folder(s, &children, LARK).await?;
    Ok(Folders {
        inbox,
        archive,
        projects,
        lark,
    })
}

fn now_secs() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// Creates two messages, reads them back and checks how Graph stored them,
/// then deletes them. Stops the run when the mail would land as drafts or
/// with the wrong dates.
async fn probe(s: &mut Session, inbox: &str) -> Result<(), String> {
    let now = now_secs();
    let path = format!("/v1.0/me/mailFolders/{}/messages", enc(inbox));
    // One with a small attachment, then a plain one with the other read state.
    let all: Vec<mail::Seed> = (0..400)
        .map(|i| {
            mail::seed(
                i,
                mail::Span {
                    count: 3000,
                    days: 730,
                    now,
                },
                &s.own,
            )
        })
        .collect();
    let small = |m: &&mail::Seed| {
        m.alone
            && m.body["attachments"][0]["contentBytes"]
                .as_str()
                .is_some_and(|b| b.len() < 200_000)
    };
    let first = all
        .iter()
        .find(small)
        .ok_or("probe: no small-attachment message")?;
    let second = all
        .iter()
        .find(|m| !m.alone && m.read != first.read)
        .ok_or("probe: no plain message")?;
    let picks = [first, second];
    let mut failed = Vec::new();
    for (n, m) in picks.iter().take(2).enumerate() {
        let mut body = m.body.clone();
        body["subject"] = json!(format!("envio seed probe {}", n + 1));
        let made = s.ok("probe create", "POST", &path, Some(body)).await?;
        let id = id_of(&made)?;
        let get = format!(
            "/v1.0/me/messages/{}?$select=isDraft,isRead,receivedDateTime,internetMessageId,hasAttachments",
            enc(&id)
        );
        let back = s.ok("probe read", "GET", &get, None).await;
        let del = format!("/v1.0/me/messages/{}/permanentDelete", enc(&id));
        let _ = s.ok("probe delete", "POST", &del, None).await;
        let back = back?;
        let want_when = mail::iso(m.when);
        let got_when = back["receivedDateTime"].as_str().unwrap_or("");
        let checks = [
            ("not a draft", back["isDraft"] == false, true),
            ("read state", back["isRead"] == m.read, false),
            (
                "received date",
                got_when.get(..19) == want_when.get(..19),
                true,
            ),
            (
                "Message-ID",
                back["internetMessageId"] == m.body["internetMessageId"],
                false,
            ),
            ("attachment", back["hasAttachments"] == m.alone, false),
        ];
        for (name, pass, fatal) in checks {
            eprintln!(
                "probe {}: {name}: {}",
                n + 1,
                if pass { "ok" } else { "FAILED" }
            );
            if !pass {
                failed.push((name, fatal));
            }
        }
    }
    if failed.iter().any(|(_, fatal)| *fatal) {
        return Err("probe: Graph does not store the mail as needed; nothing was seeded".into());
    }
    if !failed.is_empty() {
        eprintln!("probe: some checks failed (not fatal), seeding anyway");
    }
    Ok(())
}

#[derive(Clone, Copy)]
struct Plan {
    count: u64,
    days: u64,
    now: u64,
    next: u64,
}

fn load_progress(count: u64, days: u64) -> Plan {
    let saved = std::fs::read_to_string(progress_path())
        .ok()
        .and_then(|t| serde_json::from_str::<Value>(&t).ok());
    if let Some(v) = saved {
        let get = |k: &str| v[k].as_u64().unwrap_or(0);
        if get("count") == count && get("days") == days && get("now") > 0 {
            return Plan {
                count,
                days,
                now: get("now"),
                next: get("next"),
            };
        }
    }
    Plan {
        count,
        days,
        now: now_secs(),
        next: 0,
    }
}

fn save_progress(p: &Plan) -> Result<(), String> {
    let v = json!({"count": p.count, "days": p.days, "now": p.now, "next": p.next});
    std::fs::create_dir_all(target_dir()).map_err(|e| e.to_string())?;
    std::fs::write(progress_path(), v.to_string()).map_err(|e| e.to_string())
}

/// Sends `reqs` as one `$batch`, retrying the sub-requests Graph throttled.
/// Returns the number that failed for good.
async fn batch(s: &mut Session, mut reqs: Vec<Value>) -> Result<u64, String> {
    let mut failed = 0;
    for attempt in 0..6u64 {
        if reqs.is_empty() {
            break;
        }
        let res = s
            .ok(
                "batch",
                "POST",
                "/v1.0/$batch",
                Some(json!({"requests": reqs})),
            )
            .await?;
        let mut retry = Vec::new();
        let mut wait = 0u64;
        let mut renew = false;
        for r in res["responses"].as_array().into_iter().flatten() {
            let status = r["status"].as_u64().unwrap_or(0);
            let id = r["id"].as_str().unwrap_or("");
            let again = || reqs.iter().find(|q| q["id"] == id).cloned();
            match status {
                200..300 => {}
                401 | 429 | 503 | 504 => {
                    renew |= status == 401;
                    let after = r["headers"]["Retry-After"]
                        .as_str()
                        .and_then(|a| a.parse::<u64>().ok())
                        .unwrap_or(5);
                    wait = wait.max(after.min(60));
                    retry.extend(again());
                }
                _ => {
                    let code = r["body"]["error"]["code"].as_str().unwrap_or("-");
                    eprintln!("a message failed: HTTP {status}, Graph code {code}");
                    failed += 1;
                }
            }
        }
        if renew {
            s.renew().await?;
        }
        if !retry.is_empty() && attempt < 5 {
            eprintln!("{} throttled, waiting {wait} s", retry.len());
            tokio::time::sleep(Duration::from_secs(wait)).await;
        } else if !retry.is_empty() {
            failed += retry.len() as u64;
            retry.clear();
        }
        reqs = retry;
    }
    Ok(failed)
}

async fn seed(redirect: &str, count: u64, days: u64) -> Result<(), String> {
    let mut s = Session::sign_in(redirect).await?;
    let f = folders(&mut s).await?;
    probe(&mut s, &f.inbox).await?;
    let mut plan = load_progress(count, days);
    if plan.next > 0 {
        eprintln!("resuming at message {} of {count}", plan.next);
    }
    let started = std::time::Instant::now();
    let mut failed = 0u64;
    while plan.next < count {
        let end = (plan.next + CHUNK).min(count);
        let mut reqs = Vec::new();
        let mut alone = Vec::new();
        for i in plan.next..end {
            let m = mail::seed(
                i,
                mail::Span {
                    count,
                    days,
                    now: plan.now,
                },
                &s.own,
            );
            let url = format!("/me/mailFolders/{}/messages", enc(f.id(m.folder)));
            if m.alone {
                alone.push((url, m.body));
            } else {
                reqs.push(json!({
                    "id": i.to_string(),
                    "method": "POST",
                    "url": url,
                    "headers": {"Content-Type": "application/json"},
                    "body": m.body,
                }));
            }
        }
        failed += batch(&mut s, reqs).await?;
        for (url, body) in alone {
            let path = format!("/v1.0{url}");
            if let Err(e) = s
                .ok("create with attachment", "POST", &path, Some(body))
                .await
            {
                eprintln!("{e}");
                failed += 1;
            }
        }
        plan.next = end;
        save_progress(&plan)?;
        if end.is_multiple_of(200) || end == count {
            eprintln!(
                "{end}/{count} done, {failed} failed, {} s",
                started.elapsed().as_secs()
            );
        }
    }
    eprintln!("seeded: {count} messages over {days} days, {failed} failed");
    Ok(())
}

async fn clean(redirect: &str) -> Result<(), String> {
    let mut s = Session::sign_in(redirect).await?;
    let mut path = format!(
        "/v1.0/me/messages?$filter=categories/any(c:c%20eq%20'{CATEGORY}')&$select=id&$top=200"
    );
    let mut ids = Vec::new();
    loop {
        let page = s.ok("list seeded", "GET", &path, None).await?;
        for m in page["value"].as_array().into_iter().flatten() {
            ids.extend(m["id"].as_str().map(str::to_owned));
        }
        match page["@odata.nextLink"].as_str() {
            Some(next) => path = path_of(next)?,
            None => break,
        }
    }
    eprintln!("deleting {} seeded messages", ids.len());
    let mut failed = 0;
    for (n, chunk) in ids.chunks(20).enumerate() {
        let reqs = chunk
            .iter()
            .enumerate()
            .map(|(k, id)| {
                json!({
                    "id": k.to_string(),
                    "method": "POST",
                    "url": format!("/me/messages/{}/permanentDelete", enc(id)),
                })
            })
            .collect();
        failed += batch(&mut s, reqs).await?;
        if (n + 1) % 10 == 0 {
            eprintln!("{} deleted", (n + 1) * 20);
        }
    }
    if let Some(id) = find_folder(&mut s, "/v1.0/me/mailFolders?$top=100", PROJECTS).await? {
        let del = format!("/v1.0/me/mailFolders/{}", enc(&id));
        s.ok("delete folder", "DELETE", &del, None).await?;
        eprintln!("deleted folder \"{PROJECTS}\" (and \"{LARK}\")");
    }
    let _ = std::fs::remove_file(progress_path());
    eprintln!("cleaned: {} messages, {failed} failed", ids.len());
    Ok(())
}

fn flag(args: &[&str], name: &str, default: u64) -> Result<u64, String> {
    match args.iter().position(|a| *a == name) {
        None => Ok(default),
        Some(i) => args
            .get(i + 1)
            .and_then(|v| v.parse().ok())
            .filter(|v| *v > 0)
            .ok_or_else(|| format!("{name} needs a positive number")),
    }
}

#[tokio::main(flavor = "current_thread")]
async fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    let result = match args.as_slice() {
        ["url"] => print_url(),
        ["seed", redirect, rest @ ..] => match (flag(rest, "--count", 3000), flag(rest, "--days", 730)) {
            (Ok(count), Ok(days)) => seed(redirect, count, days).await,
            (Err(e), _) | (_, Err(e)) => Err(e),
        },
        ["clean", redirect] => clean(redirect).await,
        _ => Err(
            "usage: graph_seed url | graph_seed seed '<redirect url>' [--count N] [--days D] | graph_seed clean '<redirect url>'"
                .into(),
        ),
    };
    if let Err(e) = result {
        eprintln!("error: {e}");
        std::process::exit(1);
    }
}
