#!/bin/bash
# ergou-ime — end-to-end test of the fcitx5 addon: real key presses through
# fcitx5 into a GTK text field (linux/fcitx5/test/run.sh starts this in a
# container, as an ordinary user, after installing the addon).
# SPDX-License-Identifier: GPL-3.0-only
# Output: lines "ok ..." / "FAIL ...", then "RESULT <failures>".
export XDG_RUNTIME_DIR=/tmp/xdg-$$; mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
export DISPLAY=:9 GTK_IM_MODULE=fcitx XMODIFIERS=@im=fcitx LANG=C.UTF-8
out="${ERGOU_E2E_OUT:-/tmp/e2e}"; mkdir -p "$out"
Xvfb :9 -screen 0 900x420x24 -fbdir "$out" >/dev/null 2>&1 &
sleep 1
mkdir -p ~/.config/fcitx5
cat > ~/.config/fcitx5/profile <<'P'
[Groups/0]
Name=Default
Default Layout=us
DefaultIM=ergou

[Groups/0/Items/0]
Name=keyboard-us
Layout=

[Groups/0/Items/1]
Name=ergou
Layout=

[Groups/0/Items/2]
Name=rime
Layout=

[GroupOrder]
0=Default
P
fcitx5 -d --verbose "ergou=5" >"$out/fcitx5.log" 2>&1
sleep 3
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', wanted '$3'"; fails=$((fails+1)); fi; }

listed="$(dbus-send --session --print-reply --dest=org.fcitx.Fcitx5 /controller org.fcitx.Fcitx.Controller1.AvailableInputMethods 2>/dev/null | grep -A3 '"ergou"' | grep -c '二狗')"
check "输入法列表里有“二狗”" "$listed" 1

cat > /tmp/field.py <<'PY'
import gi, sys
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib
w = Gtk.Window(title="e2e"); w.set_default_size(700, 120); w.move(20, 20)
e = Gtk.Entry(); e.set_margin_top(20); e.set_margin_start(20); e.set_margin_end(20); w.add(e); w.show_all()
def dump():
    open(sys.argv[1], "w", encoding="utf-8").write(e.get_text()); return True
GLib.timeout_add(100, dump)
def clear(*_):
    e.set_text(""); return True
import signal
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, clear)
Gtk.main()
PY
python3 /tmp/field.py "$out/text" 2>/dev/null &
field=$!
sleep 2
win="$(xdotool search --name '^e2e$' | head -1)"
xdotool windowfocus "$win"; xdotool mousemove 200 80 click 1; sleep 1
fcitx5-remote -s ergou; sleep 1
check "当前输入法是二狗" "$(fcitx5-remote -n)" ergou

# wait for the first deployment (dictionaries are compiled on first use)
for i in $(seq 1 90); do [ -f ~/.local/share/fcitx5/ergou/build/ergou_pinyin_ime.prism.bin ] && [ -f ~/.local/share/fcitx5/ergou/build/ergou_radical.table.bin ] && break; sleep 1; done
sleep 3
typed() { # LABEL EXPECTED KEYS...   (each KEYS is an xdotool key name or text)
  label="$1"; want="$2"; shift 2
  kill -USR1 $field; sleep 0.3
  for k in "$@"; do case "$k" in key:*) xdotool key --delay 60 "${k#key:}" ;; *) xdotool type --delay 60 "$k" ;; esac; sleep 0.3; done
  sleep 0.7
  check "$label" "$(cat "$out/text")" "$want"
}
typed "nihao 空格 → 你好"            "你好"          nihao key:space
typed "整句"                         "今天天气真不错" jintiantianqizhenbucuo key:space
typed "模糊音 zidao"                 "知道"          zidao key:space
typed "容错 shagnhai"                "上海"          shagnhai key:space
typed "中英混输 github"              "GitHub"        github key:space
typed "以词定字 chenmo ]"            "默"            chenmo key:bracketright
typed "数字上屏 mem0"                "mem0"          mem0
typed "数字选第二个候选"             "笑"            xiao 2
# a screenshot with the candidate window open, for a human to look at
kill -USR1 $field; sleep 0.3; xdotool type --delay 60 jintiantianqi; sleep 1
cp "$out/Xvfb_screen0" "$out/candidates.xwd"; xdotool key Escape; sleep 1
# A lone Shift tap right after other synthetic keys is sometimes not seen as
# a tap (about 1 run in 3 here); give it a quiet second on both sides.
sleep 1; xdotool keydown Shift_L; sleep 0.15; xdotool keyup Shift_L; sleep 1
typed "Shift 切到英文"               "hello"         hello
sleep 0.5; xdotool keydown Shift_L; sleep 0.15; xdotool keyup Shift_L; sleep 1
typed "再按 Shift 回到中文"          "你好"          nihao key:space

