# 16: Clear Download and Automatic Candidate Queues

**What to build:** Add a confirmed queue-maintenance action that clears download task records and automatic candidate records together without deleting media-library works or application staging files.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** Implemented the Rust `clear_queues` API, queue-page action, confirmation dialog, controller state, and regression coverage. Active downloads block clearing; paused, queued, failed, cancelled, completed, and historical records can be cleared.

- [x] One action clears both persistent download tasks and automatic candidate records.
- [x] Active downloads or finalizing downloads are never terminated or discarded implicitly.
- [x] Media-library Work Roots and application temp staging files are preserved.
- [x] The UI asks for confirmation and reports success or failure.
- [x] Rust and Flutter regression tests cover the combined clear operation.

## Comments

- 2026-11-24：新增“清空队列”功能。清空操作同时删除 `download_tasks`、`automatic_candidate_queue` 和候选网络记账；不会删除 `temp/` 暂存或 Library Root 内容。正在运行或正在提交的任务会返回 `download_queue_active`，需先暂停或取消。等待用户在当前 Windows 版本上完成 UI 验证。- 2026-11-24 验证：Rust 136/136、Flutter 98/98、flutter analyze、Windows Release 构建均通过。当前 Release 已重新启动，PID 51212，等待用户完成界面操作验证。
