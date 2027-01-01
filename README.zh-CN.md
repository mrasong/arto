<p align="right">
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

# Arto

轻量级、零第三方依赖的 macOS 菜单栏图床应用（内置 CLI），使用纯 Swift 与 SwiftUI 构建，用于将图片预处理后上传至 **Cloudflare R2** 并自动复制 CDN 链接到剪贴板。

## 核心特性

- **菜单栏图标直拖上传**：基于 AppKit `NSStatusItem` + `NSDraggingDestination`，无需打开弹窗即可将图片直接拖放到菜单栏图标上上传。
- **自动图片优化管线**：
  - `.gif`、`.svg` 与小于 `500 KB` 的 `.webp` 原样透传，保留动画与矢量图。
  - 自动固化 EXIF 方向并按最大边长等比缩放（默认 `2048 px`）。
  - 通过 `ImageIO` 彻底剥离 EXIF / GPS / 相机信息等元数据。
  - 自动调用 Homebrew 的 `cwebp` 转换为 WebP；未安装时优雅降级为 PNG/JPEG。
- **内容哈希去重命名**：采用无日期扁平对象 Key `<optionalPrefix>/<base36_16>.<ext>`（SHA-256 派生的 16 位小写 Base36，约 82.7 bit 熵，与 [`temo`](https://github.com/mrasong/temo) 风格一致），跨月跨年全局去重。
- **零第三方依赖**：仅使用 Apple 系统框架（`SwiftUI`、`AppKit`、`Foundation`、`CryptoKit`、`ImageIO`、`Security`、`UniformTypeIdentifiers`、`UserNotifications`、`ServiceManagement`），内置纯 `CryptoKit` AWS SigV4 签名实现。
- **单二进制内置 CLI**：在「设置 → 命令行工具」中自动检测并管理 `/opt/homebrew/bin/arto` 与 `/usr/local/bin/arto`（兼容 Homebrew Cask 创建的软链接），与菜单栏应用完全共用同一套配置、钥匙串密钥与上传历史。
- **剪贴板与多格式输出**：支持 Finder 文件 URL、PNG 数据、macOS 截图 TIFF；一键切换 `URL`、`Markdown`、`HTML` 输出格式。
- **实时中英文切换**：支持跟随系统 / 简体中文 / English，切换后立即生效，无需重启。
- **本地历史与远端删除**：本地保存最近 50 条记录，点击即可重新复制链接，或一键同步删除 R2 远端对象。

## 系统要求

- **macOS 15.0+**（Sequoia 及以上），支持 **Apple Silicon (`arm64`) 与 Intel (`x86_64`)**
- 可选（推荐）：安装 `cwebp` 以启用 WebP 自动转换

```bash
brew install webp
```

## 安装方式

### 方式一：Homebrew（推荐）

```bash
brew tap mrasong/tap
brew install --cask mrasong/tap/arto
```

### 方式二：下载 Release DMG

前往 [Releases](https://github.com/mrasong/arto/releases) 下载对应架构的 DMG，双击打开后将 **Arto.app** 拖入 **Applications** 文件夹即可：

- `Arto-<version>-arm64.dmg` — Apple Silicon（M1 / M2 / M3 / M4+）
- `Arto-<version>-x86_64.dmg` — Intel Mac
- `Arto-<version>-universal.dmg` — 通用版（兼容两种架构）

> **首次打开提示（ad-hoc 签名）：** Release 构建未经过 Apple 公证，如果被 macOS Gatekeeper 拦截，请在终端执行：
>
> ```bash
> xattr -cr /Applications/Arto.app
> ```

### 方式三：从源码构建

需要 Swift 6.4+ 与 [`just`](https://github.com/casey/just)：

```bash
git clone https://github.com/mrasong/arto.git
cd arto
just install
```

## Cloudflare R2 配置

1. 在 Cloudflare 控制台创建 R2 Bucket，并绑定**自定义域名**（如 `https://img.example.com`）。
2. 创建仅限该 Bucket 的最小权限 API Token：**Object Read & Write**。
3. 右键点击菜单栏 Arto 图标 → **设置…**，填写：
   - Account ID
   - Bucket 名称
   - 自定义域名
   - 路径前缀（可选）
   - Access Key ID 与 Secret Access Key
4. 点击**测试连接**（会上传并立即删除一个 0 字节的 `.arto-probe` 对象验证读写权限），通过后点击**保存设置**。

## CLI 用法

通过 Homebrew Cask 安装时会自动链接到 `/opt/homebrew/bin/arto`（Apple Silicon）或 `/usr/local/bin/arto`（Intel）。如果是 DMG 或源码安装，可在「设置 → 命令行工具」中一键添加或移除（会自动检测并管理这两个路径，移除时会一并清理多处软链接），然后在终端直接使用：

```bash
arto upload photo.png screenshot.jpg      # 预处理、上传并自动复制链接
arto upload shot.png -t                   # 上传到 t/ 临时前缀（适合配合 R2 自动过期清理）
arto upload cover.png --slug arto-cover   # 指定自定义文件名（仅限单文件上传）
arto clipboard                            # 上传剪贴板图片（别名：clip）
arto clip -t                              # 上传剪贴板图片到 t/ 临时前缀
arto delete 9fe6iyrq4nohkmil.webp         # 删除 R2 远端对象与本地记录（别名：rm）
arto history --limit 10                   # 查看最近上传记录（别名：ls）
arto test                                 # 执行 .arto-probe 连接测试
arto config                               # 查看非敏感配置与密钥状态
arto --help                               # 查看完整帮助
```

常用参数：

| 参数 | 说明 |
| --- | --- |
| `-f, --format <url\|markdown\|html>` | 临时覆盖输出格式 |
| `--prefix <path>` | 临时覆盖对象路径前缀（`upload` / `clipboard`） |
| `-t, --tmp` | 临时上传至 `t/` 前缀（优先级高于 `--prefix`） |
| `--slug <name>` | 指定自定义文件名（仅限单文件 `upload`） |
| `--no-webp` | 跳过 WebP 转换（`upload`） |
| `--no-copy` | 不自动复制到剪贴板 |
| `-n, --limit <N>` | 限制历史记录输出条数（`history`） |
| `--json` | 输出 JSON 格式，便于脚本处理 |

> **小技巧：** 在 Cloudflare R2 控制台给 `t/` 前缀配置一条 Object Lifecycle Rule（例如 30 天自动删除），用 `-t` 上传的临时截图就会自动清理。

## 存储与隐私

- **访问密钥**：仅存储在 macOS 钥匙串（Service: `com.mrasong.arto.r2`），严禁写入 `UserDefaults` 或日志。
- **普通配置**：`~/Library/Preferences/com.mrasong.arto.plist`
- **上传历史**：`~/Library/Application Support/Arto/history.json`（最多保留 50 条）

## 本地开发与自动发版

```bash
just test            # 运行单元测试
just build           # 编译本机架构 Release 版本
just build-universal # 编译通用架构（arm64 + x86_64）
just bundle          # 组装并 ad-hoc 签名 dist/Arto.app
just run             # 构建并启动 dist/Arto.app
just dmg universal   # 打包单个 DMG（arm64 | x86_64 | universal）
just release-dmgs    # 一次打包 arm64 / x86_64 / universal 三个 DMG + SHA256SUMS.txt
```

推送版本标签（例如 `git tag v0.1.0 && git push origin v0.1.0`）后，`.github/workflows/release.yml` 会自动执行单元测试、构建三个架构的 DMG 与 `SHA256SUMS.txt` 并发布 GitHub Release。

## 开源协议

[MIT](LICENSE) © 2026 mrasong
