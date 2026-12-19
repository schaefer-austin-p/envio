#!/bin/sh
# The folder portal glue test: tests/portal/main.cpp against a fake
# org.freedesktop.portal FileChooser on a private session bus. Runs in the
# ut-app-ci image (tools/ci/app.sh). Never touches the real session bus:
# dbus-run-session starts its own (tests/portal/session.conf: nothing is
# activated on it, so the real portal never starts) and exports its address.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
build=${BUILD_DIR:-$root/build-ci}

[ -f "$build/CMakeCache.txt" ] || cmake -S "$root" -B "$build" -DCMAKE_BUILD_TYPE=Release \
  ${FETCHCONTENT_BASE_DIR:+"-DFETCHCONTENT_BASE_DIR=$FETCHCONTENT_BASE_DIR"}
cmake "$build" -DENVIO_PORTALTEST=ON >/dev/null
cmake --build "$build" --target envio-portaltest -j "$(nproc)"

home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
mkdir -m 700 "$home/run"
ENVIO_PORTALTEST_PRIVATE_BUS=1 HOME="$home" XDG_RUNTIME_DIR="$home/run" QT_QPA_PLATFORM=offscreen \
  dbus-run-session --config-file="$root/tests/portal/session.conf" -- "$build/envio-portaltest"
