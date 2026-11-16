# ASMR Sync Ticket 15 验收报告

- **验收日期**: 2026-11-16（Asia/Shanghai）
- **分支**: `review/fix-code-review`
- **基线**: `87023db` (`feature/asmr-sync`)
- **环境**: Windows 11 `10.0.26100.9711` x64；Flutter 3.50.0 stable / Dart 3.14.0；Rust/Cargo 1.96.0
- **结论**: code-review 修复后的自动验收、release 构建和便携打包通过；真实 Windows 托盘、通知、自启、Credential Manager、SMB/finalize 与 Kikoeru 扫描仍需人工 smoke，不能据此宣称已全部验收。最终修复包尚未重新执行 GUI 启动 smoke。

## 1. 自动验收结果

| 命令 | 结果 |
|---|---|
| `flutter pub get` | 通过 |
| `cargo fmt --manifest-path rust/Cargo.toml -- --check` | 通过，无差异 |
| `cargo check --manifest-path rust/Cargo.toml --locked` | 通过 |
| `cargo test --manifest-path rust/Cargo.toml --locked` | **124 passed, 0 failed**；另有 0 个 doc test |
| `flutter test` | **76 passed, 0 failed** |
| `flutter analyze` | `No issues found` |
| `flutter build windows --release` | 通过，产物 `build/windows/x64/runner/Release/asmr_sync.exe` |

所有默认测试均使用本地 fake、fixture、临时 SQLite 和临时目录；未要求 live ASMR.one 服务。

## 2. Application API 端到端验收

新增测试：

`api::acceptance_release_api_tests::application_api_acceptance_runs_http_planning_queue_download_and_exact_work_root`

该测试在 Rust Application API seam 上串联了：

1. 临时 portable 目录初始化与 `data/`、`temp/`、SQLite 创建。
2. `save_settings` 保存临时 Library Root 与同卷 finalize 目录。
3. 本地 fake HTTP 的 `/api/recommender/popular` 自动来源扫描。
4. 本地 fake HTTP 的 `/api/tracks/<internal-id>?v=2` Remote File Tree。
5. 自动 Audio Format Priority 选择 `mp3`，保留对应 Variant-Associated subtitle 和独立 cover，排除 WAV 及其关联 subtitle。
6. 持久 pending queue 中保存 planned selection。
7. `start_automatic_candidate` 执行真实下载、大小校验、同卷 finalize 暂存和原子 Work Root 提交。
8. 精确断言 Library Root 下只有一个 `RJ01740001`，其内容严格为：

```text
audio/
  track.mp3
  track.mp3.vtt
cover.jpg
```

未选 WAV、WAV subtitle 均未请求；Work Root 中不存在 manifest、SQLite、日志、`.part`、`.tmp`、空目录或其他下载器元数据。

测试还关闭并重新打开 Application API，确认 SQLite 中候选仍为 `completed`、task ID 保持、Work Root 内容和精确文件名不变。

## 2.1 Code-review 修复复核

本轮针对最终 code review 修复并验证：

- Home 成为默认首页，显示今日候选、待处理、活动与失败任务；下载页增加统一任务队列、速度、进度、暂停、继续、取消、重试和暂存清理操作。
- 新 Work 在任何内容传输前，通过 finalize 目录内创建探针并重命名到 Library Root，验证同卷目录 rename 能力；失败返回 `finalize_rename_unsupported` 且不创建任务。
- 自动下载字节预算在每次文件传输前预留剩余额度，读取和写入均受额度限制；重试产生的实际网络字节同样计数，测试证明不会超过每日上限。
- Candidate preview 无论是否存在排除规则都会读取 Remote File Tree，显示预计大小；只有排除后没有可用音频时才标记 `Excluded`，单纯排除封面或台本不会排除整个候选。
- App Controller 的 bridge 错误映射集中到 `bridge_error_messages.dart`；未知错误也使用简体中文 fallback，不再直接暴露英文 Rust `error.message`。
- Staging 统一为便携目录 `temp/RJxxxx`；同一 Work ID 的暂存由单个任务独占，避免并发覆盖，并补充对应 Rust API 测试。
- `AutomaticSourceConfigView` 改为嵌套 `AutomaticSourceFilterView`，消除 filter 字段 clump；共享 byte formatter 与 source label helper 已统一下沉。
- 自动预算持久化逻辑拆到 `automatic_budget.rs`，bridge 错误翻译和 Flutter 格式化职责已下沉；`application.rs` 与 `rust_app_controller.dart` 的进一步全面拆分因高回归风险未在本轮进行。

