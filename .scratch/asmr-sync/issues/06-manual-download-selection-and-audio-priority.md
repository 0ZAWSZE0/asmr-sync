# 06: Manual Download Selection and Audio Priority Shortcut

**What to build:** A user can choose a subset of a Work's Remote File Tree by extension, folder, or individual file, preview the selected count and size, and apply the fixed Audio Format Priority as a shortcut.

**Blocked by:** 05 (Resilient Download Lifecycle)

**Status:** ready-for-agent

- [ ] The manual picker defaults to all files selected and supports extension-level batch selection, folder selection with descendants, and individual file selection.
- [ ] Selected count and selected size update immediately as the selection changes.
- [ ] A file-picker action applies Audio Format Priority to the whole Work.
- [ ] Applying Audio Format Priority excludes the audio variants not chosen and their Variant-Associated Files, including WAV-associated subtitles and scripts.
- [ ] Unselected files are not downloaded, while selected independent assets are retained.
- [ ] A new Work Root is exposed only after the whole selected subset succeeds.
- [ ] Selection behavior is covered at the App Controller seam and selection planning at the Rust Application API seam.
