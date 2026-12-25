# 26: All Works Discovery Feed and Pagination

**What to build:** Add an `All works` discovery feed to the right of `推荐作品`, backed by every ASMR.one work, and paginate every discovery list including popular, recommended, all works, and search results.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** `All works` now uses `GET /api/works?order=release&sort=desc&page=N&pageSize=20&subtitle=0|1`, with logging, downloaded markers, subtitle filtering, and the same refresh/error handling as popular and recommended feeds. Discovery lists display 10 works per page with fixed previous/next controls; moving beyond the loaded backend page triggers the next 20-item fetch. Search results use the same local pagination component. Page transitions reset the list to the top.

- [x] Rust catalog, application, and Flutter Rust Bridge APIs expose All works browsing.
- [x] `All works` is shown immediately to the right of `推荐作品`.
- [x] Popular, recommended, All works, and search results paginate 10 works per page.
- [x] Existing downloaded badges remain applied to All works results.
- [x] Rust catalog test verifies the exact All works URL, page, and subtitle parameters.
- [x] Widget tests cover tab order, first-load behavior, all four paginated lists, and scroll reset.
- [x] Real Windows Release UI loads live All works data and switches from page 1 to page 2.

## Comments

- 2026-11-28：实现完成。`cargo test` `138/138`、Flutter `117/117`、`flutter analyze` 均通过。Windows Release 已重新构建。
- 2026-11-28：真实界面验证 All works 位于推荐作品右侧，加载真实 ASMR.one 数据，分页显示 `第 1 / 2+ 页 · 每页 10 个`，并可切换到 `第 2 / 2+ 页`。修复并复验了切页后列表回到顶部。最终运行 PID `14628`。截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-discovery-all-works-pagination.png`。Release `app.so` SHA-256：`570BDCE36977D4E084D2E0612CAF1196A07B5984091A92388933D31C568B2614`。
