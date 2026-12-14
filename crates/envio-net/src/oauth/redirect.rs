//! The authorize URL and the redirect that comes back.

use super::urlenc::{decode, form, safe_code};
use super::{Pkce, Provider};
use secrecy::SecretString;

/// A redirect longer than this is not ours.
const MAX_URL: usize = 8 * 1024;

pub struct Redirect {
    pub code: SecretString,
    pub state: String,
}

impl std::fmt::Debug for Redirect {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Redirect").finish_non_exhaustive()
    }
}

/// What an `access_denied` redirect says beyond the bare code: only parts
/// that cannot carry the user's address are kept.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Denial {
    /// `error_subcode` (Microsoft: `cancel` when the user pressed Cancel).
    pub subcode: Option<String>,
    /// The number of the `AADSTSnnnn` code at the start of Microsoft's
    /// `error_description`; the rest of the description is dropped.
    pub aadsts: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RedirectError {
    /// The sign-in was declined (`access_denied`): by the user, or on the
    /// way to an admin's approval.
    Denied(Denial),
    /// The `state` is missing or is not this attempt's.
    Mismatch,
    /// Not our redirect, or no usable code.
    Malformed,
    /// The provider's `error` code (never its description).
    Server(String),
}

pub fn authorize_url(p: &Provider, pkce: &Pkce, login_hint: &str) -> String {
    let query = form(&[
        ("response_type", "code"),
        ("client_id", &p.client_id),
        ("redirect_uri", &p.redirect_uri),
        ("scope", p.scopes),
        ("state", &pkce.state),
        ("code_challenge", &pkce.challenge),
        ("code_challenge_method", "S256"),
        ("login_hint", login_hint),
    ]);
    format!("{}?{query}", p.authorize_url)
}

/// Equality that does not stop at the first differing byte (the length is
/// not secret). `ring`'s own helper is deprecated.
fn same_bytes(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

#[derive(Default)]
struct Params {
    code: Option<String>,
    state: Option<String>,
    error: Option<String>,
    subcode: Option<String>,
    description: Option<String>,
}

fn params(query: &str) -> Result<Params, RedirectError> {
    let mut out = Params::default();
    for pair in query.split('&').filter(|p| !p.is_empty()) {
        let (k, v) = pair.split_once('=').unwrap_or((pair, ""));
        let key = decode(k).ok_or(RedirectError::Malformed)?;
        // Detail only: a bad or repeated one is dropped, never fatal.
        let detail = match key.as_str() {
            "error_subcode" => Some(&mut out.subcode),
            "error_description" => Some(&mut out.description),
            _ => None,
        };
        if let Some(detail) = detail {
            if detail.is_none() {
                *detail = decode(v);
            }
            continue;
        }
        let slot = match key.as_str() {
            "code" => &mut out.code,
            "state" => &mut out.state,
            "error" => &mut out.error,
            _ => continue,
        };
        if slot
            .replace(decode(v).ok_or(RedirectError::Malformed)?)
            .is_some()
        {
            return Err(RedirectError::Malformed);
        }
    }
    Ok(out)
}

/// Check a redirect against this attempt: exact scheme and host (one optional
/// `/`, an empty path, may follow the host: morph-browser dispatches
/// `enviooauth://callback/?...`), the provider's `error` (only its code is
/// kept), the `state` in constant time, then the code.
pub fn parse_redirect(
    url: &str,
    expect_state: &str,
    redirect_uri: &str,
) -> Result<Redirect, RedirectError> {
    if url.len() > MAX_URL {
        return Err(RedirectError::Malformed);
    }
    let url = url.split('#').next().unwrap_or("");
    let query = url
        .strip_prefix(redirect_uri)
        .map(|rest| rest.strip_prefix('/').unwrap_or(rest))
        .and_then(|rest| rest.strip_prefix('?'))
        .ok_or(RedirectError::Malformed)?;
    let p = params(query)?;
    // The state comes first, errors included (RFC 6749 4.1.2.1 echoes it on
    // error responses), so a forged `?error=access_denied` cannot cancel a
    // pending sign-in.
    let state = p.state.unwrap_or_default();
    if !same_bytes(state.as_bytes(), expect_state.as_bytes()) {
        return Err(RedirectError::Mismatch);
    }
    if let Some(e) = p.error {
        return Err(if e == "access_denied" {
            RedirectError::Denied(Denial {
                subcode: p.subcode.as_deref().map(safe_code),
                aadsts: p.description.as_deref().and_then(aadsts),
            })
        } else {
            RedirectError::Server(safe_code(&e))
        });
    }
    match p.code {
        Some(code) if !code.is_empty() => Ok(Redirect {
            code: SecretString::from(code),
            state,
        }),
        _ => Err(RedirectError::Malformed),
    }
}

/// `AADSTS65004: User declined...` → 65004. Only the leading code is read.
fn aadsts(description: &str) -> Option<u32> {
    let digits = description.trim_start().strip_prefix("AADSTS")?;
    let end = digits
        .find(|c: char| !c.is_ascii_digit())
        .unwrap_or(digits.len());
    digits
        .get(..end)
        .filter(|d| (1..=9).contains(&d.len()))?
        .parse()
        .ok()
}

#[cfg(test)]
mod tests;
