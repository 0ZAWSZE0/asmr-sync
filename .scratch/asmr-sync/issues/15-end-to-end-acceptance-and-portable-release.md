# 15: End-to-End Acceptance and Portable Release

**What to build:** The complete ASMR Sync flow is accepted on Windows as a portable application, including realistic failure recovery and media-library compatibility.

**Blocked by:** 01–14 (all preceding tickets)

**Status:** ready-for-human
**Resolution:** Automated acceptance, final re-review remediation, Windows release build, portable packaging, and limited startup smoke passed on `feature/asmr-sync` (`f4d5ca5`). Real Windows/Kikoeru smoke and independent post-fix review remain pending.

- [ ] A fresh installation can configure directories, authenticate, create sources and rules, plan candidates, download Works, recover pauses, and expose exact Work Roots compatible with Kikoeru.
- [ ] A new Work interrupted at any stage never creates a partial final Work Root.
- [ ] Overlay Download preserves unselected files and safely replaces selected files.
- [ ] Network loss, API failure, expired login, insufficient disk space, finalize-directory failure, and application restart have verified recovery behavior.
- [x] The full automated test suite passes without requiring the live ASMR.one service.
- [ ] A Windows smoke test verifies tray behavior, auto-start, notifications, Credential Manager, network-drive finalization, and portable packaging.
- [x] The portable application directory contains the executable, data, and temp structure described by the spec.
- [ ] The final diff has passed code review against the spec and project standards.

## Comments

- 2026-11-16：在 `review/final-fixes` 独立执行离线验证：Rust `136 passed`、Flutter `82 passed`、`flutter analyze`、Windows release 构建和便携打包均通过；finalize 父目录严格校验、preflight rename/cleanup 失败不污染 Library Root、Overlay 无 finalize、preview/queue 一致规划、旧配置迁移、短响应预算分类、活动候选 refresh 保护及中文错误收口均有自动测试。仅勾选自动测试与便携结构两项。真实 Windows GUI 行为、SMB/Kikoeru、干净机器和独立最终 code review 仍未执行，保持未勾选。
- 2026-11-16：最终 integration 修复了 re-review 的五个 material findings：无 finalize 的 Overlay 设置路径、嵌套 finalize 零残留、Overlay 外部同卷替换暂存、跨来源 accepted-only 去重、Downloads 待处理/历史语义。独立验证 Rust `143 passed`、Flutter `85 passed`、`flutter analyze`、release 构建、便携打包和有限启动 smoke 通过（SHA-256 `da84075d24396581c7c010ca5b20159551a97240f32e48a6d6bbd28d24bf7c7f`）。真实 Windows/Kikoeru smoke 和修复后独立 code review 仍未执行，保持 `ready-for-human`；仅保留自动测试与便携结构两项勾选，有限启动 smoke 作为辅助证据记录，不勾选完整 Windows smoke 项。
- 2026-11-17：对最终 portable Windows EXE 完成真实鼠标导航与页面截图检查，覆盖首页、发现、下载、规则、设置；在 1264x681 客户区下中文层级、导航选中态、主要按钮、表单字段和空态未见明显重叠/截断/不可读。截图位于 `D:\code\asmr\output\visual\ui-contact-sheet.png`。截图未覆盖 live 登录数据、弹窗、极端滚动、高 DPI、深色模式、SMB/Kikoeru 或完整 Windows smoke，因此不勾选完整 Windows smoke 项。
- 2026-11-24：修复当前 HEAD 的 Rust 并行测试竞态。`a_second_download_for_the_same_work_is_rejected_while_staging_is_owned` 现在先等待 staging 目录由 worker 创建，再执行取消并验证暂存保留；同时执行 `cargo fmt` 修复格式门禁，并移除未使用的 `NoopAsmrOneApi` 测试桩。验证结果：`cargo fmt --check` 通过，`cargo check --locked` 通过，`cargo test --locked` 默认并行连续 3 次均为 134/134 通过，`flutter analyze` 无问题，`flutter test` 96/96 通过。当前便携包仍未从该提交重建，真实 Windows/Kikoeru smoke 仍待人工验证。
