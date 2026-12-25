import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:asmr_sync/desktop/theme_preference_store.dart';

void main() {
  test('theme preference defaults to light and persists all modes', () async {
    final directory = await Directory.systemTemp.createTemp(
      'asmr-sync-theme-test-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final store = ThemePreferenceStore(dataDirectory: directory.path);

    expect(await store.load(), ThemeMode.light);

    await store.save(ThemeMode.dark);
    expect(await store.load(), ThemeMode.dark);

    await store.save(ThemeMode.system);
    expect(await store.load(), ThemeMode.system);
  });

  test('invalid theme preference falls back to light', () async {
    final directory = await Directory.systemTemp.createTemp(
      'asmr-sync-theme-invalid-',
    );
    addTearDown(() => directory.delete(recursive: true));
    await File(
      '${directory.path}${Platform.pathSeparator}ui_preferences.json',
    ).writeAsString('{"theme_mode":"unsupported"}');

    final store = ThemePreferenceStore(dataDirectory: directory.path);
    expect(await store.load(), ThemeMode.light);
  });
}