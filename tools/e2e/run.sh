#!/bin/sh
# tools/e2e/run.sh <app binary> [case...]: the end-to-end cases
# (tools/e2e/cases, on pytest; conftest.py there), each against the built app
# (compiled with -DENVIO_E2E_HOOK=ON) in a sandbox of its own, under a headless
# Wayland compositor (weston) and with a Stalwart user of its own. With no case
# named, all of them. Needs the STALWART_* settings of
# crates/envio-net/tests/stalwart/up.sh (cargo make e2e-docker starts it),
# weston, Qt's Wayland platform plugin and pytest (tools/ci/e2e.sh installs
# what is missing). Every case runs, whatever the ones before did, with a
# timeout (E2E_TIMEOUT, 120 s, times E2E_TIME_SCALE). A failed case says what
# failed and the tail of the app's log. The run fails if any case failed or if
# none passed. E2E_STRICT=1 (CI) makes a skip a failure too.
# E2E_KEEP=<dir> keeps every case's logs and screenshots there.
#
# E2E_TARGET=phone runs the cases marked `phone` on the real phone through
# ute2e instead (not built yet: the cases skip with a reason there).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
shift
out=${E2E_KEEP:-$(mktemp -d)}
mkdir -p "$out"
[ -n "${E2E_KEEP:-}" ] || trap 'rm -rf "$out"' EXIT
out=$(cd "$out" && pwd)
# No __pycache__: the tree is mounted from the host, and this may run as root.
export E2E_APP="$app" E2E_RUN_DIR="$out" E2E_CASES="$*" PYTHONDONTWRITEBYTECODE=1
status=0
python3 -m pytest -c "$here/pytest.ini" --rootdir "$here" --junitxml="$out/junit.xml" "$here/harness" "$here/cases" || status=$?
exit "$status"
