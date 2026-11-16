# 03: Manual Work Discovery and Remote File Tree Preview

**What to build:** A user can find a Work by Work ID, ASMR.one Work URL, or title search and inspect its metadata and complete Remote File Tree before downloading.

**Blocked by:** 01 (Portable Application Shell and Validated Settings)

**Status:** ready-for-agent

- [ ] Work ID and Work URL inputs resolve to the expected Work or a clear invalid-work error.
- [ ] Title search returns selectable results with cover, title, circle, and Work ID.
- [ ] The detail view shows work metadata, subtitle state, file count, total size, and the complete Remote File Tree.
- [ ] Empty, unavailable, and malformed upstream responses surface actionable errors without creating tasks.
- [ ] Catalog and file-tree behavior is covered by adapter contract tests and the Rust Application API seam.
- [ ] Flutter widget tests cover input, search results, empty states, and file-tree presentation through the App Controller seam.
