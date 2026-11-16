# 15: End-to-End Acceptance and Portable Release

**What to build:** The complete ASMR Sync flow is accepted on Windows as a portable application, including realistic failure recovery and media-library compatibility.

**Blocked by:** 01–14 (all preceding tickets)

**Status:** ready-for-human
**Resolution:** Automated acceptance, code-review remediation, Windows release build, and portable packaging passed on `review/fix-code-review`. Real Windows/Kikoeru smoke and independent final review remain pending.

- [ ] A fresh installation can configure directories, authenticate, create sources and rules, plan candidates, download Works, recover pauses, and expose exact Work Roots compatible with Kikoeru.
- [ ] A new Work interrupted at any stage never creates a partial final Work Root.
- [ ] Overlay Download preserves unselected files and safely replaces selected files.
- [ ] Network loss, API failure, expired login, insufficient disk space, finalize-directory failure, and application restart have verified recovery behavior.
- [x] The full automated test suite passes without requiring the live ASMR.one service.
- [ ] A Windows smoke test verifies tray behavior, auto-start, notifications, Credential Manager, network-drive finalization, and portable packaging.
- [x] The portable application directory contains the executable, data, and temp structure described by the spec.
- [ ] The final diff has passed code review against the spec and project standards.

## Comments

- 2026-11-16：在 `review/fix-code-review` 独立执行离线 Rust/Flutter 测试、静态分析、Windows release 构建和便携打包，并检查包内可执行文件、`data/`、空 `temp/` 及 clean-state 内容；因此仅勾选这两项自动验收。真实 Windows GUI 行为、SMB/Kikoeru、干净机器和独立最终 code review 仍未执行，保持未勾选。
