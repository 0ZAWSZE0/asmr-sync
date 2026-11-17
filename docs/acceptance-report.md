# ASMR Sync Ticket 15 验收报告

- **验收日期**: 2026-11-16（Asia/Shanghai）
- **分支**: `feature/asmr-sync`
- **基线**: `f4d5ca5`（最终 integration merge）
- **环境**: Windows 11 `10.0.26100.9711` x64；Flutter 3.50.0 stable / Dart 3.14.0；Rust/Cargo 1.96.0
- **结论**: 前次 review findings A–H 与最终 re-review 的五个 material findings 已修复；最终 integration 分支的离线自动验收、release 构建、便携打包和有限启动 smoke 通过。真实 Windows 托盘、通知、自启、Credential Manager、SMB/finalize 与 Kikoeru 扫描仍需人工 smoke，不能据此宣称已全部验收。

## 1. 自动验收结果

| 命令 | 结果 |
|---|---|
| `flutter pub get` | 通过 |
| `cargo fmt --manifest-path rust/Cargo.toml -- --check` | 通过，无差异 |
| `cargo check --manifest-path rust/Cargo.toml --locked` | 通过 |
| `cargo test --manifest-path rust/Cargo.toml --locked` | **143 passed, 0 failed**；另有 0 个 doc test |
| `flutter test` | **90 passed, 0 failed** |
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

本轮针对最终 review findings A–H 修复并验证：

- **A（finalize 路径）**：集中到 `ApplicationCore::validate_finalize_storage`；保存设置、新 Work 手动下载和自动候选执行共享同一校验。finalize 必须是 `LibraryRoot.parent` 的严格后代，不能等于父目录、等于 Library Root 或位于 Library Root 内；Windows/SMB 路径比较保持大小写不敏感，并继续校验同卷。合法 sibling under parent 已覆盖。
- **B（preflight 与 Overlay）**：filesystem preflight 只在 finalize 目录内创建 source/target 探针，验证写入、同目录 rename、内容读取和清理，不再触碰 Library Root。只有新 Work 才要求 finalize 与 preflight；已有 Work Root 的 Manual Overlay 不要求 finalize 配置，并绕过 new-Work preflight。
- **C（preview/queue 一致性）**：preview 与 refresh 复用同一候选规划路径，统一 Work ID 去重、既有队列、exact direct-child 已下载检测、Library Root 不可用检查、Remote File Tree 读取、排除规则和 `mp3 > wav > flac` 选择。preview 增加可观察的 `skipped`，可用候选大小来自 `planned_selection.selected_size_bytes`，`size_basis` 使用 `planned_selection`，Dart/FRB 已同步。
- **D（配置升级）**：Rust DTO 反序列化兼容旧 flat automatic-source filters 与旧 nested saved-search filters；真实旧 SQLite 行迁移测试通过，当前 nested/flattened 格式仍可读写。
- **E（短响应预算分类）**：只有每日剩余预算确实截断读取时才产生 `automatic_download_budget_exhausted`；预算高于完整文件时服务器短 body 在重试耗尽后报告 `size_mismatch`，真正预算不足的 chunk 前硬限制测试仍通过。
- **F（refresh 不覆盖活动候选）**：`persist_pending_candidate` 不再改写任何已存在行；Pending、Active、Finalizing 和 terminal 候选的 status、payload、selection、task ID 均保留，refresh 返回明确中文跳过原因。
- **G（简体中文错误）**：`DownloadTaskCard`、发现页、候选队列、source/skip 文案和 controller 通用 catch 不再显示原始 Rust/English message；未知 bridge code 使用中文 fallback 并保留 error code。Remote File Tree 读取失败、自动下载启动失败、日志/队列 reason 等 Rust 用户可见路径均改为中文固定说明 + code。
- **H（产品细节）**：首页“今日候选”只统计当前 preview；“待处理”单独统计 pending candidate + queued task。playlist/saved-search 与 popular/recommended 共用可增删的来源级排除规则编辑器。source/state/status/byte formatter 和 `DownloadTaskView` 操作属性已集中；`notification_policy.dart` 的未使用完成通知概念已删除。`application.rs` 与 `rust_app_controller.dart` 的全面拆分仍因高回归风险保留为 judgement call。

