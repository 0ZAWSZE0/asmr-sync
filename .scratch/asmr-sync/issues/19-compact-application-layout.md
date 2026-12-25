# 19: Compact the Application Layout

**What to build:** Reduce excess padding, control height, and vertical spacing so the desktop UI shows more operational content without sacrificing readability.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** Applied Material compact density globally, tightened page headers and content gutters from 32 px to 24 px, reduced home summary-card padding and spacing, and compacted the discovery and download page shells. Typography sizes and native window behavior remain unchanged.

- [x] Global controls use `VisualDensity.compact`.
- [x] Home summary cards and operational sections use reduced padding and inter-section spacing.
- [x] Discovery, download, rules, and settings page headers/content share tighter gutters.
- [x] No text-size or accessibility reductions were introduced.
- [x] Release build was visually checked after restarting the app.

## Comments

- 2026-11-25：完成全局与主要页面密度调整。`flutter analyze` 通过，Flutter `100/100` 测试通过，Windows Release 构建成功并已重启验证；当前 PID 41420。首页在 1280×720 下可同时显示四张摘要卡和 5 条待处理候选。