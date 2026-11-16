# 10: Playlist and Saved Search Automatic Sources

**What to build:** A user can select ASMR.one playlists or favorite lists and create Saved Search Rules for circles, voice actors, tags, or keywords as Automatic Sources.

**Blocked by:** 09 (Popular and Recommended Automatic Sources)

**Status:** ready-for-agent

- [ ] The user can select one or more playlists or favorite lists and synchronize them up to a configurable page limit.
- [ ] The user can create, edit, enable, disable, and remove Saved Search Rules.
- [ ] Saved Search Rules scan newest-first by default and support configurable Top N, date ranges, and page ranges.
- [ ] Source results are previewable and apply the shared filters and Exclusion Rules.
- [ ] Authentication failure affects only account-backed sources and produces a login-required state.
- [ ] Playlist and search behavior is covered with adapter fixtures and the Rust Application API seam; source editing is covered at the App Controller seam.
