# Changelog

All notable changes to ASMR Sync are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-26

### Added
- **Portable Windows x64 Desktop App** (Flutter + Rust core via `flutter_rust_bridge` 2.13.0) feeding Kikoeru flat `RJxxxx` Work Roots with all state stored under portable `data/` and `temp/`.
- **Account & Discovery**: ASMR.one login with Windows Credential Manager JWT storage; popular, recommended, and all-works feeds with pagination; RJ/VJ/BJ ID, URL, and title search; local filtering (`隐藏已下载` + text search); single-work one-click audio-priority download; batch multi-select download; external link to open works on ASMR.one.
- **Automatic Sources & Scheduling**: Popular, recommended, all-works, playlists/favorites, and saved search rules; subtitle and metadata filters; global and source-level exclusion rules; fixed `mp3 > wav > flac` priority with variant-associated file handling; daily schedule and work/byte budget limits.
- **Resilient Download Engine & Queue**: HTTP Range resume, pause/resume/retry/cancel, MB/s and KB/s speed limit selector, disk-space preflight, direct-copy commit with partial-target cleanup, and external same-volume overlay staging (`.asmr-sync-overlay/`). Queue UI includes cover thumbnails, work titles, ETA, open-folder action on completion, status filters, search, and batch controls (`全部暂停`, `全部继续`, `重试全部失败`, persistent `清除已完成`).
- **Home & Settings UX**: Onboarding/readiness banner, daily budget progress bar, next run time, aggregate download speed, unsaved-changes banner, navigation rail live badges, dark/light/system theme with instant save and title-bar sync, Windows tray/autostart/notifications, and diagnostics log export/copy.
- **In-App Updater**: Pure-Dart GitHub Releases updater (`设置 → 版本更新`) with SemVer comparison, SHA-256 verification, optional private-repo GitHub Token, and detached `apply-update.ps1` preserving `data/` user state and `temp/`.
- **Release Engineering**: Unified version management (`pubspec.yaml`, `rust/Cargo.toml`, `lib/update/app_version.dart`, `tool/bump-version.ps1`), GitHub Actions CI (`.github/workflows/ci.yml`), and automated Windows portable packaging/release workflow (`.github/workflows/release-windows.yml`).

### Fixed
- Persisted download task state transitions to SQLite before exposing them in memory to prevent restart races on Windows runners.
- Eliminated excessive per-tick SQLite `FULL` fsync/WAL checkpoints during high-concurrency file downloads by switching progress updates to in-memory updates and configuring `PRAGMA synchronous = NORMAL`.
- Added retry handling for transient Windows file-lock errors (`ERROR_ACCESS_DENIED`, `ERROR_SHARING_VIOLATION`, `ERROR_LOCK_VIOLATION`) during atomic replace and staged file renames.