新增/更新的关键测试包括：

`saving_settings_rejects_finalize_equal_to_library_parent`、
`saving_settings_rejects_same_volume_finalize_outside_library_parent`、
`finalize_preflight_probes_only_the_finalize_directory`、
`finalize_cleanup_failure_leaves_no_library_artifacts`、
`overlay_download_starts_without_a_saved_finalize_directory`、
`overlay_download_bypasses_new_work_finalize_preflight`、
`preview_uses_queue_planning_and_reports_planned_selection_size`、
`refresh_preserves_active_and_finalizing_candidate_payloads`、
`stored_source_configs_from_the_previous_schema_migrate_on_load`、
`automatic_short_http_response_is_not_reported_as_budget_exhaustion`、
`execution_tree_failure_reports_chinese_reason_and_error_code_without_upstream_english`、
`automatic_byte_budget_is_reserved_before_each_network_chunk_and_never_exceeded`、
`preview_always_loads_the_remote_tree_and_keeps_candidates_with_usable_audio`、
`staging_work_root_uses_the_program_temp_directory_and_is_removed_after_commit`、
`a_second_download_for_the_same_work_is_rejected_while_staging_is_owned`、
`bridge error fallback never exposes English Rust messages`、
`home is the default page and summarizes operational work`、
`downloads page exposes queue speed progress and task controls`。

## 2.2 最终 Re-review 修复

针对 `7738189` 之后的最终 standards/spec re-review，修复并验证以下五个 material findings：

- **Overlay 可在无 finalize 时通过正常设置流程使用**：`save_settings(library_root, "")` 保存 `finalize_directory=None`，不创建或验证 finalize；设置页显示可选 finalize 和用途说明。已有 Work Root 的 Manual Overlay 可完成；新 Work 在创建任务、写入 staging 或发起网络请求前返回 `invalid_download_settings`。
- **被拒绝的嵌套 finalize 不污染 Library Root**：finalize 绝对路径与父目录规则在任何目录创建前校验；Library Root 内路径、父目录本身、Library Root parent 外路径均直接拒绝。创建后的 canonical/同卷校验失败时，只移除本次创建且仍为空的目录链。
- **Overlay 替换暂存移出 Work Root**：替换文件先复制到 `LibraryRoot.parent/.asmr-sync-overlay/<task-id>/`，确认同卷、canonical 路径位于 Library Root 外且大小一致后，再原子替换目标文件。成功、失败、取消、暂停和重启清理外部暂存；清理不递归扫描 Library Root。
- **跨来源去重只消费 accepted 候选**：来源过滤、既有候选、Library Root/已下载检查和音频规划通过后才写入 `seen_work_ids`。被热门来源过滤的 Work 仍可被保存搜索/播放列表接受；多个 accepted 出现仍按首次来源去重。
- **Downloads 待处理语义**：保留 pending/active/completed/failed/skipped 候选记录，但“待处理”计数只统计 pending；活动显示“活动 · 状态”，completed/failed/skipped 显示“历史 · 状态”，操作按钮仍只对 pending 可见。

关键回归测试：

```text
saving_settings_allows_an_empty_finalize_directory_for_overlay_only_use
saving_settings_rejects_finalize_directory_inside_library_root
saving_settings_rejects_dotdot_paths_that_resolve_inside_library_root
overlay_download_starts_without_a_saved_finalize_directory
new_work_without_finalize_fails_before_task_or_network_access
overlay_replacement_staging_stays_outside_the_work_root_during_finalize
restart_cleans_orphaned_overlay_staging_without_touching_library_work_roots
filtered_source_occurrence_does_not_consume_cross_source_deduplication
accepted_cross_source_duplicate_keeps_only_the_first_source
```

