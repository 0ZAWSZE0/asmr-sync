# 25: Mark Downloaded Works in Discovery Lists

**What to build:** Show a clear downloaded marker for discovery feed and search result works whose exact Work Root already exists in the configured Library Root.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** Discovery work summaries now carry an `isDownloaded` flag derived from the configured Library Root. The controller checks exact direct child directories concurrently after loading popular/recommended feeds or search results, refreshes markers after settings changes and completed downloads, and renders a green `已下载` badge next to the Work ID.

- [x] Downloaded detection uses the same exact direct child directory semantics as automatic candidate planning.
- [x] Only safe RJ/VJ/BJ Work IDs are checked.
- [x] Popular, recommended, and search result cards show the downloaded badge.
- [x] Markers refresh after Library Root changes and completed downloads.
- [x] Unit tests cover exact direct child matching, separator handling, and invalid IDs.
- [x] Discovery widget tests cover the visible downloaded badge.

## Comments

- 2026-11-28：实现完成。`flutter analyze` 通过，Flutter `114/114` 测试通过。正在重新构建 Windows Release 并进行真实界面截图验证。

- 2026-11-28：Windows Release 重新构建并启动，最终 PID 52160。真实发现页验证：媒体库中存在的 RJ01723457 显示绿色 `已下载` 标识；媒体库中不存在的 RJ01700554 未显示标识。截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-discovery-downloaded-badge.png`。
