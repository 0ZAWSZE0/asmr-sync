# 07: Global Exclusion Rules and Manual Override

**What to build:** A user can define global file-extension and relative-folder Exclusion Rules and temporarily override them for one Manual Task without changing saved configuration.

**Blocked by:** 06 (Manual Download Selection and Audio Priority Shortcut)

**Status:** ready-for-agent

- [ ] The user can add, edit, and remove global extension and relative-folder-prefix Exclusion Rules.
- [ ] Exclusion Rules remove matching files from the default Download Selection.
- [ ] Excluded files remain visible in the manual picker and can be enabled temporarily for that task.
- [ ] A temporary override expires with the task and does not persist automatically.
- [ ] Manual selection totals and planned downloads reflect both exclusions and overrides.
- [ ] Persistence and matching behavior are covered at the Rust Application API seam; the picker override flow is covered at the App Controller seam.
