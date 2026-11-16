import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../src/rust/api.dart' as bridge;
import '../src/rust/frb_generated.dart';
import 'app_controller.dart';

class RustAppController extends AppController {
  AppState _state = const AppState();
  bridge.ApplicationApi? _application;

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
      final application = await bridge.ApplicationApi.initialize(
        programDirectory: programDirectory,
      );
      final snapshot = await application.snapshot();
      _application = application;
      _setState(
        _applySnapshot(snapshot).copyWith(
          busy: false,
          clearMessages: true,
          clearDiscoveryError: true,
        ),
      );
    } on bridge.AppError catch (error) {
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
  Future<void> login({required String name, required String password}) async {
    final application = _application;
    if (application == null) {
      _setState(_state.copyWith(accountError: '应用尚未成功初始化，无法登录。', busy: false));
      return;
    }

    _setState(_state.copyWith(busy: true, clearMessages: true));
    try {
      final account = await application.login(name: name, password: password);
      _setState(
        _state.copyWith(
          busy: false,
          accountStatus: _accountStatus(account.status),
          accountUserName: account.userName,
          clearAccountUserName: account.userName == null,
          clearMessages: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(_state.copyWith(busy: false, accountError: _messageFor(error)));
    } catch (error) {
      _setState(_state.copyWith(busy: false, accountError: '登录失败：$error'));
    }
  }

  @override
  Future<void> logout() async {
    final application = _application;
    if (application == null) {
      _setState(
        _state.copyWith(accountError: '应用尚未成功初始化，无法退出登录。', busy: false),
      );
      return;
    }

    _setState(_state.copyWith(busy: true, clearMessages: true));
    try {
      final account = await application.logout();
      _setState(
        _state.copyWith(
          busy: false,
          accountStatus: _accountStatus(account.status),
          accountUserName: account.userName,
          clearAccountUserName: account.userName == null,
          clearMessages: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(_state.copyWith(busy: false, accountError: _messageFor(error)));
    } catch (error) {
      _setState(_state.copyWith(busy: false, accountError: '退出登录失败：$error'));
    }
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
      _setState(
        _applySnapshot(snapshot).copyWith(busy: false, notice: '设置已保存'),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(busy: false, settingsError: _messageFor(error)),
      );
    } catch (error) {
      _setState(_state.copyWith(busy: false, settingsError: '保存设置失败：$error'));
    }
  }

  @override
  void setDiscoveryQueryDraft(String value) {
    _setState(_state.copyWith(discoveryQuery: value));
  }

  @override
  Future<void> submitDiscovery() async {
    final application = _application;
    if (application == null) {
      _setState(
        _state.copyWith(discoveryError: '应用尚未成功初始化，无法查询作品。'),
      );
      return;
    }

    final query = _state.discoveryQuery.trim();
    if (query.isEmpty) {
      _setState(
        _state.copyWith(discoveryError: '请输入作品 ID、ASMR.one 作品链接或标题。'),
      );
      return;
    }

    final isWorkReference = _looksLikeWorkReference(query);
    _setState(
      _state.copyWith(
        discoveryBusy: true,
        discoverySearchPerformed: false,
        searchResults: const [],
        clearDiscoveryError: true,
        clearSelectedWork: true,
      ),
    );

    if (isWorkReference) {
      await _resolveWork(application, query, clearResults: true);
    } else {
      await _searchWorks(application, query);
    }
  }

  @override
  Future<void> openWorkResult(String workId) async {
    final application = _application;
    if (application == null) {
      _setState(
        _state.copyWith(discoveryError: '应用尚未成功初始化，无法查询作品。'),
      );
      return;
    }

    _setState(
      _state.copyWith(
        discoveryQuery: workId,
        discoveryBusy: true,
        clearDiscoveryError: true,
        clearSelectedWork: true,
      ),
    );
    await _resolveWork(application, workId, clearResults: false);
  }

  @override
  void closeWorkDetail() {
    _setState(
      _state.copyWith(
        discoveryBusy: false,
        clearDiscoveryError: true,
        clearSelectedWork: true,
      ),
    );
  }

  Future<void> _searchWorks(
    bridge.ApplicationApi application,
    String query,
  ) async {
    try {
      final works = await application.searchWorks(query: query);
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: works.map(_summaryView).toList(growable: false),
          clearDiscoveryError: true,
          clearSelectedWork: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: const [],
          discoveryError: _discoveryMessageFor(error),
          clearSelectedWork: true,
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: const [],
          discoveryError: '查询作品失败：$error',
        ),
      );
    }
  }

  Future<void> _resolveWork(
    bridge.ApplicationApi application,
    String input, {
    required bool clearResults,
  }) async {
    try {
      final work = await application.resolveWork(input: input);
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: clearResults ? const [] : _state.searchResults,
          selectedWork: _detailView(work),
          clearDiscoveryError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: clearResults ? const [] : _state.searchResults,
          discoveryError: _discoveryMessageFor(error),
          clearSelectedWork: true,
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          discoveryError: '读取作品信息失败：$error',
          clearSelectedWork: true,
        ),
      );
    }
  }

  AppState _applySnapshot(bridge.AppSnapshot snapshot) {
    return _state.copyWith(
      initialized: true,
      libraryRoot: snapshot.settings.libraryRoot ?? '',
      finalizeDirectory: snapshot.settings.finalizeDirectory ?? '',
      dataDirectory: snapshot.dataDirectory,
      tempDirectory: snapshot.tempDirectory,
      databasePath: snapshot.databasePath,
      accountStatus: _accountStatus(snapshot.account.status),
      accountUserName: snapshot.account.userName,
      clearAccountUserName: snapshot.account.userName == null,
      clearAccountError: true,
    );
  }

  WorkSummaryView _summaryView(bridge.WorkSummary work) {
    return WorkSummaryView(
      workId: work.workId,
      title: work.title,
      circle: work.circle,
      coverUrl: work.coverUrl,
      hasSubtitle: work.hasSubtitle,
    );
  }

  WorkDetailView _detailView(bridge.WorkDetail work) {
    return WorkDetailView(
      workId: work.workId,
      title: work.title,
      circle: work.circle,
      coverUrl: work.coverUrl,
      hasSubtitle: work.hasSubtitle,
      fileCount: work.fileCount,
      totalSizeBytes: int.parse(work.totalSizeBytes.toString()),
      tree: work.tree
          .map(
            (entry) => RemoteFileView(
              path: entry.path,
              name: entry.name,
              depth: entry.depth,
              isDirectory: entry.isDirectory,
              sizeBytes: int.parse(entry.sizeBytes.toString()),
            ),
          )
          .toList(growable: false),
    );
  }

  String _messageFor(bridge.AppError error, {bool startup = false}) {
    final message = switch (error.code) {
      'storage_unavailable' => '无法写入应用数据或临时目录，请检查目录权限。',
      'database_unavailable' => '无法初始化或写入本地数据库。',
      'invalid_library_root' => '媒体库根目录不能包含应用数据目录。',
      'invalid_finalize_directory' => '网络盘最终目录必须位于媒体库根目录之外。',
      'different_volumes' => '媒体库根目录与网络盘最终目录必须位于同一磁盘卷。',
      'invalid_settings' => '目录无效：${error.message}',
      'invalid_credentials' => '用户名或密码错误。',
      'asmr_one_unavailable' => '无法连接 ASMR.one，请检查网络后重试。',
      'asmr_one_invalid_response' => 'ASMR.one 返回了无法识别的响应。',
      'credential_storage_unavailable' => '无法访问 Windows 凭据管理器。',
      'login_required' => '登录已失效，请重新登录。',
      _ => error.message,
    };
    return startup ? '无法启动 ASMR Sync：$message' : message;
  }

  String _discoveryMessageFor(bridge.AppError error) {
    return switch (error.code) {
      'invalid_work_input' => '作品 ID 或链接无效，请输入 RJ/VJ/BJ 编号或 ASMR.one 作品链接。',
      'work_not_found' => '未找到该作品，请检查作品 ID 或链接。',
      'catalog_unavailable' => '无法连接 ASMR.one，请检查网络后重试。',
      'catalog_malformed' => 'ASMR.one 返回的数据为空或格式异常，请稍后重试。',
      'empty_remote_tree' => '该作品没有可预览的远程文件。',
      'invalid_search_query' => '请输入搜索关键词。',
      _ => error.message,
    };
  }

  AccountStatus _accountStatus(bridge.AccountStatus status) {
    return switch (status) {
      bridge.AccountStatus.loggedOut => AccountStatus.loggedOut,
      bridge.AccountStatus.authenticated => AccountStatus.authenticated,
      bridge.AccountStatus.loginExpired => AccountStatus.loginExpired,
    };
  }

  void _setState(AppState state) {
    _state = state;
    notifyListeners();
  }
}

bool _looksLikeWorkReference(String input) {
  final trimmed = input.trim();
  if (RegExp(r'^(RJ|VJ|BJ)', caseSensitive: false).hasMatch(trimmed)) {
    return true;
  }
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.pathSegments.any((segment) => segment.toLowerCase() == 'works');
}
