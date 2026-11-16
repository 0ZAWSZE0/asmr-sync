# 08: Overlay Download

**What to build:** A Manual Task targeting an existing Work Root can replace selected files safely while preserving every unselected file.

**Blocked by:** 07 (Global Exclusion Rules and Manual Override)

**Status:** ready-for-agent

- [ ] Starting a Manual Task against an existing exact Work Root enters Overlay Download mode.
- [ ] Only selected files are replaced; unselected existing files remain unchanged.
- [ ] No backup copy is retained and no manifest or temporary project file is left in the Work Root.
- [ ] Each destination file is replaced only after its staged replacement is complete and size-verified.
- [ ] A failure or cancellation leaves existing destination files intact unless they were already replaced by completed files.
- [ ] The UI clearly distinguishes Overlay Download from creating a new Work Root.
- [ ] Behavior is covered at the Rust Application API seam with pre-populated Work Root fixtures.
