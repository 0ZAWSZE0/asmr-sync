import 'package:flutter/services.dart';

class WindowThemeAdapter {
  static const MethodChannel _channel = MethodChannel(
    'asmr_sync/native_dialog',
  );

  Future<void> setDarkMode(bool darkMode) async {
    try {
      await _channel.invokeMethod<void>('setWindowTheme', {
        'darkMode': darkMode,
      });
    } on MissingPluginException {
      // Non-Windows widget tests do not register the native runner channel.
    } on PlatformException {
      // Theme changes should not interrupt the app if the title bar update fails.
    }
  }
}