# 10: Playlist and Saved Search Automatic Sources

**What to build:** A user can select ASMR.one playlists or favorite lists and create Saved Search Rules for circles, voice actors, tags, or keywords as Automatic Sources.

**Blocked by:** 09 (Popular and Recommended Automatic Sources)

**Status:** ready-for-human
**Resolution:** Implemented; fixture-backed adapter, Rust API, and Flutter controller/widget tests passed. Live playlist/account data remains a human-account smoke item.

- [x] The user can select one or more playlists or favorite lists and synchronize them up to a configurable page limit.
- [x] The user can create, edit, enable, disable, and remove Saved Search Rules.
- [x] Saved Search Rules scan newest-first by default and support configurable Top N, date ranges, and page ranges.
- [x] Source results are previewable and apply the shared filters and Exclusion Rules.
- [x] Authentication failure affects only account-backed sources and produces a login-required state.
- [x] Playlist and search behavior is covered with adapter fixtures and the Rust Application API seam; source editing is covered at the App Controller seam.

## Comments

- Merged `ticket/10-playlist-saved-search` in `4fc1c43` (implementation `ae96f33`) on `feature/asmr-sync`.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (86 passed), `flutter test` (46 passed), `flutter analyze`, and `flutter build windows --debug`.
- Playlist success responses remain fixture-backed until a real-account acceptance run; system playlist names are never used as IDs.
