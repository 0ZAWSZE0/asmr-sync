import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

class ThemePreferenceStore {
  ThemePreferenceStore({required String dataDirectory})
    : _file = File(
        '$dataDirectory${Platform.pathSeparator}ui_preferences.json',
      );

  final File _file;

  Future<ThemeMode> load() async {
    try {
      if (!await _file.exists()) {
        return ThemeMode.light;
      }
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return ThemeMode.light;
      }
      final value = decoded['theme_mode'];
      if (value is! String) {
        return ThemeMode.light;
      }
      for (final mode in ThemeMode.values) {
        if (mode.name == value) {
          return mode;
        }
      }
    } on FileSystemException {
      return ThemeMode.light;
    } on FormatException {
      return ThemeMode.light;
    }
    return ThemeMode.light;
  }

  Future<void> save(ThemeMode mode) async {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(
      const JsonEncoder.withIndent('  ').convert({'theme_mode': mode.name}),
      flush: true,
    );
  }
}