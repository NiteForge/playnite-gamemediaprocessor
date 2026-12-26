# Changelog

All notable changes to **Game Media Processor Reforged** are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **Quick Presets Dropdown**: Added 6 curated one-click presets directly in the header (*Best Cache Saver WebP 85% for Covers/Backgrounds*, *Playnite Cover Standard `600×900`*, *Playnite Background HD `1920×1080`*, *Playnite Icon Crisp `256×256`*, and *Logo Clean Trim*) that automatically select the matching Media Type, Tool Tab, and recommended options.
- **ImageMagick Path Picker in UI**: Added a dedicated `ImageMagick` row with live path display, a `Browse...` button (saved with priority to `ConfigMagicPath.ini`), and a `Get IM7` quick download button.
- **Optimize / WebP Tab (Image Cache Size Saver)**: Added a dedicated **Optimize / WebP** tab to shrink Playnite's media cache by converting Covers, Backgrounds, and Icons to WebP (with automatic Playnite DB `AddFile`/`RemoveFile` reference updates, Logos safely kept as PNG for ExtraMetadata compatibility), configurable quality presets (`75%`–`95%` + `Lossless`), EXIF/metadata stripping, "skip if larger" protection, and total disk space saved (`MB` & `%`) reporting.
- **Reforged Edition (`v2.1.0`)**: Adopted and modernized under **NiteForge** (`Game Media Processor Reforged`).
- **Background Progress & Cancel Support**: All image processing and revert batches now run inside Playnite's `ActivateGlobalProgress` dialog with per-game progress, cancellation support, and `BufferedUpdate()` database batching (no more UI freezes).
- **Live Backup Counter**: Displays the number and total disk size (MB) of stored backup images directly in the main dialog.
- **Gravity Dropdown**: Replaced the free-text Gravity input in *Resize & Crop* with a validated `ComboBox` (`Center`, `North`, `South`, `East`, `West`, `NorthWest`, `NorthEast`, `SouthWest`, `SouthEast`).
- **WebP / AVIF / ICO Dimension Probing**: Replaced `System.Drawing.Bitmap` with `magick identify -ping` so modern formats like WebP and AVIF are supported without GDI+ file-handle leaks.
- **ImageMagick `PATH` Discovery**: Automatically detects `magick.exe` from the Windows Registry, `PATH`, or validated `ConfigMagicPath.ini`.
- **CI & Packaging**: Added GitHub Actions validation workflow (`.github/workflows/ci.yml`), `build.ps1` local sync & `.pext` packager, `CONTRIBUTORS.md`, `.github/FUNDING.yml`, and project branding assets.

### Changed
- **Single-Pass Resize & Crop**: Combined the two sequential `mogrify` passes into a single proportional `-resize WxH^ -gravity <G> -background none -extent WxH` pass, cutting processing time in half and eliminating double compression loss.
- **Modern ImageMagick 7 Syntax**: Removed deprecated `magick convert` subcommands and added `+repage` to `Trim` so trimmed PNGs reset their virtual canvas.
- **Refactored Architecture**: Eliminated all `$global:*` scope pollution and deduplicated backup, revert, and tool dispatch logic (~1,490 lines reduced to ~540 lines).
- **Cleaned Up WPF UI**: Fixed negative margins, corrected copy-paste errors in the *Invert* and *Flip* descriptions, and centered the dialog on the Playnite owner window.

### Fixed
- Fixed `continue` statements inside functions/event handlers (`ToolResize`, `ToolTrim`, `ButtonDelBackup`) that abruptly aborted the entire batch instead of skipping a single game.
- Fixed stale `$Operation` state in `ToolResizeCrop` that applied the previous game's operation when *Only Shrink* skipped a smaller image.
- Fixed unhandled `InvalidCastException` on empty/non-numeric/comma-decimal `Colorshift` inputs and enforced strict `0–360` degree range validation.
- Fixed `exit` calls terminating the script runspace when cancelling the `magick.exe` file picker.
- Fixed `.Guid` property lookup on `[Guid]` variables (`$tagNoMediaIds`, `$ToolTagId`) that caused tag counts to always read `0` and immediately deleted created tool tags.
- Fixed `Add-TagToGame` assigning a scalar `Guid` instead of `List<Guid>` when a game's `TagIds` was `null`.
- Fixed missing `$PlayniteApi.Database.Games.Update($game)` when clearing broken media references.
- Fixed silent failures where non-zero `magick.exe` exit codes were ignored and counted as processed.
- Fixed destructive Revert behavior that deleted the live image before moving the backup (now copies atomically first and only removes the backup on success).
- Fixed `ArgumentOutOfRangeException` in `ToolTrim` on empty/short ImageMagick output.

### Security
- **Strict Executable Validation**: `ConfigMagicPath.ini` and user-selected paths are strictly validated to point to an existing `magick.exe` file rather than blindly executing arbitrary binaries.
- **Safe Path Handling**: Replaced wildcard-sensitive `Test-Path -Path` / `md -Path` with `[System.IO.File]` / `[System.IO.Directory]` APIs and full path resolution (`GetFullPath`) to prevent `[` / `]` path failures and leading `-` / `@` ImageMagick argument injection.

## [2.0.0] - 2026-09-30
### Added
- Added Invert tool option.

## [1.9.6] - 2024-02-01
### Fixed
- Fixed issue with operations repeating themselves on future runs.
- Fixed issue with transparent images losing their transparency when cropped.

## [1.9.5] - 2024-01-03
### Fixed
- Fixed issue with `.ico` files not processing.

## [1.9.0] - 2021-09-09
### Added
- Initial release by azuravian.
