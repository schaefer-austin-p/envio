#!/bin/sh
# The app end-to-end cases (tools/e2e, #527), in the ut-app-ci image.
#   tools/ci/e2e.sh build   builds the app with the test hook
#                           (-DENVIO_E2E_HOOK=ON) into $BUILD_DIR (build-e2e)
#   tools/ci/e2e.sh run     runs the cases against that binary and a Stalwart
#                           (the STALWART_* settings of crates/envio-net/
#                           tests/stalwart/up.sh), under a headless Wayland
#                           compositor (weston): no X server anywhere
#   tools/ci/e2e.sh         both (what the CI job runs)
# `cargo make e2e-docker` runs build as you and run as root (apt-get),
# CI's `e2e` job runs both. E2E_CASES="reply-forward send-offline" runs a
# subset; E2E_KEEP=<dir> keeps every case's logs and screenshots.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
build=${BUILD_DIR:-$root/build-e2e}
what=${1:-all}

build_app() {
  export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$root/target/ci-qt}
  cmake -S "$root" -B "$build" -DCMAKE_BUILD_TYPE=Release -DENVIO_E2E_HOOK=ON -DENVIO_WERROR=ON \
    ${FETCHCONTENT_BASE_DIR:+"-DFETCHCONTENT_BASE_DIR=$FETCHCONTENT_BASE_DIR"}
  cmake --build "$build" -j "$(nproc)"
}

# weston and Qt's Wayland plugin are not in the image (ut-app-ci 2.x-1), nor
# pytest: install what is missing (the image gains them later; this stays as
# the fallback). Retries and a timeout, so a stalled mirror fails fast.
install_tools() {
  need=
  command -v weston >/dev/null || need="$need weston"
  ls /usr/lib/*/qt5/plugins/platforms/libqwayland-generic.so >/dev/null 2>&1 || need="$need qtwayland5"
  python3 -c 'import pytest' 2>/dev/null || need="$need python3-pytest"
  [ -z "$need" ] && return 0
  # shellcheck disable=SC2086 # $need is a list of package names
  apt-get update -q -o Acquire::Retries=3 -o Acquire::http::Timeout=20 &&
    apt-get install -yq -o Acquire::Retries=3 -o Acquire::http::Timeout=20 --no-install-recommends $need
}

run_cases() {
  install_tools
  app=${ENVIO_APP:-$build/envio}
  [ -x "$app" ] || { echo "no app at $app: run tools/ci/e2e.sh build first" >&2; exit 1; }
  # Each wait's deadline in the harness is multiplied by this (harness/log.py):
  # the runner is slower than a laptop.
  export E2E_TIME_SCALE="${E2E_TIME_SCALE:-2}"
  # A skipped case is a broken setup in CI, not a pass.
  export E2E_STRICT="${E2E_STRICT:-1}"
  exec sh "$root/tools/e2e/run.sh" "$app" ${E2E_CASES:-}
}

case "$what" in
  build) build_app ;;
  run) run_cases ;;
  all) build_app; run_cases ;;
  *) echo "usage: $0 [build|run]" >&2; exit 2 ;;
esac
