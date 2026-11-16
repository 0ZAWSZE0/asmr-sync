import 'dart:async';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../src/rust/api.dart' as bridge;
import '../src/rust/frb_generated.dart';
import 'app_controller.dart';

abstract interface class DownloadGateway {
  Future<Stream<DownloadTaskView>> events();

  Future<DownloadTaskView> start(WorkDetailView work);

  Future<DownloadTaskView> cancel(String taskId);
}

class RustAppController extends AppController {
  RustAppController({
    DownloadGateway? downloadGateway,
    AppState initialState = const AppState(),
  }) : this._(downloadGateway, initialState);

  RustAppController._(this._downloadGateway, this._state);

  AppState _state;
  bridge.ApplicationApi? _application;
  DownloadGateway? _downloadGateway;
  StreamSubscription<DownloadTaskView>? _downloadEventsSubscription;
  bool _downloadEventsReady = false;
  DownloadTaskView? _latestDownloadTask;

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
      _downloadGateway ??= RustDownloadGateway(application);
      _setState(
        _applySnapshot(
          snapshot,
        ).copyWith(busy: false, clearMessages: true, clearDiscoveryError: true),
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
      _setState(_state.copyWith(discoveryError: '应用尚未成功初始化，无法查询作品。'));
      return;
    }

    final query = _state.discoveryQuery.trim();
    if (query.isEmpty) {
      _setState(_state.copyWith(discoveryError: '请输入作品 ID、ASMR.one 作品链接或标题。'));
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
      _setState(_state.copyWith(discoveryError: '应用尚未成功初始化，无法查询作品。'));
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

  @override
  Future<void> startSelectedWorkDownload() async {
    final work = _state.selectedWork;
    if (work == null) {
      _setState(_state.copyWith(downloadError: '请先选择并打开一个作品。'));
      return;
    }
    if (_state.downloadStarting || (_state.downloadTask?.isActive ?? false)) {
      return;
    }
    final gateway = _downloadGateway ??= _application == null
        ? null
        : RustDownloadGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法下载作品。'));
      return;
    }

    _latestDownloadTask = null;
    _setState(
      _state.copyWith(
        downloadStarting: true,
        clearDownloadTask: true,
        clearDownloadError: true,
      ),
    );
    try {
      await _ensureDownloadEvents(gateway);
      final started = await gateway.start(work);
      final latest = _latestDownloadTask;
      final current = latest?.taskId == started.taskId ? latest! : started;
      _setState(
        _state.copyWith(
          downloadStarting: false,
          downloadTask: current,
          clearDownloadError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          downloadStarting: false,
          downloadError: _downloadMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          downloadStarting: false,
          downloadError: '启动下载失败：$error',
        ),
      );
    }
  }

  @override
  Future<void> cancelActiveDownload() async {
    final task = _state.downloadTask;
    if (task == null || !task.isActive) {
      return;
    }
    final gateway = _downloadGateway;
    if (gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法取消下载。'));
      return;
    }
    try {
      final updated = await gateway.cancel(task.taskId);
      _setState(
        _state.copyWith(downloadTask: updated, clearDownloadError: true),
      );
    } on bridge.AppError catch (error) {
      _setState(_state.copyWith(downloadError: _downloadMessageFor(error)));
    } catch (error) {
      _setState(_state.copyWith(downloadError: '取消下载失败：$error'));
    }
  }

  Future<void> _ensureDownloadEvents(DownloadGateway gateway) async {
    if (_downloadEventsReady) {
      return;
    }
    final events = await gateway.events();
    _downloadEventsSubscription = events.listen(
      _onDownloadTask,
      onError: (Object error) {
        final message = error is bridge.AppError
            ? _downloadMessageFor(error)
            : '读取下载进度失败：$error';
        _setState(
          _state.copyWith(downloadStarting: false, downloadError: message),
        );
      },
    );
    _downloadEventsReady = true;
  }

  void _onDownloadTask(DownloadTaskView task) {
    _latestDownloadTask = task;
    final current = _state.downloadTask;
    if (current != null && current.taskId != task.taskId) {
      return;
    }
    final selectedWorkId = _state.selectedWork?.workId;
    if (current == null &&
        selectedWorkId != null &&
        task.workId != selectedWorkId) {
      return;
    }
    _setState(
      _state.copyWith(
        downloadStarting: false,
        downloadTask: task,
        downloadError: task.state == DownloadTaskState.failed
            ? _downloadFailureMessage(task.errorCode, task.errorMessage ?? '')
            : null,
        clearDownloadError: task.state != DownloadTaskState.failed,
      ),
    );
  }

