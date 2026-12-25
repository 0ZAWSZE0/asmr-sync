# 17: Compact Automatic Candidate Preview

**What to build:** Reduce candidate-preview density so each Work is readable at a glance while preserving access to complete exclusion details on demand.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** Implemented compact candidate cards and a details dialog. Cards now show only cover, Work ID, title, source/subtitle summary, estimated size, one-line filter reason when applicable, and exclusion count.

- [x] Long excluded-file paths are no longer rendered inside the normal preview list.
- [x] A compact exclusion count replaces the full list.
- [x] Complete metadata and exclusion paths remain available in a scrollable details dialog.
- [x] Widget tests cover pagination and on-demand details.

## Comments

- 2026-11-24：候选预览改为摘要卡片；长排除路径移入“查看详情”弹窗。`flutter analyze` 通过，Flutter `100/100` 测试通过。已排除/跳过候选改为默认折叠区，展开后保留封面、标题和跳过原因。- 2026-11-24：下载管理页同步改为摘要卡片；计划文件、Queue ID、完整 Download Selection 路径和排除说明收进默认折叠的“查看下载详情”，活动任务进度仍直接可见。`flutter analyze` 通过，Flutter `100/100` 测试通过，Windows Release 构建成功并已重启验证。
