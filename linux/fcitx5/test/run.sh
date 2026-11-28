#!/usr/bin/env bash
# ergou-ime — build the fcitx5 addon (with its own static librime) in an
# Ubuntu 24.04 container and type into it with real key presses (test/e2e.sh),
# alone and side by side with fcitx5-rime. Needs docker. The first run builds
# librime (a few minutes); later runs reuse it from OUT/fcitx5-src.
# SPDX-License-Identifier: GPL-3.0-only
#   linux/fcitx5/test/run.sh        ERGOU_LINUX_OUT: work dir (default build/linux)
# Output: the e2e lines, and OUT/e2e/candidates.xwd (a screenshot with the
# candidate window open; `convert xwd:candidates.xwd shot.png`).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$(cd "$here/../../.." && pwd)"
out="${ERGOU_LINUX_OUT:-$root/build/linux}"; mkdir -p "$out/e2e" "$out/fcitx5-src"
docker build -q -t ergou-linux-dev:u2404 -f "$here/Dockerfile.ubuntu2404" "$here" >/dev/null
docker run --rm --memory 6g -v "$root:/src:ro" -v "$out/e2e:/out" -v "$out/fcitx5-src:/cache" ergou-linux-dev:u2404 bash -c '
  set -e
  git config --global --add safe.directory "*"
  cp -r /src /work && cd /work
  ERGOU_RIME_STATIC=/cache/librime-out ERGOU_SRC_CACHE=/cache linux/fcitx5/build.sh --build-dir /tmp/build >/tmp/build.log 2>&1 || { tail -40 /tmp/build.log; exit 1; }
  ldd /usr/lib/*/fcitx5/libergou.so | grep -q librime && { echo "FAIL libergou.so depends on the system librime"; exit 1; }
  useradd -m u; mkdir -p /e2e; chmod 777 /e2e
  su u -c "ERGOU_E2E_OUT=/e2e dbus-run-session -- bash /work/linux/fcitx5/test/e2e.sh" | tee /e2e/result.txt
  cp /e2e/candidates.xwd /e2e/fcitx5.log /e2e/result.txt /out/ 2>/dev/null || true
  grep -q "^RESULT 0$" /e2e/result.txt'
