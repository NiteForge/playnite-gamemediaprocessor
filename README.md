<div align="center">
  <img src=".github/assets/social-banner.png" alt="Game Media Processor Reforged Banner" width="100%" />

  # Game Media Processor Reforged

  **Batch-process, resize, crop, trim, fade, and enhance your Playnite game artwork with ImageMagick 7.**

  [![CI](https://github.com/NiteForge/playnite-gamemediaprocessor/actions/workflows/ci.yml/badge.svg)](https://github.com/NiteForge/playnite-gamemediaprocessor/actions/workflows/ci.yml)
  [![GitHub Release](https://img.shields.io/github/v/release/NiteForge/playnite-gamemediaprocessor?include_prereleases&label=Version&color=brightgreen&logo=github)](https://github.com/NiteForge/playnite-gamemediaprocessor/releases/latest)
  [![Playnite](https://img.shields.io/badge/Playnite-Desktop%2010+-7c3aed?logo=gamepad&logoColor=white)](https://playnite.link)
  [![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
  [![Support](https://img.shields.io/badge/Support-donate.goover.dev-ff69b4?logo=ko-fi&logoColor=white)](https://donate.goover.dev)
</div>

---

## ✨ Features

- **6 Curated Quick Presets**: One-click dropdown for the best Playnite settings (*Cache Saver WebP 85% Covers/Backgrounds*, *Cover Standard `600×900`*, *Background HD `1920×1080`*, *Icon Crisp `256×256`*, *Logo Clean Trim*).
- **Built-in ImageMagick Picker**: View, browse for, or download `magick.exe` directly inside the main dialog (auto-detected via Registry/`PATH` or saved persistently).
- **9 Batch Image Tools**:
  - **Resize** — Scale images to target pixel dimensions with *Keep Aspect Ratio* and *Only Shrink* options.
  - **Resize & Crop** — Single-pass proportional fill and crop with selectable **Gravity** dropdown (`Center`, `North`, `South`, `East`, `West`, `NorthWest`, `NorthEast`, `SouthWest`, `SouthEast`) and preserved transparency.
  - **Trim** — Remove solid or transparent borders and reset virtual canvas offsets (`+repage`).
  - **Flip** — Mirror images horizontally.
  - **Fade** — Softly fade image edges to transparent by a configurable pixel radius.
  - **Grayscale** — Convert artwork to Rec709 luminance grayscale.
  - **Colorshift** — Rotate image hue by `0–360°`.
  - **Invert** — Invert RGB channels while preserving alpha transparency.
  - **Optimize / WebP** — Shrink Playnite's media cache by converting Covers, Backgrounds, and Icons to WebP (or recompressing in-place with `-strip`), with quality presets (`75%–95%` + `Lossless`), *Skip if output is larger* safety, and total MB/% savings summary.
- **Full Media Support**: Process **Covers**, **Backgrounds**, **Icons**, and **ExtraMetadata Logos** in PNG, JPG, ICO, WebP, and AVIF formats.
- **Non-Blocking Progress & Cancel**: Runs inside Playnite's `ActivateGlobalProgress` dialog with live per-game progress, cancellation support, and `BufferedUpdate()` database batching.
- **Safe Backups & Atomic Revert**: Automatically backs up originals per operation before modifying, shows live backup count and disk usage, and restores safely without deleting the live file first.

---

## 📋 Requirements

- **Playnite Desktop** (API 6.0.0+)
- **[ImageMagick 7](https://imagemagick.org/script/download.php#windows)** (`magick.exe` — detected automatically via Registry, `PATH`, or one-time file picker)

---

## 🚀 Installation & Usage

1. Download the latest `.pext` package from [GitHub Releases](https://github.com/NiteForge/playnite-gamemediaprocessor/releases) and drag it into Playnite (or build locally with `.\build.ps1 -Pack`).
2. Open **Main Menu → Extensions → Game Media Tools → Open Media Processor (Reforged)** or right-click selected games → **Game Media Tools → Process Game Media (Reforged)**.
3. Choose **Game Selection**, **Media Type**, select a tool tab, and click **Process Images**.

---

## 🤝 Contributors & Support

- See [CONTRIBUTORS.md](CONTRIBUTORS.md) for credits and contribution guidelines.
- See [CHANGELOG.md](CHANGELOG.md) for the full release history.
- If you find my Playnite Reforged extensions useful, you can support my work at [donate.goover.dev](https://donate.goover.dev).
