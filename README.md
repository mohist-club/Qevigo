# Qevigo

读作 “Key-vee-go”，中文名「奇维果」。

macOS 菜单栏划词翻译：选中文字，按一下全局快捷键，弹出翻译窗口。

设置窗口是 **macOS 原生的工具栏标签页样式**（`NSTabViewController`，与系统 App 的设置窗口同一套控件），
支持**多服务自动故障转移**，解决免费额度下"有时候翻译没有响应"的问题，并通过 Sparkle 自动升级。

作者：[Wayne](https://moaclab.com/u/wayne)

## 功能

- **划词翻译**：Accessibility 读取选中文字，失败时自动用「模拟 ⌘C 并恢复剪贴板」兜底；没有选中内容时弹出输入框手动翻译
- **翻译服务**：智谱 GLM、OpenAI、DeepL、Groq、Google AI (Gemini)、Cerebras、Together AI、本地 Ollama、自定义 OpenAI 兼容端点
  - 有免费额度：智谱 GLM（GLM-4-Flash）、Groq、Google AI、DeepL（每月额度）、本地 Ollama（完全免费）
  - 需付费：OpenAI、Cerebras（绑卡送 5 美元 / 30 天）、Together AI（最低充值 5 美元）
- **自动故障转移**：限流 / 额度用尽 / 长时间无响应时切换到下一个服务，出错的服务会被临时跳过
- **智能方向**：自动识别原文语言（NaturalLanguage，50+ 种），翻成「默认目标语言」，原文已是该语言则翻成「备用语言」
- **读取可用模型**、**验证并测速**（首字耗时 / 总耗时 / 字符每秒）
- **全局快捷键**：绑定应用、快捷指令、系统操作（锁屏、睡眠等，危险操作二次确认）、Shell / AppleScript / JXA 脚本
- **所有应用（启动台）**：macOS 26 起系统去掉了全屏的「启动台」。在 设置 → 快捷键 里给「所有应用」录一个快捷键，按下就会全屏显示所有应用：7×5 分页，触控板左右滑动或方向键翻页，直接打字搜索（支持中文名、英文名、拼音和拼音首字母，如 `jsq` 找到「计算器」），回车或点击打开，Esc 或点空白处关闭。按住图标拖动可以调整顺序（拖到屏幕左右边缘停一下会翻页）；拖到另一个应用中间停一下再松手会合并成文件夹，拖到文件夹上会放进去。点开文件夹可以改名、调整顺序，把应用拖出文件夹面板即可移回主网格。排列会自动保存，新装的应用排在最后。长按图标（或按住 Option）进入编辑状态，图标会抖动，可删除的应用左上角出现 ✕，点它确认后把应用移到废纸篓（正在运行的会先退出；系统自带应用不能删；需要管理员权限的交给访达处理，由系统询问密码；留在「资源库」里的设置不会一起删除）
- **剪贴板历史**：在 设置 → 剪贴板 开启并录一个快捷键，按下后屏幕底部升起一排卡片，显示复制过的文字、链接、图片和文件。可以搜索、按类型筛选，← → 选择，回车粘贴到当前应用（⇧回车粘贴为纯文本，⌘1–⌘9 直接粘贴前九条），右键可删除或翻译。密码管理器标记为隐藏的内容不记录；可设置保留时长、最多条数和忽略的应用。历史只存在本机并加密
- **快捷键提示层**：按下快捷键切换应用、VPN、脚本时，屏幕上会出现一个与系统音量提示同款的半透明提示，告诉你发生了什么（划词翻译不显示，因为翻译窗口本身就是反馈）
- **VPN 状态面板**：菜单栏下拉里显示连接时长、出口 IP 与归属地、实时上下行速度和累计流量，并可直接连接 / 断开。出口 IP 通过 ipinfo.io 查询，**仅在已连接时查询一次**（此时查询走的是 VPN 出口，不会暴露你本机的 IP）
- **SSH 服务器**：从 `~/.ssh/config` 读取主机列表，一个快捷键连上；可选用系统终端或 VS Code Remote-SSH 打开，并能一键运行 `ssh-copy-id` 配置免密登录（密码只在终端里输一次，Qevigo 不保存）
- **OpenVPN**：在设置里选择 `.ovpn` 配置文件，一个快捷键连接 / 断开（同一个配置只会有一条隧道；断不开时会按配置路径强制结束）。使用 `openvpn` 命令行引擎（不需要图形客户端）。设置里会按以下顺序找它：手动指定的路径 → Homebrew / MacPorts 等常见位置 → 下载到 `~/.qevigo/bin/` 的引擎 → Tunnelblick 自带的 openvpn。都没有时，点一下即可下载我们预编译的引擎（14 MB，自包含，**不需要 Homebrew 和 Xcode 命令行工具**），下载内容会与 App 内固定的 SHA-256 比对，不符则丢弃。也可以改用 Homebrew 安装。

预编译引擎由 [.github/workflows/openvpn-engine.yml](.github/workflows/openvpn-engine.yml) 在 GitHub Actions 上从官方源码构建：openvpn 与 OpenSSL、LZO 静态链接，源码包的校验和固定在 [scripts/build-openvpn.sh](scripts/build-openvpn.sh) 里，构建产物会验证不依赖系统以外的任何库。openvpn 为 GPL-2.0，发布页附有版本、校验和与构建脚本链接。建隧道需要管理员权限：Qevigo 通过系统原生授权对话框请求一次（密码交给系统，不经过 Qevigo），同时写入免密规则（规则写在 `/etc/sudoers.d/qevigo-openvpn`，与实际执行的命令逐字匹配），之后按快捷键直接连接
- 浮窗可拖动、缩放、记住位置和大小、可锁定；朗读、复制、互换语言；浅色 / 深色 / 自动；中英文界面
- 检测到旧版配置时可一键导入（服务、API Key、快捷键、偏好）：设置 → 高级

## 自动故障转移

设置 → 翻译服务：勾选「自动故障转移」，拖动左侧列表调整优先级，勾选要参与的服务。

一次翻译的顺序：**你选中的服务 → 列表中其余可用服务**。某个服务出现下列情况就换下一个：

| 情况 | 处理 | 该服务的冷却时间 |
| --- | --- | --- |
| HTTP 429（限流） | 切换 | `Retry-After`，缺省 60 秒（10 秒–10 分钟） |
| 需要付费或账户未激活（402）、额度用尽（456） | 切换 | 1 小时 |
| Key 无效（401 / 403） | 切换 | 15 分钟 |
| 首字超时（默认 6–10 秒，本地模型 45 秒） | 切换 | 30 秒 |
| 5xx、空响应、网络错误 | 切换 | 15–30 秒 |
| 模型名错误（400 / 404） | 切换 | 5 分钟 |

- 冷却中的服务在后续翻译里排到最后，所以已知被限流的服务不会再让你干等。
- **译文一旦开始流式输出就不再切换**，避免拼出两个服务混合的译文；此时出错会保留已收到的部分并显示错误。
- 全部失败时，错误信息会逐个列出每个服务的原因。
- 首字超时可在 设置 → 高级 调整。

## 安装

从 [Releases](https://github.com/mohist-club/Qevigo/releases) 下载 `Qevigo.dmg`，把 `Qevigo.app` 拖进「应用程序」。
App 使用自签名证书，没有经过 Apple 公证，首次打开会被系统拦截：到 系统设置 → 隐私与安全性 里点「仍要打开」即可。
之后的版本会自动升级，不会再被拦截，辅助功能授权也会保留。

## 构建与运行

构建需要带 **macOS 27 SDK** 的完整 Xcode（Xcode 27 或更新，只装命令行工具不够）：浮窗和快捷键提示层用到了 macOS 26 / 27 才有的 Liquid Glass 接口。
构建出的 App 仍支持 macOS 14+，新接口都有 `#available` 判断。CI（[.github/workflows/ci.yml](.github/workflows/ci.yml)）每次推送都会在 macOS 上跑测试并构建，构建产物可在 Actions 页面下载。

```bash
swift test                          # 单元测试
./scripts/setup-signing.sh          # 只需一次：生成签名证书与 Sparkle 密钥（见「签名与自动升级」）
./scripts/build-app.sh              # 生成 dist/Qevigo.app（release，用上面的证书签名）
CONFIG=debug ./scripts/build-app.sh # 调试构建，更快
./scripts/make-dmg.sh               # 生成 dist/Qevigo.dmg 与 dist/Qevigo.zip
open dist/Qevigo.app
```

首次运行需要在 系统设置 → 隐私与安全性 → 辅助功能 中授权。
授权与 App 路径绑定：日常使用请把 `Qevigo.app` 放到 `/Applications` 后再授权，避免反复授权。
没有运行 `setup-signing.sh` 时会退回 ad-hoc 签名，可以本地调试，但不能用于发版。

默认翻译快捷键是 `⌃⌥T`（避免占用各 App 通用的 `⌘G` 查找下一个），可在 设置 → 快捷键 修改。

## 结构

```
Sources/QevigoCore/       无 UI 的核心库（可单测）
  Models/                 设置、语言目录、快捷键绑定
  Providers/              服务商目录 + 4 种协议后端（OpenAI 兼容 / Gemini / DeepL / Ollama）
  Routing/                健康状态与冷却、路由规划、首字超时、故障转移路由器
  Support/                存储、API Key 加密、语言识别、<think> 过滤、旧版配置导入
scripts/make-icon.swift   生成 App 图标（Resources/AppIcon.iconset）
Sources/Qevigo/           App
  App/                    入口、AppDelegate、SettingsStore（唯一设置来源）
  Settings/               原生设置窗口与五个标签页
  Panel/                  翻译浮窗与协调器
  Services/               取词、权限、热键、动作执行、开机启动、更新检查
Tests/QevigoCoreTests/
```

**设计要点**

- 服务后端统一为 `AsyncThrowingStream`，基于 `URLSession.bytes`，每次请求相互独立，并发请求不会互相覆盖。
- 设置只有一个来源 `SettingsStore`，各设置页读写同一份数据，不会互相覆盖。
- 新增服务商只需在 `ProviderCatalog` 加一项数据；OpenAI 兼容的服务不需要新代码。
- 新请求会取消旧请求，过期结果不会写进界面。
- 过滤 Qwen3 / DeepSeek 等模型输出的 `<think>…</think>`，不会混进译文。
- Gemini 的 API Key 放在请求头，不会出现在 URL 里。

## 出问题时断开 VPN

VPN 隧道会接管系统路由。万一 Qevigo 不在手边或界面没反应，在终端里直接结束它即可恢复上网：

```bash
sudo pkill -TERM openvpn
```

如果路由仍不正常，关掉再打开 Wi-Fi 会重新获取路由：

```bash
networksetup -setairportpower en0 off && sleep 2 && networksetup -setairportpower en0 on
```

## 数据

数据在 `~/Library/Application Support/Qevigo/`。
剪贴板历史加密保存在同一目录的 `clipboard/` 下（与 API Key 使用同一把本机密钥），在 设置 → 剪贴板 可一键清空。
「所有应用」的排列和文件夹保存在同一目录的 `launcher_layout.json`，删掉它即恢复按名称排序。
API Key 用 AES-GCM 加密后保存（密钥由本机硬件 UUID 派生），文件权限 0600。这样可避免明文落盘，
也避免未公证的 App 反复弹钥匙串授权；但它不等同于钥匙串或硬件安全模块。

环境变量 `QEVIGO_DATA_DIR` 可改数据目录（测试用）。

## 开发辅助

```bash
# 把每个设置标签页渲染成 PNG（进程内渲染，不需要屏幕录制权限）
dist/Qevigo.app/Contents/MacOS/Qevigo --snapshot /tmp/shots [--english] [--dark]
# 打开全屏应用网格并截图（可带搜索词）
dist/Qevigo.app/Contents/MacOS/Qevigo --demo-launcher /tmp/launcher.png [--query jsq]
# 用固定文本打开翻译浮窗并截图
QEVIGO_DATA_DIR=/tmp/data dist/Qevigo.app/Contents/MacOS/Qevigo --demo-panel "Hello" /tmp/panel.png
```

## 尚需真机手测

以下依赖系统权限或真实第三方 App，自动化测试覆盖不到：辅助功能取词与剪贴板兜底（原生 App、浏览器、
Electron）、全局快捷键、开机启动、多屏幕下浮窗位置、各服务商的真实接口。

## 签名与自动升级

App 通过 [Sparkle 2](https://sparkle-project.org) 自动升级：每天检查一次，新版本在后台下载，
翻译窗口关闭时自动安装并重启。设置 → 通用 → 软件更新 可以关闭自动检查或自动安装；
菜单栏菜单和「关于」页有「检查更新…」。

两道校验保证只安装我们发布的版本：

1. **EdDSA 签名**：每个更新包都用 Sparkle 私钥签名，App 内置对应公钥（Info.plist 的 `SUPublicEDKey`），
   签名不符的包会被拒绝。
2. **代码签名身份**：新版本必须和正在运行的版本使用同一张代码签名证书，否则 Sparkle 拒绝安装。

所有构建都用同一张自签名证书签名（不是 ad-hoc）。macOS 的辅助功能授权认的是「Bundle ID + 证书」，
所以升级后授权会保留。首次安装仍会被系统拦截一次，这一步只有 Apple 开发者账号加公证才能去掉。

### 签名材料

`./scripts/setup-signing.sh` 会在 `~/.qevigo-signing/` 生成下面这些文件，它们不在仓库里，**请务必备份**：

| 文件 | 用途 |
| --- | --- |
| `signing.keychain-db`、`keychain-password` | 专用钥匙串及其密码，里面是代码签名证书（不影响登录钥匙串） |
| `signing.p12` | 证书和私钥的备份，密码同上 |
| `sparkle_private_key` | Sparkle EdDSA 私钥，用来给更新包签名 |
| `sparkle_public_key` | 对应公钥，已写进 Info.plist |

**这些文件不在 GitHub 上，也不应该放进仓库。** GitHub Secrets 只能写不能读，也不算备份。
请把整个文件夹另存一份，例如放进密码管理器或加密磁盘映像。
丢失证书或 Sparkle 私钥后，已安装的用户就收不到自动升级了，只能手动重装并重新授权辅助功能。
换一台 Mac 发版时，把整个文件夹复制过去即可。

### 签名材料丢失后更换身份

1.7.0 就是这样换的。只有在旧材料确实找不回来时才这样做：

1. 在一台 Mac 上运行 `scripts/setup-signing.sh`，生成新的证书和 Sparkle 密钥，并**立刻备份** `~/.qevigo-signing/`。
2. 把新的 `sparkle_public_key` 写进 `Resources/Info.plist` 的 `SUPublicEDKey`，同时更新 GitHub 上的三个 Secret。
3. 把 `scripts/make-appcast.sh` 里的 `FIRST_BUILD_WITH_CURRENT_KEY` 改成这次发版的构建号。
4. 发版时勾选 `new_identity`（本机发版则设置 `QEVIGO_NEW_IDENTITY=1`）。`check-signing.sh` 只在 Info.plist 的公钥确实已更换时才接受这个选项。

旧版本检查更新时会收到一条「信息型更新」：Sparkle 提示有新版本并打开下载页，不会尝试安装。
从新版本开始，自动升级恢复正常。

### 发版

```bash
./scripts/release.sh 1.0.3 release-notes.md
```

脚本会先运行 `scripts/check-signing.sh`：Sparkle 私钥必须对应 Info.plist 里的 `SUPublicEDKey`，
签名证书必须和上一个 `v*` 版本相同，否则直接中止（换电脑后误跑 `setup-signing.sh` 生成新证书时，就会在这里被拦下）。
然后依次：提升版本号和构建号、运行测试、签名构建、打包 DMG / ZIP、
生成签名过的 `appcast.xml`、提交并打标签、推送、创建 GitHub Release（附 DMG、ZIP、appcast.xml）。

### 在 GitHub 上发版

不想在本机发版时，可以用 [.github/workflows/release.yml](.github/workflows/release.yml)：
Actions → Release → Run workflow，填版本号和更新说明。它在 macOS 机器上跑同一个 `release.sh`，只能从 `main` 运行。

需要先在仓库里添加三个 Secret，内容来自发版那台电脑的 `~/.qevigo-signing/`（在有 `gh` 的电脑上执行）：

```bash
base64 -i ~/.qevigo-signing/signing.p12 | gh secret set QEVIGO_SIGNING_P12 --repo mohist-club/Qevigo
gh secret set QEVIGO_KEYCHAIN_PASSWORD --repo mohist-club/Qevigo < ~/.qevigo-signing/keychain-password
gh secret set QEVIGO_SPARKLE_PRIVATE_KEY --repo mohist-club/Qevigo < ~/.qevigo-signing/sparkle_private_key
```

也可以在网页上 Settings → Secrets and variables → Actions 里手动添加。`signing.p12` 要填 base64 后的内容。
App 的更新源是 `releases/latest/download/appcast.xml`，因此始终指向最新的 Release。

### 测试自动升级

```bash
QEVIGO_FEED_URL=http://127.0.0.1:8765/appcast.xml QEVIGO_CHECK_UPDATES_ON_LAUNCH=1 \
  /path/to/旧版/Qevigo.app/Contents/MacOS/Qevigo
```

`QEVIGO_FEED_URL` 把更新源指向本地服务器，`QEVIGO_CHECK_UPDATES_ON_LAUNCH=1` 让它启动后立即检查。
本地的 appcast 可以用 `./scripts/make-appcast.sh http://127.0.0.1:8765` 生成。

## 许可

MIT，见 [LICENSE](LICENSE)。
