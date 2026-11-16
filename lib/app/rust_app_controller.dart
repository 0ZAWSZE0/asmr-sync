import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../src/rust/api.dart';
import '../src/rust/frb_generated.dart';
import 'app_controller.dart';

class RustAppController extends AppController {
  AppState _state = const AppState();
  ApplicationApi? _application;

  @override
  AppState get state => _state;

  @override
  Future<void> initialize() async {
    _setState(_state.copyWith(busy: true, clearMessages: true));
    try {
      await RustLib.init(
        externalLibrary: ExternalLibrary.open('asmr_sync_core.dll'),
      );
      final programDirectory = File(Platform.resolvedExecutable).parent.path;
      final application = await ApplicationApi.initialize(
        programDirectory: programDirectory,
      );
      final snapshot = await application.snapshot();
      _application = application;
      _setState(_fromSnapshot(snapshot));
    } on AppError catch (error) {
      _setState(
        _state.copyWith(
          busy: false,
          startupError: _messageFor(error, startup: true),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(busy: false, startupError: '无法启动 ASMR Sync：$error'),
      );
    }
  }

  @override
  void setLibraryRootDraft(String value) {
    _setState(_state.copyWith(libraryRoot: value, clearMessages: true));
  }

  @override
  void setFinalizeDirectoryDraft(String value) {
    _setState(_state.copyWith(finalizeDirectory: value, clearMessages: true));
  }

  @override
  Future<void> saveSettings() async {
    final application = _application;
    if (application == null) {
      _setState(_state.copyWith(settingsError: '应用尚未成功初始化，无法保存设置。'));
      return;
    }

    _setState(_state.copyWith(busy: true, clearMessages: true));
    try {
      final snapshot = await application.saveSettings(
        libraryRoot: _state.libraryRoot.trim(),
        finalizeDirectory: _state.finalizeDirectory.trim(),
      );
      _setState(_fromSnapshot(snapshot).copyWith(busy: false, notice: '设置已保存'));
    } on AppError catch (error) {
      _setState(
        _state.copyWith(busy: false, settingsError: _messageFor(error)),
      );
    } catch (error) {
      _setState(_state.copyWith(busy: false, settingsError: '保存设置失败：$error'));
    }
  }

  AppState _fromSnapshot(AppSnapshot snapshot) {
    return AppState(
      initialized: true,
      libraryRoot: snapshot.settings.libraryRoot ?? '',
      finalizeDirectory: snapshot.settings.finalizeDirectory ?? '',
      dataDirectory: snapshot.dataDirectory,
      tempDirectory: snapshot.tempDirectory,
      databasePath: snapshot.databasePath,
    );
  }

  String _messageFor(AppError error, {bool startup = false}) {
    final message = switch (error.code) {
      'storage_unavailable' => '无法写入应用数据或临时目录，请检查目录权限。',
      'database_unavailable' => '无法初始化或写入本地数据库。',
      'invalid_library_root' => '媒体库根目录不能包含应用数据目录。',
      'invalid_finalize_directory' => '网络盘最终目录必须位于媒体库根目录之外。',
      'different_volumes' => '媒体库根目录与网络盘最终目录必须位于同一磁盘卷。',
      'invalid_settings' => '目录无效：${error.message}',
      _ => error.message,
    };
    return startup ? '无法启动 ASMR Sync：$message' : message;
  }

  void _setState(AppState state) {
    _state = state;
    notifyListeners();
  }
}
