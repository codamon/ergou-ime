# 二狗输入法 Linux 版 0.8.2 alpha 1（测试版）

二狗输入法的第一个 Linux 版本，是 fcitx5 的输入法插件。装好后 fcitx5 的输入法列表里有一个“二狗”，有自己的设置和词库目录，和 fcitx5-rime（中州韵）互不影响，两个可以同时用。

**这是测试版。** 我们只在容器里的 Ubuntu 24.04 和 Debian 13 上做过自动测试，用真实按键经过 fcitx5 打字，还没有在真实桌面上用过。遇到问题请到 [issue #1](https://github.com/codamon/ergou-ime/issues/1) 留言，或者新开一个 issue。

## 能用什么

和 Mac 版 0.8.2 同一套方案和 librime 1.17.0：

- 拼音（默认）：整句、简拼、模糊音、容错、小鹤 / 自然码 / 微软双拼
- 五笔拼音混输：五笔 86（极点码表），直接打拼音也行，拼音候选显示五笔码
- 中英混输（打 `github` 出 GitHub）、emoji 和符号候选、以词定字（`[` `]`）、自动调频
- 打字母时按没有对应候选的数字，字母和数字一起上屏（`mem0`）
- Shift 切换中英

设置在 fcitx5 的配置程序里：选中“二狗”后点配置。

## 还没有

- 语音输入
- 拼音大词库、整句模型的下载（现在用的是自带的小词库）
- 联想、自动空格、候选窗外观设置
- Arch、Fedora 等其他发行版的安装包，ARM

## 系统要求

- x86_64（amd64）
- fcitx5 5.1.7 及以上：Ubuntu 24.04、Debian 13 及更新的版本。Ubuntu 22.04、Debian 12 的 fcitx5 太旧，装不上。
- X11 测试过；Wayland 没有测试过。

## 安装

```sh
sudo apt install ./ergou-ime_0.8.2-alpha1_amd64.deb
fcitx5 -r -d          # 重启 fcitx5，或者注销后重新登录
fcitx5-configtool     # 在“输入法”里添加“二狗”
```

还没用过 fcitx5 的，先装上并设成默认的输入法框架：

```sh
sudo apt install fcitx5 fcitx5-frontend-gtk3 fcitx5-frontend-qt5 fcitx5-config-qt
im-config -n fcitx5   # Ubuntu；然后注销重新登录
```

卸载：`sudo apt remove ergou-ime`。设置和调频记录在 `~/.local/share/fcitx5/ergou` 和 `~/.config/fcitx5/conf/ergou.conf`，不需要了可以手动删掉。

## 报告问题时请附上

- 发行版和版本、桌面环境、X11 还是 Wayland
- `fcitx5 --version`
- 在终端里运行 `fcitx5 -r`，复现一次问题，把输出贴上。不要加 `--verbose "ergou=5"`：那个级别会把按键也记下来

## 校验安装包

```sh
sha256sum -c ergou-ime_0.8.2-alpha1_amd64.deb.sha256
```

## 许可证

GPL-3.0-only。插件里的 fcitx5 对接代码改自 fcitx5-rime（LGPL-2.1-or-later），见 [linux/fcitx5/NOTICE.md](https://github.com/codamon/ergou-ime/blob/main/linux/fcitx5/NOTICE.md)；librime 及其依赖编译在插件里，许可证随安装包放在 `/usr/share/doc/ergou-ime/`。
