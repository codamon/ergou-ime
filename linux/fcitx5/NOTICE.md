# 二狗输入法 for Linux — the fcitx5 addon

`src/rime*.cpp` and `src/rime*.h` are derived from
[fcitx5-rime](https://github.com/fcitx/fcitx5-rime) 5.1.4
(Copyright 2017 CSSlayer and contributors, LGPL-2.1-or-later; the text is in
`LICENSE.LGPL-2.1-or-later`). Changes made for 二狗输入法: the addon and
input method are named 二狗 and use their own configuration file, D-Bus
object, icons and Rime user directory (`~/.local/share/fcitx5/ergou`); the
Rime data is the one shipped with this package; the Rime configuration files
are written from the addon's settings (`src/ergouconfig.cpp`); messages are
in Chinese.

`icons/scalable/apps/fcitx_ergou_{deploy,sync,latin,disable}.svg` are
fcitx5-rime's icons under the same licence.

Everything else here is part of ergou-ime, GPL-3.0-only. The combined addon
is distributed under GPL-3.0-only, as LGPL-2.1 section 3 allows.

## Libraries linked into `libergou.so`

Built from source by `build-librime.sh` at pinned commits and linked
statically; their licence texts are installed in `share/doc/ergou-ime`.

| Library | Licence |
|---|---|
| librime 1.17.0 | BSD-3-Clause |
| librime-lua, with Lua 5.4 | BSD-3-Clause, MIT |
| librime-octagram | GPL-3.0 |
| OpenCC (and its 简繁 tables in `rime-data/opencc`) | Apache-2.0 |
| LevelDB | BSD-3-Clause |
| marisa-trie | BSD-2-Clause or LGPL-2.1-or-later |
| yaml-cpp | MIT |
| glog | BSD-3-Clause |
| Boost.Regex (the distribution's static library) | BSL-1.0 |
