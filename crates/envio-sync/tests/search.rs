//! "Search on server" against the fake server.

mod support;

use envio_net::NetError;
use envio_store::FolderId;
use envio_sync::driver::{search_server, search_server_outside, sync_folder, sync_folders};
use envio_sync::plan::sync::Kept;
use support::fake::{FakeServer, NOW_MS, NOW_SECS, eml};
use support::local::{ACCOUNT, Store};

const OLD: i64 = NOW_SECS - 90 * 86_400;

/// Syncs the INBOX (the last thirty days) and returns it.
async fn synced_inbox(server: &mut FakeServer, store: &mut Store) -> FolderId {
    sync_folders(server, &mut store.local(), ACCOUNT)
        .await
        .unwrap();
    let id = store.folder("INBOX").id;
    sync_folder(server, &mut store.local(), id, NOW_MS, Some(30), None)
        .await
        .unwrap();
    id
}

fn fetches(server: &FakeServer) -> Vec<&String> {
    server
        .calls
        .iter()
        .filter(|call| call.starts_with("fetch_summaries"))
        .collect()
}

#[tokio::test]
async fn server_search_fetches_only_uncached_matches() {
    let mut server = FakeServer::new();
    server.deliver("INBOX", &eml("alpha"), NOW_SECS);
    server.deliver("INBOX", &eml("beta"), NOW_SECS);
    let mut store = Store::new();
    let folder = synced_inbox(&mut server, &mut store).await;
    // Older than the window: sync did not fetch it.
    let old = server.deliver("INBOX", &eml("alpha-old"), OLD);
    server.calls.clear();

    let ids = search_server(&mut server, &mut store.local(), folder, "alpha")
        .await
        .unwrap();
    assert_eq!(ids.len(), 2);
    assert_eq!(fetches(&server), [&format!("fetch_summaries [{old}]")]);
    assert!(store.uids("INBOX").contains(&old));
}

#[tokio::test]
async fn server_search_returns_cached_and_fetched() {
    let mut server = FakeServer::new();
    let recent = server.deliver("INBOX", &eml("alpha"), NOW_SECS);
    server.deliver("INBOX", &eml("beta"), NOW_SECS);
    let mut store = Store::new();
    let folder = synced_inbox(&mut server, &mut store).await;
    let old = server.deliver("INBOX", &eml("alpha-old"), OLD);

    let ids = search_server(&mut server, &mut store.local(), folder, "alpha")
        .await
        .unwrap();
    let mut want = store.db.ids_of(folder, &[recent, old]).unwrap();
    want.sort();
    let mut got = ids.clone();
    got.sort();
    assert_eq!(want.len(), 2);
    assert_eq!(got, want);
    // Asking again fetches nothing.
    server.calls.clear();
    let again = search_server(&mut server, &mut store.local(), folder, "alpha")
        .await
        .unwrap();
    assert_eq!(again.len(), 2);
    assert!(fetches(&server).is_empty());
}

#[tokio::test]
async fn matches_are_fetched_in_batches_of_fifty() {
    let mut server = FakeServer::new();
    let mut store = Store::new();
    let folder = synced_inbox(&mut server, &mut store).await;
    for n in 0..120 {
        server.deliver("INBOX", &eml(&format!("alpha{n}")), OLD);
    }
    server.calls.clear();
    let ids = search_server(&mut server, &mut store.local(), folder, "alpha")
        .await
        .unwrap();
    assert_eq!(ids.len(), 120);
    assert_eq!(fetches(&server).len(), 3);
}

#[tokio::test]
async fn a_folder_whose_uidvalidity_changed_is_refused() {
    let mut server = FakeServer::new();
    server.deliver("INBOX", &eml("alpha"), NOW_SECS);
    let mut store = Store::new();
    let folder = synced_inbox(&mut server, &mut store).await;
    server.folders.get_mut("INBOX").unwrap().uid_validity += 1;
    server.calls.clear();
    let result = search_server(&mut server, &mut store.local(), folder, "alpha").await;
    assert!(result.is_err());
    assert!(fetches(&server).is_empty());
}

