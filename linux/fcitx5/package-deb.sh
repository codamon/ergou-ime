#!/usr/bin/env bash
# ergou-ime — build the Linux .deb (二狗输入法 as a fcitx5 addon) in an
# Ubuntu 24.04 container. Needs docker.
# SPDX-License-Identifier: GPL-3.0-only
#
#   linux/fcitx5/package-deb.sh [VERSION]     e.g. 0.8.2~alpha1
#
# VERSION defaults to MARKETING_VERSION from project.yml. The package is
# built against Ubuntu 24.04's fcitx5 (5.1.7) and also installs on Debian 13
# (linux/fcitx5/test/install-deb.sh checks both). librime is linked in
# statically (build-librime.sh), so the package does not depend on librime.
# Output: OUT/deb/ergou-ime_VERSION_amd64.deb (with "~" written as "-") and its .sha256
#   OUT = ERGOU_LINUX_OUT (default build/linux); the librime build is cached
#   in OUT/fcitx5-src, shared with test/run.sh.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$(cd "$here/../.." && pwd)"
out="${ERGOU_LINUX_OUT:-$root/build/linux}"; mkdir -p "$out/fcitx5-src" "$out/deb"
version="${1:-$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([0-9][0-9.]*\)"\{0,1\} *$/\1/p' "$root/project.yml" | head -1)}"
[[ "$version" =~ ^[0-9][0-9A-Za-z.+~]*$ ]] || { echo "bad version '$version'" >&2; exit 2; }
docker build -q -t ergou-linux-dev:u2404 -f "$here/test/Dockerfile.ubuntu2404" "$here/test" >/dev/null
docker run --rm --memory 6g -e VERSION="$version" -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
  -v "$root:/src:ro" -v "$out/deb:/out" -v "$out/fcitx5-src:/cache" ergou-linux-dev:u2404 bash -c '
  set -euo pipefail
  git config --global --add safe.directory "*"
  cp -r /src /work && cd /work
  rm -rf build
  ERGOU_RIME_STATIC=/cache/librime-out ERGOU_SRC_CACHE=/cache \
    linux/fcitx5/build.sh --prefix /usr --build-dir /tmp/build --no-install >/tmp/build.log 2>&1 \
    || { tail -40 /tmp/build.log; exit 1; }
  pkg=/tmp/pkg; rm -rf $pkg
  DESTDIR=$pkg cmake --install /tmp/build/cmake >/dev/null
  so="$(find $pkg -name libergou.so)"
  strip --strip-unneeded "$so"
  ldd "$so" | grep -q librime && { echo "libergou.so depends on the system librime" >&2; exit 1; }
  # Library dependencies as dpkg-shlibdeps sees them (needs a debian/control).
  mkdir -p /tmp/shl/debian && printf "Source: ergou-ime\n\nPackage: ergou-ime\nArchitecture: any\n" > /tmp/shl/debian/control
  deps="$(cd /tmp/shl && dpkg-shlibdeps -O "$so" 2>/dev/null | sed -n "s/^shlibs:Depends=//p")"
  [[ -n "$deps" ]] || { echo "dpkg-shlibdeps found no dependencies" >&2; exit 1; }
  size="$(du -sk $pkg | cut -f1)"
  mkdir -p $pkg/DEBIAN
  cat > $pkg/DEBIAN/control <<C
Package: ergou-ime
Version: $VERSION
Architecture: amd64
Maintainer: codamon <3380337+codamon@users.noreply.github.com>
Installed-Size: $size
Depends: $deps, fcitx5 (>= 5.1.2)
Recommends: fcitx5-frontend-gtk3, fcitx5-frontend-qt5, fcitx5-config-qt
Section: utils
Priority: optional
Homepage: https://github.com/codamon/ergou-ime
Description: 二狗输入法 (Ergou IME) for fcitx5
 A Chinese input method for fcitx5: 五笔 86, 拼音 (whole sentences,
 initials, fuzzy pinyin, typo tolerance, 双拼), 五笔拼音混输 and mixed
 Chinese/English. Shows up as "二狗" in the fcitx5 input method list and
 keeps its own settings and Rime user directory (~/.local/share/fcitx5/ergou).
 librime 1.17.0 is built in, so it does not touch fcitx5-rime.
C
  # GitHub release assets cannot hold "~": the file says 0.8.2-alpha1, the package 0.8.2~alpha1.
  deb=/out/ergou-ime_${VERSION//\~/-}_amd64.deb
  dpkg-deb --root-owner-group --build $pkg "$deb" >/dev/null
  (cd /out && sha256sum "$(basename "$deb")" > "$(basename "$deb").sha256")
  chown "$HOST_UID:$HOST_GID" /out/*
  dpkg-deb --info "$deb" | sed -n "/Package:/,/Description/p"
  echo "built $deb"'
