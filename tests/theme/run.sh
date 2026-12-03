#!/bin/sh
# The platform-theme choice test (#494): tests/theme/main.cpp, QtCore only.
# Runs in the ut-app-ci image (tools/ci/app.sh). No window, no bus.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
build=${BUILD_DIR:-$root/build-ci}

[ -f "$build/CMakeCache.txt" ] || cmake -S "$root" -B "$build" -DCMAKE_BUILD_TYPE=Release \
  ${FETCHCONTENT_BASE_DIR:+"-DFETCHCONTENT_BASE_DIR=$FETCHCONTENT_BASE_DIR"}
cmake "$build" -DENVIO_THEMETEST=ON >/dev/null
cmake --build "$build" --target envio-themetest -j "$(nproc)"
"$build/envio-themetest"
