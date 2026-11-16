# 06: Manual Download Selection and Audio Priority Shortcut

**What to build:** A user can choose a subset of a Work's Remote File Tree by extension, folder, or individual file, preview the selected count and size, and apply the fixed Audio Format Priority as a shortcut.

**Blocked by:** 05 (Resilient Download Lifecycle)

**Status:** ready-for-human
**Resolution:** Implemented; Rust selection planning and App Controller widget automation passed.

- [x] The manual picker defaults to all files selected and supports extension-level batch selection, folder selection with descendants, and individual file selection.
- [x] Selected count and selected size update immediately as the selection changes.
- [x] A file-picker action applies Audio Format Priority to the whole Work.
- [x] Applying Audio Format Priority excludes the audio variants not chosen and their Variant-Associated Files, including WAV-associated subtitles and scripts.
- [x] Unselected files are not downloaded, while selected independent assets are retained.
- [x] A new Work Root is exposed only after the whole selected subset succeeds.
- [x] Selection behavior is covered at the App Controller seam and selection planning at the Rust Application API seam.

## Comments

- Merged `ticket/06-manual-selection` in `0f30fe9` (implementation `3e1b556`) on `feature/asmr-sync`.
- Verified on Windows: `cargo fmt --check`, `cargo check --locked`, `cargo test --locked` (48 passed), `flutter test` (28 passed), `flutter analyze`, and `flutter build windows --debug`.
- Selection planning uses the Rust Application API seam; tree/extension/folder interactions and audio-priority shortcut use the Flutter App Controller seam.
