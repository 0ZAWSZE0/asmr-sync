# ASMR Sync

ASMR Sync 是一个便携式 Windows 桌面下载器，用于从 ASMR.one 发现作品，并把原始文件写入 Kikoeru 可识别的平铺 `RJxxxx` Work Root。

当前代码以 Flutter 提供简体中文界面，以 Rust 提供 ASMR.one API Adapter、认证、SQLite、自动来源、候选队列、下载、暂存、finalize、日志和 Windows 平台服务编排。程序数据固定在可执行文件所在便携目录的 `data/`，下载暂存固定在 `temp/`，不会回退到 AppData 或 Library Root。

Ticket 15 的端到端自动验收与便携发布结果见
[`docs/acceptance-report.md`](docs/acceptance-report.md)。真实 Windows 系统行为仍需按
[`docs/windows-smoke-checklist.md`](docs/windows-smoke-checklist.md) 人工验证。

## 已实现能力

- Flutter Windows 桌面壳和 Rust `ApplicationApi`（`flutter_rust_bridge` 2.13.0）
- 启动时创建并校验便携 `data/`、`temp/`；不可写时拒绝启动
- SQLite 设置、自动来源、保存搜索、候选队列、下载任务和通知去重状态
- Library Root 必填；finalize 可选，已有 Work Root 的 Manual Overlay 不需要 finalize；填写 finalize 时必须是 `LibraryRoot.parent` 之下的独立目录，不能等于该父目录或进入 Library Root，且必须与 Library Root 同卷可写
- ASMR.one 登录、启动会话恢复、登录失效状态，以及 Windows Credential Manager JWT 存储
- 手动 Work ID / Work URL / 标题搜索、完整 Remote File Tree 预览与下载选择
- 固定 Audio Format Priority（`mp3 > wav > flac`）、排除规则和 Variant-Associated File 处理
- 自动热门、推荐、播放列表/收藏夹和 Saved Search Rule 候选发现与 Work ID 去重
- 持久 pending queue、每日调度、作品数与实际下载字节预算
- HTTP Range 续传、暂停/恢复/重启/取消、重试、超时、限速和空间预检
- 下载完成后先写 finalize 暂存目录，再原子重命名到 `LibraryRoot/<WorkID>`
- Manual Overlay Download：只替换选中文件并保留未选文件；目标 Work Root 已存在时不需要 finalize 配置；替换临时文件位于 Library Root 外的同卷 `.asmr-sync-overlay/<task-id>/`，终态和重启时清理
- `data/logs/` 下的 SQLite 诊断日志、脱敏、分页、保留期和 Windows notifications dedupe
- Windows 托盘、隐藏窗口、登录自启、portable toast 和显式 Quit 适配层
- 可重复执行的 Windows release 打包脚本、ZIP、SHA-256 和第三方声明

密码只进入当次登录请求，不写入 SQLite、设置、日志或 Credential Manager。Work Root 内不写 manifest、数据库、日志或下载器状态文件。

## 便携目录布局

打包后的初始目录如下：

```text
asmr-sync/
  asmr_sync.exe
  flutter_windows.dll
  asmr_sync_core.dll
  cnativeapi.dll
  flutter_local_notifications_windows.dll
  msvcp140.dll                 # 构建机可发现 VC++ runtime 时随包提供
  vcruntime140.dll
  vcruntime140_1.dll
  data/
    app.so
    icudtl.dat
    flutter_assets/            # Flutter runtime bundle 与图标资源
  temp/                        # 初始为空
  README-PORTABLE.txt
  THIRD_PARTY_NOTICES.txt
  BUILD-INFO.txt
```

首次启动后在 `data/` 内增加用户数据库和日志：

```text
data/
  asmr_sync.sqlite3
  logs/
    app_logs.sqlite3
temp/
  RJxxxx/                      # 仅在存在该 Work 的任务或暂存时出现
```

`data/flutter_assets/` 是发布 runtime 资源，`data/asmr_sync.sqlite3` 和 `data/logs/` 是用户运行数据。两者共享 `data/`，但用途不同。升级时必须保留用户数据目录，不能整体删除 `data/` 或 `temp/`。

