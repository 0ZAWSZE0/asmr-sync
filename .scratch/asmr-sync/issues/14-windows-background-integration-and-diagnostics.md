# 14: Windows Background Integration and Diagnostics

**What to build:** The application runs naturally as a background Windows downloader with tray behavior, configurable login auto-start, actionable notifications, and inspectable logs.

**Blocked by:** 13 (Daily Scheduling, Budgets, and Queue Ordering)

**Status:** ready-for-agent

- [ ] Closing the main window hides the application to the system tray while scheduling and active downloads continue.
- [ ] Explicit Quit stops background work and exits intentionally.
- [ ] Windows login auto-start is enabled by default and can be switched off.
- [ ] Notifications cover daily summaries, failures, insufficient space, and authentication expiry, and can be disabled.
- [ ] Logs are viewable in the application and default to 30-day retention with a configurable setting.
- [ ] Tray, auto-start, notifications, and Credential Manager integrations are isolated behind thin platform adapters and covered by behavior fakes plus a Windows smoke checklist.
