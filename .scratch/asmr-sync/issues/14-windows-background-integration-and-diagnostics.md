# 14: Windows Background Integration and Diagnostics

**What to build:** The application runs naturally as a background Windows downloader with tray behavior, configurable login auto-start, actionable notifications, and inspectable logs.

**Blocked by:** 13 (Daily Scheduling, Budgets, and Queue Ordering)

**Status:** ready-for-human
**Resolution:** Automated behavior, fakes, logs, notifications policy, and lifecycle ordering passed. Real tray, Alt+F4, toast activation, HKCU auto-start, Credential Manager, and network-drive smoke remain pending.

- [ ] Closing the main window hides the application to the system tray while scheduling and active downloads continue.
- [ ] Explicit Quit stops background work and exits intentionally.
- [ ] Windows login auto-start is enabled by default and can be switched off.
- [ ] Notifications cover daily summaries, failures, insufficient space, and authentication expiry, and can be disabled.
- [x] Logs are viewable in the application and default to 30-day retention with a configurable setting.
- [x] Tray, auto-start, notifications, and Credential Manager integrations are isolated behind thin platform adapters and covered by behavior fakes plus a Windows smoke checklist.

## Comments

- Merged `ticket/14-windows-integration` in `e482293` (implementation `9fbcacd`) on `feature/asmr-sync`.
- Verification also included shutdown lifecycle ordering fix `62b4460`, validated with repeated focused tests.
- Verified on Windows: `flutter pub get`, `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (117 passed), `flutter test` (71 passed), `flutter analyze`, and `flutter build windows --debug`.
- Real tray, Alt+F4, notification activation, HKCU auto-start, Credential Manager, and network-drive behavior remain manual smoke items documented in `docs/windows-smoke-checklist.md`.