echo "-- 改设置：五笔拼音混输（和设置窗口走同一个 D-Bus 接口）"
python3 - 2>"$out/setconfig.err" <<'PY' || { echo "FAIL SetConfig: $(tail -1 "$out/setconfig.err")"; fails=$((fails+1)); }
from gi.repository import Gio, GLib
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
value = GLib.Variant("a{sv}", {"Scheme": GLib.Variant("s", "五笔拼音混输")})
bus.call_sync("org.fcitx.Fcitx5", "/controller", "org.fcitx.Fcitx.Controller1", "SetConfig",
              GLib.Variant("(sv)", ("fcitx://config/addon/ergou", value)), None, 0, 10000, None)
PY
for i in $(seq 1 90); do [ -f ~/.local/share/fcitx5/ergou/build/wubi86_jidian.table.bin ] && [ -f ~/.local/share/fcitx5/ergou/build/ergou_wubi.prism.bin ] && break; sleep 1; done
sleep 4
typed "五笔 khlg → 中国"             "中国"          khlg key:space
typed "五笔里打拼音 zhongguo"        "中国"          zhongguo key:space
grep -q "^Scheme=五笔拼音混输" ~/.config/fcitx5/conf/ergou.conf && echo "ok   设置存进了 conf/ergou.conf" || { echo "FAIL 设置没有保存"; fails=$((fails+1)); }

[ -d ~/.local/share/fcitx5/rime ] && { echo "FAIL 动了 fcitx5-rime 的目录"; fails=$((fails+1)); } || echo "ok   没有碰 fcitx5-rime 的目录（~/.local/share/fcitx5/rime）"
echo "-- 和 fcitx5-rime 同时使用（同一个 fcitx5 进程里两份 librime）"
if [ -e /usr/share/fcitx5/inputmethod/rime.conf ]; then
  fcitx5-remote -s rime; sleep 1
  check "切到中州韵" "$(fcitx5-remote -n)" rime
  for i in $(seq 1 120); do [ -f ~/.local/share/fcitx5/rime/build/luna_pinyin.prism.bin ] && break; sleep 1; done
  sleep 5
  typed "中州韵里打 nihao"             "你好"          nihao key:space
  fcitx5-remote -s ergou; sleep 1
  typed "切回二狗：五笔 khlg"          "中国"          khlg key:space
  typed "切回二狗：中英混输"           "GitHub"        github key:space
  fcitx5-remote -s rime; sleep 1
  typed "再切到中州韵"                 "你好"          nihao key:space
  fcitx5-remote -s ergou; sleep 1
  [ -e ~/.local/share/fcitx5/rime/ergou_wubi.schema.yaml ] || [ -e ~/.local/share/fcitx5/ergou/luna_pinyin.schema.yaml ] \
    && { echo "FAIL 两个输入法的目录混了"; fails=$((fails+1)); } || echo "ok   两个输入法各用各的目录"
  pgrep -x fcitx5 >/dev/null && echo "ok   fcitx5 没有崩溃" || { echo "FAIL fcitx5 崩溃了"; fails=$((fails+1)); }
else
  echo "skip fcitx5-rime 没有安装"
fi

errors="$(grep -v "portal\|wayland" "$out/fcitx5.log" | grep -c 'error creating\|Error\b\|^E20')"
check "fcitx5 日志里没有 librime 错误" "$errors" 0
kill $field 2>/dev/null; fcitx5-remote -e 2>/dev/null
echo "RESULT $fails"
