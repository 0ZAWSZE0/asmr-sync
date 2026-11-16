# 11: Automatic Candidate Planning and Persistent Queue

**What to build:** Enabled Automatic Sources produce a deduplicated, filter-aware pending queue of Work candidates with planned Download Selections and estimated sizes, without downloading them yet.

**Blocked by:** 07 (Global Exclusion Rules and Manual Override), 10 (Playlist and Saved Search Automatic Sources)

**Status:** ready-for-human
**Resolution:** Implemented; queue persistence, deduplication, exact-direct-child detection, refresh, and controller/widget tests passed.

- [x] Candidates from all enabled Automatic Sources are deduplicated by Work ID.
- [x] Downloaded Work detection uses only an exact direct child Work Root and never scans recursively.
- [x] Filtered, excluded, duplicate, and already-downloaded candidates are recorded with an understandable skip reason.
- [x] Each pending candidate exposes its planned Download Selection and estimated size.
- [x] Pending candidates persist across application restarts and can be removed explicitly.
- [x] Newly discovered candidates do not replace older pending candidates.
- [x] Planning behavior is covered end-to-end at the Rust Application API seam and the queue state is visible through the App Controller seam.

## Comments

- Merged `ticket/11-candidate-queue` in `0dff483` (implementation `c0f6e4c`) on `feature/asmr-sync`.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (92 passed), `flutter test` (48 passed), `flutter analyze`, and `flutter build windows --debug`.
- Pending candidates persist in stable queue-ID order; skipped reasons are exposed for the most recent refresh. Existing pending payloads are never overwritten by later refreshes.
