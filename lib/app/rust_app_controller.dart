import 'dart:async';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../desktop/auto_start_manager.dart';
import '../desktop/desktop_ports.dart';
import '../discovery/downloaded_work_lookup.dart';
import '../logs/rust_log_repository.dart';
import '../notifications/notification_policy.dart';
import '../notifications/rust_notification_delivery_store.dart';
import '../src/rust/api.dart' as bridge;
import '../src/rust/frb_generated.dart';
import '../ui/formatters.dart';
import 'app_controller.dart';
import 'bridge_error_messages.dart';
import 'download_event_shutdown.dart';
import 'download_speed_tracker.dart';

abstract interface class DownloadGateway {
  Future<Stream<DownloadTaskView>> events();

  Future<List<DownloadTaskView>> tasks();

  Future<DownloadSelectionPlanView> planAudioPriority(WorkDetailView work);

  Future<DownloadTaskView> start(
    WorkDetailView work,
    Set<String> selectedPaths,
  );

  Future<DownloadTaskView> pause(String taskId);

  Future<DownloadTaskView> resume(String taskId);

  Future<DownloadTaskView> restart(String taskId);

  Future<DownloadTaskView> cancel(String taskId);

  Future<DownloadTaskView> cleanupStaging(String taskId);

  Future<void> clearQueues();

  Future<int> clearCompleted();
}

abstract interface class AutomaticSourceGateway {
  Future<List<AutomaticSourceConfig>> save(AutomaticSourceConfig config);

  Future<AutomaticSourcePreview> preview();
}

abstract interface class CandidateQueueGateway {
  Future<List<AutomaticCandidateQueueItem>> queue();

  Future<AutomaticCandidateRefresh> refresh();

  Future<List<AutomaticCandidateQueueItem>> delete(String queueId);

  Future<AutomaticCandidateExecution> execute(String queueId);
}

abstract interface class PlaylistSavedSearchGateway {
  Future<List<PlaylistOption>> playlists();

  Future<List<PlaylistSourceConfig>> savePlaylistSources(
    List<PlaylistSourceConfig> sources,
  );

  Future<List<SavedSearchRule>> createSavedSearchRule(
    SavedSearchRuleInput input,
  );

  Future<List<SavedSearchRule>> updateSavedSearchRule(
    String id,
    SavedSearchRuleInput input,
  );

  Future<List<SavedSearchRule>> setSavedSearchRuleEnabled(
    String id,
    bool enabled,
  );

  Future<List<SavedSearchRule>> deleteSavedSearchRule(String id);
}

abstract interface class ExclusionGateway {
  Future<List<ExclusionRuleView>> rules();

  Future<List<ExclusionRuleView>> add(ExclusionRuleKind kind, String value);

  Future<List<ExclusionRuleView>> update(
    String id,
    ExclusionRuleKind kind,
    String value,
  );

  Future<List<ExclusionRuleView>> delete(String id);

  Future<ManualSelectionPlanView> planManualDefaults(WorkDetailView work);
}

abstract interface class AutomaticScheduleGateway {
  Future<AutomaticScheduleStatus> status();

  Future<AutomaticScheduleStatus> save(AutomaticScheduleConfig config);

  Future<AutomaticScheduleStatus> syncNow();
}

class RustAppController extends AppController implements DesktopLifecycle {
  RustAppController({
    DownloadGateway? downloadGateway,
    ExclusionGateway? exclusionGateway,
    AutomaticSourceGateway? automaticSourceGateway,
    PlaylistSavedSearchGateway? playlistSavedSearchGateway,
    CandidateQueueGateway? candidateQueueGateway,
    AutomaticScheduleGateway? automaticScheduleGateway,
    AutoStartPort? autoStartPort,
    NotificationPort? notificationPort,
    LogRepository? logRepository,
    AppState initialState = const AppState(),
  }) : this._(
         downloadGateway,
         exclusionGateway,
         automaticSourceGateway,
         playlistSavedSearchGateway,
         candidateQueueGateway,
         automaticScheduleGateway,
         autoStartPort,
         notificationPort,
         logRepository,
         initialState,
       );

  RustAppController._(
    this._downloadGateway,
    this._exclusionGateway,
    this._automaticSourceGateway,
    this._playlistSavedSearchGateway,
    this._candidateQueueGateway,
    this._automaticScheduleGateway,
    AutoStartPort? autoStartPort,
    this._notificationPort,
    this._logRepository,
    this._state,
  ) : _autoStartManager = autoStartPort == null
          ? null
          : AutoStartManager(port: autoStartPort) {
    final work = _state.selectedWork;
    if (work != null && !_state.selectionReady) {
      _state = _defaultSelectionState(work);
    }
  }

