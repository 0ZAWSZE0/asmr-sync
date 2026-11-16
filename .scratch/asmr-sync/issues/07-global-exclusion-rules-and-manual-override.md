# 07: Global Exclusion Rules and Manual Override

**What to build:** A user can define global file-extension and relative-folder Exclusion Rules and temporarily override them for one Manual Task without changing saved configuration.

**Blocked by:** 06 (Manual Download Selection and Audio Priority Shortcut)

**Status:** ready-for-human
**Resolution:** Implemented; SQLite persistence, matching, temporary override, and picker automation passed.

- [x] The user can add, edit, and remove global extension and relative-folder-prefix Exclusion Rules.
- [x] Exclusion Rules remove matching files from the default Download Selection.
- [x] Excluded files remain visible in the manual picker and can be enabled temporarily for that task.
- [x] A temporary override expires with the task and does not persist automatically.
- [x] Manual selection totals and planned downloads reflect both exclusions and overrides.
- [x] Persistence and matching behavior are covered at the Rust Application API seam; the picker override flow is covered at the App Controller seam.

## Comments

- Merged `ticket/07-exclusion-rules` in `2b77854` (implementation `b0109db`) on `feature/asmr-sync`.
- Verification also included a test-only timing stabilization commit `60b84a5` for an existing stalled-download timeout assertion.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (53 passed), `flutter test` (35 passed), `flutter analyze`, and `flutter build windows --debug`.
- Global rules persist in SQLite; Temporary Exclusion Override is scoped to the manual task and reflected in the picker.
