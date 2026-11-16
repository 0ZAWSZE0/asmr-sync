# 15: End-to-End Acceptance and Portable Release

**What to build:** The complete ASMR Sync flow is accepted on Windows as a portable application, including realistic failure recovery and media-library compatibility.

**Blocked by:** 01–14 (all preceding tickets)

**Status:** ready-for-agent

- [ ] A fresh installation can configure directories, authenticate, create sources and rules, plan candidates, download Works, recover pauses, and expose exact Work Roots compatible with Kikoeru.
- [ ] A new Work interrupted at any stage never creates a partial final Work Root.
- [ ] Overlay Download preserves unselected files and safely replaces selected files.
- [ ] Network loss, API failure, expired login, insufficient disk space, finalize-directory failure, and application restart have verified recovery behavior.
- [ ] The full automated test suite passes without requiring the live ASMR.one service.
- [ ] A Windows smoke test verifies tray behavior, auto-start, notifications, Credential Manager, network-drive finalization, and portable packaging.
- [ ] The portable application directory contains the executable, data, and temp structure described by the spec.
- [ ] The final diff has passed code review against the spec and project standards.
