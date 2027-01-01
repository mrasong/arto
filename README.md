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
- **Content-Addressed Deduplication**: Flat, date-free object keys `<optionalPrefix>/<base36_16>.<ext>` (16-char lowercase Base36 derived from SHA-256, ~82.7 bits entropy — matching [`temo`](https://github.com/mrasong/temo) style) so duplicate uploads overwrite the same key globally.
- **Zero Third-Party Dependencies**: Uses only Apple system frameworks (`SwiftUI`, `AppKit`, `Foundation`, `CryptoKit`, `ImageIO`, `Security`, `UniformTypeIdentifiers`, `UserNotifications`, `ServiceManagement`) with custom AWS SigV4 signing.
- **Built-in Single-Binary CLI**: Automatically detects and manages `/opt/homebrew/bin/arto` and `/usr/local/bin/arto` inside **Settings → Command Line Tool** (including symlinks created by Homebrew Cask), sharing the exact same R2 config, Keychain credentials, and history.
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

### Option 1: Homebrew (Recommended)

```bash
brew tap mrasong/tap
brew install --cask mrasong/tap/arto
```

### Option 2: Download Release DMG

Download the DMG matching your Mac from [Releases](https://github.com/mrasong/arto/releases), open it, and drag **Arto.app** into **Applications**:

- `Arto-<version>-arm64.dmg` — Apple Silicon (M1 / M2 / M3 / M4+)
- `Arto-<version>-x86_64.dmg` — Intel Macs
- `Arto-<version>-universal.dmg` — Universal binary (both architectures)

> **First launch (ad-hoc signed):** Release builds are ad-hoc signed without Apple notarization. If Gatekeeper blocks opening Arto, run:
>
> ```bash
> xattr -cr /Applications/Arto.app
> ```

### Option 3: Build from Source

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

Homebrew Cask automatically links `/opt/homebrew/bin/arto` (Apple Silicon) or `/usr/local/bin/arto` (Intel). For DMG or source builds, enable the CLI from **Settings → Command Line Tool** (Arto automatically detects and manages both paths, including removing links across both locations), then run:

```bash
arto upload photo.png screenshot.jpg      # Preprocess, upload, copy link to clipboard
arto upload shot.png -t                   # Upload under t/ prefix (great with R2 lifecycle auto-delete)
arto upload cover.png --slug arto-cover   # Custom filename slug (single file only)
arto clipboard                            # Upload image from clipboard (alias: clip)
arto clip -t                              # Upload clipboard image under t/ prefix
arto delete 9fe6iyrq4nohkmil.webp         # Delete object from R2 & local history (alias: rm)
arto history --limit 10                   # List recent uploads (alias: ls)
arto test                                 # Run .arto-probe connection check
arto config                               # Show non-secret config & credential status
arto --help                               # Show full help
```

Common flags:

| Flag | Description |
| --- | --- |
| `-f, --format <url\|markdown\|html>` | Override output format |
| `--prefix <path>` | Override object key prefix (`upload` / `clipboard`) |
| `-t, --tmp` | Upload under `t/` prefix (overrides `--prefix`) |
| `--slug <name>` | Custom filename slug (single-file `upload` only) |
| `--no-webp` | Skip WebP conversion (`upload`) |
| `--no-copy` | Do not copy result to clipboard |
| `-n, --limit <N>` | Limit number of history records (`history`) |
| `--json` | Output machine-readable JSON |

> **Tip:** Set a Cloudflare R2 Object Lifecycle Rule on prefix `t/` (e.g. expire after 30 days) so temporary screenshots uploaded with `-t` clean themselves up automatically.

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
