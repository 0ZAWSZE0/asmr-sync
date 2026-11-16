# 01: Portable Application Shell and Validated Settings

**What to build:** A launchable portable Windows application with a Flutter UI and Rust Application API that initializes local application state, validates writable directories, and lets the user configure the Library Root and network-drive finalize directory.

**Blocked by:** None (can start immediately)

**Status:** ready-for-human
**Resolution:** Implemented; automated Rust API, controller, widget, analyze, and Windows build verification passed.

- [x] The application launches from a portable application directory and refuses startup when required application data or temp storage is not writable.
- [x] The user can configure and persist the Library Root and finalize directory.
- [x] Library Root and finalize-directory validation confirms access, write capability, and the same-volume relationship before accepting the settings.
- [x] SQLite-backed local state initializes outside the Library Root.
- [x] Settings changes survive restart and do not create files inside the Library Root.
- [x] Behavior is covered at the Rust Application API seam and the Flutter App Controller seam.

## Comments

Resolved on integration branch in merge commit `8294789`. Re-verified directly from the integration worktree: Rust tests 8/8 passed, Flutter widget tests 2/2 passed, `flutter analyze` reported no issues, and `flutter build windows --debug` produced `asmr_sync.exe`.
