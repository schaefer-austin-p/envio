# Envio

A native email app for Ubuntu Touch first. Spec, design and plans are in
`docs/`; the working rules are in `CLAUDE.md`.

## Microsoft work and school accounts

Envio signs in to Microsoft 365 with OAuth (IMAP and SMTP). It is not a
Microsoft-verified publisher (#546), so an organisation that restricts user
consent shows "Approval required". Microsoft offers to send the request
to an admin. Back in Envio nothing is saved; it says to ask the administrator,
or, when Microsoft reports a cancel, to sign in again once the admin has
approved Envio. (Which of the two follows a sent request is not checked yet:
testing it sends a real request to a real admin.)

For the admin of such a tenant:

- Approve the request in the Entra admin center (Enterprise applications,
  Admin consent requests), or grant consent directly by opening
  `https://login.microsoftonline.com/<tenant>/adminconsent?client_id=65905258-cf99-4019-b7a1-a0c401a115c6`.
- Envio asks for `IMAP.AccessAsUser.All`, `SMTP.Send`, `offline_access`,
  `openid`, `email` and `profile`.
- IMAP and Authenticated SMTP must be allowed for the mailbox. Without
  Authenticated SMTP, mail syncs but sending fails with the server's
  `5.7.139` reply.

## Run on the desktop

Envio runs on an x86_64 Linux desktop with its own Qt 5.15, without click or
a container:

    git submodule update --init
    cargo make run-desktop

The task configures CMake in `build/desktop`, builds through cxx-qt, and
starts `build/desktop/envio`. Prerequisites: git, a Rust toolchain,
`cargo-make`, `cmake` 3.24+, gettext (`msgfmt`), a C++17 compiler, and Qt 5.15
base, declarative, quickcontrols2 and dbus development files (Manjaro:
`qt5-base qt5-declarative qt5-quickcontrols2`). The first CMake run downloads
cxx-qt-cmake. `cargo make app-docker` is the container route (build and
checks only, no window).

The window starts at the phone's 360x640 and is resizable. From 90 grid units
wide (a 720 px window at scale 1) it switches to the wide layout, the list
and a pane side by side, with keyboard shortcuts.

Data: the app keeps it in `$XDG_DATA_HOME/envio.aps` (Outbox, drafts,
`passwords.json`, `oauth.json`) and `$XDG_CACHE_HOME/envio.aps` (SQLite cache,
logs, attachments). `run-desktop` points these at `build/desktop/dev-data`
and `dev-cache`, so a branch build never touches real accounts. Run with
`ENVIO_REAL_DATA=1` to use your XDG folders (default `~/.local/share` and
`~/.cache`) on purpose; that syncs real accounts, sends the Outbox and runs
this branch's migrations on them.

### Known gaps

Read from the code, not yet checked by hand.

- Receiving shares: no Content Hub on the desktop. (Attaching opens the
  system file picker.)
- `mailto:` links: `cargo make run-desktop -- mailto:a@b.c` (or
  `build/desktop/envio mailto:...`) is read at startup only. A second launch
  is a second instance on the same data; Envio is not the system mail handler.
- Microsoft sign-in on the desktop needs #318: the browser's return to
  `enviooauth://` is not handled here.
- New-mail notifications: Lomiri's Postal on Ubuntu Touch, a card through
  `org.freedesktop.Notifications` elsewhere (one card per account, replaced
  by the next one). Clicking it raises the window; it does not yet open the
  account's Inbox. There is no launcher badge on a desktop; without a
  notification server there are no cards.
- Passwords are a `0600` file in the data folder, as on the phone; no
  system keyring.
- On-screen keyboard: none reported, so layouts are unchanged.
