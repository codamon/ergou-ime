#!/usr/bin/env bash
# ergou-ime — build and install the fcitx5 addon (二狗输入法 for Linux).
# SPDX-License-Identifier: GPL-3.0-only
#
#   linux/fcitx5/build.sh [--prefix /usr] [--build-dir DIR] [--no-install] [--system-librime]
#
# librime 1.17.0 is built from source and linked in statically
# (build-librime.sh; the first build takes a few minutes, later ones reuse
# it). --system-librime links the distribution's librime instead: quicker,
# for development only.
# Needs: g++, cmake, make, extra-cmake-modules, pkg-config, git, python3, the
# development files of fcitx5 5.1.2+ (core, config, utils, modules) and Boost.
# Ubuntu 24.04 / Debian 13:
#   sudo apt install g++ cmake make extra-cmake-modules pkg-config git python3 \
#     libfcitx5core-dev libfcitx5config-dev libfcitx5utils-dev fcitx5-modules-dev \
#     libboost-dev libboost-regex-dev
# Installing into /usr needs root (run with sudo, or use --no-install and
# `sudo cmake --install DIR`). Then restart fcitx5 and add 二狗 in its settings.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$(cd "$here/../.." && pwd)"
prefix=/usr; build="$root/build/linux/fcitx5"; install=1; system=0
while [[ $# -gt 0 ]]; do
  case "$1" in --prefix) prefix="$2"; shift ;; --build-dir) build="$2"; shift ;; --no-install) install=0 ;; --system-librime) system=1 ;;
    *) echo "unknown option $1" >&2; exit 2 ;; esac; shift
done
version="$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([0-9][0-9.]*\)"\{0,1\} *$/\1/p' "$root/project.yml" | head -1)"
python3 "$root/scripts/gen-linux-tables.py" --check
mkdir -p "$build"
"$here/prepare-data.sh" "$build/rime-data" "${ERGOU_SRC_CACHE:-$build/src}"
if (( system )); then rime=(-DERGOU_SYSTEM_RIME=ON); else
  "$here/build-librime.sh" "${ERGOU_RIME_STATIC:-$build/librime}" "${ERGOU_SRC_CACHE:-$build/src}"
  rime=(-DERGOU_RIME_STATIC="${ERGOU_RIME_STATIC:-$build/librime}")
fi
cmake -S "$here" -B "$build/cmake" -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_BUILD_TYPE=Release \
  -DERGOU_VERSION="$version" -DERGOU_RIME_DATA="$build/rime-data" "${rime[@]}" >/dev/null
cmake --build "$build/cmake" -j"$(nproc 2>/dev/null || echo 4)"
if (( install )); then cmake --install "$build/cmake" >/dev/null; echo "二狗输入法 $version 已安装到 $prefix"; fi
