# Changelog

All notable changes to ASMR Sync are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.0] - 2026-12-26

### Added
- **Windows Single-Instance Guard**: Added a named Win32 mutex (`Local\ASMRSync_SingleInstance_Mutex_v1`) and custom show-window message so launching a second instance restores and focuses the existing window (including when hidden in the system tray) instead of competing for `data/` and `temp/`.
- **Multi-Work Queuing in Work Detail**: Unlocked queuing additional works directly from the Discovery work-detail panel (`加入下载队列` / `加入覆盖队列`) when another work is already downloading, matching card quick-download and engine capabilities.
- **Discovery Search Results Parity & Pagination**: Added `隐藏已下载`, local keyword filtering, batch multi-select audio-priority download, and real multi-page loading (`search_works_page`) to search results.
- **Home Page & Library Visibility**: Added work titles/covers/open-folder action on failed task cards, work titles/ETA/tap-to-downloads on active and queued rows, clickable and quick-downloadable candidate rows, a quick `打开媒体库` button, and live library storage info (`library_storage_info`: downloaded work count and free disk space) on both Home and Settings (`目录与账号`).
- **Rules Page UX Polish**: Added unsaved-changes dirty banners with quick save on both `AutomaticSourcesCard` and `PlaylistSavedSearchCard`, a switch-confirmation dialog (`取消` / `放弃并切换` / `保存并切换`) when switching sources with unsaved edits, calendar date pickers for release date filters, a `前往登录` CTA on the logged-out playlist prompt, and interactive candidate preview actions (`在发现页打开`, `立即下载`).
- **System Tray Live Status & Controls**: Added dynamic tray tooltips summarizing active downloads/speed/queue/failures/available updates, expanded the tray menu with `暂停全部下载`, `继续全部下载`, and `检查更新`, and wired notification action click routing (including `NotificationTarget.updates`).
- **In-App Updater Polish**: Added cancelable streaming downloads (`UpdateCancellationToken` + `取消下载`), persistent `跳过此版本` / `取消跳过` (`skipped_version`), a collapsible private-repo GitHub Token section, and background update Windows toast notifications.

### Changed
- Replaced internal developer copy (`MSIX` / `人工 smoke`) in Settings (`外观与系统`) with clear end-user notification permission guidance.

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
