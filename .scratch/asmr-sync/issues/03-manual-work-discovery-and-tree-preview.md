# 03: Manual Work Discovery and Remote File Tree Preview

**What to build:** A user can find a Work by Work ID, ASMR.one Work URL, or title search and inspect its metadata and complete Remote File Tree before downloading.

**Blocked by:** 01 (Portable Application Shell and Validated Settings)

**Status:** ready-for-human
**Resolution:** Implemented; adapter fixtures, Rust API tests, and Flutter widget tests passed.

- [x] Work ID and Work URL inputs resolve to the expected Work or a clear invalid-work error.
- [x] Title search returns selectable results with cover, title, circle, and Work ID.
- [x] The detail view shows work metadata, subtitle state, file count, total size, and the complete Remote File Tree.
- [x] Empty, unavailable, and malformed upstream responses surface actionable errors without creating tasks.
- [x] Catalog and file-tree behavior is covered by adapter contract tests and the Rust Application API seam.
- [x] Flutter widget tests cover input, search results, empty states, and file-tree presentation through the App Controller seam.

## Comments

Resolved on the integration branch in merge commit `9de11bf`. The branch merged the latest account/session integration before final verification. Integration verification passed: cargo fmt/check, 20 Rust tests, 9 Flutter widget tests, `flutter analyze`, and Windows debug build.
