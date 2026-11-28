# 项目规则

## 升级版本后更新官网

官网源码在 `site/`：中文页 `site/index.html`，英文页 `site/en/index.html`，两页共用 `styles.css` 和 `app.js`。线上地址 <https://ergou.signalhouse.nz>（英文页 `/en/`）。

每次改 `project.yml` 的 `MARKETING_VERSION`（发新版本），同一次提交里把官网一起改完：

1. 运行 `python3 scripts/site-version.py`，把两页里带 `data-version` 的版本号改成新版本。`scripts/release.sh` 开头会用 `--check` 核对，版本号没跟上就不让发版。
2. 对照 `docs/releases/v<版本>.md` 改官网的说明：新功能、变了的行为、系统要求、安装步骤、问答。脚本只管版本号，这一步要人来写。小修正版本没有值得写上官网的内容时可以只改版本号。
3. 中文页和英文页一起改，内容保持一致。
4. 发版后部署官网（Cloudflare Pages 项目 `ergou`，`npx wrangler pages deploy site --project-name ergou --branch main`，凭证不在仓库里），再打开线上的中文页和英文页，确认版本号和新内容都对。

## 官网的写法

- 英文页要写明：这是中文输入法，用来在 Mac 上打中文，菜单和设置界面只有中文。
- 页面不加载任何第三方资源，不放统计脚本，不用 Cookie。
- 示意图里的界面是画出来的，图注要写“界面示意”/“Illustration”。
- 官网上承诺的日期（比如某个平台的版本什么时候出）写成具体日期，到期后及时改掉。

## Linux 版（fcitx5 插件）

- Linux 版是一个独立的输入法：`linux/fcitx5/` 是 fcitx5 插件，输入法列表里叫“二狗”，有自己的配置文件和 Rime 用户目录（`~/.local/share/fcitx5/ergou`），不和 fcitx5-rime 共用任何东西。不要把它做成“装进别人 Rime 里的配置包”。
- `linux/fcitx5/src/rime*.{cpp,h}` 来自 fcitx5-rime 5.1.4（LGPL-2.1-or-later，见 `linux/fcitx5/NOTICE.md`），改动要保留原来的版权声明。`src/ergouconfig.cpp` 是我们自己的，和 Mac 上的 `ErgouIME/Engine/RimeUserConfig.swift` 做同一件事：按设置生成 `*.custom.yaml`。改了 `RimeUserConfig.swift`、`RimeData/` 里的方案或 Lua，要同步看它要不要跟着改。
- 模糊音、双拼的规则表从 Swift 源码生成：改了之后运行 `python3 scripts/gen-linux-tables.py`。
- 插件自带 librime：`linux/fcitx5/build-librime.sh` 按固定提交把 librime 1.17.0（和 Mac 版同一版本）、Lua 和 octagram 插件及依赖编成静态库，链接进 `libergou.so`，不导出它们的符号。不要改成链接系统的 librime：librime 一个进程只能有一份，用系统的会和 fcitx5-rime 互相破坏，各发行版的版本行为也不一样。
- 改完运行 `linux/fcitx5/test/run.sh`（需要 docker）：在 Ubuntu 24.04 容器里编译、安装，用真实按键经过 fcitx5 打字，并和 fcitx5-rime 同时使用。
