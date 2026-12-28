# IPARetriever · iOS App Store IPA 提取器

原生 iOS App（SwiftUI）：列出本机已安装 App，支持把已装 App 导出为 IPA；对受 iOS 沙盒限制的 App，可通过自有 GitHub Actions 获取 App Store 官方签名 IPA，并产出可全能签重签的 App 本体 IPA。

## 功能

- iTunes Search API 搜索应用（名称 / Bundle ID / App Store 链接 / 纯数字 trackId）
- 选择地区（默认 `cn`），展示图标、开发者、版本号、Bundle ID
- 支持填入已有官方 IPA 直链快速通道（无需 Apple 会话）
- GitHub Actions macOS runner 获取 → 校验 `Payload/*.app/Info.plist` → SHA-256 → Release 发布
- 轮询任务状态、历史记录、后台下载、分享/存储到「文件」App
- 完全在自有 GitHub 账号与 Apple ID 会话内完成，不解密、不重签、不修改系统 App

## 目录

```
IPARetriever/
├── IPARetriever/           # SwiftUI 源码
│   ├── App/                # @main
│   ├── Models/             # 设置、请求/结果模型
│   ├── Services/           # GitHub API、iTunes、下载器
│   └── Views/              # 提取、历史、设置、说明
├── scripts/
│   ├── fetch_ipa.py        # IPA 获取 + zip/Info.plist 校验 + SHA256
│   └── resolve_app.py      # App Store 元数据解析
├── ipa-requests/
│   ├── cells/              # App 写入的请求 JSON
│   └── results/            # runner 写入的结果 JSON
├── .github/workflows/
│   ├── ipa-fetch.yml       # IPA 获取工作流
│   └── build-ios.yml       # 编译本 App 并发布 .ipa
└── project.yml             # XcodeGen 工程定义
```

## 快速开始

### 1. 构建 App 本体

推送到 GitHub 后，在 Actions → **Build iOS App** → Run workflow。macOS runner 用 XcodeGen + xcodebuild 生成 `IPARetriever.ipa`，发布到 Releases 与 Artifacts。下载后安装到 iPhone（Ad-hoc 需签名证书或 Apple Developer Program；有免费 Apple ID 时可通过 Xcode 侧载，7 天有效）。

若本地有 macOS + Xcode：

```bash
brew install xcodegen
xcodegen generate --spec project.yml
open IPARetriever.xcodeproj
```

### 2. 配置 IPA 提取后端

在 GitHub 仓库 **Settings → Secrets and variables → Actions** 添加：

| Secret | 用途 |
| --- | --- |
| `APPLE_COOKIES` | 可选。macOS Safari 登录 `apps.apple.com` 后导出的 Netscape cookie（`apps.apple.com` / `itunes.apple.com`），对应已购买/下载过目标应用的 Apple ID |
| `SIGNING_CERTIFICATE_P12` / `SIGNING_CERTIFICATE_PASSWORD` / `PROVISIONING_PROFILE` | 可选。给本 App 自身签名用（base64） |
| `APPLE_TEAM_ID` | 可选。Apple Developer Team ID |

### 3. App 内设置

打开 App →「设置」：

- Owner：`czy2778`
- Repo：`ipa`（或专用仓库名）
- 分支：`main`
- Token：具有 `repo` + `workflow` 权限的 GitHub PAT（只保存在本机）

点击「验证仓库与 Token」确认连通。

### 4. 提取流程

1. 「提取 IPA」输入应用名 → 搜索 → 选中结果
2. （可选）填入已有官方 IPA 直链；若无直链则使用仓库的 `APPLE_COOKIES`
3. 点「开始提取 IPA」→ 请求写入 `ipa-requests/cells/<id>.json` → 触发 Actions
4. 轮询 `ipa-requests/results/<id>.json`，成功后点「下载 IPA 到本机」
5. 弹窗点「分享 / 存到文件」选择「存储到文件」

## 工作原理与限制

- App Store 的官方签名 IPA 下载与 Apple ID 购买记录绑定；iOS 端无法匿名拿到任意 App 的官方 IPA。本 App 把这一步放到用户自有 macOS runner + 自己的 Apple ID 会话中完成。
- `scripts/fetch_ipa.py` 只接受包含 `Payload/*.app/Info.plist` 的真实 zip 包，输出 SHA-256 与从包内读取的 Bundle ID / 版本。
- 工作流需要 `permissions: contents: write` 才能把结果 JSON 提交回仓库并创建 Release。
- 若未配置 `APPLE_COOKIES` 且未填直链，工作流会返回明确错误提示，不会伪造结果。

## 本机 App 提取与全能签

- 「本机 App」页通过 `LSApplicationWorkspace` 枚举已安装 App，显示图标、Bundle ID、版本。
- **越狱 / 可读取 Bundle 目录环境**：直接把目标 App 的 `.app` 打包成 `Payload/*.app` 的标准 `.ipa`，可交给全能签重签安装。
- **非越狱 iOS 沙盒**：系统禁止读取其它 App 的 Bundle 目录，无法在本机直接拼装 IPA；此时「云端提取」会把 Bundle ID 提交到 GitHub Actions 获取 App Store 官方签名 IPA。
- **App 本体**：`build-ios.yml` 使用 ad-hoc 手动签名（`CODE_SIGN_IDENTITY="-"`，无 Team ID），产出的 `IPARetriever.ipa` 可直接用全能签重签。
