# 02: ASMR.one Account Session

**What to build:** A user can log in to ASMR.one, retain a protected session across restarts, log out, and understand when the session has expired.

**Blocked by:** 01 (Portable Application Shell and Validated Settings)

**Status:** ready-for-human
**Resolution:** Implemented; automated authentication and fake-vault verification passed. A real Windows Credential Manager round-trip remains a human smoke item.

- [x] Valid credentials produce an authenticated session; invalid credentials produce a clear error.
- [x] The password is never persisted after the login request.
- [ ] The JWT is stored in and retrieved from Windows Credential Manager.
- [x] Logout clears the stored token and returns the UI to a logged-out state.
- [x] Expired or rejected sessions surface a login-required state.
- [x] Authentication behavior is covered with a fake ASMR.one API and does not depend on the live service.

## Comments

Resolved on the integration branch in merge commit `daa4659`. Integration verification passed: cargo fmt/check, 14 Rust tests, 5 Flutter widget tests, `flutter analyze`, and Windows debug build. Authentication tests use a mock ASMR.one API and fake credential vault.
