# 12: Automatic Download Execution

**What to build:** Pending automatic candidates can be executed using whole-Work Audio Format Priority, Exclusion Rules, staging, size verification, and final Work Root commit.

**Blocked by:** 05 (Resilient Download Lifecycle), 11 (Automatic Candidate Planning and Persistent Queue)

**Status:** resolved

- [ ] Automatic execution selects one whole-Work audio format using `mp3 > wav > flac` after applying Exclusion Rules.
- [ ] Unselected audio variants and their Variant-Associated Files are excluded.
- [ ] Independent non-audio assets remain in the Download Selection unless separately excluded.
- [ ] A Work with no allowed MP3, WAV, or FLAC is skipped with a clear reason and creates no Work Root.
- [ ] Successful execution reuses staging, size verification, finalize-directory commit, and exact Work Root rules.
- [ ] Task states transition through pending, active, finalizing, completed, failed, or skipped as appropriate.
- [ ] Automatic execution and skip reasons are covered at the Rust Application API seam and visible at the App Controller seam.

## Comments

- Merged `ticket/12-automatic-execution` in `ec6b951` (implementation `9ca3e66`) on `feature/asmr-sync`.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (98 passed), `flutter test` (50 passed), `flutter analyze`, and `flutter build windows --debug`.
- Automatic execution consumes the persisted planned selection and tree fingerprint, refuses Overlay, and persists pending/active/finalizing/completed/failed/skipped candidate states.
