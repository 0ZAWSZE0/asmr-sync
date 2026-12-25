# 28: Use the Kikoeru Icon as the Application Icon

**What to build:** Replace the current ASMR Sync application, notification, and tray icons with the upstream Kikoeru icon so Windows shell surfaces consistently identify the app by the Kikoeru blue pinwheel mark.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** Replaced both Windows executable ICO resources and the bundled notification ICO with a multi-resolution ICO generated from the Kikoeru web frontend's blue pinwheel icon. The tray icon now uses the same source at 32 px. Upstream provenance and GPL-3.0 attribution are recorded in the portable third-party notices.

- [x] `windows/runner/resources/app_icon.ico` contains Kikoeru icon frames at 16, 24, 32, 48, 64, 128, and 256 px.
- [x] `assets/app_icon.ico` uses the same Kikoeru icon for notification/runtime use.
- [x] `assets/tray_icon.png` uses the Kikoeru icon at 32 px.
- [x] The built `asmr_sync.exe` exposes the Kikoeru icon through its embedded Windows resource.
- [x] Portable third-party notices identify the upstream source and GPL-3.0 license.
- [x] Windows Release rebuild succeeds and the rebuilt app launches.

## Comments

- 2026-11-30：图标来源为 `https://github.com/yodhcn/kikoeru-quasar/blob/master/src/statics/icons/icon-512x512.png` 与同目录 `favicon.ico`，上游项目采用 GPL-3.0。16 px 和 32 px 使用上游 favicon 原始帧，其他尺寸由 512 px 图标生成。
- 2026-11-30：`flutter build windows --release` 通过。构建产物中的通知图标和托盘图标与源资产 SHA-256 一致；从 `asmr_sync.exe` 提取的关联图标确认是 Kikoeru 蓝色风车图标。真实窗口标题栏已视觉复验。截图：`C:\Users\ZAWSZE\AppData\Local\Temp\asmr-sync-kikoeru-pinwheel-window.png`。
- 2026-11-30：Windows Release 已重新启动，当前进程 PID `52264`。
