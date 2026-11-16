# 15: End-to-End Acceptance and Portable Release

**What to build:** The complete ASMR Sync flow is accepted on Windows as a portable application, including realistic failure recovery and media-library compatibility.

**Blocked by:** 01–14 (all preceding tickets)

**Status:** ready-for-human
**Resolution:** Automated acceptance, final review-fix remediation, Windows release build, and portable packaging passed on `review/final-fixes`. Real Windows/Kikoeru smoke and independent final review remain pending.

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