Flutter widget 回归覆盖无 finalize 设置保存，以及 pending/active/completed/failed 混合队列的待处理计数与历史标签。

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
| finalize 路径不符合父目录规则 | `saving_settings_rejects_finalize_equal_to_library_parent`、`saving_settings_rejects_same_volume_finalize_outside_library_parent`、`saving_settings_rejects_finalize_directory_inside_library_root` |
| preflight 不污染 Library Root | `finalize_preflight_probes_only_the_finalize_directory`、`finalize_rename_preflight_fails_before_task_creation_or_network_access`、`finalize_cleanup_failure_leaves_no_library_artifacts` |
| Overlay 无 finalize 配置 | `overlay_download_starts_without_a_saved_finalize_directory`、`overlay_download_bypasses_new_work_finalize_preflight` |
| 自动短响应 | `automatic_short_http_response_is_not_reported_as_budget_exhaustion`、`automatic_byte_budget_is_reserved_before_each_network_chunk_and_never_exceeded` |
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
D:\code\asmr\output\portable\asmr-sync\
D:\code\asmr\output\release\asmr-sync-1.0.0-windows-x64.zip
D:\code\asmr\output\release\asmr-sync-1.0.0-windows-x64.zip.sha256
```

SHA-256：

```text
268db1c251fe4970e5d9cd2fe28808eb25850f30deea7e12adfdd00b554c6c25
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

## 5. 最终有限启动 smoke（不含真实交互）

2026-11-16 将最终 integration 产物复制到包含空格的临时路径并启动 `asmr_sync.exe`：

| 检查 | 结果 |
|---|---|
| 进程启动后保持存活 | 通过 |
| `temp/` 可由运行时代码创建 | 通过 |
| `data/asmr_sync.sqlite3` 创建 | 通过 |
| `data/logs/` 创建 | 通过 |
| 路径包含空格 | 通过 |
| HKCU Run `ASMR Sync` smoke 前后恢复 | 通过；smoke 前不存在，结束后仍不存在 |
| smoke copy 清理 | 通过 |

该 smoke 只证明最终 EXE 能在便携路径启动、进程存活并创建本地运行目录/数据库。**没有**验证托盘菜单实际交互、toast、Windows 通知中心、HKCU 自启实际生效、Credential Manager UI、登录、SMB 网络盘、Kikoeru、Windows 注销/重启、SmartScreen 或干净机器运行。smoke 未执行登录或同步操作，不作为 live ASMR.one 验收。

### 5.1 真实桌面 UI 截图检查（2026-11-17）

使用最终 portable package 启动真实 Windows `asmr_sync.exe`，通过系统鼠标点击导航，分别截取以下页面：

- 首页：今日候选、待处理、活动任务、失败任务四个摘要卡片及空态。
- 发现：Work ID/URL/标题搜索输入、查找按钮和未搜索空态。
- 下载：同步状态、下载队列、候选队列、已跳过区块和空态。
- 规则：全局排除规则、热门/推荐来源配置区域。
- 设置：媒体库根目录、可选 finalize、下载资源限制、账号面板。

截图文件：

```text
D:\code\asmr\output\visual\ui-contact-sheet.png
D:\code\asmr\output\visual\01-home-clean.png
D:\code\asmr\output\visual\02-discover.png
D:\code\asmr\output\visual\03-downloads.png
D:\code\asmr\output\visual\05-settings.png
```

本轮检查结论：在 1264x681 客户区下，五个页面的中文层级、导航选中态、主要按钮、表单字段和空态没有发现明显重叠、截断或不可读问题。此次截图时账号处于未登录状态，候选/下载/规则均为空态；未验证 live 数据填充、弹窗、极端滚动、高 DPI、深色模式或窗口缩放。截图目录属于本地 ignored 构建产物，不进入 source diff 或 release ZIP。

### 5.2 登录后真实下载流程复验（2026-11-17）

在用户已登录 ASMR.one 的真实 portable 应用上，使用本地同卷测试目录完成以下桌面 UI 流程：

- Library Root：`D:\ASMR-Sync-Test\Library`
- finalize：`D:\ASMR-Sync-Test\finalize`
- 本轮使用本地 D 盘验证同卷 finalize，**不代表** SMB/网络盘或 Kikoeru 扫描已验收。

手动下载：

