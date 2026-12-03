//! "Search on server": the server's answer for one folder, cached.

use std::collections::BTreeSet;

use envio_net::NetError;
use envio_store::{FolderId, MessageRowId};

use super::Local;
use super::folders::store_summaries;
use crate::error::{Result, SyncError};
use crate::plan::pending::Pending;
use crate::plan::sync::BATCH;
use crate::server::MailServer;

/// The most matches a server search keeps (the newest by UID): at most
/// four batches of [`BATCH`] are fetched.
pub const SERVER_SEARCH_LIMIT: usize = 200;

/// Asks the server which messages of the folder contain `text`, fetches the
/// envelopes of those not cached (in batches of [`BATCH`]) and caches them
/// like synced rows, and returns the row ids of every match, cached or
/// fetched. A message older than the sync window stays cached only if the
/// caller passes its UID to the folder's next sync as `Kept` (see
/// [`search_server_outside`]); otherwise that sync drops it.
///
/// A folder whose UIDVALIDITY changed since its last sync is refused: the
/// cached UIDs name other messages, and the next sync resets the folder.
pub async fn search_server(
    server: &mut impl MailServer,
    local: &mut Local<'_>,
    folder: FolderId,
    text: &str,
) -> Result<Vec<MessageRowId>> {
    Ok(search_server_outside(server, local, (folder, text), None)
        .await?
        .0)
}

/// [`search_server`], also returning the UIDs of the matches that lie
/// outside the sync window starting at `since` (Unix seconds, the
/// `SEARCH SINCE` argument; `None`: no window, so none are outside). The
/// server's own window answer decides, as the next sync's does (arrival
/// date, not the Date header). The caller keeps those UIDs through the next
/// sync (`Kept`).
///
/// The matches are returned even if the window lookup fails: that one
/// answer is then the `Err` of the second part (nothing known to be
/// outside), which the caller logs. The search itself already succeeded.
pub async fn search_server_outside(
    server: &mut impl MailServer,
    local: &mut Local<'_>,
    (folder, text): (FolderId, &str),
    since: Option<i64>,
) -> Result<(Vec<MessageRowId>, Result<Vec<u32>>)> {
    let row = local.db.folder(folder)?;
    let state = server.select(&row.path).await?;
    if row
        .sync
        .is_some_and(|sync| sync.uidvalidity != state.uid_validity)
    {
        return Err(SyncError::Net(NetError::Refused(String::new())));
    }
    let mut found = server.search_text(text).await?;
    // Only the newest matches (highest UIDs) are kept: one step must not
    // run for hundreds of round trips.
    found.sort_unstable();
    let skip = found.len().saturating_sub(SERVER_SEARCH_LIMIT);
    found.drain(..skip);
    let cached: BTreeSet<u32> = local.db.uids(folder)?.into_iter().collect();
    let missing: Vec<u32> = found
        .iter()
        .copied()
        .filter(|uid| !cached.contains(uid))
        .collect();
    let pending = Pending::of(
        local.journal.pending(),
        &row.account,
        &row.path,
        state.uid_validity,
    );
    for batch in missing.chunks(BATCH) {
        let summaries = server.fetch_summaries(batch).await?;
        store_summaries(local, folder, &summaries, &pending)?;
    }
    let outside = match since {
        Some(since) => server.search_since(since).await.map(|window| {
            let window: BTreeSet<u32> = window.into_iter().collect();
            found
                .iter()
                .copied()
                .filter(|uid| !window.contains(uid))
                .collect()
        }),
        None => Ok(Vec::new()),
    };
    Ok((
        local.db.ids_of(folder, &found)?,
        outside.map_err(Into::into),
    ))
}
