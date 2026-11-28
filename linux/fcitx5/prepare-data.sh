#!/usr/bin/env bash
# ergou-ime — assemble the Rime data the Linux addon ships (its shared data dir).
# SPDX-License-Identifier: GPL-3.0-only
#
#   linux/fcitx5/prepare-data.sh OUT_DIR [SRC_CACHE]
#
# Same content as the Mac app's SharedSupport/rime-data (scripts/fetch-rime-data.sh
# + scripts/embed-vendor.sh): rime-prelude's default/key_bindings/punctuation/
# symbols, the rime-wubi86-jidian dictionaries, and RimeData/ (our schemas, Lua
# scripts, OpenCC tables). Repositories and commits are read from
# scripts/fetch-rime-data.sh so both platforms pin the same data.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:?usage: prepare-data.sh OUT_DIR [SRC_CACHE]}"
cache="${2:-$out/../src}"
pin() { sed -n "s/^$1=\"\(.*\)\"$/\1/p" "$root/scripts/fetch-rime-data.sh"; }
checkout() { # repo commit dir
  [[ -d "$3/.git" ]] || git clone --quiet --filter=blob:none "$1" "$3"
  git -C "$3" cat-file -e "$2^{commit}" 2>/dev/null || git -C "$3" fetch --quiet origin
  git -C "$3" -c advice.detachedHead=false checkout --quiet "$2"
}
mkdir -p "$cache"
checkout "$(pin PRELUDE_REPO)" "$(pin PRELUDE_COMMIT)" "$cache/rime-prelude"
checkout "$(pin JIDIAN_REPO)" "$(pin JIDIAN_COMMIT)" "$cache/rime-wubi86-jidian"
rm -rf "$out"; mkdir -p "$out"
cp "$cache"/rime-prelude/*.yaml "$out/"
find "$cache/rime-wubi86-jidian/" -maxdepth 1 -type f -name '*.dict.yaml' -exec cp {} "$out/" \;
cp -R "$root/RimeData/." "$out/"
cp "$cache/rime-prelude/LICENSE" "$out/LICENSE.rime-prelude"
cp "$cache/rime-wubi86-jidian/LICENSE" "$out/LICENSE.rime-wubi86-jidian"
find "$out" -name '.DS_Store' -delete
echo "$out: $(find "$out" -type f | wc -l | tr -d ' ') files"