  AppState _state;
  bridge.ApplicationApi? _application;
  DownloadGateway? _downloadGateway;
  ExclusionGateway? _exclusionGateway;
  AutomaticSourceGateway? _automaticSourceGateway;
  PlaylistSavedSearchGateway? _playlistSavedSearchGateway;
  CandidateQueueGateway? _candidateQueueGateway;
  AutomaticScheduleGateway? _automaticScheduleGateway;
  final AutoStartManager? _autoStartManager;
  final NotificationPort? _notificationPort;
  LogRepository? _logRepository;
  NotificationDispatcher? _notificationDispatcher;
  StreamSubscription<DownloadTaskView>? _downloadEventsSubscription;
  Timer? _automaticSchedulePoll;
  bool _automaticScheduleStatusLoading = false;
  bool _downloadEventsReady = false;
  bool _shuttingDown = false;
  int _authEpoch = 0;
  DownloadTaskView? _latestDownloadTask;
  final DownloadSpeedTracker _downloadSpeedTracker = DownloadSpeedTracker();
  final DownloadedWorkLookup _downloadedWorkLookup =
      const DownloadedWorkLookup();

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
      final tasks = await application.downloadTasks();
      final mappedTasks = tasks.map(_mapDownloadTask).toList(growable: false);
      final exclusionRules = await application.exclusionRules();
      final candidateQueue = await application.automaticCandidateQueue();
      final automaticSchedule = await application.automaticScheduleStatus();
      _application = application;
      final logRepository = _logRepository ??= RustLogRepository();
      if (logRepository is RustLogRepository) {
        logRepository.attach(application);
      }
      final notificationPort = _notificationPort;
      if (notificationPort != null) {
        _notificationDispatcher = NotificationDispatcher(
          enabled: snapshot.settings.notificationsEnabled,
          clock: const SystemClock(),
          store: RustNotificationDeliveryStore(application),
          port: notificationPort,
        );
      }
      AutoStartStatus? autoStartStatus;
      final autoStartManager = _autoStartManager;
      if (autoStartManager != null) {
        autoStartStatus = await autoStartManager.reconcile(
          desiredEnabled: snapshot.settings.autoStartEnabled,
          executablePath: Platform.resolvedExecutable,
        );
      }
      _downloadGateway ??= RustDownloadGateway(application);
      _exclusionGateway ??= RustExclusionGateway(application);
      _automaticSourceGateway ??= RustAutomaticSourceGateway(application);
      _playlistSavedSearchGateway ??= RustPlaylistSavedSearchGateway(
        application,
      );
      _candidateQueueGateway ??= RustCandidateQueueGateway(application);
      _automaticScheduleGateway ??= RustAutomaticScheduleGateway(application);
      await _ensureDownloadEvents(_downloadGateway!);
      bridge.DownloadTaskView? restoredTask;
      for (final task in tasks) {
        if (task.state != bridge.DownloadTaskState.completed) {
          restoredTask = task;
        }
      }
      restoredTask ??= tasks.isEmpty ? null : tasks.last;
      _setState(
        _applySnapshot(snapshot).copyWith(
          busy: false,
          exclusionRules: exclusionRules
              .map(_mapExclusionRule)
              .toList(growable: false),
          automaticCandidateQueue: candidateQueue
              .map(_mapAutomaticCandidateQueueItem)
              .toList(growable: false),
          automaticScheduleStatus: _mapAutomaticScheduleStatus(
            automaticSchedule,
          ),
          clearMessages: true,
          clearDiscoveryError: true,
          downloadTasks: mappedTasks,
          downloadTask: restoredTask == null
              ? null
              : mappedTasks
                    .where((task) => task.taskId == restoredTask!.taskId)
                    .firstOrNull,
          clearDownloadTask: restoredTask == null,
          autoStartEffectiveState: autoStartStatus?.state,
          autoStartStatusMessage: autoStartStatus?.message,
        ),
      );
      _startAutomaticSchedulePolling();
      unawaited(refreshLibraryStorageInfo());
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          busy: false,
          startupError: settingsBridgeErrorMessage(error, startup: true),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          busy: false,
          startupError: unexpectedOperationMessage(
            error,
            fallback: '无法启动 ASMR Sync，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> addExclusionRule({
    required ExclusionRuleKind kind,
    required String value,
  }) async {
    final gateway = _exclusionGateway ??= _application == null
        ? null
        : RustExclusionGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(rulesError: '应用尚未成功初始化，无法保存排除规则。'));
      return;
    }
    _setState(_state.copyWith(rulesBusy: true, clearRulesError: true));
    try {
      final rules = await gateway.add(kind, value);
      _applySavedExclusionRules(rules, notice: '排除规则已保存');
    } catch (error) {
      _setState(
        _state.copyWith(
          rulesBusy: false,
          rulesError: rulesBridgeErrorMessage(error),
        ),
      );
    }
  }

  @override
  Future<void> updateExclusionRule({
    required String id,
    required ExclusionRuleKind kind,
    required String value,
  }) async {
    final gateway = _exclusionGateway ??= _application == null
        ? null
        : RustExclusionGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(rulesError: '应用尚未成功初始化，无法修改排除规则。'));
      return;
    }
    _setState(_state.copyWith(rulesBusy: true, clearRulesError: true));
    try {
      final rules = await gateway.update(id, kind, value);
      _applySavedExclusionRules(rules, notice: '排除规则已更新');
    } catch (error) {
      _setState(
        _state.copyWith(
          rulesBusy: false,
          rulesError: rulesBridgeErrorMessage(error),
        ),
      );
    }
  }

  @override
  Future<void> deleteExclusionRule(String id) async {
    final gateway = _exclusionGateway ??= _application == null
        ? null
        : RustExclusionGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(rulesError: '应用尚未成功初始化，无法删除排除规则。'));
      return;
    }
    _setState(_state.copyWith(rulesBusy: true, clearRulesError: true));
    try {
      final rules = await gateway.delete(id);
      _applySavedExclusionRules(rules, notice: '排除规则已删除');
    } catch (error) {
      _setState(
        _state.copyWith(
          rulesBusy: false,
          rulesError: rulesBridgeErrorMessage(error),
        ),
      );
    }
  }

  @override
  Future<void> saveAutomaticSource(AutomaticSourceConfig config) async {
    final gateway = _automaticSourceGateway ??= _application == null
        ? null
        : RustAutomaticSourceGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(automaticSourcesError: '应用尚未成功初始化，无法保存自动来源。'));
      return;
    }
    _setState(
      _state.copyWith(
        automaticSourcesBusy: true,
        clearAutomaticSourcesError: true,
      ),
    );
    try {
      final sources = await gateway.save(config);
      _setState(
        _state.copyWith(
          automaticSources: List.unmodifiable(sources),
          automaticSourcesBusy: false,
          notice: '自动来源已保存',
          clearAutomaticSourcesError: true,
          clearAutomaticPreviewError: true,
          clearAutomaticPreview: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticSourcesBusy: false,
          automaticSourcesError: automaticSourceBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticSourcesBusy: false,
          automaticSourcesError: unexpectedOperationMessage(
            error,
            fallback: '保存自动来源失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> previewAutomaticSources() async {
    final gateway = _automaticSourceGateway ??= _application == null
        ? null
        : RustAutomaticSourceGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(automaticPreviewError: '应用尚未成功初始化，无法预览候选。'));
      return;
    }
    _setState(
      _state.copyWith(
        automaticPreviewBusy: true,
        clearAutomaticPreviewError: true,
      ),
    );
    try {
      final preview = await gateway.preview();
      _setState(
        _state.copyWith(
          automaticPreview: preview,
          automaticPreviewBusy: false,
          accountStatus: preview.accountStatus,
          accountUserName: preview.accountUserName,
          clearAccountUserName: preview.accountUserName == null,
          clearAutomaticPreviewError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticPreviewBusy: false,
          automaticPreviewError: automaticSourceBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticPreviewBusy: false,
          automaticPreviewError: unexpectedOperationMessage(
            error,
            fallback: '预览自动来源失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> loadAutomaticCandidateQueue() async {
    final gateway = _candidateQueueGateway ??= _application == null
        ? null
        : RustCandidateQueueGateway(_application!);
    if (gateway == null) {
      _setState(
        _state.copyWith(automaticCandidateError: '应用尚未成功初始化，无法读取候选队列。'),
      );
      return;
    }
    _setState(
      _state.copyWith(
        automaticCandidateBusy: true,
        clearAutomaticCandidateError: true,
      ),
    );
    try {
      final queue = await gateway.queue();
      _setState(
        _state.copyWith(
          automaticCandidateQueue: queue,
          automaticCandidateBusy: false,
          clearAutomaticCandidateError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: automaticSourceBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: unexpectedOperationMessage(
            error,
            fallback: '读取候选队列失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> refreshAutomaticCandidates() async {
    final gateway = _candidateQueueGateway ??= _application == null
        ? null
        : RustCandidateQueueGateway(_application!);
    if (gateway == null) {
      _setState(
        _state.copyWith(automaticCandidateError: '应用尚未成功初始化，无法刷新自动候选。'),
      );
      return;
    }
    if (_state.automaticCandidateBusy || _state.automaticSyncRunning) {
      return;
    }
    _setState(
      _state.copyWith(
        automaticCandidateBusy: true,
        clearAutomaticCandidateError: true,
      ),
    );
    try {
      final refreshed = await gateway.refresh();
      _setState(
        _state.copyWith(
          automaticCandidateQueue: _mergeRefreshedAutomaticCandidates(
            _state.automaticCandidateQueue,
            refreshed.pending,
          ),
          automaticCandidateSkipped: refreshed.skipped,
          automaticCandidateSources: refreshed.sources,
          automaticCandidateBusy: false,
          accountStatus: refreshed.accountStatus,
          accountUserName: refreshed.accountUserName,
          clearAccountUserName: refreshed.accountUserName == null,
          clearAutomaticCandidateError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: automaticSourceBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: unexpectedOperationMessage(
            error,
            fallback: '刷新自动候选失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> deletePendingCandidate(String queueId) async {
    final gateway = _candidateQueueGateway ??= _application == null
        ? null
        : RustCandidateQueueGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(automaticCandidateError: '应用尚未成功初始化，无法删除候选。'));
      return;
    }
    _setState(_state.copyWith(clearAutomaticCandidateError: true));
    try {
      final queue = await gateway.delete(queueId);
      _setState(
        _state.copyWith(
          automaticCandidateQueue: queue,
          clearAutomaticCandidateError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateError: automaticSourceBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateError: unexpectedOperationMessage(
            error,
            fallback: '删除待处理候选失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> downloadAutomaticCandidate(String queueId) async {
    final id = int.tryParse(queueId);
    final target = _state.automaticCandidateQueue
        .where((item) => item.queueId == id)
        .firstOrNull;
    if (target == null ||
        target.status != AutomaticCandidateQueueStatus.pending ||
        _state.automaticCandidateBusy ||
        _state.automaticSyncRunning) {
      return;
    }
    final gateway = _candidateQueueGateway ??= _application == null
        ? null
        : RustCandidateQueueGateway(_application!);
    final downloadGateway = _downloadGateway ??= _application == null
        ? null
        : RustDownloadGateway(_application!);
    if (gateway == null || downloadGateway == null) {
      _setState(_state.copyWith(automaticCandidateError: '应用尚未成功初始化，无法下载此候选。'));
      return;
    }

    _setState(
      _state.copyWith(
        automaticCandidateBusy: true,
        clearAutomaticCandidateError: true,
        clearDownloadError: true,
      ),
    );
    try {
      await _ensureDownloadEvents(downloadGateway);
      final execution = await gateway.execute(queueId);
      final queue = [
        for (final item in _state.automaticCandidateQueue)
          if (item.queueId == execution.candidate.queueId)
            execution.candidate
          else
            item,
      ];
      final started = execution.task;
      final latest = _latestDownloadTask;
      final downloadTask = started == null
          ? _state.downloadTask
          : _withMeasuredSpeed(
              latest?.taskId == started.taskId ? latest! : started,
            );
      _setState(
        _state.copyWith(
          automaticCandidateQueue: queue,
          automaticCandidateBusy: false,
          downloadTasks: downloadTask == null
              ? _state.downloadTasks
              : _upsertDownloadTask(_state.downloadTasks, downloadTask),
          downloadTask: downloadTask,
          clearAutomaticCandidateError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: automaticSourceBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: unexpectedOperationMessage(
            error,
            fallback: '下载此候选失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> loadPlaylists() async {
    final gateway = _playlistSavedSearchGateway ??= _application == null
        ? null
        : RustPlaylistSavedSearchGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(playlistOptionsError: '应用尚未成功初始化，无法加载播放列表。'));
      return;
    }
    _setState(
      _state.copyWith(
        playlistOptionsBusy: true,
        clearPlaylistOptionsError: true,
      ),
    );
    try {
      final options = await gateway.playlists();
      _setState(
        _state.copyWith(
          playlistOptions: List.unmodifiable(options),
          playlistOptionsBusy: false,
          clearPlaylistOptionsError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      final loginExpired = error.code == 'login_required';
      _setState(
        _state.copyWith(
          playlistOptionsBusy: false,
          playlistOptionsError: playlistSavedSearchBridgeErrorMessage(error),
          accountStatus: loginExpired
              ? AccountStatus.loginExpired
              : _state.accountStatus,
          clearAccountUserName: loginExpired,
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          playlistOptionsBusy: false,
          playlistOptionsError: unexpectedOperationMessage(
            error,
            fallback: '加载播放列表失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> savePlaylistSources(List<PlaylistSourceConfig> sources) async {
    final gateway = _playlistSavedSearchGateway ??= _application == null
        ? null
        : RustPlaylistSavedSearchGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(playlistSourcesError: '应用尚未成功初始化，无法保存播放列表选择。'));
      return;
    }
    _setState(
      _state.copyWith(
        playlistSourcesBusy: true,
        clearPlaylistSourcesError: true,
      ),
    );
    try {
      final saved = await gateway.savePlaylistSources(sources);
      _setState(
        _state.copyWith(
          playlistSources: List.unmodifiable(saved),
          playlistSourcesBusy: false,
          notice: '播放列表来源已保存',
          clearPlaylistSourcesError: true,
          clearAutomaticPreview: true,
          clearAutomaticPreviewError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          playlistSourcesBusy: false,
          playlistSourcesError: playlistSavedSearchBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          playlistSourcesBusy: false,
          playlistSourcesError: unexpectedOperationMessage(
            error,
            fallback: '保存播放列表来源失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> createSavedSearchRule(SavedSearchRuleInput input) async {
    final gateway = _playlistSavedSearchGateway ??= _application == null
        ? null
        : RustPlaylistSavedSearchGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(savedSearchRulesError: '应用尚未成功初始化，无法创建搜索规则。'));
      return;
    }
    _setState(
      _state.copyWith(
        savedSearchRulesBusy: true,
        clearSavedSearchRulesError: true,
      ),
    );
    try {
      final rules = await gateway.createSavedSearchRule(input);
      _applySavedSearchRules(rules, notice: '搜索规则已创建');
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: playlistSavedSearchBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: unexpectedOperationMessage(
            error,
            fallback: '创建搜索规则失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> updateSavedSearchRule(
    String id,
    SavedSearchRuleInput input,
  ) async {
    final gateway = _playlistSavedSearchGateway ??= _application == null
        ? null
        : RustPlaylistSavedSearchGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(savedSearchRulesError: '应用尚未成功初始化，无法编辑搜索规则。'));
      return;
    }
    _setState(
      _state.copyWith(
        savedSearchRulesBusy: true,
        clearSavedSearchRulesError: true,
      ),
    );
    try {
      final rules = await gateway.updateSavedSearchRule(id, input);
      _applySavedSearchRules(rules, notice: '搜索规则已更新');
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: playlistSavedSearchBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: unexpectedOperationMessage(
            error,
            fallback: '编辑搜索规则失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> setSavedSearchRuleEnabled(String id, bool enabled) async {
    final gateway = _playlistSavedSearchGateway ??= _application == null
        ? null
        : RustPlaylistSavedSearchGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(savedSearchRulesError: '应用尚未成功初始化，无法切换搜索规则。'));
      return;
    }
    _setState(
      _state.copyWith(
        savedSearchRulesBusy: true,
        clearSavedSearchRulesError: true,
      ),
    );
    try {
      final rules = await gateway.setSavedSearchRuleEnabled(id, enabled);
      _applySavedSearchRules(rules, notice: enabled ? '搜索规则已启用' : '搜索规则已暂停');
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: playlistSavedSearchBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: unexpectedOperationMessage(
            error,
            fallback: '切换搜索规则失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> deleteSavedSearchRule(String id) async {
    final gateway = _playlistSavedSearchGateway ??= _application == null
        ? null
        : RustPlaylistSavedSearchGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(savedSearchRulesError: '应用尚未成功初始化，无法删除搜索规则。'));
      return;
    }
    _setState(
      _state.copyWith(
        savedSearchRulesBusy: true,
        clearSavedSearchRulesError: true,
      ),
    );
    try {
      final rules = await gateway.deleteSavedSearchRule(id);
      _applySavedSearchRules(rules, notice: '搜索规则已删除');
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: playlistSavedSearchBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: unexpectedOperationMessage(
            error,
            fallback: '删除搜索规则失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  void _applySavedSearchRules(
    List<SavedSearchRule> rules, {
    required String notice,
  }) {
    _setState(
      _state.copyWith(
        savedSearchRules: List.unmodifiable(rules),
        savedSearchRulesBusy: false,
        notice: notice,
        clearSavedSearchRulesError: true,
        clearAutomaticPreview: true,
        clearAutomaticPreviewError: true,
      ),
    );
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
  void setMaxConcurrentWorksDraft(String value) {
    _setState(
      _state.copyWith(
        maxConcurrentWorks: int.tryParse(value) ?? _state.maxConcurrentWorks,
        clearMessages: true,
      ),
    );
  }

  @override
  void setFilesPerWorkDraft(String value) {
    _setState(
      _state.copyWith(
        filesPerWork: int.tryParse(value) ?? _state.filesPerWork,
        clearMessages: true,
      ),
    );
  }

  @override
  void setTimeoutSecondsDraft(String value) {
    _setState(
      _state.copyWith(
        timeoutSeconds: int.tryParse(value) ?? _state.timeoutSeconds,
        clearMessages: true,
      ),
    );
  }

  @override
  void setSpeedLimitBytesPerSecondDraft(String value) {
    _setState(
      _state.copyWith(
        speedLimitBytesPerSecond:
            int.tryParse(value) ?? _state.speedLimitBytesPerSecond,
        clearMessages: true,
      ),
    );
  }

  @override
  void setMaxRetriesDraft(String value) {
    _setState(
      _state.copyWith(
        maxRetries: int.tryParse(value) ?? _state.maxRetries,
        clearMessages: true,
      ),
    );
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
      _setState(
        _state.copyWith(
          busy: false,
          accountError: settingsBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          busy: false,
          accountError: unexpectedOperationMessage(
            error,
            fallback: '登录失败，请稍后重试。',
          ),
        ),
      );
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
      _setState(
        _state.copyWith(
          busy: false,
          accountError: settingsBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          busy: false,
          accountError: unexpectedOperationMessage(
            error,
            fallback: '退出登录失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  void setAutoStartEnabledDraft(bool value) {
    _setState(_state.copyWith(autoStartEnabled: value));
  }

  @override
  void setNotificationsEnabledDraft(bool value) {
    _setState(_state.copyWith(notificationsEnabled: value));
  }

  @override
  void setLogRetentionDaysDraft(int value) {
    if (value < 1 || value > 365) {
      return;
    }
    _setState(_state.copyWith(logRetentionDays: value));
  }

  @override
  void setLogLevelFilterDraft(LogLevel? value) {
    _setState(
      _state.copyWith(
        logLevelFilter: value,
        clearLogLevelFilter: value == null,
        clearLogsError: true,
      ),
    );
  }

  @override
  void setLogKeywordDraft(String value) {
    _setState(_state.copyWith(logKeyword: value, clearLogsError: true));
  }

  @override
  Future<void> refreshLogs({bool reset = true}) async {
    if (_state.logsBusy) {
      return;
    }
    final repository = _logRepository;
    if (repository == null) {
      _setState(_state.copyWith(logsError: '应用尚未成功初始化，无法读取日志。'));
      return;
    }
    _setState(
      _state.copyWith(
        logsBusy: true,
        clearLogsError: true,
        clearLogs: reset,
        clearLogsNextCursor: reset,
      ),
    );
    try {
      final page = await repository.query(
        LogQuery(
          minimumLevel: _state.logLevelFilter,
          keyword: _state.logKeyword.trim().isEmpty
              ? null
              : _state.logKeyword.trim(),
          limit: 200,
        ),
      );
      _setState(
        _state.copyWith(
          logs: reset ? page.entries : [..._state.logs, ...page.entries],
          logsNextCursor: page.nextCursor,
          logsBusy: false,
          clearLogsError: true,
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          logsBusy: false,
          logsError: unexpectedOperationMessage(
            error,
            fallback: '读取日志失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> loadMoreLogs() async {
    if (_state.logsBusy || _state.logsNextCursor == null) {
      return;
    }
    final repository = _logRepository;
    if (repository == null) {
      return;
    }
    _setState(_state.copyWith(logsBusy: true, clearLogsError: true));
    try {
      final page = await repository.query(
        LogQuery(
          minimumLevel: _state.logLevelFilter,
          keyword: _state.logKeyword.trim().isEmpty
              ? null
              : _state.logKeyword.trim(),
          cursor: _state.logsNextCursor,
          limit: 200,
        ),
      );
      _setState(
        _state.copyWith(
          logs: [..._state.logs, ...page.entries],
          logsNextCursor: page.nextCursor,
          logsBusy: false,
          clearLogsError: true,
          clearLogsNextCursor: page.nextCursor == null,
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          logsBusy: false,
          logsError: unexpectedOperationMessage(
            error,
            fallback: '加载更多日志失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  void setAutomaticScheduleEnabledDraft(bool value) {
    _updateAutomaticScheduleConfig(
      _state.automaticScheduleStatus.config.copyWith(enabled: value),
    );
  }

  @override
  void setAutomaticScheduleTimeDraft(String value) {
    _updateAutomaticScheduleConfig(
      _state.automaticScheduleStatus.config.copyWith(timeOfDay: value),
    );
  }

  @override
  void setAutomaticScheduleTimezoneDraft(String value) {
    _updateAutomaticScheduleConfig(
      _state.automaticScheduleStatus.config.copyWith(timezone: value),
    );
  }

  @override
  void setAutomaticScheduleMaxWorksDraft(String value) {
    final parsed = int.tryParse(value);
    if (parsed == null) {
      return;
    }
    _updateAutomaticScheduleConfig(
      _state.automaticScheduleStatus.config.copyWith(maxNewWorksPerDay: parsed),
    );
  }

  @override
  void setAutomaticScheduleMaxGigabytesDraft(String value) {
    final parsed = double.tryParse(value.replaceAll(',', '.'));
    if (parsed == null || parsed < 0) {
      return;
    }
    final bytes = (parsed * 1024 * 1024 * 1024).round();
    _updateAutomaticScheduleConfig(
      _state.automaticScheduleStatus.config.copyWith(
        maxDownloadBytesPerDay: bytes,
      ),
    );
  }

  void _updateAutomaticScheduleConfig(AutomaticScheduleConfig config) {
    _setState(
      _state.copyWith(
        automaticScheduleStatus: AutomaticScheduleStatus(
          config: config,
          nextRunAtEpochSeconds:
              _state.automaticScheduleStatus.nextRunAtEpochSeconds,
          lastRun: _state.automaticScheduleStatus.lastRun,
          usage: _state.automaticScheduleStatus.usage,
        ),
      ),
    );
  }

  @override
  Future<void> saveAutomaticSchedule() async {
    if (_state.automaticScheduleBusy || _state.automaticSyncRunning) {
      return;
    }
    final gateway = _automaticScheduleGateway ??= _application == null
        ? null
        : RustAutomaticScheduleGateway(_application!);
    if (gateway == null) {
      _setState(
        _state.copyWith(automaticScheduleError: '应用尚未成功初始化，无法保存自动同步设置。'),
      );
      return;
    }
    _setState(
      _state.copyWith(
        automaticScheduleBusy: true,
        clearAutomaticScheduleError: true,
      ),
    );
    try {
      final status = await gateway.save(_state.automaticScheduleStatus.config);
      _setState(
        _state.copyWith(
          automaticScheduleStatus: status,
          automaticScheduleBusy: false,
          notice: '自动同步设置已保存',
          clearAutomaticScheduleError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticScheduleBusy: false,
          automaticScheduleError: automaticScheduleBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticScheduleBusy: false,
          automaticScheduleError: unexpectedOperationMessage(
            error,
            fallback: '保存自动同步设置失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> syncNow() async {
    if (_shuttingDown ||
        _state.automaticScheduleBusy ||
        _state.automaticSyncRunning) {
      return;
    }
    final gateway = _automaticScheduleGateway ??= _application == null
        ? null
        : RustAutomaticScheduleGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(automaticScheduleError: '应用尚未成功初始化，无法立即同步。'));
      return;
    }
    _setState(
      _state.copyWith(
        automaticSyncRunning: true,
        clearAutomaticScheduleError: true,
      ),
    );
    try {
      final status = await gateway.syncNow();
      final queueGateway = _candidateQueueGateway;
      List<AutomaticCandidateQueueItem>? queue;
      if (queueGateway != null) {
        try {
          queue = await queueGateway.queue();
        } catch (_) {
          queue = null;
        }
      }
      _setState(
        _state.copyWith(
          automaticScheduleStatus: status,
          automaticSyncRunning: false,
          automaticCandidateQueue: queue ?? _state.automaticCandidateQueue,
          clearAutomaticScheduleError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticSyncRunning: false,
          automaticScheduleError: automaticScheduleBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticSyncRunning: false,
          automaticScheduleError: unexpectedOperationMessage(
            error,
            fallback: '立即同步失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> saveSettings() async {
    final application = _application;
    if (application == null || _shuttingDown) {
      _setState(_state.copyWith(settingsError: '应用尚未成功初始化，无法保存设置。'));
      return;
    }

    _setState(_state.copyWith(busy: true, clearMessages: true));
    try {
      await application.saveSettings(
        libraryRoot: _state.libraryRoot.trim(),
        finalizeDirectory: '',
      );
      var snapshot = await application.saveDownloadSettings(
        settings: bridge.DownloadSettingsView(
          maxConcurrentWorks: _state.maxConcurrentWorks,
          filesPerWork: _state.filesPerWork,
          timeoutSeconds: _state.timeoutSeconds,
          speedLimitBytesPerSecond: _state.speedLimitBytesPerSecond,
          maxRetries: _state.maxRetries,
        ),
      );
      snapshot = await application.saveDesktopPreferences(
        autoStartEnabled: _state.autoStartEnabled,
        notificationsEnabled: _state.notificationsEnabled,
        logRetentionDays: _state.logRetentionDays,
      );
      snapshot = await application.applyLogRetention(
        days: _state.logRetentionDays,
      );
      _notificationDispatcher?.enabled = _state.notificationsEnabled;
      AutoStartStatus? autoStartStatus;
      final autoStartManager = _autoStartManager;
      if (autoStartManager != null) {
        autoStartStatus = await autoStartManager.setEnabled(
          enabled: _state.autoStartEnabled,
          executablePath: Platform.resolvedExecutable,
        );
      }
      final notice = autoStartStatus?.state == AutoStartEffectiveState.blocked
          ? '设置已保存；${autoStartStatus!.message}'
          : '设置已保存';
      _setState(
        _applySnapshot(snapshot).copyWith(
          busy: false,
          notice: notice,
          autoStartEffectiveState: autoStartStatus?.state,
          autoStartStatusMessage: autoStartStatus?.message,
        ),
      );
      await _refreshDownloadedMarkers();
      unawaited(refreshLibraryStorageInfo());
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          busy: false,
          settingsError: settingsBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          busy: false,
          settingsError: unexpectedOperationMessage(
            error,
            fallback: '保存设置失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  void setDiscoveryQueryDraft(String value) {
    _setState(_state.copyWith(discoveryQuery: value));
  }

  @override
  Future<void> refreshLibraryStorageInfo() async {
    final application = _application;
    if (application == null || _shuttingDown) {
      return;
    }
    final path = _state.libraryRoot.trim();
    if (path.isEmpty) {
      _setState(_state.copyWith(clearLibraryStorageInfo: true));
      return;
    }
    try {
      final raw = await application.libraryStorageInfo(path: path);
      if (_shuttingDown) {
        return;
      }
      _setState(
        _state.copyWith(
          libraryStorageInfo: LibraryStorageInfo(
            exists: raw.exists,
            availableBytes: raw.availableBytes?.toInt(),
            downloadedWorkCount: raw.downloadedWorkCount,
          ),
        ),
      );
    } catch (_) {
      // Storage info is informational only and must not break core workflows.
    }
  }

  @override
  void clearDiscoverySearch() {
    _setState(
      _state.copyWith(
        discoveryQuery: '',
        discoveryBusy: false,
        discoverySearchPerformed: false,
        searchResults: const [],
        searchPage: 0,
        searchHasMore: false,
        searchLoadingMore: false,
        clearDiscoveryError: true,
        clearSelectedWork: true,
      ),
    );
  }

  @override
  void setDiscoveryFeed(DiscoveryFeedKind feed) {
    if (_state.discoveryFeed == feed) {
      return;
    }
    _setState(_state.copyWith(discoveryFeed: feed));
    final shouldLoad = switch (feed) {
      DiscoveryFeedKind.popular =>
        _state.popularWorks.isEmpty &&
            !_state.popularBusy &&
            _state.popularError == null,
      DiscoveryFeedKind.recommended =>
        _state.recommendedWorks.isEmpty &&
            !_state.recommendedBusy &&
            _state.recommendedError == null,
      DiscoveryFeedKind.allWorks =>
        _state.allWorks.isEmpty && !_state.allBusy && _state.allError == null,
    };
    if (!shouldLoad) {
      return;
    }
    unawaited(switch (feed) {
      DiscoveryFeedKind.popular => loadPopularWorks(),
      DiscoveryFeedKind.recommended => loadRecommendedWorks(),
      DiscoveryFeedKind.allWorks => loadAllWorks(),
    });
  }

  @override
  Future<void> setDiscoverySubtitleOnly(bool value) async {
    if (_state.discoverySubtitleOnly == value) {
      return;
    }
    _setState(_state.copyWith(discoverySubtitleOnly: value));
    switch (_state.discoveryFeed) {
      case DiscoveryFeedKind.popular:
        return loadPopularWorks(refresh: true);
      case DiscoveryFeedKind.recommended:
        return loadRecommendedWorks(refresh: true);
      case DiscoveryFeedKind.allWorks:
        return loadAllWorks(refresh: true);
    }
  }

  @override
  Future<void> loadPopularWorks({bool refresh = false}) =>
      _loadDiscoveryFeed(DiscoveryFeedKind.popular, refresh: refresh);

  @override
  Future<void> loadRecommendedWorks({bool refresh = false}) =>
      _loadDiscoveryFeed(DiscoveryFeedKind.recommended, refresh: refresh);

  @override
  Future<void> loadAllWorks({bool refresh = false}) =>
      _loadDiscoveryFeed(DiscoveryFeedKind.allWorks, refresh: refresh);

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
        searchPage: 0,
        searchHasMore: false,
        searchLoadingMore: false,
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
  void setFileSelected(String path, {required bool selected}) {
    final work = _state.selectedWork;
    if (work == null) {
      return;
    }
    final matching = work.tree
        .where(
          (entry) => !entry.isDirectory && _sameRemotePath(entry.path, path),
        )
        .firstOrNull;
    if (matching == null) {
      return;
    }
    final paths = {..._state.selectedPaths};
    final existing = paths
        .where((selectedPath) => _sameRemotePath(selectedPath, matching.path))
        .firstOrNull;
    if (selected) {
      paths.add(matching.path);
    } else if (existing != null) {
      paths.remove(existing);
    }
    _setState(_selectionState(work, paths));
  }

  @override
  void setDirectorySelected(String path, {required bool selected}) {
    final work = _state.selectedWork;
    if (work == null) {
      return;
    }
    final directory = work.tree
        .where(
          (entry) => entry.isDirectory && _sameRemotePath(entry.path, path),
        )
        .firstOrNull;
    if (directory == null) {
      return;
    }
    final paths = {..._state.selectedPaths};
    final descendants = work.tree
        .where(
          (entry) =>
              !entry.isDirectory &&
              _isRemotePathDescendant(entry.path, directory.path),
        )
        .map((entry) => entry.path)
        .toList(growable: false);
    if (selected) {
      paths.addAll(descendants);
    } else {
      final descendantKeys = descendants.map(_remotePathKey).toSet();
      paths.removeWhere((selectedPath) {
        return descendantKeys.contains(_remotePathKey(selectedPath));
      });
    }
    _setState(_selectionState(work, paths));
  }

  @override
  void setExtensionSelected(String extension, {required bool selected}) {
    final work = _state.selectedWork;
    if (work == null) {
      return;
    }
    final normalizedExtension = _normalizeExtension(extension);
    if (normalizedExtension.isEmpty) {
      return;
    }
    final paths = {..._state.selectedPaths};
    final matching = work.tree
        .where(
          (entry) =>
              !entry.isDirectory &&
              _fileExtension(entry.name) == normalizedExtension,
        )
        .map((entry) => entry.path)
        .toList(growable: false);
    if (selected) {
      paths.addAll(matching);
    } else {
      final matchingKeys = matching.map(_remotePathKey).toSet();
      paths.removeWhere(
        (selectedPath) => matchingKeys.contains(_remotePathKey(selectedPath)),
      );
    }
    _setState(_selectionState(work, paths));
  }

  @override
  void resetSelectionToGlobalRules() {
    final work = _state.selectedWork;
    if (work == null) {
      return;
    }
    _setState(_defaultSelectionState(work));
  }

  @override
  void selectAllFiles() {
    final work = _state.selectedWork;
    if (work == null) {
      return;
    }
    final allPaths = work.tree
        .where((entry) => !entry.isDirectory)
        .map((entry) => entry.path)
        .toSet();
    _setState(_selectionState(work, allPaths));
  }

  @override
  void clearSelectedFiles() {
    final work = _state.selectedWork;
    if (work == null) {
      return;
    }
    _setState(_selectionState(work, const <String>{}));
  }

  AppState _selectionState(WorkDetailView work, Set<String> requestedPaths) {
    final requestedKeys = requestedPaths.map(_remotePathKey).toSet();
    final selectedPaths = <String>{};
    var selectedSizeBytes = 0;
    for (final entry in work.tree) {
      if (entry.isDirectory ||
          !requestedKeys.contains(_remotePathKey(entry.path))) {
        continue;
      }
      selectedPaths.add(entry.path);
      selectedSizeBytes += entry.sizeBytes;
    }
    return _state.copyWith(
      selectedPaths: Set.unmodifiable(selectedPaths),
      selectionReady: true,
      selectedFileCount: selectedPaths.length,
      selectedSizeBytes: selectedSizeBytes,
      clearSelectionError: true,
    );
  }

  AppState _defaultSelectionState(WorkDetailView work) {
    final selectedPaths = <String>{};
    final excludedFileRules = <String, List<ExclusionRuleMatchView>>{};
    for (final entry in work.tree.where((entry) => !entry.isDirectory)) {
      final matchedRules = _state.exclusionRules
          .where((rule) => _exclusionRuleMatches(entry, rule))
          .map(
            (rule) =>
                ExclusionRuleMatchView(kind: rule.kind, value: rule.value),
          )
          .toList(growable: false);
      if (matchedRules.isEmpty) {
        selectedPaths.add(entry.path);
      } else {
        excludedFileRules[_remotePathKey(entry.path)] =
            List<ExclusionRuleMatchView>.unmodifiable(matchedRules);
      }
    }
    return _selectionState(
      work,
      selectedPaths,
    ).copyWith(excludedFileRules: Map.unmodifiable(excludedFileRules));
  }

  void _applySavedExclusionRules(
    List<ExclusionRuleView> rules, {
    required String notice,
  }) {
    _state = _state.copyWith(
      exclusionRules: List.unmodifiable(rules),
      rulesBusy: false,
      notice: notice,
      clearRulesError: true,
    );
    final work = _state.selectedWork;
    if (work != null) {
      _setState(_defaultSelectionState(work));
    } else {
      _setState(_state);
    }
  }

  bool _exclusionRuleMatches(RemoteFileView entry, ExclusionRuleView rule) {
    final normalizedValue = _remotePathKey(rule.value);
    return switch (rule.kind) {
      ExclusionRuleKind.fileExtension =>
        _fileExtension(entry.name) == normalizedValue,
      ExclusionRuleKind.folderPrefix => _remotePathKey(
        entry.path,
      ).startsWith('$normalizedValue/'),
      ExclusionRuleKind.pathContains => _remotePathKey(
        entry.path,
      ).contains(normalizedValue),
    };
  }

  @override
  Future<void> useAudioPrioritySelection() async {
    final work = _state.selectedWork;
    if (work == null || _state.selectionBusy) {
      return;
    }
    final gateway = _downloadGateway ??= _application == null
        ? null
        : RustDownloadGateway(_application!);
    if (gateway == null) {
      _setState(
        _state.copyWith(
          selectionError: '应用尚未成功初始化，无法按音频优先级选择。',
          clearSelectionError: false,
        ),
      );
      return;
    }

    _setState(_state.copyWith(selectionBusy: true, clearSelectionError: true));
    try {
      final plan = await gateway.planAudioPriority(work);
      _setState(
        _state.copyWith(
          selectedPaths: Set.unmodifiable(plan.selectedPaths),
          selectionReady: true,
          selectionBusy: false,
          selectedFileCount: plan.selectedCount,
          selectedSizeBytes: plan.selectedSizeBytes,
          clearSelectionError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          selectionBusy: false,
          selectionError: selectionBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          selectionBusy: false,
          selectionError: unexpectedOperationMessage(
            error,
            fallback: '按音频优先级选择失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> startSelectedWorkDownload() async {
    final work = _state.selectedWork;
    if (work == null) {
      _setState(_state.copyWith(downloadError: '请先选择并打开一个作品。'));
      return;
    }
    if (_state.selectedPaths.isEmpty) {
      _setState(_state.copyWith(downloadError: '请至少选择一个文件后再下载。'));
      return;
    }
    final workIdUpper = work.workId.toUpperCase();
    final sameWorkActive =
        _state.downloadTasks.any(
          (task) => task.isActive && task.workId.toUpperCase() == workIdUpper,
        ) ||
        (_state.downloadTask?.isActive == true &&
            _state.downloadTask!.workId.toUpperCase() == workIdUpper);
    if (_state.downloadStarting || sameWorkActive) {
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
        clearDownloadError: true,
      ),
    );
    try {
      await _ensureDownloadEvents(gateway);
      final started = await gateway.start(work, _state.selectedPaths);
      final latest = _latestDownloadTask;
      final current = _withMeasuredSpeed(
        latest?.taskId == started.taskId ? latest! : started,
      );
      _setState(
        _state.copyWith(
          downloadStarting: false,
          downloadTasks: _upsertDownloadTask(_state.downloadTasks, current),
          downloadTask: current,
          workMetadataById: _mergeWorkMetadata(_state.workMetadataById, [
            WorkMetadataBrief(
              workId: work.workId,
              title: work.title,
              coverUrl: work.coverUrl,
              circle: work.circle,
            ),
          ]),
          notice: current.state == DownloadTaskState.queued
              ? '已将 ${work.workId} 加入下载队列。'
              : null,
          clearDownloadError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          downloadStarting: false,
          downloadError: downloadBridgeErrorMessage(error),
        ),
      );
      await _notifyStartError(error);
    } catch (error) {
      _setState(
        _state.copyWith(
          downloadStarting: false,
          downloadError: unexpectedOperationMessage(
            error,
            fallback: '启动下载失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> pauseActiveDownload() async {
    final task = _state.downloadTask;
    if (task != null) {
      await pauseDownload(task.taskId);
    }
  }

  @override
  Future<void> resumeActiveDownload() async {
    final task = _state.downloadTask;
    if (task != null) {
      await resumeDownload(task.taskId);
    }
  }

  @override
  Future<void> restartActiveDownload() async {
    final task = _state.downloadTask;
    if (task != null) {
      await restartDownload(task.taskId);
    }
  }

  @override
  Future<void> cleanupActiveDownloadStaging() async {
    final task = _state.downloadTask;
    if (task != null) {
      await cleanupDownloadStaging(task.taskId);
    }
  }

  @override
  Future<void> cancelActiveDownload() async {
    final task = _state.downloadTask;
    if (task != null) {
      await cancelDownload(task.taskId);
    }
  }

  @override
  Future<void> pauseDownload(String taskId) async {
    await _performDownloadTaskAction(
      taskId,
      operation: '暂停下载',
      action: (gateway) => gateway.pause(taskId),
    );
  }

  @override
  Future<void> resumeDownload(String taskId) async {
    await _performDownloadTaskAction(
      taskId,
      operation: '继续下载',
      action: (gateway) => gateway.resume(taskId),
    );
  }

  @override
  Future<void> restartDownload(String taskId) async {
    await _performDownloadTaskAction(
      taskId,
      operation: '重试下载',
      action: (gateway) => gateway.restart(taskId),
    );
  }

  @override
  Future<void> cancelDownload(String taskId) async {
    await _performDownloadTaskAction(
      taskId,
      operation: '取消下载',
      action: (gateway) => gateway.cancel(taskId),
    );
  }

  @override
  Future<void> cleanupDownloadStaging(String taskId) async {
    await _performDownloadTaskAction(
      taskId,
      operation: '清理暂存文件',
      action: (gateway) => gateway.cleanupStaging(taskId),
      notice: '下载暂存文件已清理。',
    );
  }

  @override
  Future<void> clearQueues() async {
    if (_state.queuesClearing || _state.automaticSyncRunning) {
      return;
    }
    if (_state.downloadTasks.any((task) => task.isRunning) ||
        (_state.downloadTask?.isRunning ?? false)) {
      _setState(
        _state.copyWith(automaticCandidateError: '请先暂停或取消正在运行的下载，再清空队列。'),
      );
      return;
    }
    final gateway = _downloadGateway ??= _application == null
        ? null
        : RustDownloadGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(automaticCandidateError: '应用尚未成功初始化，无法清空队列。'));
      return;
    }
    _setState(
      _state.copyWith(
        queuesClearing: true,
        clearAutomaticCandidateError: true,
        clearDownloadError: true,
      ),
    );
    try {
      await gateway.clearQueues();
      _latestDownloadTask = null;
      _setState(
        _state.copyWith(
          downloadTasks: const <DownloadTaskView>[],
          clearDownloadTask: true,
          automaticCandidateQueue: const <AutomaticCandidateQueueItem>[],
          automaticCandidateSkipped: const <AutomaticCandidateSkip>[],
          automaticCandidateSources: const <AutomaticSourceResult>[],
          queuesClearing: false,
          clearAutomaticCandidateError: true,
          clearDownloadError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          queuesClearing: false,
          automaticCandidateError: localizedBridgeError(error.code),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          queuesClearing: false,
          automaticCandidateError: unexpectedOperationMessage(
            error,
            fallback: '清空队列失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  Map<String, WorkMetadataBrief> _mergeWorkMetadata(
    Map<String, WorkMetadataBrief> existing,
    Iterable<WorkMetadataBrief> additions,
  ) {
    final next = <String, WorkMetadataBrief>{...existing};
    for (final item in additions) {
      final key = item.workId.trim().toUpperCase();
      if (key.isEmpty) {
        continue;
      }
      next[key] = item;
    }
    return Map<String, WorkMetadataBrief>.unmodifiable(next);
  }

  @override
  Future<void> pauseAllDownloads() async {
    final targets = _state.downloadTasks
        .where((task) => task.canPause)
        .map((task) => task.taskId)
        .toList(growable: false);
    for (final taskId in targets) {
      await pauseDownload(taskId);
    }
  }

  @override
  Future<void> resumeAllDownloads() async {
    final targets = _state.downloadTasks
        .where((task) => task.canResume)
        .map((task) => task.taskId)
        .toList(growable: false);
    for (final taskId in targets) {
      await resumeDownload(taskId);
    }
  }

  @override
  Future<void> retryAllFailedDownloads() async {
    final targets = _state.downloadTasks
        .where((task) => task.canRetry)
        .map((task) => task.taskId)
        .toList(growable: false);
    for (final taskId in targets) {
      await restartDownload(taskId);
    }
  }

  @override
  Future<int> clearCompletedDownloads() async {
    final gateway = _downloadGateway ??= _application == null
        ? null
        : RustDownloadGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法清除已完成记录。'));
      return 0;
    }
    try {
      final removed = await gateway.clearCompleted();
      final remaining = _state.downloadTasks
          .where((task) => task.state != DownloadTaskState.completed)
          .toList(growable: false);
      final clearCurrent =
          _state.downloadTask?.state == DownloadTaskState.completed;
      _setState(
        _state.copyWith(
          downloadTasks: List<DownloadTaskView>.unmodifiable(remaining),
          clearDownloadTask: clearCurrent,
          notice: removed > 0 ? '已清除 $removed 条已完成记录。' : '没有可清除的已完成记录。',
          clearDownloadError: true,
        ),
      );
      return removed;
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(downloadError: downloadBridgeErrorMessage(error)),
      );
      return 0;
    } catch (error) {
      _setState(
        _state.copyWith(
          downloadError: unexpectedOperationMessage(
            error,
            fallback: '清除已完成记录失败，请稍后重试。',
          ),
        ),
      );
      return 0;
    }
  }

  @override
  Future<bool> quickDownloadWork(String workId) async {
    final normalized = workId.trim().toUpperCase();
    if (normalized.isEmpty ||
        _state.quickDownloadingWorkIds.contains(normalized)) {
      return false;
    }
    final application = _application;
    final gateway = _downloadGateway ??= application == null
        ? null
        : RustDownloadGateway(application);
    if (application == null || gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法一键下载。'));
      return false;
    }

    _setState(
      _state.copyWith(
        quickDownloadingWorkIds: Set<String>.unmodifiable({
          ..._state.quickDownloadingWorkIds,
          normalized,
        }),
        clearDownloadError: true,
      ),
    );
    try {
      final work = await application.resolveWork(input: normalized);
      final detail = _detailView(work);
      final plan = await gateway.planAudioPriority(detail);
      if (plan.selectedPaths.isEmpty) {
        _setState(
          _state.copyWith(
            downloadError: '作品 ${detail.workId} 排除规则生效后没有可下载文件。',
            workMetadataById: _mergeWorkMetadata(_state.workMetadataById, [
              WorkMetadataBrief(
                workId: detail.workId,
                title: detail.title,
                coverUrl: detail.coverUrl,
                circle: detail.circle,
              ),
            ]),
          ),
        );
        return false;
      }
      await _ensureDownloadEvents(gateway);
      final started = await gateway.start(detail, plan.selectedPaths.toSet());
      final current = _withMeasuredSpeed(started);
      _setState(
        _state.copyWith(
          downloadTasks: _upsertDownloadTask(_state.downloadTasks, current),
          downloadTask: _isCurrentDownloadTask(current) ? current : null,
          workMetadataById: _mergeWorkMetadata(_state.workMetadataById, [
            WorkMetadataBrief(
              workId: detail.workId,
              title: detail.title,
              coverUrl: detail.coverUrl,
              circle: detail.circle,
            ),
          ]),
          notice: '已将 ${detail.workId} 加入下载队列（音频优先）。',
          clearDownloadError: true,
        ),
      );
      unawaited(_refreshDownloadedMarkers());
      return true;
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(downloadError: downloadBridgeErrorMessage(error)),
      );
      return false;
    } catch (error) {
      _setState(
        _state.copyWith(
          downloadError: unexpectedOperationMessage(
            error,
            fallback: '一键下载失败，请稍后重试。',
          ),
        ),
      );
      return false;
    } finally {
      final nextBusy = Set<String>.of(_state.quickDownloadingWorkIds)
        ..remove(normalized);
      _setState(
        _state.copyWith(
          quickDownloadingWorkIds: Set<String>.unmodifiable(nextBusy),
        ),
      );
    }
  }

  @override
  Future<BatchQuickDownloadResult> quickDownloadWorks(
    List<String> workIds,
  ) async {
    final seen = <String>{};
    var started = 0;
    var failed = 0;
    String? lastError;
    for (final rawId in workIds) {
      final normalized = rawId.trim().toUpperCase();
      if (normalized.isEmpty || !seen.add(normalized)) {
        continue;
      }
      final ok = await quickDownloadWork(normalized);
      if (ok) {
        started++;
      } else {
        failed++;
        lastError = _state.downloadError ?? lastError;
      }
    }
    return BatchQuickDownloadResult(
      started: started,
      failed: failed,
      lastError: lastError,
    );
  }

  Future<void> _performDownloadTaskAction(
    String taskId, {
    required String operation,
    required Future<DownloadTaskView> Function(DownloadGateway gateway) action,
    String? notice,
  }) async {
    final gateway = _downloadGateway ??= _application == null
        ? null
        : RustDownloadGateway(_application!);
    if (gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法$operation。'));
      return;
    }
    try {
      await _ensureDownloadEvents(gateway);
      final updated = await action(gateway);
      _setState(
        _state.copyWith(
          downloadTasks: _upsertDownloadTask(_state.downloadTasks, updated),
          downloadTask: _isCurrentDownloadTask(updated) ? updated : null,
          notice: notice,
          clearDownloadError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(downloadError: downloadBridgeErrorMessage(error)),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          downloadError: unexpectedOperationMessage(
            error,
            fallback: '$operation失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  bool _isCurrentDownloadTask(DownloadTaskView task) {
    final current = _state.downloadTask;
    if (current != null && current.taskId == task.taskId) {
      return true;
    }
    return current == null && _state.selectedWork?.workId == task.workId;
  }

  List<DownloadTaskView> _upsertDownloadTask(
    List<DownloadTaskView> tasks,
    DownloadTaskView updated,
  ) {
    final byId = <String, DownloadTaskView>{
      for (final task in tasks) task.taskId: task,
      updated.taskId: updated,
    };
    final result = byId.values.toList(growable: false);
    result.sort((left, right) {
      final rank = _downloadTaskStateRank(left.state)
          .compareTo(_downloadTaskStateRank(right.state));
      return rank != 0 ? rank : left.taskId.compareTo(right.taskId);
    });
    return List.unmodifiable(result);
  }

  int _downloadTaskStateRank(DownloadTaskState state) {
    return switch (state) {
      DownloadTaskState.downloading => 0,
      DownloadTaskState.preparing => 1,
      DownloadTaskState.finalizing => 2,
      DownloadTaskState.queued => 3,
      DownloadTaskState.paused => 4,
      DownloadTaskState.cancelling => 5,
      DownloadTaskState.failed => 6,
      DownloadTaskState.cancelled => 7,
      DownloadTaskState.completed => 8,
    };
  }

  DownloadTaskView _withMeasuredSpeed(DownloadTaskView task) {
    return task.withSpeedBytesPerSecond(_downloadSpeedTracker.speedFor(task));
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
            ? downloadBridgeErrorMessage(error)
            : '读取下载进度失败，请稍后重试。';
        _setState(
          _state.copyWith(downloadStarting: false, downloadError: message),
        );
      },
    );
    _downloadEventsReady = true;
  }

  void _onDownloadTask(DownloadTaskView rawTask) {
    final task = _withMeasuredSpeed(rawTask);
    final previousTask = _latestDownloadTask;
    _latestDownloadTask = task;
    final downloadTasks = _upsertDownloadTask(_state.downloadTasks, task);
    if (task.state == DownloadTaskState.failed &&
        (previousTask?.taskId != task.taskId ||
            previousTask?.state != DownloadTaskState.failed)) {
      unawaited(_notifyTaskFailure(task));
    }
    if (task.state == DownloadTaskState.completed &&
        (previousTask?.taskId != task.taskId ||
            previousTask?.state != DownloadTaskState.completed)) {
      unawaited(_refreshDownloadedMarkers());
      unawaited(refreshLibraryStorageInfo());
    }
    final candidateQueue = _applyAutomaticCandidateTask(task);
    final current = _state.downloadTask;
    if (current != null && current.taskId != task.taskId) {
      _setState(
        _state.copyWith(
          automaticCandidateQueue: candidateQueue,
          downloadTasks: downloadTasks,
        ),
      );
      return;
    }
    final selectedWorkId = _state.selectedWork?.workId;
    if (current == null &&
        selectedWorkId != null &&
        task.workId != selectedWorkId) {
      _setState(
        _state.copyWith(
          automaticCandidateQueue: candidateQueue,
          downloadTasks: downloadTasks,
        ),
      );
      return;
    }
    _state = _state.copyWith(
      automaticCandidateQueue: candidateQueue,
      downloadTasks: downloadTasks,
      downloadStarting: false,
      downloadTask: task,
      downloadError: task.state == DownloadTaskState.failed
          ? downloadFailureMessage(task.errorCode, task.errorMessage ?? '')
          : null,
      clearDownloadError: task.state != DownloadTaskState.failed,
    );
    final work = _state.selectedWork;
    final taskEnded = switch (task.state) {
      DownloadTaskState.completed ||
      DownloadTaskState.failed ||
      DownloadTaskState.cancelled => true,
      _ => false,
    };
    if (taskEnded && work != null) {
      _setState(_defaultSelectionState(work));
    } else {
      _setState(_state);
    }
  }

  List<AutomaticCandidateQueueItem> _applyAutomaticCandidateTask(
    DownloadTaskView task,
  ) {
    final status = switch (task.state) {
      DownloadTaskState.queued ||
      DownloadTaskState.preparing ||
      DownloadTaskState.downloading ||
      DownloadTaskState.paused ||
      DownloadTaskState.cancelling => AutomaticCandidateQueueStatus.active,
      DownloadTaskState.finalizing => AutomaticCandidateQueueStatus.finalizing,
      DownloadTaskState.completed => AutomaticCandidateQueueStatus.completed,
      DownloadTaskState.failed ||
      DownloadTaskState.cancelled => AutomaticCandidateQueueStatus.failed,
    };
    final reason = switch (task.state) {
      DownloadTaskState.paused ||
      DownloadTaskState.failed ||
      DownloadTaskState.cancelled => downloadFailureMessage(
        task.errorCode,
        task.errorMessage ?? '',
      ),
      _ => null,
    };
    return [
      for (final item in _state.automaticCandidateQueue)
        if (item.taskId == task.taskId)
          item.copyWith(
            status: status,
            reason: reason,
            clearReason: reason == null,
            taskId: task.taskId,
          )
        else
          item,
    ];
  }

  List<AutomaticCandidateQueueItem> _mergeRefreshedAutomaticCandidates(
    List<AutomaticCandidateQueueItem> existing,
    List<AutomaticCandidateQueueItem> pending,
  ) {
    final byId = <int, AutomaticCandidateQueueItem>{
      for (final item in existing)
        if (item.status != AutomaticCandidateQueueStatus.pending)
          item.queueId: item,
      for (final item in pending) item.queueId: item,
    };
    final merged = byId.values.toList(growable: false)
      ..sort((left, right) => left.queueId.compareTo(right.queueId));
    return merged;
  }

  @override
  void dispose() {
    _shuttingDown = true;
    _automaticSchedulePoll?.cancel();
    _downloadEventsSubscription?.cancel();
    super.dispose();
  }

  void _startAutomaticSchedulePolling() {
    _automaticSchedulePoll?.cancel();
    _automaticSchedulePoll = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_refreshAutomaticScheduleStatus()),
    );
  }

  Future<void> _refreshAutomaticScheduleStatus() async {
    final gateway = _automaticScheduleGateway;
    if (gateway == null ||
        _automaticScheduleStatusLoading ||
        _state.automaticSyncRunning) {
      return;
    }
    _automaticScheduleStatusLoading = true;
    try {
      final status = await gateway.status();
      final snapshot = await _application?.snapshot();
      final previousLastRun = _state.automaticScheduleStatus.lastRun;
      if (status.lastRun != null && status.lastRun != previousLastRun) {
        unawaited(_notifyDailySummary(status.lastRun!));
      }
      final merged = AutomaticScheduleStatus(
        config: _state.automaticScheduleStatus.config,
        nextRunAtEpochSeconds: status.nextRunAtEpochSeconds,
        lastRun: status.lastRun,
        usage: status.usage,
      );
      if (_state.automaticSyncRunning ||
          merged == _state.automaticScheduleStatus) {
        return;
      }
      _setState(
        _state.copyWith(
          automaticScheduleStatus: merged,
          accountStatus: snapshot == null
              ? null
              : _accountStatus(snapshot.account.status),
          accountUserName: snapshot?.account.userName,
          clearAccountUserName: snapshot?.account.userName == null,
          clearAutomaticScheduleError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticScheduleError: automaticScheduleBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticScheduleError: unexpectedOperationMessage(
            error,
            fallback: '刷新自动同步状态失败，请稍后重试。',
          ),
        ),
      );
    } finally {
      _automaticScheduleStatusLoading = false;
    }
  }

  Future<void> _loadDiscoveryFeed(
    DiscoveryFeedKind feed, {
    required bool refresh,
  }) async {
    final currentlyBusy = switch (feed) {
      DiscoveryFeedKind.popular => _state.popularBusy,
      DiscoveryFeedKind.recommended => _state.recommendedBusy,
      DiscoveryFeedKind.allWorks => _state.allBusy,
    };
    if (currentlyBusy) {
      return;
    }

    final application = _application;
    if (application == null) {
      final message = switch (feed) {
        DiscoveryFeedKind.popular => '应用尚未成功初始化，无法加载热门作品。',
        DiscoveryFeedKind.recommended => '应用尚未成功初始化，无法加载推荐作品。',
        DiscoveryFeedKind.allWorks => '应用尚未成功初始化，无法加载全部作品。',
      };
      _setState(switch (feed) {
        DiscoveryFeedKind.popular => _state.copyWith(popularError: message),
        DiscoveryFeedKind.recommended => _state.copyWith(
          recommendedError: message,
        ),
        DiscoveryFeedKind.allWorks => _state.copyWith(allError: message),
      });
      return;
    }

    final currentPage = switch (feed) {
      DiscoveryFeedKind.popular => _state.popularPage,
      DiscoveryFeedKind.recommended => _state.recommendedPage,
      DiscoveryFeedKind.allWorks => _state.allPage,
    };
    final nextPage = refresh || currentPage <= 0 ? 1 : currentPage + 1;
    final subtitleOnly = _state.discoverySubtitleOnly;

    _setState(switch (feed) {
      DiscoveryFeedKind.popular => _state.copyWith(
        popularBusy: true,
        clearPopularError: true,
      ),
      DiscoveryFeedKind.recommended => _state.copyWith(
        recommendedBusy: true,
        recommendedLoginRequired: false,
        clearRecommendedError: true,
      ),
      DiscoveryFeedKind.allWorks => _state.copyWith(
        allBusy: true,
        clearAllError: true,
      ),
    });

    try {
      final fetched = switch (feed) {
        DiscoveryFeedKind.popular => await application.browsePopularWorks(
          page: nextPage,
          subtitleOnly: subtitleOnly,
        ),
        DiscoveryFeedKind.recommended =>
          await application.browseRecommendedWorks(
            page: nextPage,
            subtitleOnly: subtitleOnly,
          ),
        DiscoveryFeedKind.allWorks => await application.browseAllWorks(
          page: nextPage,
          subtitleOnly: subtitleOnly,
        ),
      };
      final mapped = await _markDownloadedWorks(
        fetched.map(_summaryView).toList(growable: false),
      );
      final existing = refresh || nextPage == 1
          ? const <WorkSummaryView>[]
          : switch (feed) {
              DiscoveryFeedKind.popular => _state.popularWorks,
              DiscoveryFeedKind.recommended => _state.recommendedWorks,
              DiscoveryFeedKind.allWorks => _state.allWorks,
            };
      final seenIds = existing.map((item) => item.workId).toSet();
      final merged = <WorkSummaryView>[
        ...existing,
        for (final item in mapped)
          if (seenIds.add(item.workId)) item,
      ];
      final hasMore = mapped.length >= 20;

      _setState(switch (feed) {
        DiscoveryFeedKind.popular => _state.copyWith(
          popularBusy: false,
          popularWorks: merged,
          popularPage: nextPage,
          popularHasMore: hasMore,
          clearPopularError: true,
        ),
        DiscoveryFeedKind.recommended => _state.copyWith(
          recommendedBusy: false,
          recommendedWorks: merged,
          recommendedPage: nextPage,
          recommendedHasMore: hasMore,
          recommendedLoginRequired: false,
          clearRecommendedError: true,
        ),
        DiscoveryFeedKind.allWorks => _state.copyWith(
          allBusy: false,
          allWorks: merged,
          allPage: nextPage,
          allHasMore: hasMore,
          clearAllError: true,
        ),
      });
    } on bridge.AppError catch (error) {
      final isLoginRequired =
          feed == DiscoveryFeedKind.recommended &&
          error.code == 'login_required';
      _setState(switch (feed) {
        DiscoveryFeedKind.popular => _state.copyWith(
          popularBusy: false,
          popularError: discoveryBridgeErrorMessage(error),
        ),
        DiscoveryFeedKind.recommended => _state.copyWith(
          recommendedBusy: false,
          recommendedLoginRequired: isLoginRequired,
          recommendedError: isLoginRequired
              ? null
              : discoveryBridgeErrorMessage(error),
          accountStatus:
              isLoginRequired &&
                  _state.accountStatus == AccountStatus.authenticated
              ? AccountStatus.loginExpired
              : null,
        ),
        DiscoveryFeedKind.allWorks => _state.copyWith(
          allBusy: false,
          allError: discoveryBridgeErrorMessage(error),
        ),
      });
    } catch (error) {
      final fallback = switch (feed) {
        DiscoveryFeedKind.popular => '加载热门作品失败，请稍后重试。',
        DiscoveryFeedKind.recommended => '加载推荐作品失败，请稍后重试。',
        DiscoveryFeedKind.allWorks => '加载全部作品失败，请稍后重试。',
      };
      final message = unexpectedOperationMessage(error, fallback: fallback);
      _setState(switch (feed) {
        DiscoveryFeedKind.popular => _state.copyWith(
          popularBusy: false,
          popularError: message,
        ),
        DiscoveryFeedKind.recommended => _state.copyWith(
          recommendedBusy: false,
          recommendedError: message,
        ),
        DiscoveryFeedKind.allWorks => _state.copyWith(
          allBusy: false,
          allError: message,
        ),
      });
    }
  }

  Future<void> _searchWorks(
    bridge.ApplicationApi application,
    String query,
  ) async {
    try {
      final works = await application.searchWorksPage(query: query, page: 1);
      final results = await _markDownloadedWorks(
        works.map(_summaryView).toList(growable: false),
      );
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: results,
          searchPage: 1,
          searchHasMore: results.length >= 20,
          searchLoadingMore: false,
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
          searchPage: 0,
          searchHasMore: false,
          searchLoadingMore: false,
          discoveryError: discoveryBridgeErrorMessage(error),
          clearSelectedWork: true,
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: const [],
          searchPage: 0,
          searchHasMore: false,
          searchLoadingMore: false,
          discoveryError: unexpectedOperationMessage(
            error,
            fallback: '查询作品失败，请稍后重试。',
          ),
        ),
      );
    }
  }

  @override
  Future<void> loadMoreSearchResults() async {
    final application = _application;
    final query = _state.discoveryQuery.trim();
    if (application == null ||
        query.isEmpty ||
        _state.discoveryBusy ||
        _state.searchLoadingMore ||
        !_state.searchHasMore) {
      return;
    }
    final nextPage = _state.searchPage <= 0 ? 1 : _state.searchPage + 1;
    _setState(
      _state.copyWith(
        searchLoadingMore: true,
        clearDiscoveryError: true,
      ),
    );
    try {
      final works = await application.searchWorksPage(
        query: query,
        page: nextPage,
      );
      final mapped = await _markDownloadedWorks(
        works.map(_summaryView).toList(growable: false),
      );
      final seenIds = _state.searchResults
          .map((item) => item.workId.toUpperCase())
          .toSet();
      final merged = <WorkSummaryView>[
        ..._state.searchResults,
        for (final item in mapped)
          if (seenIds.add(item.workId.toUpperCase())) item,
      ];
      _setState(
        _state.copyWith(
          searchResults: List<WorkSummaryView>.unmodifiable(merged),
          searchPage: nextPage,
          searchHasMore: mapped.length >= 20,
          searchLoadingMore: false,
          clearDiscoveryError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          searchLoadingMore: false,
          discoveryError: discoveryBridgeErrorMessage(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          searchLoadingMore: false,
          discoveryError: unexpectedOperationMessage(
            error,
            fallback: '加载更多搜索结果失败，请稍后重试。',
          ),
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
      final detail = _detailView(work);
      final exclusionGateway = _exclusionGateway ??= RustExclusionGateway(
        application,
      );
      final defaults = await exclusionGateway.planManualDefaults(detail);
      _setState(
        _manualSelectionState(detail, defaults).copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: clearResults ? const [] : _state.searchResults,
          selectedWork: detail,
          clearDiscoveryError: true,
          clearSelectionError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          searchResults: clearResults ? const [] : _state.searchResults,
          discoveryError: discoveryBridgeErrorMessage(error),
          clearSelectedWork: true,
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          discoveryBusy: false,
          discoverySearchPerformed: true,
          discoveryError: unexpectedOperationMessage(
            error,
            fallback: '读取作品信息失败，请稍后重试。',
          ),
          clearSelectedWork: true,
        ),
      );
    }
  }

  AppState _manualSelectionState(
    WorkDetailView work,
    ManualSelectionPlanView plan,
  ) {
    return _state.copyWith(
      selectedPaths: Set.unmodifiable(plan.selectedPaths),
      selectionReady: true,
      selectedFileCount: plan.selectedCount,
      selectedSizeBytes: plan.selectedSizeBytes,
      excludedFileRules: excludedFileRulesByPath(plan.excludedFiles),
      clearSelectionError: true,
    );
  }

  AppState _applySnapshot(bridge.AppSnapshot snapshot) {
    return _state.copyWith(
      initialized: true,
      libraryRoot: snapshot.settings.libraryRoot ?? '',
      finalizeDirectory: snapshot.settings.finalizeDirectory ?? '',
      dataDirectory: snapshot.dataDirectory,
      tempDirectory: snapshot.tempDirectory,
      databasePath: snapshot.databasePath,
      logsDirectory: snapshot.logsDirectory,
      autoStartEnabled: snapshot.settings.autoStartEnabled,
      notificationsEnabled: snapshot.settings.notificationsEnabled,
      logRetentionDays: snapshot.settings.logRetentionDays,
      maxConcurrentWorks: snapshot.settings.download.maxConcurrentWorks,
      filesPerWork: snapshot.settings.download.filesPerWork,
      timeoutSeconds: snapshot.settings.download.timeoutSeconds,
      speedLimitBytesPerSecond:
          snapshot.settings.download.speedLimitBytesPerSecond,
      maxRetries: snapshot.settings.download.maxRetries,
      automaticSources: snapshot.automaticSources
          .map(_mapAutomaticSourceConfig)
          .toList(growable: false),
      playlistSources: snapshot.playlistSources
          .map(_mapPlaylistSourceConfig)
          .toList(growable: false),
      savedSearchRules: snapshot.savedSearchRules
          .map(_mapSavedSearchRule)
          .toList(growable: false),
      accountStatus: _accountStatus(snapshot.account.status),
      accountUserName: snapshot.account.userName,
      clearAccountUserName: snapshot.account.userName == null,
      clearAccountError: true,
    );
  }

  Future<List<WorkSummaryView>> _markDownloadedWorks(
    List<WorkSummaryView> works,
  ) async {
    if (works.isEmpty) {
      return works;
    }
    final downloaded = await _downloadedWorkLookup.findDownloaded(
      libraryRoot: _state.libraryRoot,
      workIds: works.map((work) => work.workId),
    );
    return [
      for (final work in works)
        work.copyWith(isDownloaded: downloaded.contains(work.workId)),
    ];
  }

  Future<void> _refreshDownloadedMarkers() async {
    if (_shuttingDown) {
      return;
    }
    final marked = await Future.wait([
      _markDownloadedWorks(_state.popularWorks),
      _markDownloadedWorks(_state.recommendedWorks),
      _markDownloadedWorks(_state.allWorks),
      _markDownloadedWorks(_state.searchResults),
    ]);
    if (_shuttingDown) {
      return;
    }
    _setState(
      _state.copyWith(
        popularWorks: marked[0],
        recommendedWorks: marked[1],
        allWorks: marked[2],
        searchResults: marked[3],
      ),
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

  AccountStatus _accountStatus(bridge.AccountStatus status) {
    return switch (status) {
      bridge.AccountStatus.loggedOut => AccountStatus.loggedOut,
      bridge.AccountStatus.authenticated => AccountStatus.authenticated,
      bridge.AccountStatus.loginExpired => AccountStatus.loginExpired,
    };
  }

  void _setState(AppState state) {
    final previousAccountStatus = _state.accountStatus;
    if (previousAccountStatus == AccountStatus.authenticated &&
        state.accountStatus == AccountStatus.loginExpired) {
      _authEpoch++;
    }
    final becameLoginExpired =
        previousAccountStatus != AccountStatus.loginExpired &&
        state.accountStatus == AccountStatus.loginExpired;
    _state = state;
    notifyListeners();
    if (becameLoginExpired) {
      unawaited(_notifyAuthExpired());
    }
  }

  Future<void> _notifyTaskFailure(DownloadTaskView task) async {
    final isDiskEvent =
        task.errorCode == 'insufficient_disk_space' ||
        task.errorCode == 'disk_space_unavailable';
    final event = isDiskEvent
        ? NotificationEvent(
            type: NotificationEventType.insufficientSpace,
            dedupeKey: 'disk:${_localDayKey()}:${task.errorCode}',
            title: '磁盘空间不足',
            body: '${task.workId} 下载因磁盘空间不足而停止，请清理空间后重试。',
            target: NotificationTarget.settings,
            payload: task.taskId,
          )
        : NotificationEvent(
            type: NotificationEventType.downloadFailure,
            dedupeKey: 'failure:${task.taskId}',
            title: '下载失败',
            body: '${task.workId} 下载失败，点击查看下载详情。',
            target: NotificationTarget.downloads,
            payload: task.taskId,
          );
    await _emitNotification(event);
  }

  Future<void> _notifyStartError(bridge.AppError error) async {
    if (error.code != 'insufficient_disk_space' &&
        error.code != 'disk_space_unavailable') {
      return;
    }
    try {
      await _application?.appendLog(
        level: bridge.LogLevelView.warning,
        eventCode: error.code,
        message: downloadFailureMessage(error.code, error.message),
        taskId: null,
        workId: null,
      );
    } catch (_) {
      // Logging is diagnostic only and must not block the download path.
    }
    await _emitNotification(
      NotificationEvent(
        type: NotificationEventType.insufficientSpace,
        dedupeKey: 'disk:${_localDayKey()}:${error.code}',
        title: '磁盘空间不足',
        body: '下载无法开始：磁盘剩余空间不足，请清理空间后重试。',
        target: NotificationTarget.settings,
      ),
    );
  }

  Future<void> _notifyDailySummary(AutomaticSyncRunSummary run) async {
    await _emitNotification(
      NotificationEvent(
        type: NotificationEventType.dailySummary,
        dedupeKey: 'summary:${_localDayKey()}',
        title: 'ASMR Sync 今日摘要',
        body:
            '恢复 ${run.resumedTasks} 个任务，启动 ${run.startedNewWorks} 个新作品，'
            '跳过 ${run.skippedCandidates} 个候选。',
        target: NotificationTarget.home,
      ),
    );
  }

  Future<void> _notifyAuthExpired() async {
    await _emitNotification(
      NotificationEvent(
        type: NotificationEventType.authExpired,
        dedupeKey: 'auth:${_localDayKey()}:$_authEpoch',
        title: 'ASMR.one 登录已失效',
        body: '推荐和账户来源已暂停，热门来源仍可继续。请重新登录。',
        target: NotificationTarget.account,
      ),
    );
  }

  Future<void> _emitNotification(NotificationEvent event) async {
    final dispatcher = _notificationDispatcher;
    if (dispatcher == null) {
      return;
    }
    try {
      await dispatcher.show(event);
    } catch (error) {
      try {
        await _application?.appendLog(
          level: bridge.LogLevelView.warning,
          eventCode: 'notification_delivery_failed',
          message: unexpectedOperationMessage(error, fallback: '通知发送失败，请稍后重试。'),
          taskId: null,
          workId: null,
        );
      } catch (_) {
        // Notification and log delivery must not break the download path.
      }
    }
  }

  String _localDayKey() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  @override
  Future<void> shutdown() async {
    if (_shuttingDown) {
      return;
    }
    _shuttingDown = true;
    _automaticSchedulePoll?.cancel();
    _automaticSchedulePoll = null;
    final downloadEventsSubscription = _downloadEventsSubscription;
    _downloadEventsSubscription = null;
    await shutdownWithoutWaitingForDownloadEvents(
      subscription: downloadEventsSubscription,
      shutdownApplication: () async {
        await _application?.shutdown();
      },
    );
  }
}

class RustDownloadGateway implements DownloadGateway {
  RustDownloadGateway(this._application);

  final bridge.ApplicationApi _application;

  @override
  Future<Stream<DownloadTaskView>> events() async {
    final events = await _application.subscribeDownloadTasks();
    return events.map(_mapDownloadTask);
  }

  @override
  Future<List<DownloadTaskView>> tasks() async {
    final tasks = await _application.downloadTasks();
    return tasks.map(_mapDownloadTask).toList(growable: false);
  }

  @override
  Future<DownloadSelectionPlanView> planAudioPriority(
    WorkDetailView work,
  ) async {
    final plan = await _application.planAudioPriorityDownload(
      work: _bridgeWork(work),
    );
    return DownloadSelectionPlanView(
      selectedPaths: plan.selectedPaths,
      selectedCount: plan.selectedCount,
      selectedSizeBytes: int.parse(plan.selectedSizeBytes.toString()),
    );
  }

  @override
  Future<DownloadTaskView> start(
    WorkDetailView work,
    Set<String> selectedPaths,
  ) async {
    final task = await _application.startSelectedManualDownload(
      work: _bridgeWork(work),
      selectedPaths: selectedPaths.toList(growable: false),
    );
    return _mapDownloadTask(task);
  }

  @override
  Future<DownloadTaskView> pause(String taskId) async {
    final task = await _application.pauseDownload(taskId: taskId);
    return _mapDownloadTask(task);
  }

  @override
  Future<DownloadTaskView> resume(String taskId) async {
    final task = await _application.resumeDownload(taskId: taskId);
    return _mapDownloadTask(task);
  }

  @override
  Future<DownloadTaskView> restart(String taskId) async {
    final task = await _application.restartDownload(taskId: taskId);
    return _mapDownloadTask(task);
  }

  @override
  Future<DownloadTaskView> cancel(String taskId) async {
    final task = await _application.cancelDownload(taskId: taskId);
    return _mapDownloadTask(task);
  }

  @override
  Future<DownloadTaskView> cleanupStaging(String taskId) async {
    final task = await _application.cleanupDownloadStaging(taskId: taskId);
    return _mapDownloadTask(task);
  }

  @override
  Future<void> clearQueues() => _application.clearQueues();

  @override
  Future<int> clearCompleted() => _application.clearCompletedDownloads();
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

class RustPlaylistSavedSearchGateway implements PlaylistSavedSearchGateway {
  RustPlaylistSavedSearchGateway(this._application);

  final bridge.ApplicationApi _application;

  @override
  Future<List<PlaylistOption>> playlists() async {
    final options = await _application.listPlaylists();
    return options
        .map(
          (option) => PlaylistOption(
            playlistId: option.playlistId,
            name: option.name,
            isSystem: option.isSystem,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<List<PlaylistSourceConfig>> savePlaylistSources(
    List<PlaylistSourceConfig> sources,
  ) async {
    final saved = await _application.savePlaylistSources(
      sources: sources.map(_bridgePlaylistSourceConfig).toList(growable: false),
    );
    return saved.map(_mapPlaylistSourceConfig).toList(growable: false);
  }

  @override
  Future<List<SavedSearchRule>> createSavedSearchRule(
    SavedSearchRuleInput input,
  ) async {
    final rules = await _application.createSavedSearchRule(
      input: _bridgeSavedSearchRuleInput(input),
    );
    return rules.map(_mapSavedSearchRule).toList(growable: false);
  }

  @override
  Future<List<SavedSearchRule>> updateSavedSearchRule(
    String id,
    SavedSearchRuleInput input,
  ) async {
    final rules = await _application.updateSavedSearchRule(
      id: int.parse(id),
      input: _bridgeSavedSearchRuleInput(input),
    );
    return rules.map(_mapSavedSearchRule).toList(growable: false);
  }

  @override
  Future<List<SavedSearchRule>> setSavedSearchRuleEnabled(
    String id,
    bool enabled,
  ) async {
    final rules = await _application.setSavedSearchRuleEnabled(
      id: int.parse(id),
      enabled: enabled,
    );
    return rules.map(_mapSavedSearchRule).toList(growable: false);
  }

  @override
  Future<List<SavedSearchRule>> deleteSavedSearchRule(String id) async {
    final rules = await _application.deleteSavedSearchRule(id: int.parse(id));
    return rules.map(_mapSavedSearchRule).toList(growable: false);
  }
}

class RustAutomaticSourceGateway implements AutomaticSourceGateway {
  RustAutomaticSourceGateway(this._application);

  final bridge.ApplicationApi _application;

  @override
  Future<List<AutomaticSourceConfig>> save(AutomaticSourceConfig config) async {
    final sources = await _application.saveAutomaticSource(
      config: _bridgeAutomaticSourceConfig(config),
    );
    return sources.map(_mapAutomaticSourceConfig).toList(growable: false);
  }

  @override
  Future<AutomaticSourcePreview> preview() async {
    final preview = await _application.previewAutomaticSources();
    return AutomaticSourcePreview(
      candidates: preview.candidates
          .map(_mapAutomaticCandidate)
          .toList(growable: false),
      sources: preview.sources
          .map(_mapAutomaticSourceResult)
          .toList(growable: false),
      skipped: preview.skipped
          .map(
            (item) => AutomaticCandidateSkip(
              candidate: _mapAutomaticCandidate(item.candidate),
              kind: _automaticCandidateSkipKind(item.kind),
              reason: item.reason,
            ),
          )
          .toList(growable: false),
      accountStatus: _mapAccountStatus(preview.account.status),
      accountUserName: preview.account.userName,
    );
  }
}

class RustCandidateQueueGateway implements CandidateQueueGateway {
  RustCandidateQueueGateway(this._application);

  final bridge.ApplicationApi _application;

  @override
  Future<List<AutomaticCandidateQueueItem>> queue() async {
    final queue = await _application.automaticCandidateQueue();
    return queue.map(_mapAutomaticCandidateQueueItem).toList(growable: false);
  }

  @override
  Future<AutomaticCandidateRefresh> refresh() async {
    final refreshed = await _application.refreshAutomaticCandidates();
    return AutomaticCandidateRefresh(
      pending: refreshed.pending
          .map(_mapAutomaticCandidateQueueItem)
          .toList(growable: false),
      skipped: refreshed.skipped
          .map(
            (item) => AutomaticCandidateSkip(
              candidate: _mapAutomaticCandidate(item.candidate),
              kind: _automaticCandidateSkipKind(item.kind),
              reason: item.reason,
            ),
          )
          .toList(growable: false),
      sources: refreshed.sources
          .map(_mapAutomaticSourceResult)
          .toList(growable: false),
      accountStatus: _mapAccountStatus(refreshed.account.status),
      accountUserName: refreshed.account.userName,
    );
  }

  @override
  Future<List<AutomaticCandidateQueueItem>> delete(String queueId) async {
    final queue = await _application.deletePendingCandidate(
      queueId: int.parse(queueId),
    );
    return queue.map(_mapAutomaticCandidateQueueItem).toList(growable: false);
  }

  @override
  Future<AutomaticCandidateExecution> execute(String queueId) async {
    final execution = await _application.startAutomaticCandidate(
      queueId: int.parse(queueId),
    );
    return AutomaticCandidateExecution(
      candidate: _mapAutomaticCandidateQueueItem(execution.candidate),
      task: execution.task == null ? null : _mapDownloadTask(execution.task!),
    );
  }
}

class RustAutomaticScheduleGateway implements AutomaticScheduleGateway {
  RustAutomaticScheduleGateway(this._application);

  final bridge.ApplicationApi _application;

  @override
  Future<AutomaticScheduleStatus> status() async {
    return _mapAutomaticScheduleStatus(
      await _application.automaticScheduleStatus(),
    );
  }

  @override
  Future<AutomaticScheduleStatus> save(AutomaticScheduleConfig config) async {
    return _mapAutomaticScheduleStatus(
      await _application.saveAutomaticSchedule(
        config: _bridgeAutomaticScheduleConfig(config),
      ),
    );
  }

  @override
  Future<AutomaticScheduleStatus> syncNow() async {
    return _mapAutomaticScheduleStatus(await _application.syncNow());
  }
}

class RustExclusionGateway implements ExclusionGateway {
  RustExclusionGateway(this._application);

  final bridge.ApplicationApi _application;

  @override
  Future<List<ExclusionRuleView>> rules() async {
    final rules = await _application.exclusionRules();
    return rules.map(_mapExclusionRule).toList(growable: false);
  }

  @override
  Future<List<ExclusionRuleView>> add(
    ExclusionRuleKind kind,
    String value,
  ) async {
    final rules = await _application.addExclusionRule(
      rule: bridge.ExclusionRuleInput(
        kind: _bridgeExclusionRuleKind(kind),
        value: value,
      ),
    );
    return rules.map(_mapExclusionRule).toList(growable: false);
  }

  @override
  Future<List<ExclusionRuleView>> update(
    String id,
    ExclusionRuleKind kind,
    String value,
  ) async {
    final rules = await _application.updateExclusionRule(
      id: int.parse(id),
      rule: bridge.ExclusionRuleInput(
        kind: _bridgeExclusionRuleKind(kind),
        value: value,
      ),
    );
    return rules.map(_mapExclusionRule).toList(growable: false);
  }

  @override
  Future<List<ExclusionRuleView>> delete(String id) async {
    final rules = await _application.deleteExclusionRule(id: int.parse(id));
    return rules.map(_mapExclusionRule).toList(growable: false);
  }

  @override
  Future<ManualSelectionPlanView> planManualDefaults(
    WorkDetailView work,
  ) async {
    final plan = await _application.planManualDownloadDefaults(
      work: _bridgeWork(work),
      supplementalRules: const [],
    );
    return ManualSelectionPlanView(
      selectedPaths: plan.selectedPaths,
      selectedCount: plan.selectedCount,
      selectedSizeBytes: int.parse(plan.selectedSizeBytes.toString()),
      excludedFiles: plan.excludedFiles
          .map(
            (file) => ExcludedFileView(
              path: file.path,
              matchedRules: file.matchedRules
                  .map(
                    (rule) => ExclusionRuleMatchView(
                      kind: _exclusionRuleKind(rule.kind),
                      value: rule.value,
                    ),
                  )
                  .toList(growable: false),
            ),
          )
          .toList(growable: false),
    );
  }
}

AccountStatus _mapAccountStatus(bridge.AccountStatus status) {
  return switch (status) {
    bridge.AccountStatus.loggedOut => AccountStatus.loggedOut,
    bridge.AccountStatus.authenticated => AccountStatus.authenticated,
    bridge.AccountStatus.loginExpired => AccountStatus.loginExpired,
  };
}

AutomaticScheduleStatus _mapAutomaticScheduleStatus(
  bridge.AutomaticScheduleStatusView status,
) {
  return AutomaticScheduleStatus(
    config: AutomaticScheduleConfig(
      enabled: status.config.enabled,
      timeOfDay: status.config.timeOfDay,
      timezone: status.config.timezone,
      maxNewWorksPerDay: status.config.maxNewWorksPerDay,
      maxDownloadBytesPerDay: int.parse(
        status.config.maxDownloadBytesPerDay.toString(),
      ),
    ),
    nextRunAtEpochSeconds: status.nextRunAtEpochSeconds == null
        ? null
        : int.parse(status.nextRunAtEpochSeconds.toString()),
    lastRun: status.lastRun == null
        ? null
        : AutomaticSyncRunSummary(
            trigger: switch (status.lastRun!.trigger) {
              bridge.AutomaticSyncTrigger.scheduled =>
                AutomaticSyncTrigger.scheduled,
              bridge.AutomaticSyncTrigger.syncNow =>
                AutomaticSyncTrigger.syncNow,
            },
            status: switch (status.lastRun!.status) {
              bridge.AutomaticSyncRunStatus.completed =>
                AutomaticSyncRunStatus.completed,
              bridge.AutomaticSyncRunStatus.budgetExhausted =>
                AutomaticSyncRunStatus.budgetExhausted,
              bridge.AutomaticSyncRunStatus.paused =>
                AutomaticSyncRunStatus.paused,
              bridge.AutomaticSyncRunStatus.failed =>
                AutomaticSyncRunStatus.failed,
            },
            startedAtEpochSeconds: int.parse(
              status.lastRun!.startedAtEpochSeconds.toString(),
            ),
            finishedAtEpochSeconds: int.parse(
              status.lastRun!.finishedAtEpochSeconds.toString(),
            ),
            resumedTasks: status.lastRun!.resumedTasks,
            startedNewWorks: status.lastRun!.startedNewWorks,
            skippedCandidates: status.lastRun!.skippedCandidates,
            message: status.lastRun!.message,
          ),
    usage: AutomaticBudgetUsage(
      day: status.usage.day,
      newWorksStarted: status.usage.newWorksStarted,
      downloadedBytes: int.parse(status.usage.downloadedBytes.toString()),
    ),
  );
}

bridge.AutomaticScheduleConfigView _bridgeAutomaticScheduleConfig(
  AutomaticScheduleConfig config,
) {
  return bridge.AutomaticScheduleConfigView(
    enabled: config.enabled,
    timeOfDay: config.timeOfDay,
    timezone: config.timezone,
    maxNewWorksPerDay: config.maxNewWorksPerDay,
    maxDownloadBytesPerDay: config.maxDownloadBytesPerDay,
  );
}

AutomaticSourceConfig _mapAutomaticSourceConfig(
  bridge.AutomaticSourceConfigView config,
) {
  return AutomaticSourceConfig(
    kind: _automaticSourceKind(config.kind),
    enabled: config.enabled,
    topN: config.topN,
    pageStart: config.pageStart,
    pageEnd: config.pageEnd,
    filters: _mapAutomaticSourceFilter(config.filters),
  );
}

bridge.AutomaticSourceConfigView _bridgeAutomaticSourceConfig(
  AutomaticSourceConfig config,
) {
  return bridge.AutomaticSourceConfigView(
    kind: _bridgeAutomaticSourceKind(config.kind),
    enabled: config.enabled,
    topN: config.topN,
    pageStart: config.pageStart,
    pageEnd: config.pageEnd,
    filters: _bridgeAutomaticSourceFilter(config.filters),
  );
}

AutomaticSourceFilterConfig _mapAutomaticSourceFilter(
  bridge.AutomaticSourceFilterView filter,
) {
  return AutomaticSourceFilterConfig(
    subtitleOnly: filter.subtitleOnly,
    ageCategories: filter.ageCategories,
    releaseFrom: filter.releaseFrom,
    releaseTo: filter.releaseTo,
    circles: filter.circles,
    voiceActors: filter.voiceActors,
    tags: filter.tags,
    minRating: filter.minRating,
    minSales: _nullableInt(filter.minSales),
    exclusionRules: filter.exclusionRules
        .map(
          (rule) => ExclusionRuleInputView(
            kind: _exclusionRuleKind(rule.kind),
            value: rule.value,
          ),
        )
        .toList(growable: false),
  );
}

bridge.AutomaticSourceFilterView _bridgeAutomaticSourceFilter(
  AutomaticSourceFilterConfig filter,
) {
  return bridge.AutomaticSourceFilterView(
    subtitleOnly: filter.subtitleOnly,
    ageCategories: filter.ageCategories,
    releaseFrom: filter.releaseFrom,
    releaseTo: filter.releaseTo,
    circles: filter.circles,
    voiceActors: filter.voiceActors,
    tags: filter.tags,
    minRating: filter.minRating,
    minSales: filter.minSales,
    exclusionRules: filter.exclusionRules
        .map(
          (rule) => bridge.ExclusionRuleInput(
            kind: _bridgeExclusionRuleKind(rule.kind),
            value: rule.value,
          ),
        )
        .toList(growable: false),
  );
}

PlaylistSourceConfig _mapPlaylistSourceConfig(
  bridge.PlaylistSourceConfigView source,
) {
  return PlaylistSourceConfig(
    playlistId: source.playlistId,
    nameSnapshot: source.nameSnapshot,
    maxPages: source.maxPages,
    filters: _mapAutomaticSourceFilter(source.filters),
  );
}

bridge.PlaylistSourceConfigView _bridgePlaylistSourceConfig(
  PlaylistSourceConfig source,
) {
  return bridge.PlaylistSourceConfigView(
    playlistId: source.playlistId,
    nameSnapshot: source.nameSnapshot,
    maxPages: source.maxPages,
    filters: _bridgeAutomaticSourceFilter(source.filters),
  );
}

SavedSearchRule _mapSavedSearchRule(bridge.SavedSearchRuleView rule) {
  return SavedSearchRule(
    id: rule.id.toString(),
    name: rule.name,
    enabled: rule.enabled,
    keywords: rule.keywords,
    topN: rule.topN,
    pageStart: rule.pageStart,
    pageEnd: rule.pageEnd,
    filters: _mapAutomaticSourceFilter(rule.filters),
  );
}

bridge.SavedSearchRuleInputView _bridgeSavedSearchRuleInput(
  SavedSearchRuleInput input,
) {
  return bridge.SavedSearchRuleInputView(
    name: input.name,
    enabled: input.enabled,
    keywords: input.keywords,
    topN: input.topN,
    pageStart: input.pageStart,
    pageEnd: input.pageEnd,
    filters: _bridgeAutomaticSourceFilter(input.filters),
  );
}

AutomaticCandidate _mapAutomaticCandidate(
  bridge.AutomaticCandidateView candidate,
) {
  return AutomaticCandidate(
    source: _automaticSourceKind(candidate.source),
    sourceKey: candidate.sourceKey,
    sourceLabel: candidate.sourceLabel,
    sourceRank: candidate.sourceRank,
    workId: candidate.workId,
    title: candidate.title,
    circle: candidate.circle,
    coverUrl: candidate.coverUrl,
    hasSubtitle: candidate.hasSubtitle,
    releaseDate: candidate.releaseDate,
    createDate: candidate.createDate,
    ageCategory: candidate.ageCategory,
    durationSeconds: _nullableInt(candidate.durationSeconds),
    price: _nullableInt(candidate.price),
    downloadCount: _nullableInt(candidate.downloadCount),
    rating: candidate.rating,
    reviewCount: _nullableInt(candidate.reviewCount),
    tags: candidate.tags,
    voiceActors: candidate.voiceActors,
    status: _automaticCandidateStatus(candidate.status),
    filterReasons: candidate.filterReasons
        .map(
          (reason) => CandidateFilterReasonView(
            kind: _candidateFilterKind(reason.kind),
            message: reason.message,
          ),
        )
        .toList(growable: false),
    excludedFiles: candidate.excludedFiles
        .map(
          (file) => CandidateExcludedFileView(
            path: file.path,
            matchedRules: file.matchedRules
                .map(
                  (rule) => ExclusionRuleMatchView(
                    kind: _exclusionRuleKind(rule.kind),
                    value: rule.value,
                  ),
                )
                .toList(growable: false),
          ),
        )
        .toList(growable: false),
    estimatedSizeBytes: _nullableInt(candidate.estimatedSizeBytes),
    sizeBasis: switch (candidate.sizeBasis) {
      bridge.CandidateSizeBasis.remoteFileTreeTotal =>
        CandidateSizeBasis.remoteFileTreeTotal,
      bridge.CandidateSizeBasis.plannedSelection =>
        CandidateSizeBasis.plannedSelection,
      bridge.CandidateSizeBasis.unavailable => CandidateSizeBasis.unavailable,
    },
  );
}

AutomaticSourceResult _mapAutomaticSourceResult(
  bridge.AutomaticSourceResultView source,
) {
  return AutomaticSourceResult(
    kind: _automaticSourceKind(source.kind),
    sourceKey: source.sourceKey,
    sourceLabel: source.sourceLabel,
    state: _automaticSourcePreviewState(source.state),
    errorCode: source.errorCode,
    message: source.message,
    candidateCount: source.candidateCount,
  );
}

AutomaticCandidateQueueItem _mapAutomaticCandidateQueueItem(
  bridge.AutomaticCandidateQueueItemView item,
) {
  return AutomaticCandidateQueueItem(
    queueId: int.parse(item.queueId.toString()),
    candidate: _mapAutomaticCandidate(item.candidate),
    status: switch (item.status) {
      bridge.AutomaticCandidateQueueStatus.pending =>
        AutomaticCandidateQueueStatus.pending,
      bridge.AutomaticCandidateQueueStatus.active =>
        AutomaticCandidateQueueStatus.active,
      bridge.AutomaticCandidateQueueStatus.finalizing =>
        AutomaticCandidateQueueStatus.finalizing,
      bridge.AutomaticCandidateQueueStatus.completed =>
        AutomaticCandidateQueueStatus.completed,
      bridge.AutomaticCandidateQueueStatus.failed =>
        AutomaticCandidateQueueStatus.failed,
      bridge.AutomaticCandidateQueueStatus.skipped =>
        AutomaticCandidateQueueStatus.skipped,
    },
    plannedPaths: item.plannedSelection.selectedPaths,
    plannedCount: _nullableInt(item.plannedSelection.selectedCount) ?? 0,
    plannedSizeBytes:
        _nullableInt(item.plannedSelection.selectedSizeBytes) ?? 0,
    reason: item.reason == null
        ? null
        : localizedCandidateQueueReason(item.reason!),
    taskId: item.taskId,
  );
}

AutomaticCandidateSkipKind _automaticCandidateSkipKind(
  bridge.AutomaticCandidateSkipKind kind,
) {
  return switch (kind) {
    bridge.AutomaticCandidateSkipKind.filtered =>
      AutomaticCandidateSkipKind.filtered,
    bridge.AutomaticCandidateSkipKind.excluded =>
      AutomaticCandidateSkipKind.excluded,
    bridge.AutomaticCandidateSkipKind.noAudioFormat =>
      AutomaticCandidateSkipKind.noAudioFormat,
    bridge.AutomaticCandidateSkipKind.duplicate =>
      AutomaticCandidateSkipKind.duplicate,
    bridge.AutomaticCandidateSkipKind.alreadyDownloaded =>
      AutomaticCandidateSkipKind.alreadyDownloaded,
    bridge.AutomaticCandidateSkipKind.libraryUnavailable =>
      AutomaticCandidateSkipKind.libraryUnavailable,
    bridge.AutomaticCandidateSkipKind.planningUnavailable =>
      AutomaticCandidateSkipKind.planningUnavailable,
  };
}

AutomaticSourceKind _automaticSourceKind(bridge.AutomaticSourceKind kind) {
  return switch (kind) {
    bridge.AutomaticSourceKind.popular => AutomaticSourceKind.popular,
    bridge.AutomaticSourceKind.recommended => AutomaticSourceKind.recommended,
    bridge.AutomaticSourceKind.allWorks => AutomaticSourceKind.allWorks,
    bridge.AutomaticSourceKind.playlist => AutomaticSourceKind.playlist,
    bridge.AutomaticSourceKind.savedSearch => AutomaticSourceKind.savedSearch,
  };
}

bridge.AutomaticSourceKind _bridgeAutomaticSourceKind(
  AutomaticSourceKind kind,
) {
  return switch (kind) {
    AutomaticSourceKind.popular => bridge.AutomaticSourceKind.popular,
    AutomaticSourceKind.recommended => bridge.AutomaticSourceKind.recommended,
    AutomaticSourceKind.allWorks => bridge.AutomaticSourceKind.allWorks,
    AutomaticSourceKind.playlist => bridge.AutomaticSourceKind.playlist,
    AutomaticSourceKind.savedSearch => bridge.AutomaticSourceKind.savedSearch,
  };
}

AutomaticSourcePreviewState _automaticSourcePreviewState(
  bridge.AutomaticSourcePreviewState state,
) {
  return switch (state) {
    bridge.AutomaticSourcePreviewState.disabled =>
      AutomaticSourcePreviewState.disabled,
    bridge.AutomaticSourcePreviewState.ready =>
      AutomaticSourcePreviewState.ready,
    bridge.AutomaticSourcePreviewState.loginRequired =>
      AutomaticSourcePreviewState.loginRequired,
    bridge.AutomaticSourcePreviewState.unavailable =>
      AutomaticSourcePreviewState.unavailable,
  };
}

AutomaticCandidateStatus _automaticCandidateStatus(
  bridge.AutomaticCandidateStatus status,
) {
  return switch (status) {
    bridge.AutomaticCandidateStatus.included =>
      AutomaticCandidateStatus.included,
    bridge.AutomaticCandidateStatus.filtered =>
      AutomaticCandidateStatus.filtered,
    bridge.AutomaticCandidateStatus.excluded =>
      AutomaticCandidateStatus.excluded,
    bridge.AutomaticCandidateStatus.evaluationUnavailable =>
      AutomaticCandidateStatus.evaluationUnavailable,
  };
}

CandidateFilterKind _candidateFilterKind(bridge.CandidateFilterKind kind) {
  return switch (kind) {
    bridge.CandidateFilterKind.subtitle => CandidateFilterKind.subtitle,
    bridge.CandidateFilterKind.age => CandidateFilterKind.age,
    bridge.CandidateFilterKind.releaseDate => CandidateFilterKind.releaseDate,
    bridge.CandidateFilterKind.circle => CandidateFilterKind.circle,
    bridge.CandidateFilterKind.voiceActor => CandidateFilterKind.voiceActor,
    bridge.CandidateFilterKind.tag => CandidateFilterKind.tag,
    bridge.CandidateFilterKind.rating => CandidateFilterKind.rating,
    bridge.CandidateFilterKind.sales => CandidateFilterKind.sales,
    bridge.CandidateFilterKind.noAudioFormat =>
      CandidateFilterKind.noAudioFormat,
    bridge.CandidateFilterKind.exclusionEvaluationUnavailable =>
      CandidateFilterKind.exclusionEvaluationUnavailable,
  };
}

int? _nullableInt(Object? value) {
  return value == null ? null : int.parse(value.toString());
}

ExclusionRuleView _mapExclusionRule(bridge.ExclusionRuleView rule) {
  return ExclusionRuleView(
    id: rule.id.toString(),
    kind: _exclusionRuleKind(rule.kind),
    value: rule.value,
  );
}

ExclusionRuleKind _exclusionRuleKind(bridge.ExclusionRuleKind kind) {
  return switch (kind) {
    bridge.ExclusionRuleKind.fileExtension => ExclusionRuleKind.fileExtension,
    bridge.ExclusionRuleKind.folderPrefix => ExclusionRuleKind.folderPrefix,
    bridge.ExclusionRuleKind.pathContains => ExclusionRuleKind.pathContains,
  };
}

bridge.ExclusionRuleKind _bridgeExclusionRuleKind(ExclusionRuleKind kind) {
  return switch (kind) {
    ExclusionRuleKind.fileExtension => bridge.ExclusionRuleKind.fileExtension,
    ExclusionRuleKind.folderPrefix => bridge.ExclusionRuleKind.folderPrefix,
    ExclusionRuleKind.pathContains => bridge.ExclusionRuleKind.pathContains,
  };
}

DownloadTaskView _mapDownloadTask(bridge.DownloadTaskView task) {
  return DownloadTaskView(
    taskId: task.taskId,
    workId: task.workId,
    overlayDownload: task.overlayDownload,
    state: switch (task.state) {
      bridge.DownloadTaskState.queued => DownloadTaskState.queued,
      bridge.DownloadTaskState.preparing => DownloadTaskState.preparing,
      bridge.DownloadTaskState.downloading => DownloadTaskState.downloading,
      bridge.DownloadTaskState.paused => DownloadTaskState.paused,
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
    activeFiles: task.activeFiles,
    retryAttempt: task.retryAttempt,
    maxRetries: task.maxRetries,
    stagingPath: task.stagingPath,
    errorCode: task.errorCode,
    errorMessage: task.errorMessage,
  );
}

Map<String, List<ExclusionRuleMatchView>> excludedFileRulesByPath(
  Iterable<ExcludedFileView> files,
) {
  return Map<String, List<ExclusionRuleMatchView>>.unmodifiable({
    for (final file in files)
      _remotePathKey(file.path): List<ExclusionRuleMatchView>.unmodifiable(
        file.matchedRules,
      ),
  });
}

String _remotePathKey(String path) {
  return path.replaceAll('\\', '/').toLowerCase();
}

bool _sameRemotePath(String left, String right) {
  return _remotePathKey(left) == _remotePathKey(right);
}

String _normalizeExtension(String extension) {
  return extension.trim().replaceFirst(RegExp(r'^\.+'), '').toLowerCase();
}

String? _fileExtension(String name) {
  final separator = name.lastIndexOf('.');
  if (separator <= 0 || separator == name.length - 1) {
    return null;
  }
  return name.substring(separator + 1).toLowerCase();
}

bool _isRemotePathDescendant(String path, String directoryPath) {
  final normalizedPath = _remotePathKey(path);
  final prefix = '${_remotePathKey(directoryPath)}/';
  return normalizedPath.startsWith(prefix);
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
