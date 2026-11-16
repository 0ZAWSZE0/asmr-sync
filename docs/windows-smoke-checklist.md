# Windows 后台集成 Smoke Checklist

本清单用于 Ticket 14 的 Windows 人工验收。自动化测试和真实 Windows smoke 是两类证据，不能互相替代。

## 自动验证范围

以下行为已由离线测试覆盖，不需要真实托盘、通知中心、注册表或 SMB：

- `DesktopIntegrationCoordinator`：关闭请求隐藏窗口、托盘打开/立即同步/退出命令、显式 Quit 的幂等顺序、初始化失败时释放关闭钩子、toast 点击只显示并聚焦现有窗口。
- `AutoStartManager`：默认偏好、关闭、启动时 reconcile、绝对路径传递、含空格/中文路径、Windows 阻止状态与路径错误。
- `NotificationDispatcher`：每日摘要、失败、空间不足、登录失效四类通知，禁用、同 key 去重、发送失败不记已送达、Work 完成不通知。
- Rust SQLite 日志：分页、级别/事件/关键词过滤、30 天保留边界、1–365 天校验、JWT/Authorization/password/签名 URL query 脱敏、日志库不可用时写入失败不 panic。
- Rust 桌面设置：`auto_start_enabled=true`、`notifications_enabled=true`、`log_retention_days=30` 默认值及重启持久化。
- Rust 通知投递状态：同一 dedupe key 在主 SQLite 重启后仍视为已处理。
- Rust shutdown：使用本地 HTTP 任务验证活动下载协作式暂停、staging 保留、最终 Work Root 不出现、新工作被拒绝、重复 shutdown 幂等。
- Flutter widget：自启/通知开关、保留期、日志筛选、刷新、空态和日志条目展示均使用 fake controller，不初始化真实 Windows 插件。

## 真实 Windows 人工 smoke

执行者应勾选并记录 Windows 版本、应用路径、测试时间和实际结果。未勾选项不得报告为已验证。

### 窗口与托盘

- [ ] 正常启动显示主窗口，设置页能显示当前日志目录。
- [ ] 点击标题栏 X 后窗口隐藏，进程仍在运行，系统托盘出现 ASMR Sync 图标。
- [ ] 使用 Alt+F4 触发相同隐藏行为。
- [ ] 托盘左键单击恢复并聚焦现有窗口，不创建第二个进程或第二个 Rust Application。
- [ ] 托盘菜单包含“打开 ASMR Sync”“立即同步”“退出 ASMR Sync”。
- [ ] 托盘“立即同步”触发一次同步，不改变窗口可见性。
- [ ] 窗口隐藏期间，下载进度和调度状态仍更新；重新打开后可见。
- [ ] 托盘“退出”后应用真正结束，托盘图标消失，任务管理器不再有该进程。

### 显式 Quit 与活动下载

- [ ] 启动一个较慢的真实或本地 fixture 下载，在下载中执行托盘“退出”。
- [ ] 退出过程没有 `TerminateProcess` 强制终止迹象；活动下载先转为暂停。
- [ ] `temp/RJxxxx/` staging 保留，重启后任务可恢复。
- [ ] `LibraryRoot` 中未出现 partial final Work Root。
- [ ] 同一进程重复触发 Quit 不会重复 shutdown 或崩溃。
- [ ] Quit 后日志 SQLite 可打开，最后记录包含 shutdown 开始/结束事件。

### 登录自启

- [ ] 默认设置中“登录 Windows 后自动启动”为开启。
- [ ] 保存后 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 下存在 `ASMR Sync`。
- [ ] Run 数据是带引号的 `Platform.resolvedExecutable` 绝对路径并带 `--autostart`。
- [ ] 应用放在含空格和中文的路径下，重新保存后 Run 路径正确。
- [ ] 手动移动便携目录并启动新副本后，reconcile 将 Run 路径改为当前 EXE。
- [ ] 从任务管理器“启动应用”禁用该项后，设置页显示“受 Windows 设置阻止”，同时保留 desired=true。
- [ ] 在应用内关闭自启后，Run 项被删除或不再启动应用。
- [ ] 注销并重新登录，应用按实际 effective 状态启动；`--autostart` 路径不会创建第二个 Rust Application。

### Windows 通知

