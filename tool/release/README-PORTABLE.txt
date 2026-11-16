ASMR Sync 便携版（Windows x64）

启动方式
1. 请先完整解压 ZIP，不要直接在压缩包预览窗口中运行。
2. 将整个 asmr-sync 文件夹放在当前用户有写权限的位置，例如桌面或 D:\Apps。
   不要直接放到需要管理员权限的 C:\Program Files 下运行。
3. 双击 asmr_sync.exe。首次启动会在程序目录创建 data\asmr_sync.sqlite3、
   data\logs\ 和 temp\RJxxxx\ 等运行时内容。

目录说明
- asmr_sync.exe、*.dll：程序和原生运行库。
- data\flutter_assets\、data\app.so、data\icudtl.dat：Flutter 运行时资源，必须保留。
- data\asmr_sync.sqlite3：设置、来源、候选、任务和通知去重状态。
- data\logs\：本地诊断日志。
- temp\：下载暂存。未完成任务恢复时需要保留。
- Library Root 的父目录下可能出现 .asmr-sync-overlay\：这是 Overlay Download
  的短期同卷替换暂存，位于媒体库之外，应用会在成功、失败、取消和下次启动时清理。

升级与备份
- 先退出 ASMR Sync，并确认任务管理器中没有 asmr_sync.exe。
- 升级时不要删除或替换整个 data\、temp\ 目录。推荐解压新版本到临时目录，
  然后仅用新版本中的 asmr_sync.exe、*.dll、data\app.so、data\icudtl.dat 和
  data\flutter_assets\ 覆盖旧便携目录。
- 不要把 data\ 或 temp\ 指向 Library Root；媒体库中只应出现 Work Root。
- finalize 可以留空，此时只能对已有 RJxxxx Work Root 执行 Manual Overlay；
  下载新 Work 或运行自动同步前必须配置同卷 finalize。
- 移动整个便携目录后首次启动会自动校正登录自启路径（该行为的真实系统效果
  仍需按人工清单验证）。

Windows 与运行库前置条件
- 目标系统：Windows 10/11 x64。
- 打包脚本若在构建机找到 Visual C++ Redistributable，会把 msvcp140.dll、
  vcruntime140.dll、vcruntime140_1.dll 放在 asmr_sync.exe 同级。
- 若上述三个 DLL 未随包提供，请先安装“Microsoft Visual C++ 2015-2022
  Redistributable (x64)”。Windows 自带组件不等同于完整的 VC++ 运行库，
  因此本项目不声称“完全无依赖”。
- 便携版不是安装程序，不创建开始菜单快捷方式，不写入系统级安装目录。

账号与凭据
- ASMR.one 密码只用于当次登录请求，不写入 SQLite 或日志。
- JWT 由 Windows Credential Manager 保护，不随便携目录复制到其他机器或用户。
- 复制便携目录后需要在新用户环境中重新登录。

已验证范围与人工 smoke 边界
- 自动测试使用本地 fake HTTP 和临时目录，不访问 live ASMR.one。
- 自动化覆盖目录设置、自动来源规划、pending queue、下载、exact Work Root、
  Overlay 外部替换暂存、HTTP/网络失败、登录失效、空间不足、finalize 失败和暂停恢复。
- 真实系统托盘菜单、toast、HKCU 自启、Credential Manager UI、SMB/网络盘
  finalize、Kikoeru 扫描、专注助手、Windows 注销/重启以及干净机器运行，
  必须在目标 Windows 环境中按仓库 docs\windows-smoke-checklist.md 人工验证。
- 本轮便携包只做了有限启动 smoke：确认进程存活，且 data\、temp\ 可创建；
  这不等于托盘、通知、自启、凭据或网络盘 smoke 已通过。

排错
- 启动提示 data 或 temp 不可写：将整个便携目录移到用户可写路径。
- ZIP 解压后缺少 DLL：确认解压完整，并检查杀毒软件隔离记录。
- 缺少 VC 运行库：安装上述 Microsoft VC++ Redistributable x64 后重启应用。
