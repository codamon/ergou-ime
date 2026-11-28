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
