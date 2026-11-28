#!/usr/bin/env bash
# ergou-ime — install the .deb from package-deb.sh into clean containers
# (no build tools) with apt, then type into it with real key presses
# (test/e2e.sh), alone and next to fcitx5-rime. Needs docker.
# SPDX-License-Identifier: GPL-3.0-only
#
#   linux/fcitx5/test/install-deb.sh DEB [ubuntu:24.04 debian:13 ...]
#
# Output per image: the e2e lines and "PASS <image>" / "FAIL <image>".
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
deb="$(cd "$(dirname "${1:?usage: install-deb.sh DEB [IMAGE...]}")" && pwd)/$(basename "$1")"; shift
[[ -f "$deb" ]] || { echo "no such file: $deb" >&2; exit 2; }
images=("$@"); (( ${#images[@]} )) || images=(ubuntu:24.04 debian:13)
# What a desktop user would have, plus what e2e.sh needs (X server, xdotool,
# a GTK window, fcitx5-rime with the data of its default schema list).
runtime="fcitx5 fcitx5-rime fcitx5-frontend-gtk3 fcitx5-module-xorg rime-data-luna-pinyin rime-data-stroke rime-data-terra-pinyin rime-data-bopomofo rime-data-cangjie5 \
  dbus dbus-x11 xvfb xdotool x11-utils python3 python3-gi gir1.2-gtk-3.0 fonts-noto-cjk ca-certificates"
failed=0
for image in "${images[@]}"; do
  tag="ergou-linux-run:${image//[:.]/-}"
  printf 'FROM %s\nENV DEBIAN_FRONTEND=noninteractive\nRUN apt-get update -qq && apt-get install -y -qq --no-install-recommends %s && rm -rf /var/lib/apt/lists/*\n' \
    "$image" "$runtime" | docker build -q -t "$tag" - >/dev/null || { echo "FAIL $image (image build)"; failed=1; continue; }
  echo "== $image"
  if docker run --rm --memory 4g -v "$deb:/pkg/$(basename "$deb"):ro" -v "$here:/test:ro" "$tag" bash -c '
      set -e
      apt-get update -qq >/dev/null
      apt-get install -y -qq --no-install-recommends /pkg/*.deb >/tmp/apt.log 2>&1 || { tail -20 /tmp/apt.log; exit 1; }
      dpkg -s ergou-ime | sed -n "s/^Version: /installed ergou-ime /p"
      so="$(dpkg -L ergou-ime | grep "/libergou.so$")"
      ldd "$so" | grep "not found" && exit 1
      useradd -m u; mkdir -p /e2e; chmod 777 /e2e
      su u -c "ERGOU_E2E_OUT=/e2e dbus-run-session -- bash /test/e2e.sh" | tee /e2e/result.txt
      grep -q "^RESULT 0$" /e2e/result.txt
      apt-get remove -y -qq ergou-ime >/dev/null 2>&1
      [ ! -e "$so" ] && echo "ok   removed cleanly"'; then
    echo "PASS $image"
  else
    echo "FAIL $image"; failed=1
  fi
done
exit $failed
