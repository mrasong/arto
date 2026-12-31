<p align="right">
  <strong>English</strong> | <a href="README.zh-CN.md">简体中文</a>
</p>

# Arto

A lightweight, zero-dependency macOS menubar application (with a built-in CLI) written in pure Swift and SwiftUI for uploading images to **Cloudflare R2** and copying CDN URLs straight to your clipboard.

## Features

- **Direct Menubar Drag-and-Drop**: Built on AppKit `NSStatusItem` + `NSDraggingDestination` so you can drop image files directly onto the menubar icon without opening the popover.
- **Image Optimization Pipeline**:
  - Passes through `.gif`, `.svg`, and small `.webp` (`< 500 KB`) untouched.
  - Bakes EXIF orientation and downscales oversized images proportionally (`maxDimension`, default `2048 px`).
  - Strips EXIF / GPS / camera metadata via `ImageIO`.
  - Converts to WebP via Homebrew `cwebp` when available (graceful PNG/JPEG fallback).
- **Content-Addressed Deduplication**: Objects are named `<optionalPrefix>/<YYYY>/<MM>/<base36_10>.<ext>` (10-char lowercase Base36 derived from SHA-256) so duplicate uploads overwrite the same key.
- **Zero Third-Party Dependencies**: Uses only Apple system frameworks (`SwiftUI`, `AppKit`, `Foundation`, `CryptoKit`, `ImageIO`, `Security`, `UniformTypeIdentifiers`, `UserNotifications`, `ServiceManagement`) with custom AWS SigV4 signing.
- **Built-in Single-Binary CLI**: Toggle installing or removing `/usr/local/bin/arto` directly inside **Settings → Command Line Tool**, sharing the exact same R2 config, Keychain credentials, and history.
- **Clipboard & Output Formats**: Upload Finder file URLs, raw PNGs, or macOS TIFF screenshots; copy as `URL`, `Markdown`, or `HTML`.
- **Live Bilingual UI**: Switch between Follow System, English, and Simplified Chinese (`简体中文`) instantaneously without restarting.
- **Local History & Remote Delete**: Stores the last 50 uploads locally with one-click re-copy and remote R2 deletion.

## Requirements

- **macOS 15.0+** (Sequoia or later), **Apple Silicon (`arm64`) & Intel (`x86_64`)**
- Optional (recommended): `cwebp` for WebP conversion

```bash
brew install webp
```

## Installation

### Option 1: Download Release DMG

Download the DMG matching your Mac from [Releases](https://github.com/mrasong/arto/releases), open it, and drag **Arto.app** into **Applications**:

- `Arto-<version>-arm64.dmg` — Apple Silicon (M1 / M2 / M3 / M4+)
- `Arto-<version>-x86_64.dmg` — Intel Macs
- `Arto-<version>-universal.dmg` — Universal binary (both architectures)

> **First launch (ad-hoc signed):** Release builds are ad-hoc signed without Apple notarization. If Gatekeeper blocks opening Arto, run:
>
> ```bash
> xattr -cr /Applications/Arto.app
> ```

### Option 2: Build from Source

Requires Swift 6.4+ and [`just`](https://github.com/casey/just):

```bash
git clone https://github.com/mrasong/arto.git
cd arto
just install
```

## Cloudflare R2 Setup

1. Create an R2 bucket in the Cloudflare Dashboard and attach a **Custom Domain** (e.g., `https://img.example.com`).
2. Create an R2 API Token with the least-privilege **Object Read & Write** permission scoped to that bucket.
3. Right-click the Arto menubar icon → **Settings…**, fill in:
   - Account ID
   - Bucket Name
   - Custom Domain
   - Optional Path Prefix
   - Access Key ID & Secret Access Key
4. Click **Test Connection** — Arto uploads and immediately deletes a 0-byte `.arto-probe` object to verify read/write access — then click **Save Settings**.

## CLI Usage

Enable the CLI from **Settings → Command Line Tool → Install to `/usr/local/bin`**, then run:

```bash
arto upload photo.png screenshot.jpg      # Preprocess, upload, copy link to clipboard
arto clipboard                            # Upload image from clipboard (alias: clip)
arto delete 2026/12/a1b2c3d4e5.webp       # Delete object from R2 & local history (alias: rm)
arto history --limit 10                   # List recent uploads (alias: ls)
arto test                                 # Run .arto-probe connection check
arto config                               # Show non-secret config & credential status
arto --help                               # Show full help
```

Common flags:

| Flag | Description |
| --- | --- |
| `-f, --format <url\|markdown\|html>` | Override output format |
| `--prefix <path>` | Override object key prefix (`upload`) |
| `--no-webp` | Skip WebP conversion (`upload`) |
| `--no-copy` | Do not copy result to clipboard |
| `-n, --limit <N>` | Limit number of history records (`history`) |
| `--json` | Output machine-readable JSON |

## Storage & Privacy

- **Credentials**: Stored strictly in the macOS Keychain under service `com.mrasong.arto.r2` (never written to `UserDefaults` or logs).
- **Preferences**: `~/Library/Preferences/com.mrasong.arto.plist`
- **History**: `~/Library/Application Support/Arto/history.json` (max 50 records)

## Development & Release

```bash
just test            # Run unit tests
just build           # Release build (native arch)
just build-universal # Release build (arm64 + x86_64)
just bundle          # Assemble & ad-hoc sign dist/Arto.app
just run             # Build & launch dist/Arto.app
just dmg universal   # Build a single DMG (arm64 | x86_64 | universal)
just release-dmgs    # Build all 3 DMGs + dist/SHA256SUMS.txt
```

Pushing a version tag (`git tag v0.1.0 && git push origin v0.1.0`) triggers the GitHub Actions workflow in `.github/workflows/release.yml` to run tests, package all three DMGs (`arm64`, `x86_64`, `universal`) with `SHA256SUMS.txt`, and publish a GitHub Release automatically.

## License

[MIT](LICENSE) © 2026 mrasong