  @override
  void dispose() {
    _downloadEventsSubscription?.cancel();
    super.dispose();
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
              downloadUrl: entry.downloadUrl,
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

  String _downloadMessageFor(bridge.AppError error) {
    return _downloadFailureMessage(error.code, error.message);
  }

  String _downloadFailureMessage(String? code, String rawMessage) {
    return switch (code) {
      'invalid_download_settings' => '请先在设置中配置并保存有效的媒体库根目录和网络盘最终目录。',
      'work_root_exists' => '目标 Work Root 已存在。首次下载不会覆盖现有目录，请检查媒体库。',
      'invalid_remote_path' ||
      'invalid_remote_tree' => '作品文件树包含不安全、重复或 Windows 不兼容的路径，下载已拒绝。',
      'empty_download_selection' => '该作品没有可下载的文件。',
      'download_in_progress' => '已有下载任务正在运行，请等待其结束。',
      'download_network_error' => '下载网络连接失败，请检查网络后重试。',
      'download_http_error' => 'ASMR.one 拒绝或无法提供下载文件，请稍后重试。',
      'size_mismatch' => '下载文件大小与作品目录不一致，已停止且未提交作品。',
      'invalid_library_root' ||
      'invalid_finalize_directory' ||
      'different_volumes' => '媒体库根目录或网络盘最终目录无效，请重新保存设置。',
      'staging_unavailable' ||
      'staging_write_failed' => '无法写入应用临时目录，请检查程序目录权限和磁盘空间。',
      'finalize_unavailable' ||
      'finalize_failed' => '无法写入网络盘最终目录，请检查磁盘空间和目录权限。',
      'work_root_commit_failed' => '无法原子提交 Work Root，请检查目标目录是否被占用。',
      'download_worker_unavailable' ||
      'internal_download_error' => '下载工作线程失败，请重启应用后重试。',
      'download_cancelled' => '下载已取消，已完成的部分保留在应用暂存目录。',
      _ => rawMessage,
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

class RustDownloadGateway implements DownloadGateway {
  RustDownloadGateway(this._application);

  final bridge.ApplicationApi _application;

  @override
  Future<Stream<DownloadTaskView>> events() async {
    final events = await _application.subscribeDownloadTasks();
    return events.map(_downloadView);
  }

  @override
  Future<DownloadTaskView> start(WorkDetailView work) async {
    final task = await _application.startManualDownload(
      work: _bridgeWork(work),
    );
    return _downloadView(task);
  }

  @override
  Future<DownloadTaskView> cancel(String taskId) async {
    final task = await _application.cancelDownload(taskId: taskId);
    return _downloadView(task);
  }

  bridge.WorkDetail _bridgeWork(WorkDetailView work) {
    return bridge.WorkDetail(
      workId: work.workId,
      title: work.title,
      circle: work.circle,
      coverUrl: work.coverUrl,
      hasSubtitle: work.hasSubtitle,
      fileCount: work.fileCount,
      totalSizeBytes: work.totalSizeBytes,
      tree: work.tree
          .map(
            (entry) => bridge.RemoteFileEntry(
              path: entry.path,
              name: entry.name,
              depth: entry.depth,
              isDirectory: entry.isDirectory,
              sizeBytes: entry.sizeBytes,
              downloadUrl: entry.downloadUrl,
            ),
          )
          .toList(growable: false),
    );
  }

  DownloadTaskView _downloadView(bridge.DownloadTaskView task) {
    return DownloadTaskView(
      taskId: task.taskId,
      workId: task.workId,
      state: switch (task.state) {
        bridge.DownloadTaskState.queued => DownloadTaskState.queued,
        bridge.DownloadTaskState.preparing => DownloadTaskState.preparing,
        bridge.DownloadTaskState.downloading => DownloadTaskState.downloading,
        bridge.DownloadTaskState.finalizing => DownloadTaskState.finalizing,
        bridge.DownloadTaskState.completed => DownloadTaskState.completed,
        bridge.DownloadTaskState.failed => DownloadTaskState.failed,
        bridge.DownloadTaskState.cancelling => DownloadTaskState.cancelling,
        bridge.DownloadTaskState.cancelled => DownloadTaskState.cancelled,
      },
      currentFilePath: task.currentFilePath,
      completedFiles: task.completedFiles,
      totalFiles: task.totalFiles,
      transferredBytes: int.parse(task.transferredBytes.toString()),
      totalBytes: int.parse(task.totalBytes.toString()),
      currentFileBytes: int.parse(task.currentFileBytes.toString()),
      currentFileSizeBytes: int.parse(task.currentFileSizeBytes.toString()),
      stagingPath: task.stagingPath,
      errorCode: task.errorCode,
      errorMessage: task.errorMessage,
    );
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
