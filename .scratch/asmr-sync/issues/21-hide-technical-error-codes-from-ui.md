# 21: Keep Technical Error Codes Out of User-Facing UI

**What to build:** Replace technical bridge codes and raw upstream details in user-facing messages with concise Simplified Chinese guidance while retaining the original codes and messages in diagnostic logs.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** Added a presentation-layer sanitizer for `错误码` / `error code` details, converted unknown bridge errors to a generic readable fallback, and applied the formatter to automatic-run summaries, source messages, candidate queue reasons, filter reasons, and skipped reasons. Raw state and the log database are not modified.

- [x] Unknown bridge errors no longer expose internal codes.
- [x] Automatic sync summaries strip parenthetical error codes.
- [x] Source, filter, skip, and candidate messages use Chinese fallbacks instead of raw technical text.
- [x] Diagnostic logs retain the original error code and raw log entry.
- [x] Unit and widget tests cover sanitized UI copy and preserved raw state.

## Comments

- 2026-11-25：用户界面统一隐藏 `错误码` 与原始上游错误文本。`flutter analyze` 通过，Flutter `102/102` 测试通过，Windows Release 构建成功并已重启；当前 PID 2492。实际界面显示“今日新自动作品数量已达上限，剩余候选已保留。”；日志数据库仍保留 `automatic_new_work_budget_exhausted` 原文。