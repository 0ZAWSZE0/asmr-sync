# 01: Portable Application Shell and Validated Settings

**What to build:** A launchable portable Windows application with a Flutter UI and Rust Application API that initializes local application state, validates writable directories, and lets the user configure the Library Root and network-drive finalize directory.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] The application launches from a portable application directory and refuses startup when required application data or temp storage is not writable.
- [ ] The user can configure and persist the Library Root and finalize directory.
- [ ] Library Root and finalize-directory validation confirms access, write capability, and the same-volume relationship before accepting the settings.
- [ ] SQLite-backed local state initializes outside the Library Root.
- [ ] Settings changes survive restart and do not create files inside the Library Root.
- [ ] Behavior is covered at the Rust Application API seam and the Flutter App Controller seam.
