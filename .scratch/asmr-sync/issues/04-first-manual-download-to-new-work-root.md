# 04: First Manual Download to a New Work Root

**What to build:** A user can download every file in one Work's Remote File Tree into staging so that a complete exact Work Root appears in the Library Root.

**Blocked by:** 03 (Manual Work Discovery and Remote File Tree Preview)

**Status:** resolved

- [ ] Starting a download creates no final Work Root until every selected file succeeds.
- [ ] Files download into application staging, are size-verified, and then commit through the finalize directory to a direct child named exactly by the Work ID.
- [ ] Final Work Roots contain only selected Remote File Tree files and no manifest or downloader metadata.
- [ ] A failure leaves staging recoverable and no partial final Work Root.
- [ ] Unsafe tree entries, including path traversal and invalid Windows paths, are rejected without writing outside the intended Work Root.
- [ ] The UI shows overall progress, current file, bytes, and actionable failures.
- [ ] End-to-end behavior is covered at the Rust Application API seam with temporary staging and library directories.

## Comments

- Merged `ticket/04-first-download` in `04c3117` (implementation `c52cc8b`) on `feature/asmr-sync`.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (29 passed), `flutter test` (16 passed), `flutter analyze`, and `flutter build windows --debug`.
- Known verification boundaries are recorded in the ticket scope: live ASMR.one media transfer and real SMB/UNC finalize behavior remain part of later acceptance.