#[tokio::test]
async fn server_search_keeps_the_newest_200() {
    let mut server = FakeServer::new();
    let mut store = Store::new();
    let folder = synced_inbox(&mut server, &mut store).await;
    let uids: Vec<u32> = (0..450)
        .map(|n| server.deliver("INBOX", &eml(&format!("alpha{n}")), OLD))
        .collect();
    server.calls.clear();
    let ids = search_server(&mut server, &mut store.local(), folder, "alpha")
        .await
        .unwrap();
    assert_eq!(ids.len(), 200);
    assert!(fetches(&server).len() <= 4);
    let newest = &uids[250..];
    let mut want = store.db.ids_of(folder, newest).unwrap();
    want.sort();
    let mut got = ids.clone();
    got.sort();
    assert_eq!(got, want);
    assert!(store.uids("INBOX").iter().all(|u| *u >= newest[0]));
}

#[tokio::test]
async fn server_search_names_the_matches_outside_the_window() {
    let mut server = FakeServer::new();
    let recent = server.deliver("INBOX", &eml("alpha"), NOW_SECS);
    let mut store = Store::new();
    let folder = synced_inbox(&mut server, &mut store).await;
    let old = server.deliver("INBOX", &eml("alpha-old"), OLD);

    let since = Some(NOW_SECS - 30 * 86_400);
    let (ids, outside) =
        search_server_outside(&mut server, &mut store.local(), (folder, "alpha"), since)
            .await
            .unwrap();
    let outside = outside.unwrap();
    assert_eq!(ids.len(), 2);
    assert_eq!(outside, [old]);
    assert!(!outside.contains(&recent));
    // No window: nothing is outside it.
    let (_, none) = search_server_outside(&mut server, &mut store.local(), (folder, "alpha"), None)
        .await
        .unwrap();
    assert!(none.unwrap().is_empty());
}

#[tokio::test]
async fn a_failed_window_lookup_still_returns_the_matches() {
    let mut server = FakeServer::new();
    server.deliver("INBOX", &eml("alpha"), NOW_SECS);
    let mut store = Store::new();
    let folder = synced_inbox(&mut server, &mut store).await;
    server.deliver("INBOX", &eml("alpha-old"), OLD);
    server.fail_on("search_since", NetError::Timeout);

    let since = Some(NOW_SECS - 30 * 86_400);
    let (ids, outside) =
        search_server_outside(&mut server, &mut store.local(), (folder, "alpha"), since)
            .await
            .unwrap();
    assert_eq!(ids.len(), 2);
    assert!(outside.is_err());
}

#[tokio::test]
async fn a_window_row_expunged_elsewhere_is_still_pruned_after_a_search() {
    let mut server = FakeServer::new();
    let mut store = Store::new();
    let folder = synced_inbox(&mut server, &mut store).await;
    // Both match; one is in the window, one is not.
    let recent = server.deliver("INBOX", &eml("alpha"), NOW_SECS);
    let old = server.deliver("INBOX", &eml("alpha-old"), OLD);
    let since = Some(NOW_SECS - 30 * 86_400);
    let (ids, outside) =
        search_server_outside(&mut server, &mut store.local(), (folder, "alpha"), since)
            .await
            .unwrap();
    assert_eq!(ids.len(), 2);
    let kept = Kept::default().with(&outside.unwrap());

    // Another client expunges the in-window match; the next sync keeps the
    // old match but must drop the expunged one.
    let inbox = server.folders.get_mut("INBOX").unwrap();
    inbox.messages.remove(&recent);
    inbox.modseq += 1;
    sync_folder(
        &mut server,
        &mut store.local(),
        folder,
        NOW_MS,
        Some(30),
        Some(kept),
    )
    .await
    .unwrap();
    assert_eq!(store.uids("INBOX"), [old]);
}
