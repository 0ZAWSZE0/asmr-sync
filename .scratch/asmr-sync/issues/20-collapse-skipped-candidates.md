# 20: Collapse Skipped Candidates on Download Management

**What to build:** Treat the `已跳过` group on the automatic-candidate subpage as secondary information and collapse it by default while preserving access to every skip reason on demand.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** The `已跳过` section now uses an `ExpansionTile` that starts collapsed and exposes the skip count plus concise explanation in its header. Expanding it reveals the existing skipped-candidate cards and localized reasons.

- [x] Skipped candidates are hidden by the default collapsed state.
- [x] The header keeps the skipped count and reason summary visible.
- [x] Expanding the section restores all skipped cards and reasons.
- [x] The empty state remains available inside the expanded section.
- [x] Widget coverage verifies collapsed-by-default and expandable behavior.

## Comments

- 2026-11-25：下载管理页“已跳过”改为默认折叠的 `ExpansionTile`。`flutter analyze` 通过，Flutter `100/100` 测试通过，Windows Release 构建成功并已重启；当前 PID 37416。