新增/更新的关键测试包括：

`finalize_rename_preflight_fails_before_task_creation_or_network_access`、
`automatic_byte_budget_is_reserved_before_each_network_chunk_and_never_exceeded`、
`preview_always_loads_the_remote_tree_and_keeps_candidates_with_usable_audio`、
`staging_work_root_uses_the_program_temp_directory_and_is_removed_after_commit`、
`a_second_download_for_the_same_work_is_rejected_while_staging_is_owned`、
`bridge error fallback never exposes English Rust messages`、
`home is the default page and summarizes operational work`、
`downloads page exposes queue speed progress and task controls`。

## 3. 失败恢复覆盖

| 场景 | 自动化测试与结果 |
|---|---|
| 新 Work HTTP 下载失败 | `failed_execution_keeps_no_final_root_and_persists_a_readable_failure`；Library Root 为空，失败状态与 reason 重启后保留 |
| 新 Work 下载失败/可恢复暂存 | `failed_download_keeps_recoverable_staging_and_never_exposes_a_partial_work_root`、`content_size_mismatch_fails_without_committing_the_work_root` |
| 取消 | `cancellation_leaves_no_final_work_root_and_keeps_staging`、`overlay_cancellation_keeps_old_files_and_leaves_no_work_root_artifacts` |
| 暂停/恢复 | `pause_and_resume_preserve_completed_files_and_range_download_the_partial_file` |
| 暂停后重启 | `paused_task_metadata_and_range_progress_survive_application_restart` |
| 失败后重启 | `failed_task_can_restart_from_preserved_staging_without_a_partial_work_root` |
| finalize 失败 | 新增 `new_work_finalize_failure_leaves_no_partial_root_and_restart_recovers`：finalize 路径在下载中被文件占用后任务失败，Library Root 无部分目录，staging 完整保留；恢复目录后重启成功提交 exact Work Root |
| 空间不足 | `insufficient_free_space_fails_before_task_creation_or_network_access` |
| 网络瞬时错误重试 | `retryable_http_failures_use_exponential_backoff_and_exhaust_the_configured_retries` |
| 永久 HTTP 错误 | `permanent_http_failures_stop_without_retrying` |
| 登录失效 | `rejected_startup_session_becomes_login_expired_and_clears_the_token`、`recommendation_auth_failure_pauses_only_recommendations_and_keeps_popular_results` |
| Overlay 成功 | `manual_download_into_an_existing_work_root_replaces_only_selected_files` |
| Overlay 失败保护旧文件 | `overlay_download_failure_before_finalizing_keeps_old_selected_files`、`overlay_finalize_failure_keeps_unreplaced_files_and_cleans_temporary_files`、`overlay_size_mismatch_keeps_every_existing_file_unchanged` |

上述行为都是 fake/fixture/API seam 验证，不等于真实 SMB 权限、真实断网、真实磁盘配额或真实 Windows 文件系统锁的验收。

## 4. 便携 release 与打包

新增并实际执行的脚本：

`tool/package-windows.ps1`

脚本默认执行 `flutter pub get` 和 `flutter build windows --release`；本轮最终打包使用已验证 release 产物并传入 `-SkipBuild`，随后：

- 清理旧 `output/portable/asmr-sync/` package。
- 从 Flutter Release 输出复制 EXE、所有 DLL、`data/app.so`、`data/icudtl.dat` 和完整 `data/flutter_assets/`。
- 删除 PDB、`kernel_blob.bin`、SQLite、日志、下载暂存等开发机/用户状态。
- 创建空 `temp/`。
- 加入 `README-PORTABLE.txt`、`THIRD_PARTY_NOTICES.txt` 和 `BUILD-INFO.txt`。
- 从本机 Visual Studio redistributable 自动发现并复制 `msvcp140.dll`、`vcruntime140.dll`、`vcruntime140_1.dll`。
- 创建固定时间戳 entry 的 ZIP 和 SHA-256 文件。

最终产物：

