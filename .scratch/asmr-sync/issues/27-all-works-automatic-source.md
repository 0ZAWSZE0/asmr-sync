# 27: All Works Automatic Download Rule Page

**What to build:** Add a dedicated automatic download rule page for the `All works` feed so users can configure and persist its scan range, filters, and source-level exclusions independently from popular, recommended, playlist, and saved-search sources.

**Blocked by:** 26 (All Works Discovery Feed and Pagination)

**Status:** ready-for-human
**Resolution:** Implemented as a dedicated `全部作品` rules subpage backed by a new `AllWorks` automatic-source kind. The Rust adapter scans `GET /api/works?order=release&sort=desc&page=N&pageSize=...&subtitle=0|1`, applies the existing Top N, page-range, subtitle, metadata, and exclusion filters, and skips works already present in a Work Root. Existing databases are migrated to allow the new source kind.

- [x] `全部作品` appears as a rules subpage immediately after `热门与推荐`.
- [x] The page shows `全部作品自动下载规则` and explains that login is not required and downloaded Work Roots are skipped.
- [x] Top N, start/end pages, subtitle filtering, age, release date, circle, voice actor, tag, rating, and sales filters are available.
- [x] Source-level exclusion rules are available and remain separate from global rules.
- [x] `AllWorks` configuration can be saved, loaded, and persisted across restart.
- [x] Rust scanning test verifies the exact newest-first `/api/works` URL, page, page size, and subtitle parameters.
- [x] Flutter widget test covers the dedicated subpage, fixed source kind, hidden popular/recommended switcher, and save payload.
- [x] `cargo fmt --check`, Rust tests (`139/139`), Flutter tests (`118/118`), `flutter analyze`, and Windows Release build pass.

## Comments

- 2026-11-29：实现完成，Windows Release 已重新构建并启动，运行进程 PID `49004`。`build/windows/x64/runner/Release/data/app.so` SHA-256：`B3F4986398791E9D9F9B49FF876F8313E6271319945D1F9CB95B43C253A4F616`。
- 2026-11-29：真实 Windows Release 界面验证通过：`规则` 页面存在 `全部作品` 子页面，页面标题为 `全部作品自动下载规则`，显示无需登录及已存在 Work Root 自动跳过的说明，且没有热门/推荐来源切换器。截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-all-works-automatic-rule.png`。
- 2026-11-29：下半页视觉复验通过：来源级排除规则、`保存来源配置`、`预览候选` 和候选预览说明均正常显示。截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-all-works-automatic-rule-lower.png`。
- 2026-11-30：继续完成真实保存/重启验证。`全部作品` 默认配置在界面点击 `保存来源配置` 后写入 `automatic_sources` 表（`all_works`，`enabled=false`、Top N `100`、页码 `1-1`）；正常退出并重新启动后，配置仍在页面正确回显。截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-all-works-rule-after-restart.png`。当前运行进程 PID `45720`。
