# 22: Add Light, Dark, and System Theme Modes

**What to build:** Add a persistent appearance setting with light, dark, and follow-system modes, including a matching native Windows title bar.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** Added a persisted `ui_preferences.json` theme preference, Material light/dark themes, and an `外观与系统` settings card with `浅色 / 深色 / 跟随系统`. The Windows runner now switches DWM caption colors, text colors, and dark-mode window controls through the native method channel.

- [x] Users can switch between light, dark, and system themes from Settings.
- [x] Theme selection is persisted across restarts.
- [x] Dark mode uses theme-aware surfaces and status colors.
- [x] The native Windows title bar and window controls follow the effective theme.
- [x] Unit and widget tests cover persistence, theme switching, and title-bar notification.

## Comments

- 2026-11-26：完成黑暗模式。`flutter analyze` 通过，Flutter `105/105` 测试通过，Windows Release 构建成功；当前 PID 41140，已写入深色偏好并重启验证深色界面及标题栏。启动时 ASMR.one API 当前网络超时，因此实际窗口显示启动错误页，但深色主题和深色标题栏已生效。
- 2026-11-26：复验通过。已修复 ASMR.one 临时不可达导致应用停在启动错误页的问题：启动降级为未登录并记录警告，保留 Windows 安全存储中的 token。cargo test 137/137、Flutter 105/105、lutter analyze 均通过，Windows Release 重新构建成功；最终 PID 39840。已实际打开程序并截图验证正常深色首页与“设置 → 外观与系统”深色界面，无启动错误页。截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-dark-home.png`、`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-dark-settings.png`。