- [ ] 完成一次每日同步后收到摘要；同一本地日手动再次同步不重复发摘要。
- [ ] 制造一次下载失败，收到一条可操作通知，不按每个 Work 完成发通知。
- [ ] 多个同类失败在同一任务/批次内不会无限刷屏。
- [ ] 使用小容量卷或配额触发空间不足，收到空间不足通知。
- [ ] 让 ASMR.one 会话失效，收到一次登录失效通知。
- [ ] 关闭通知后重复上述故障：Windows 通知中心无新 toast，但日志仍记录事件及 suppressed 状态。
- [ ] 关闭通知后重新开启，不补发关闭期间的旧事件。
- [ ] 窗口隐藏时点击 toast，应用显示并聚焦；不出现第二个进程。
- [ ] 退出应用后点击遗留 toast，记录是否重新拉起应用。当前 portable/no-package-identity 方案不保证该行为。
- [ ] 在 Windows 专注助手或系统通知关闭状态下操作，应用不崩溃，日志可定位发送失败或被抑制。

### 便携版通知限制

`flutter_local_notifications_windows 4.0.1` 在无 package identity 的 portable EXE 中：

- 不依赖 Windows 通知 ID/tag 撤销已显示 toast；应用自己持久化 dedupe。
- `getActiveNotifications` 不提供可靠的活动通知列表。
- repeating notification、自定义声音、网络图片等 package identity 功能不可用。
- 进程退出后 toast 激活能否重新启动应用必须实测；若产品要求强保证，需要 URL protocol、COM LocalServer 或非 portable 发布方式。

### 日志与脱敏

- [ ] 设置页“日志与诊断”默认保留期显示 30 天。
- [ ] 可将保留期改为 1、7、365 并重启后保持；0 或 366 被拒绝。
- [ ] 按最低级别、关键词、event code 和 Work/task 上下文筛选。
- [ ] 分页“加载更多”无重复或漏项。
- [ ] 空库显示“当前保留期内没有符合条件的日志”。
- [ ] 下载失败、finalize 失败、登录失效、空间不足、自动同步开始/结束均有可定位 event code。
- [ ] 日志目录为程序目录 `data/logs/`，Library Root 内没有日志、SQLite 或 manifest。
- [ ] 使用带 password、JWT、Authorization header 和 signed URL query 的测试事件，数据库中不出现原值，URL query 被整体替换。
- [ ] 将日志目录设为不可写或制造损坏：启动和下载主流程仍可运行，UI 显示日志不可用诊断。
- [ ] 缩短保留期并触发清理，早于窗口的记录被删除，边界记录保留。

### 下载与媒体库

- [ ] Library Root 必填，finalize 留空也能保存；设置页明确显示“仅可 Overlay，新 Work/自动同步需要 finalize”。
- [ ] 对已有 RJxxxx Work Root 使用选中文件执行 Overlay，未选文件保留，目标文件被替换。
- [ ] Overlay 期间 Library Root 同级出现 `.asmr-sync-overlay/<task-id>/`，Work Root 内不出现 `.asmr-sync-overlay-*`、`.part` 或其他替换临时文件。
- [ ] Overlay 成功、失败和取消后外部 `.asmr-sync-overlay` 被清理；模拟中断后重启也能清理，且不会递归修改 Library Root 中其他 Work Root。
- [ ] finalize 留空时下载新 Work 在创建任务和发起网络请求前返回中文设置错误。
- [ ] Downloads 同时存在 pending、活动和历史候选时，“待处理”数量只计算 pending，终态明确显示为历史。

### 构建与资源

- [ ] 构建机已启用 Windows Developer Mode，或使用具备 symlink 权限的终端，否则 Flutter 插件链接步骤会拒绝构建。
- [ ] `flutter build windows --debug` 成功。
- [ ] Debug 产物包含 `asmr_sync.exe`、`asmr_sync_core.dll`、`cnativeapi.dll`、`flutter_local_notifications_windows.dll`、`data/flutter_assets/assets/app_icon.ico`、`data/flutter_assets/assets/tray_icon.png`。
- [ ] `flutter build windows --release` 成功；自动验收结果以 `docs/acceptance-report.md` 为准。
- [ ] 运行 `tool/package-windows.ps1 -Flutter <flutter.bat>`，确认 ZIP、SHA-256、空 `temp/`、DLL/runtime 清单和 VC++ runtime 状态。
- [ ] 在没有 Flutter/Visual Studio/Rust 的干净 Windows 11 用户环境解压 ZIP 并启动，确认便携 `data/`、`temp/` 可写。
- [ ] 将新版本覆盖到已有便携目录，确认 `data/asmr_sync.sqlite3`、`data/logs/` 和未完成 `temp/RJxxxx/` 未被删除。

## 已知不可自动化项

- Explorer 是否实际读取 HKCU Run/StartupApproved。
- 真实系统托盘图标、菜单、左键与 Alt+F4 行为。
- Windows 通知中心、专注助手、toast 激活和进程退出后的 toast 行为。
- Windows Credential Manager UI/`cmdkey` 的真实恢复与删除。
- 真实 SMB/网络盘、Kikoeru 扫描和 portable 目录迁移。