```text
D:\code\asmr-worktrees\review-fixes\output\portable\asmr-sync\
D:\code\asmr-worktrees\review-fixes\output\release\asmr-sync-1.0.0-windows-x64.zip
D:\code\asmr-worktrees\review-fixes\output\release\asmr-sync-1.0.0-windows-x64.zip.sha256
```

SHA-256：

```text
75d11893380f4224f57b0e384da4a10ca8c5d42a2cd363d9d1e4e57fb862d3e4
```

包内已验证存在：

```text
asmr_sync.exe
flutter_windows.dll
asmr_sync_core.dll
cnativeapi.dll
flutter_local_notifications_windows.dll
msvcp140.dll
vcruntime140.dll
vcruntime140_1.dll
data/app.so
data/icudtl.dat
data/flutter_assets/AssetManifest.bin
data/flutter_assets/assets/app_icon.ico
data/flutter_assets/assets/tray_icon.png
temp/（空）
README-PORTABLE.txt
THIRD_PARTY_NOTICES.txt
BUILD-INFO.txt
```

未发现 PDB、`kernel_blob.bin`、`asmr_sync.sqlite3`、日志库、`.part`、测试 fixture、源码、staging 或下载内容。`data/flutter_assets/` 与运行时用户 `data/asmr_sync.sqlite3`、`data/logs/` 共用 `data/` 的设计可共存；README 明确要求升级时保留用户 `data/` 和 `temp/`。

## 5. 前次有限启动 smoke（历史基线，不代表最终修复包）

以下 smoke 在 Ticket 15 原始产物上执行，仅作为历史基线；本轮新增 Home/Downloads 与下载引擎修复后未重新执行 GUI smoke。

`output\smoke\ASMR Sync 便携版\asmr-sync\`

从该 copy 启动 `asmr_sync.exe` 后的结果：

| 检查 | 结果 |
|---|---|
| 进程启动后保持存活 | 通过 |
| `temp/` 可由运行时代码创建 | 通过 |
| `data/asmr_sync.sqlite3` 创建 | 通过 |
| `data/logs/` 创建 | 通过 |
| 路径包含空格和中文 | 通过 |
| smoke copy 清理 | 通过 |
| HKCU Run `ASMR Sync` smoke 前后恢复 | 通过；smoke 前不存在，结束后仍不存在 |

该 smoke 只证明 EXE 能在便携路径启动、进程存活并创建本地运行目录/数据库。**没有**验证托盘菜单实际交互、toast、Windows 通知中心、HKCU 自启实际生效、Credential Manager UI、登录、SMB 网络盘、Kikoeru、Windows 注销/重启、SmartScreen 或干净机器运行。smoke 未执行登录或同步操作，不作为 live ASMR.one 验收。

## 6. 仍需用户人工 smoke

按 `docs/windows-smoke-checklist.md` 在目标 Windows 环境继续验证：

- 真实托盘图标、菜单、左键/双击、窗口隐藏、Alt+F4 和托盘 Quit。
- 通知中心 toast、专注助手、关闭通知后的 suppressed 行为、点击 toast 聚焦、退出后点击限制。
- HKCU Run 自启、Task Manager StartupApproved、路径含空格/中文、目录移动和注销后登录。
- Credential Manager 的 JWT 恢复/删除、login-expired 清理和跨用户隔离。
- 真实 SMB/网络盘的同卷 finalize、权限失败、断网、空间配额、rename 和 Kikoeru 扫描。
- 无 Flutter/Visual Studio/Rust 的干净 Windows 11 机器、VC++ runtime 前置条件、SmartScreen 和签名策略。
- Windows 注销/关机期间活动下载 shutdown、SQLite flush 和单实例行为。

这些项目未在本次自动验收中伪造为通过。

## 7. 环境说明与限制

- 当前机器 Developer Mode 未启用，干净 worktree 的 `flutter pub get` 遇到 `windows/flutter/ephemeral/.plugin_symlinks` 权限问题。
- 本机验证时为 git-ignored `flutter_local_notifications_windows` plugin 建立 pub cache junction；该机器特定 junction 未提交，也不会进入 release。
- 包内包含本机自动发现的 VC++ runtime DLL；若在其他构建机未发现，打包脚本会警告，README-PORTABLE 明确要求目标机安装 Microsoft Visual C++ 2015-2022 Redistributable (x64)。
- 未执行代码签名、安装器、自动更新或 clean Windows VM 验证。
