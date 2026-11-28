#!/usr/bin/env bash
# ergou-ime — build librime and its dependencies as static libraries for the
# Linux addon, so 二狗 carries its own librime (the Mac app does the same).
# SPDX-License-Identifier: GPL-3.0-only
#
#   linux/fcitx5/build-librime.sh OUT_DIR [SRC_CACHE]
#
# Why not the distribution's librime:
#   - librime is one instance per process. With the system library, 二狗 and
#     fcitx5-rime in the same fcitx5 would share it and break each other.
#   - Distributions ship anything from 1.8 to 1.18, which behave differently
#     (key correction splits whole sentences before 1.16; before 1.8 the Lua
#     plugin cannot load our scripts at all).
# Built here, all pinned:
#   librime 1.17.0 (same version as the Mac app; BSD-3-Clause) with its
#   submodules glog, leveldb, marisa-trie, OpenCC, yaml-cpp;
#   librime-lua + Lua 5.4 (BSD-3-Clause / MIT); librime-octagram (GPL-3.0).
# Everything is compiled -fPIC with hidden visibility; CMakeLists.txt links
# it into libergou.so without exporting any of its symbols.
# Needs: git, g++, cmake, make, Boost headers and Boost.Regex (libboost-regex-dev).
# Output: OUT_DIR/include, OUT_DIR/lib/*.a, OUT_DIR/share/opencc (简繁 tables).
set -euo pipefail
out="${1:?usage: build-librime.sh OUT_DIR [SRC_CACHE]}"
cache="${2:-$out/../src}"
LIBRIME_REPO="https://github.com/rime/librime.git"
LIBRIME_COMMIT="33e78140250125871856cdc5b42ddc6a5fcd3cd4"      # 1.17.0
LUA_REPO="https://github.com/hchunhui/librime-lua.git"
LUA_COMMIT="6da5d6cedb853380ed1b5b9b6979cb1a9c028353"
LUA_THIRDPARTY_COMMIT="9e5bb71db1544913f8005dadc3df8439c00d08b7"   # branch thirdparty: Lua 5.4 sources
OCTAGRAM_REPO="https://github.com/lotem/librime-octagram.git"
OCTAGRAM_COMMIT="57d18b9f58e5284bd891d559f6bdd16cf60341e9"
stamp="$LIBRIME_COMMIT $LUA_COMMIT $LUA_THIRDPARTY_COMMIT $OCTAGRAM_COMMIT v2"
if [[ -f "$out/STAMP" && "$(cat "$out/STAMP")" == "$stamp" ]]; then
  echo "$out: up to date"; exit 0
fi

checkout() { # repo commit dir
  if [[ ! -d "$3/.git" ]]; then git init --quiet "$3"; git -C "$3" remote add origin "$1"; fi
  git -C "$3" cat-file -e "$2^{commit}" 2>/dev/null || git -C "$3" fetch --quiet --depth 1 origin "$2"
  git -C "$3" -c advice.detachedHead=false checkout --quiet --force "$2"
}
src="$cache/librime"
mkdir -p "$cache"
checkout "$LIBRIME_REPO" "$LIBRIME_COMMIT" "$src"
git -C "$src" submodule --quiet update --init --depth 1 deps/glog deps/leveldb deps/marisa-trie deps/opencc deps/yaml-cpp
git -C "$src/deps/leveldb" submodule --quiet update --init --depth 1 2>/dev/null || true
checkout "$LUA_REPO" "$LUA_COMMIT" "$src/plugins/lua"
checkout "$LUA_REPO" "$LUA_THIRDPARTY_COMMIT" "$src/plugins/lua/thirdparty"
checkout "$OCTAGRAM_REPO" "$OCTAGRAM_COMMIT" "$src/plugins/octagram"

jobs="$(nproc 2>/dev/null || echo 4)"
export CFLAGS="-fPIC -fvisibility=hidden -O2" CXXFLAGS="-fPIC -fvisibility=hidden -fvisibility-inlines-hidden -O2"
export MAKEFLAGS="-j$jobs"
work="$cache/librime-build"; rm -rf "$work" "$out"; mkdir -p "$work" "$out"
for dep in glog leveldb marisa-trie opencc yaml-cpp; do rm -rf "$src/deps/$dep/build-ergou"; done
# The dependencies install into $work/deps (librime's own deps.mk recipe).
( cd "$src" && make --no-print-directory -f deps.mk NOPARALLEL=1 build=build-ergou prefix="$work/deps" \
    glog leveldb marisa-trie opencc yaml-cpp ) >"$work/deps.log" 2>&1 || { tail -40 "$work/deps.log"; exit 1; }

cmake -S "$src" -B "$work/rime" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$out" \
  -DCMAKE_PREFIX_PATH="$work/deps" -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC=ON -DBUILD_MERGED_PLUGINS=ON -DBUILD_TEST=OFF \
  -DBUILD_DATA=OFF -DENABLE_EXTERNAL_PLUGINS=OFF -DALSO_LOG_TO_STDERR=OFF \
  >"$work/rime-cmake.log" 2>&1 || { tail -40 "$work/rime-cmake.log"; exit 1; }
cmake --build "$work/rime" --target rime-static -j"$jobs" >"$work/rime-build.log" 2>&1 \
  || cmake --build "$work/rime" -j"$jobs" >>"$work/rime-build.log" 2>&1 || { grep -B2 -A12 "error" "$work/rime-build.log" | head -60; exit 1; }

mkdir -p "$out/lib" "$out/include" "$out/share/opencc"
find "$work/rime" -name 'librime*.a' -exec cp {} "$out/lib/" \;
cp "$work"/deps/lib*/*.a "$out/lib/"
cp "$src"/src/rime_api.h "$src"/src/rime_api_deprecated.h "$src"/src/rime_api_stdbool.h "$src"/src/rime_levers_api.h "$out/include/" 2>/dev/null || cp "$src"/src/rime_api*.h "$src"/src/rime_levers_api.h "$out/include/"
# OpenCC tables for 简 → 繁 (s2t), Apache-2.0.
cp "$work"/deps/share/opencc/s2t.json "$work"/deps/share/opencc/STCharacters.ocd2 "$work"/deps/share/opencc/STPhrases.ocd2 "$out/share/opencc/"
for l in "$src/LICENSE" ; do cp "$l" "$out/share/LICENSE.librime"; done
cp "$src/plugins/lua/LICENSE" "$out/share/LICENSE.librime-lua"
cp "$src/plugins/octagram/LICENSE" "$out/share/LICENSE.librime-octagram" 2>/dev/null || true
cp "$src/deps/opencc/LICENSE" "$out/share/LICENSE.opencc"
echo "$stamp" > "$out/STAMP"
ls "$out/lib"
