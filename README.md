# ASMR Sync

ASMR Sync 是一个便携式 Windows 桌面下载器，用于从 ASMR.one 发现作品，并把原始文件写入 Kikoeru 可识别的平铺 `RJxxxx` Work Root。

当前代码以 Flutter 提供简体中文界面，以 Rust 提供 ASMR.one API Adapter、认证、SQLite、自动来源、候选队列、下载、暂存、finalize、日志和 Windows 平台服务编排。程序数据固定在可执行文件所在便携目录的 `data/`，下载暂存固定在 `temp/`，不会回退到 AppData 或 Library Root。

Ticket 15 的端到端自动验收与便携发布结果见
[`docs/acceptance-report.md`](docs/acceptance-report.md)。真实 Windows 系统行为仍需按
[`docs/windows-smoke-checklist.md`](docs/windows-smoke-checklist.md) 人工验证。

## 界面预览

以下截图由真实 `AsmrSyncApp` Flutter 界面渲染生成（使用示例数据，无真实账号或本地路径）。每次修改界面后，可通过 `.\tool\capture-screenshots.ps1` 重新捕获；GitHub Actions CI 也会在每次推送时自动重绘并更新 `docs/screenshots/`。

### 首页（浅色模式）
![ASMR Sync 首页](docs/screenshots/01-home.png)

### 发现作品
![ASMR Sync 发现作品](docs/screenshots/02-discovery.png)

### 下载管理
![ASMR Sync 下载管理](docs/screenshots/03-downloads.png)

### 规则与自动来源
![ASMR Sync 规则与自动来源](docs/screenshots/04-rules.png)

### 设置：目录与账号
![ASMR Sync 设置：目录与账号](docs/screenshots/05-settings-storage.png)

### 设置：版本更新（深色模式）
![ASMR Sync 设置：版本更新（深色模式）](docs/screenshots/06-settings-update-dark.png)

## 已实现能力

- Flutter Windows 桌面壳和 Rust `ApplicationApi`（`flutter_rust_bridge` 2.13.0）
- 启动时创建并校验便携 `data/`、`temp/`；不可写时拒绝启动
- SQLite 设置、自动来源、保存搜索、候选队列、下载任务和通知去重状态
- 只需配置 Library Root：新 Work 下载完成后直接从 `temp/RJxxxx` 复制提交到 `LibraryRoot/<WorkID>`（失败/取消时自动清理半成品目录）；不再需要手动配置 `finalize` 目录
- ASMR.one 登录、启动会话恢复、登录失效状态，以及 Windows Credential Manager JWT 存储
- 首页引导与运行状态面板：未配置媒体库或登录失效/未登录提示、快捷 `立即同步` / `查找作品`、每日预算进度条、下次定时同步时间与当前总速度
- 发现页支持热门/推荐/全部作品分页浏览、手动 Work ID / URL / 标题搜索、隐藏已下载与当前列表本地筛选、单作品一键下载（音频优先）、批量多选下载、“在 ASMR.one 打开”外链，以及完整 Remote File Tree 预览与下载选择
- 固定 Audio Format Priority（`mp3 > wav > flac`）、排除规则和 Variant-Associated File 处理
- 自动热门、推荐、全部作品、播放列表/收藏夹和 Saved Search Rule 候选发现与 Work ID 去重
- 持久 pending queue、每日调度、作品数与实际下载字节预算
- HTTP Range 续传、暂停/恢复/重启/取消、重试、超时、MB/s 与 KB/s 限速单位切换和空间预检
- 下载队列支持状态筛选（全部/进行中/已暂停/失败/已完成）、按 ID/标题搜索、全部暂停/全部继续/重试全部失败/持久化清除已完成，以及卡片显示作品标题、封面缩略图、预计剩余时间（ETA）与完成后“打开文件夹”
- Manual Overlay Download：只替换选中文件并保留未选文件；替换临时文件位于 Library Root 外的同卷 `.asmr-sync-overlay/<task-id>/`，终态和重启时清理
- `data/logs/` 下的 SQLite 诊断日志、脱敏、分页、保留期、打开日志目录、导出诊断报告、复制日志摘要和 Windows notifications dedupe
- 应用内更新（`设置 → 版本更新`）：通过 GitHub Releases 检查新版本、显示更新说明、SHA-256 校验、后台下载解压，并以独立 `apply-update.ps1` 在退出后安全替换程序与 Flutter 运行时文件（保留 `data/asmr_sync.sqlite3*`、`data/logs/`、`data/*.json` 和 `temp/`）；支持为私有仓库配置只读 GitHub Token
- Windows 托盘、隐藏窗口、深色模式（跟随系统/浅色/深色，即时生效并同步标题栏）、登录自启、portable toast 和显式 Quit 适配层
- 导航栏实时徽标（下载进行中/失败数量、设置页更新/配置提醒）与设置页未保存更改提示条
- 可重复执行的 Windows release 打包脚本（支持 `-Version` 与 `--dart-define=APP_VERSION`）、ZIP、SHA-256、第三方声明与 GitHub Actions CI/Release 工作流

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

