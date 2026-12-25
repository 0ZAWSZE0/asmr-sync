# 18: Match Native Window Title Bar to the App Surface

**What to build:** Keep the Windows native title bar visually consistent with the app's fixed light Material theme instead of inheriting a dark system title bar.

**Blocked by:** None

**Status:** ready-for-human
**Resolution:** The Windows runner now forces light DWM window decorations and applies the same `#F5FBF6` caption color as the Flutter app surface. The native title bar no longer follows the Windows app dark-mode preference while the app itself remains light-only.

- [x] Dark Windows app mode no longer produces a black title bar above the light app.
- [x] Native title-bar background matches the primary Flutter surface color.
- [x] Window title and native minimize/maximize/close controls remain intact.
- [x] Release build was visually checked after restarting the app.

## Comments

- 2026-11-24：修改 `windows/runner/win32_window.cpp`，固定使用浅色 DWM 标题栏并设置标题栏底色为 `#F5FBF6`。`flutter analyze` 通过，Flutter `100/100` 测试通过，Windows Release 构建成功并已重启验证；当前 PID 15648。- 2026-11-24：标题栏底色由 `#F5FBF6` 加深为 `#E9F2EC`，保留浅色风格并与主界面 `#F5FBF6` 形成可辨边界。Windows Release 已重新构建并启动验证；当前 PID 24032。
