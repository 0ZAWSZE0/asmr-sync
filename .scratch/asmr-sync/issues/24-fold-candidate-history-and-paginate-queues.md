# 24: Fold Candidate History and Paginate Queue Views

**What to build:** Keep completed, failed, and skipped automatic candidates out of the main queue, collapse them as history, and paginate long download and automatic candidate queues.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** The automatic candidate page now shows only pending and active/finalizing work in the main list. Completed, failed, and skipped candidate records live in a collapsed history section. Download tasks, visible automatic candidates, history records, and skipped records use a shared 10-item pagination control with previous/next navigation and automatic scrollback to the start of the list.

- [x] Completed automatic candidates are hidden from the default candidate list.
- [x] Candidate history is collapsed and can be expanded on demand.
- [x] Download queue is paginated at 10 tasks per page.
- [x] Automatic candidate main and history lists are paginated at 10 items per page.
- [x] Skipped candidate records are also paginated.
- [x] Widget tests cover download and automatic candidate pagination plus collapsed history.

## Comments

- 2026-11-26：实现完成。`flutter analyze` 通过，Flutter `111/111` 测试通过。正在重新构建 Windows Release 并进行实际界面截图验证。

- 2026-11-26：Windows Release 重新构建并启动，最终 PID 2312。实际界面验证：下载队列显示 `第 1 / 5 页 · 共 46 个任务` 并可切到第 2 页；自动候选显示 `第 1 / 2 页 · 共 14 个候选` 并可切到第 2 页；`历史记录（47）` 默认折叠。截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-download-queue-pagination.png`、`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-candidate-history-collapsed.png`、`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-candidate-pagination.png`。
