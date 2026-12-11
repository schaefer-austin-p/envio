# Envio

A native email app for Ubuntu Touch first (24.04, Lomiri, clickable,
AppArmor). Spec: `docs/superpowers/specs/2026-11-07-envio-design.md`; look:
`docs/10-design.md` and `docs/design/`; plans: `docs/superpowers/plans/`.
Hosted on Forgejo (code.austinschaefer.com/schaefera/envio), default branch
`master`.

## Layout

- `crates/envio-core` commands and events, worker thread; `envio-sync`
  planner and driver; `envio-net` IMAP, SMTP, autoconfig, TLS;
  `envio-store` SQLite, migrations, journal, Outbox and draft files;
  `envio-mime` parse, build, HTML to Qt rich text; `envio-e2e` cross-crate
  tests only; `envio-ui` the screens' state (list models as row
  operations, selection, paging, signals), Qt-free.
- Dependencies point one way: ui → core → sync → net, store, mime. net,
  store and mime never depend on each other.
- `qt/` cxx-qt glue (its own workspace, holds no logic). `qml/` views;
  Lomiri and Suru APIs only in `qml/platform/ut/`.
- `xtask/` CI helpers (`cargo xtask affected`).

## Rules

- Logic in Rust, Qt and QML only for UI and platform APIs. The core is
  Qt-free; `unsafe` only in `qt/`.
- One concept per module, files around 300 lines, logic kept out of I/O
  code (pure planners, thin drivers).
- Migrations are numbered and never edited after merge.
- Unsent work (Outbox, drafts, pending actions) lives outside the SQLite
  cache and is saved within about 1 s.
- No swipe actions on list rows (Ubuntu Touch edge gestures).
- User-facing text is translated: `qsTr()` in QML, gettext in Rust,
  domain `envio.aps`. Run `cargo make pot` after changing strings.
- Single-crate integration tests go in `crates/<crate>/tests/`; anything
  that needs two crates goes in `envio-e2e`.
- Bindle first: a new or reworked QML piece that lectern or touchpass
  could use unchanged (a platform quirk, a behaviour like a sheet, toast
  or adaptive layout, a generic control) goes into bindle
  (schaefera/bindle), following bindle's CLAUDE.md (no user-visible
  strings or colours in Platform and Behaviours, LGPL header, Lomiri and
  Suru only under its `Platform/ut/`). Plans and briefs name their bindle
  candidates. `qml/platform/ut/` keeps only envio-specific glue.
- Bindle order: open the bindle PR, then an envio branch pinning its
  commit that passes `cargo make qml-test` (bindle's adoption gate);
  after the bindle PR merges, re-pin to the merged commit and run
  `qml-test` again before the envio PR merges.
- Plans (from Plan 6): signatures, invariants and test cases; full code
  only for tricky parts. Code sketches stay in the git-ignored
  `.superpowers/sdd/<plan>/`.

## Commands

- `git submodule update --init`: once per clone or worktree. `qml/bindle` is a
  submodule; CMake fails with "Cannot find source file qml/bindle/bindle.qrc"
  without it.
- `git config core.hooksPath .githooks`: once per clone; `.githooks/pre-push` runs CI's fmt and clippy.
- `cargo make ci`: fmt, clippy, tests, audit, the bindle.qrc check (Qt-free
  workspace). Needs `git submodule update --init`: the qrc check reads
  `qml/bindle`.
- `cargo make app-docker`: the app checks and build in the CI image.
- `cargo make qml-test`: QML tests in the CI image.
- `cargo xtask affected --base origin/master`: what CI would test.
- `cargo make click` / `cargo make click-install`: phone build.
- `cargo make run-desktop`: native x86_64 build and run, on dev data under
  `build/desktop/` (`ENVIO_REAL_DATA=1` for your XDG folders).
- `cargo make e2e-docker`: the app end-to-end cases (`tools/e2e`, pytest) in
  the CI image: the real app built with the test hook, under a headless Wayland
  compositor (weston), against a throwaway Stalwart.
  `E2E_CASES="send-arrives move-delete"` runs some; `E2E_KEEP=<dir>` keeps
  logs and screenshots.
- `cargo make net-it` / `e2e-it`: tests against a throwaway Stalwart named
  `envio-stalwart-<pid>`; `STALWART_NAME=envio-stalwart` gives the fixed name.
  The container is labelled with its owner PID (`envio.owner-*`); `up.sh`
  removes labelled containers of dead owners (same host, PID namespace and
  user) at the next start,
  never unlabelled or hand-named ones.

## Testing tiers

- Light (leaf: docs, QML details, translations): `cargo make ci`, and
  `cargo make qml-test` for QML.
- Standard (a feature or fix in trunk code): the light tier, plus
  `cargo make app-docker` and the full E2E suite, `cargo make e2e-docker`.
  CI runs the same as its `e2e` job: on a push always; on a PR when
  `cargo xtask affected` picks a crate, or a file changed under `qt/`,
  `qml/`, `tools/e2e/`, `crates/envio-net/tests/stalwart/`, or one of
  `tools/ci/{e2e,stalwart,dind}.sh`, `CMakeLists.txt`, `Makefile.toml`,
  `.forgejo/workflows/ci.yml`. A failed run uploads its screenshots and logs.
- A change to a screen or flow the six cases cover (add account, send,
  Outbox offline, draft kill, reply and forward, move and delete) runs the
  case first and adds or extends one when it adds a main flow.
- The cases drive the built app through the test hook (`qt/e2e_hook.cpp`,
  compiled only with `-DENVIO_E2E_HOOK=ON`, never in a release or click):
  find an item by `objectName`, click, type, read a property, screenshot.
  No logic in it. Give an item the `objectName` a case needs instead of
  teaching the hook to look. Wayland only: no Xvfb, xdotool or xcb.
  The cases marked `phone` are meant for `E2E_TARGET=phone` (ute2e); that
  driver is not built, so they skip there.

## Blast radius

Trunk:
- `crates/envio-store/`, `crates/envio-sync/`, `crates/envio-net/`,
  `crates/envio-ui/`,
  `crates/envio-core/`, `crates/envio-mime/`: user data, migrations, sync,
  TLS and passwords, the Outbox, what mail shows on screen.
- `qt/`, `qml/Main.qml`, `qml/platform/Theme.qml`.
- `Cargo.toml`, `CMakeLists.txt`, `clickable.yaml`, `manifest.json`,
  `envio.apparmor`, `.forgejo/workflows/`, `xtask/`, `tools/ci/`.
- Gate configs: `clippy.toml`, `Makefile.toml`.

Leaf: other QML pages, `qml/platform/ut/` details, docs, translations,
`crates/envio-e2e/` tests, `tools/e2e/` (the case harness; its CI job and
`tools/ci/e2e.sh` stay trunk).