- 搜索并打开真实作品 `RJ01332754`。
- Remote File Tree 共 6 个文件；使用“按音频优先级选择”后选择 5/6，选中大小 30.8 MiB，WAV 及其关联选择被排除。
- 下载任务完成后，`Library/RJ01332754` 严格包含 1 个 MP3、2 个 PNG、2 个 TXT；没有 WAV、`.part`、manifest、SQLite、日志或下载器状态文件。
- `finalize` 与本应用 `temp/` 在完成后为空。

自动来源与恢复：

- Rules 中开启热门来源、Top N=1、仅保留带字幕作品。
- 刷新后生成候选 `RJ01723457`，来源顺序 #2，33 个文件，预计 674.4 MiB。
- 实际执行时下载到 6/33 后暂停；暂存目录保留完整文件与 `.part`，媒体库和 finalize 仍无半成品 Work Root。
- 强制重启应用后，下载管理中恢复为“已暂停”且进度、暂存路径和文件数一致；继续后完成 33/33。
- 完成目录严格包含 12 个 MP3、12 个 VTT、6 个 TXT、3 个 JPG，没有 WAV、临时文件或下载器元数据；`temp/` 与 `finalize/` 清理完成。
- Top N=2 再次刷新时生成 1 个新 pending，并将已在队列中的 `RJ01723457` 放入“已跳过”，原因显示为“重复或已在队列”；pending 候选删除操作通过。

Overlay 与排除规则：

- 对已有 `RJ01332754` 执行 5 文件 Overlay；任务状态记录 `overlay=True`，目标文件被直接替换，未选择的 WAV 未出现，外部 Overlay 暂存和程序暂存均清理。
- 添加 `.png` 全局排除规则后，重启后规则仍存在；作品默认选择为 4/6，两个 PNG 显示“已排除 · 命中规则：.png”。
- 首次复验发现：命中排除规则后打开作品会报“读取作品信息失败”。debug 栈定位为 `Map.unmodifiable` 中 `List.unmodifiable` 被推断为 `List<dynamic>` 并触发运行时类型转换。已改为强类型不可变列表并增加回归测试。
- 修复后同一作品可正常打开；手动点击 `.png` 扩展名后选择恢复为 17/17，目标文件显示“临时覆盖 · 命中规则：.png”，证明手动任务可临时覆盖全局排除规则。

本轮发现并修复的其他 UI/核心问题：

- 全新便携数据首次保存设置时，Library Root 与 finalize 已写入 SQLite，但按钮长期保持忙碌且不显示“设置已保存”。debug 日志定位到 Rust `apply_log_retention` 在同一调用中重复锁定设置互斥量形成自死锁；已改为单次短锁读取两个布尔值，并补充合法保留期成功路径测试。修复后真实 UI 立即显示“设置已保存”。
- 最终 portable 包在设置页关闭“登录 Windows 后自动启动”并保存后，HKCU Run 条目被删除；重新开启并保存后，条目恢复为 `D:\code\asmr\output\portable\asmr-sync\asmr_sync.exe --autostart`。
- 下载管理中的暂停任务曾显示“操作失败，请稍后重试（错误码：download_paused）”；已增加专用中性文案。
- 发现页曾显示上一个作品的完成/进度卡；已按当前 Work ID 过滤，并在其他作品活动下载时显示阻塞说明。

本轮验证结果：

- `flutter test`：**90 passed, 0 failed**
- `flutter analyze`：`No issues found`
- `cargo test --manifest-path rust/Cargo.toml --locked`：**143 passed, 0 failed**
- `flutter build windows --release`：通过
- 最终重建的 portable 包从全新数据目录启动并通过首次保存 smoke，4 秒内显示“设置已保存”。
- 真实 UI 截图保存在 `D:\code\asmr\output\visual\`，包括 `flow-exclusion-fixed.png`、`flow-manual-override-marker.png`、`flow-stale-task-fixed.png`、`flow-first-save-fixed-final.png`、`flow-final-package-save.png`、`flow-autostart-off-state2.png`、`flow-autostart-on-restored.png`；暂停专用文案由 `bridge_error_messages_test` 回归覆盖。

仍未验证：真实注销/登录后的自动启动、真实托盘/通知中心交互、SMB/Kikoeru 与高 DPI。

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