## 构建前置条件

- Windows 10/11 x64
- Flutter stable，且 `flutter doctor` 的 Windows desktop 检查通过
- Visual Studio 2022 Desktop development with C++
- Rust MSVC toolchain 与 Cargo
- `flutter_rust_bridge_codegen` 2.13.0（只有重新生成 bridge 时需要）
- `cargo-expand`（只有重新生成 bridge 时需要）
- Windows Developer Mode；或由终端预先提供 Flutter plugin symlink/junction 权限

当前机器未启用 Developer Mode。干净 worktree 的 `flutter pub get` 可能因 `windows/flutter/ephemeral/.plugin_symlinks` 失败；本机验证时使用了指向 pub cache 的 git-ignored junction。该 junction 不属于提交内容，也不得进入 release。

## 自动验证

在 PowerShell 中，Flutter 和 Cargo 位于 `PATH` 时：

```powershell
flutter pub get
cargo fmt --manifest-path rust/Cargo.toml -- --check
cargo check --manifest-path rust/Cargo.toml --locked
cargo test --manifest-path rust/Cargo.toml --locked
flutter test
flutter analyze
flutter build windows --release
```

也可以使用验证脚本：

```powershell
.\tool\verify.ps1 `
  -Flutter 'D:\tools\flutter\bin\flutter.bat' `
  -Cargo 'C:\Users\ZAWSZE\.cargo\bin\cargo.exe' `
  -BuildWindows
```

从当前 WSL workspace 调用 Windows 工具时：

```bash
cmd.exe /d /c "cd /d D:\code\asmr-worktrees\15-acceptance-release && D:\tools\flutter\bin\flutter.bat pub get"
cmd.exe /d /c "cd /d D:\code\asmr-worktrees\15-acceptance-release && C:\Users\ZAWSZE\.cargo\bin\cargo.exe fmt --manifest-path rust\Cargo.toml -- --check"
cmd.exe /d /c "cd /d D:\code\asmr-worktrees\15-acceptance-release && C:\Users\ZAWSZE\.cargo\bin\cargo.exe check --manifest-path rust\Cargo.toml --locked"
cmd.exe /d /c "cd /d D:\code\asmr-worktrees\15-acceptance-release && C:\Users\ZAWSZE\.cargo\bin\cargo.exe test --manifest-path rust\Cargo.toml --locked"
cmd.exe /d /c "cd /d D:\code\asmr-worktrees\15-acceptance-release && D:\tools\flutter\bin\flutter.bat test"
cmd.exe /d /c "cd /d D:\code\asmr-worktrees\15-acceptance-release && D:\tools\flutter\bin\flutter.bat analyze"
cmd.exe /d /c "cd /d D:\code\asmr-worktrees\15-acceptance-release && D:\tools\flutter\bin\flutter.bat build windows --release"
```

默认自动测试不连接 live ASMR.one。应用 API 验收测试使用本地 fake HTTP、仓库 fixture、临时 SQLite、临时 Library Root 和 finalize 目录。

## 便携 release 打包

推荐从 PowerShell 运行：

```powershell
.\tool\package-windows.ps1 `
  -Flutter 'D:\tools\flutter\bin\flutter.bat'
```

脚本会：

1. 执行 `flutter pub get` 和 `flutter build windows --release`。
2. 清理旧的 `output/portable/asmr-sync/` package。
3. 只从 Flutter Release 输出复制 EXE、所有 DLL、`data/` runtime 资源和已有 native assets。
4. 删除 PDB、调试 kernel、SQLite、日志、下载暂存等开发机或用户状态。
5. 重建空 `temp/`，加入 `README-PORTABLE.txt`、`THIRD_PARTY_NOTICES.txt` 和 `BUILD-INFO.txt`。
6. 尝试从构建机 Visual Studio redistributable 自动复制 `msvcp140.dll`、`vcruntime140.dll`、`vcruntime140_1.dll`。
7. 创建带顶层 `asmr-sync/` 目录的 ZIP，并生成 SHA-256。

默认输出：

```text
output/portable/asmr-sync/
output/release/asmr-sync-1.0.0-windows-x64.zip
output/release/asmr-sync-1.0.0-windows-x64.zip.sha256
```

