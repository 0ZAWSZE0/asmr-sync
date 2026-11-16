# 08: Overlay Download

**What to build:** A Manual Task targeting an existing Work Root can replace selected files safely while preserving every unselected file.

**Blocked by:** 07 (Global Exclusion Rules and Manual Override)

**Status:** ready-for-human
**Resolution:** Implemented; pre-populated Work Root overlay automation passed. Real SMB/UNC replacement behavior remains a human smoke item.

- [x] Starting a Manual Task against an existing exact Work Root enters Overlay Download mode.
- [x] Only selected files are replaced; unselected existing files remain unchanged.
- [x] No backup copy is retained and no manifest or temporary project file is left in the Work Root.
- [x] Each destination file is replaced only after its staged replacement is complete and size-verified.
- [x] A failure or cancellation leaves existing destination files intact unless they were already replaced by completed files.
- [x] The UI clearly distinguishes Overlay Download from creating a new Work Root.
- [x] Behavior is covered at the Rust Application API seam with pre-populated Work Root fixtures.

## Comments

- Merged `ticket/08-overlay-download` in `a597d04` (implementation `aaa70c6`) on `feature/asmr-sync`.
- Verification also included a test-only concurrency timing stabilization commit `1ae9f3d`; production behavior was unchanged.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (58 passed), `flutter test` (37 passed), `flutter analyze`, and `flutter build windows --debug`.
- Overlay replaces selected files through same-volume temporary files and MoveFileExW; unselected files remain untouched. Real SMB/UNC replacement semantics remain part of end-to-end acceptance.
