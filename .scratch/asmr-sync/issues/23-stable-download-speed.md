# 23: Stabilize Download Speed Sampling

**What to build:** Prevent an active download speed from flickering to `0 B/s` because of overly frequent or duplicate progress events while preserving a real zero reading during a sustained stall.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** Rust now publishes progress at a 500ms cadence and folds exact current-file bytes into the same task update, removing duplicate events. Flutter now measures with a minimum 500ms window, ignores duplicate zero-delta samples, smooths changes, and only reports zero after a sustained stall or a non-downloading state.

- [x] Active download speed no longer alternates to zero on duplicate progress samples.
- [x] Progress events use a stable sampling cadence instead of 120ms bursts.
- [x] A sustained zero-byte interval still resolves to `0 B/s`.
- [x] Paused, completed, failed, and cancelled tasks always show zero speed.
- [x] Unit tests cover duplicate samples, short intervals, sustained stalls, and task-state resets.

## Comments

- 2026-11-26：根本原因是 Rust 每 120ms 推送一次，并在同一进度点连续发布两次；前端对每次事件都按极短间隔计算瞬时速度。修复后 `cargo test` 137/137、Flutter `109/109`、`flutter analyze` 均通过。

- 2026-11-26：Windows Release 重新构建并启动，最终 PID 51008。真实下载验证中连续观察到 `7.76 MB/s`、`8.35 MB/s`、`19.8 MB/s` 等非零速度；任务完成后才稳定显示 `0 B/s`。短暂继续验证的 RJ01208916 已推进并完成。下载中截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-download-speed-active.png`。