如果构建机未发现 VC++ redistributable，脚本会警告；此时目标机器必须先安装 Microsoft Visual C++ 2015-2022 Redistributable (x64)。便携包不能声称完全无系统依赖。

`-SkipBuild` 只用于已有可靠 Release 输出的本地重复打包；正式发布不应跳过构建。

## 便携使用与升级

1. 完整解压 ZIP，不要直接在 ZIP 预览中运行 EXE。
2. 将整个 `asmr-sync` 目录放在当前用户可写的位置。
3. 运行 `asmr_sync.exe`，首次启动会创建用户 SQLite、日志和下载暂存。
4. 升级前退出应用，只替换程序、DLL 和 Flutter runtime 文件。
5. 不要删除或整体替换 `data/asmr_sync.sqlite3`、`data/logs/`、`temp/RJxxxx/`。
6. 不要把 `data/` 或 `temp/` 放进 Library Root；媒体库内只应出现 Work Root。

JWT 由当前 Windows 用户的 Credential Manager 保存，不随便携目录复制。移动目录后，自启路径适配的真实注册表/Explorer 行为仍要人工 smoke。

## 关键验证规则

保存目录设置会拒绝：

- 空路径或不能创建/写入的路径
- 包含程序 `data/` 的 Library Root
- 位于 Library Root 内的 finalize 目录
- Library Root 与 finalize 目录不同卷

finalize 留空是合法设置，但只能用于已有 Work Root 的 Overlay Download；新 Work 和自动同步仍要求配置 finalize。finalize 位置会在创建任何目录前先做绝对路径/父目录规则校验，创建后再校验 canonical 路径与同卷关系。

校验写入探针会立即删除，因此保存设置不会在 Library Root 内留下应用文件。

Remote File Tree 路径会被规范化并拒绝绝对路径、`..`、Windows 禁止/保留名称、大小写不敏感重复和文件/目录冲突。新 Work 只在全部选中文件下载、大小校验并进入同卷 finalize 暂存后，才原子重命名为 exact Work Root。失败、暂停或取消不会暴露部分最终目录，可恢复暂存保留在 `temp/`。

Manual Overlay Download 对每个选中文件先复制到 Library Root 外的同卷应用暂存区，校验大小后再原子替换目标文件；未选中的已有文件保持不变。应用不备份旧目录，Work Root 内不会出现 `.asmr-sync-overlay-*` 临时文件；成功、失败、暂停、取消和下次启动都会清理外部暂存。

## 测试重点

- Rust Application API 端到端验收：目录设置 → 本地 HTTP 自动来源 → Remote File Tree → pending queue → 自动执行 → exact Work Root → 重启后队列仍为 completed。
- Work Root 内容与选中 Remote File Tree 完全一致，不包含 manifest、SQLite、日志、`.part`、`.tmp` 或下载器元数据。
- 网络/HTTP 失败、取消、finalize 失败、空间不足、暂停/重启恢复都不产生部分最终 Work Root。
- Manual Overlay 覆盖选中文件并保留未选文件；失败时旧文件不被破坏；外部替换暂存不会进入 Work Root，并在终态或重启时清理。
- 自动来源、队列、预算、登录失效、日志脱敏和通知 dedupe 使用本地 fixture/fake。

## 仍需人工 smoke

自动化不能证明以下真实 Windows 系统行为：

- Explorer 是否实际读取 HKCU Run / StartupApproved，以及注销后是否自启
- 真实托盘图标、菜单、点击、Alt+F4、窗口隐藏和显式 Quit
- Windows 通知中心、专注助手、toast 点击和进程退出后的激活行为
- Credential Manager UI、`cmdkey` 恢复、删除和跨用户隔离
- 真实 SMB/网络盘权限、断网、同卷 rename、空间配额和 finalize 失败
- Kikoeru 实际扫描 exact Work Root
- 无 Flutter/Visual Studio/Rust 的干净 Windows 11 机器运行、SmartScreen 和签名

以上项目必须在目标机器执行 `docs/windows-smoke-checklist.md`，不能由本轮 fake/fixture 测试冒充通过。