## GitHub Actions CI 与发布

仓库已配置两个 GitHub Actions 工作流（均运行在 `windows-latest`）：

- [`.github/workflows/ci.yml`](.github/workflows/ci.yml)：在推送到 `main` / `feature/**` 或发起 PR 时自动执行 `cargo fmt --check`、`cargo check --locked`、`cargo test --locked`、`flutter pub get`、`flutter analyze` 和 `flutter test`。
- [`.github/workflows/release-windows.yml`](.github/workflows/release-windows.yml)：支持推送 `v*` 标签或手动 `workflow_dispatch` 打包便携版 ZIP + `.sha256` 并上传 Actions artifact；推送标签或勾选 `publish_release=true` 时自动创建/更新 GitHub Release。

发布新版本：

```powershell
# 1. 统一更新 pubspec.yaml、rust/Cargo.toml、Cargo.lock、lib/update/app_version.dart 与 CHANGELOG.md 模板
.\tool\bump-version.ps1 -Version 1.0.1

# 2. 编辑 CHANGELOG.md 并提交
git add -A
git commit -m "chore(release): prepare v1.0.1"

# 3. 打标签并推送，自动触发 GitHub Actions 打包与发布（Release 说明自动从 CHANGELOG.md 提取）
git tag -a v1.0.1 -m "Release v1.0.1"
git push origin main feature/asmr-sync v1.0.1
```

CI 会在每次推送时校验 `pubspec.yaml`、`rust/Cargo.toml` 和 `lib/update/app_version.dart` 的版本号一致性；标签发布时也会校验 Git Tag 与源码版本号一致。

应用内更新默认检查 `0ZAWSZE0/asmr-sync` 的最新 GitHub Release（仓库现已公开，无需配置 Token；若后续切回私有仓库，可在 `设置 → 版本更新` 中填写只读 GitHub Token）。发布包目前未进行代码签名，在干净的 Windows 11 机器上首次运行可能触发 SmartScreen 提示。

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

当前版本不再要求用户手动配置 `finalize` 目录。新 Work 在全部选中文件下载并校验大小后，从 `temp/RJxxxx` 直接复制提交到 `LibraryRoot/<WorkID>`；若中途失败、暂停或取消，会自动移除不完整的目标目录并保留 `temp/RJxxxx` 暂存以便续传。

校验写入探针会立即删除，因此保存设置不会在 Library Root 内留下应用文件。

Remote File Tree 路径会被规范化并拒绝绝对路径、`..`、Windows 禁止/保留名称、大小写不敏感重复和文件/目录冲突。

Manual Overlay Download 对每个选中文件先复制到 Library Root 外的同卷应用暂存区 `.asmr-sync-overlay/<task-id>/`，校验大小后再原子替换目标文件（遇到 Windows 短暂文件占用会自动有限次重试）；未选中的已有文件保持不变。应用不备份旧目录，Work Root 内不会出现 `.asmr-sync-overlay-*` 临时文件；成功、失败、暂停、取消和下次启动都会清理外部暂存。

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
