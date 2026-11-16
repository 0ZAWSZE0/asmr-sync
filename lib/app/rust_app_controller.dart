import 'dart:async';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../desktop/auto_start_manager.dart';
import '../desktop/desktop_ports.dart';
import '../logs/rust_log_repository.dart';
import '../notifications/notification_policy.dart';
import '../notifications/rust_notification_delivery_store.dart';
import '../src/rust/api.dart' as bridge;
import '../src/rust/frb_generated.dart';
import 'app_controller.dart';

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
          downloadTask: restoredTask == null
              ? null
              : _mapDownloadTask(restoredTask),
          clearDownloadTask: restoredTask == null,
          autoStartEffectiveState: autoStartStatus?.state,
          autoStartStatusMessage: autoStartStatus?.message,
        ),
      );
      _startAutomaticSchedulePolling();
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
        _state.copyWith(rulesBusy: false, rulesError: _rulesMessageFor(error)),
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
        _state.copyWith(rulesBusy: false, rulesError: _rulesMessageFor(error)),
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
        _state.copyWith(rulesBusy: false, rulesError: _rulesMessageFor(error)),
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
          automaticSourcesError: _automaticSourceMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticSourcesBusy: false,
          automaticSourcesError: '保存自动来源失败：$error',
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
          automaticPreviewError: _automaticSourceMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticPreviewBusy: false,
          automaticPreviewError: '预览自动来源失败：$error',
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
          automaticCandidateError: _automaticSourceMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: '读取候选队列失败：$error',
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
          automaticCandidateError: _automaticSourceMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: '刷新自动候选失败：$error',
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
          automaticCandidateError: _automaticSourceMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(_state.copyWith(automaticCandidateError: '删除待处理候选失败：$error'));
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
          : latest?.taskId == started.taskId
          ? latest
          : started;
      _setState(
        _state.copyWith(
          automaticCandidateQueue: queue,
          automaticCandidateBusy: false,
          downloadTask: downloadTask,
          clearAutomaticCandidateError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: _automaticSourceMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticCandidateBusy: false,
          automaticCandidateError: '下载此候选失败：$error',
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
          playlistOptionsError: _playlistSavedSearchMessageFor(error),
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
          playlistOptionsError: '加载播放列表失败：$error',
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
          playlistSourcesError: _playlistSavedSearchMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          playlistSourcesBusy: false,
          playlistSourcesError: '保存播放列表来源失败：$error',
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
          savedSearchRulesError: _playlistSavedSearchMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: '创建搜索规则失败：$error',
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
          savedSearchRulesError: _playlistSavedSearchMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: '编辑搜索规则失败：$error',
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
          savedSearchRulesError: _playlistSavedSearchMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: '切换搜索规则失败：$error',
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
          savedSearchRulesError: _playlistSavedSearchMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          savedSearchRulesBusy: false,
          savedSearchRulesError: '删除搜索规则失败：$error',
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
      _setState(_state.copyWith(logsBusy: false, logsError: '读取日志失败：$error'));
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
      _setState(_state.copyWith(logsBusy: false, logsError: '加载更多日志失败：$error'));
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
          automaticScheduleError: _automaticScheduleMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticScheduleBusy: false,
          automaticScheduleError: '保存自动同步设置失败：$error',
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
          automaticScheduleError: _automaticScheduleMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          automaticSyncRunning: false,
          automaticScheduleError: '立即同步失败：$error',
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
        finalizeDirectory: _state.finalizeDirectory.trim(),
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
        excludedFileRules[_remotePathKey(entry.path)] = List.unmodifiable(
          matchedRules,
        );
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
          selectionError: _selectionMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(
        _state.copyWith(
          selectionBusy: false,
          selectionError: '按音频优先级选择失败：$error',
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
      final started = await gateway.start(work, _state.selectedPaths);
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
      await _notifyStartError(error);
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
  Future<void> pauseActiveDownload() async {
    final task = _state.downloadTask;
    if (task == null || !task.isActive) {
      return;
    }
    final gateway = _downloadGateway;
    if (gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法暂停下载。'));
      return;
    }
    try {
      await _ensureDownloadEvents(gateway);
      final updated = await gateway.pause(task.taskId);
      _setState(
        _state.copyWith(downloadTask: updated, clearDownloadError: true),
      );
    } on bridge.AppError catch (error) {
      _setState(_state.copyWith(downloadError: _downloadMessageFor(error)));
    } catch (error) {
      _setState(_state.copyWith(downloadError: '暂停下载失败：$error'));
    }
  }

  @override
  Future<void> resumeActiveDownload() async {
    final task = _state.downloadTask;
    if (task == null || task.state != DownloadTaskState.paused) {
      return;
    }
    final gateway = _downloadGateway;
    if (gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法继续下载。'));
      return;
    }
    try {
      await _ensureDownloadEvents(gateway);
      final updated = await gateway.resume(task.taskId);
      _setState(
        _state.copyWith(downloadTask: updated, clearDownloadError: true),
      );
    } on bridge.AppError catch (error) {
      _setState(_state.copyWith(downloadError: _downloadMessageFor(error)));
    } catch (error) {
      _setState(_state.copyWith(downloadError: '继续下载失败：$error'));
    }
  }

  @override
  Future<void> restartActiveDownload() async {
    final task = _state.downloadTask;
    if (task == null ||
        !(task.state == DownloadTaskState.failed ||
            task.state == DownloadTaskState.cancelled ||
            task.state == DownloadTaskState.paused)) {
      return;
    }
    final gateway = _downloadGateway;
    if (gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法重试下载。'));
      return;
    }
    try {
      await _ensureDownloadEvents(gateway);
      final updated = await gateway.restart(task.taskId);
      _setState(
        _state.copyWith(downloadTask: updated, clearDownloadError: true),
      );
    } on bridge.AppError catch (error) {
      _setState(_state.copyWith(downloadError: _downloadMessageFor(error)));
    } catch (error) {
      _setState(_state.copyWith(downloadError: '重试下载失败：$error'));
    }
  }

  @override
  Future<void> cleanupActiveDownloadStaging() async {
    final task = _state.downloadTask;
    if (task == null ||
        task.stagingPath == null ||
        (task.state != DownloadTaskState.paused &&
            task.state != DownloadTaskState.failed &&
            task.state != DownloadTaskState.cancelled)) {
      return;
    }
    final gateway = _downloadGateway;
    if (gateway == null) {
      _setState(_state.copyWith(downloadError: '应用尚未成功初始化，无法清理暂存文件。'));
      return;
    }
    try {
      final updated = await gateway.cleanupStaging(task.taskId);
      _setState(
        _state.copyWith(
          downloadTask: updated,
          notice: '下载暂存文件已清理。',
          clearDownloadError: true,
        ),
      );
    } on bridge.AppError catch (error) {
      _setState(_state.copyWith(downloadError: _downloadMessageFor(error)));
    } catch (error) {
      _setState(_state.copyWith(downloadError: '清理暂存文件失败：$error'));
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
    final previousTask = _latestDownloadTask;
    _latestDownloadTask = task;
    if (task.state == DownloadTaskState.failed &&
        (previousTask?.taskId != task.taskId ||
            previousTask?.state != DownloadTaskState.failed)) {
      unawaited(_notifyTaskFailure(task));
    }
    final candidateQueue = _applyAutomaticCandidateTask(task);
    final current = _state.downloadTask;
    if (current != null && current.taskId != task.taskId) {
      _setState(_state.copyWith(automaticCandidateQueue: candidateQueue));
      return;
    }
    final selectedWorkId = _state.selectedWork?.workId;
    if (current == null &&
        selectedWorkId != null &&
        task.workId != selectedWorkId) {
      _setState(_state.copyWith(automaticCandidateQueue: candidateQueue));
      return;
    }
    _state = _state.copyWith(
      automaticCandidateQueue: candidateQueue,
      downloadStarting: false,
      downloadTask: task,
      downloadError: task.state == DownloadTaskState.failed
          ? _downloadFailureMessage(task.errorCode, task.errorMessage ?? '')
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
      DownloadTaskState.cancelled => task.errorMessage,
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
          automaticScheduleError: _automaticScheduleMessageFor(error),
        ),
      );
    } catch (error) {
      _setState(_state.copyWith(automaticScheduleError: '刷新自动同步状态失败：$error'));
    } finally {
      _automaticScheduleStatusLoading = false;
    }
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

  AppState _manualSelectionState(
    WorkDetailView work,
    ManualSelectionPlanView plan,
  ) {
    return _state.copyWith(
      selectedPaths: Set.unmodifiable(plan.selectedPaths),
      selectionReady: true,
      selectedFileCount: plan.selectedCount,
      selectedSizeBytes: plan.selectedSizeBytes,
      excludedFileRules: Map.unmodifiable({
        for (final file in plan.excludedFiles)
          _remotePathKey(file.path): List.unmodifiable(file.matchedRules),
      }),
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

  String _rulesMessageFor(Object error) {
    if (error is bridge.AppError) {
      return switch (error.code) {
        'invalid_exclusion_rule' => '规则值无效，请检查扩展名或 Work Root 内的相对文件夹路径。',
        'duplicate_exclusion_rule' => '已存在等效的排除规则。',
        'exclusion_rule_not_found' => '该排除规则已不存在，请刷新后重试。',
        'database_unavailable' => '无法读写本地数据库中的排除规则。',
        _ => '保存排除规则失败：${error.message}',
      };
    }
    return '保存排除规则失败：$error';
  }

  String _automaticScheduleMessageFor(bridge.AppError error) {
    return switch (error.code) {
      'invalid_automatic_schedule' => '自动同步设置无效，请检查时间（HH:mm）、时区、每日作品数和下载上限。',
      'automatic_sync_in_progress' => '自动同步正在运行，请等待本次执行结束。',
      'automatic_new_work_budget_exhausted' => '今日新自动作品数量已达上限，剩余候选已保留。',
      'automatic_download_budget_exhausted' => '今日自动下载字节预算不足，任务已暂停或候选保持待处理。',
      'automatic_download_failed' => '自动下载失败：${error.message}',
      'automatic_sync_timeout' => '自动同步等待下载超时，请检查下载任务状态。',
      'database_unavailable' => '无法读写自动同步设置或预算账本。',
      'asmr_one_unavailable' => '无法连接 ASMR.one，请稍后重试。',
      _ => error.message,
    };
  }

  String _automaticSourceMessageFor(bridge.AppError error) {
    return switch (error.code) {
      'invalid_automatic_source' => '自动来源配置无效，请检查 Top N、页码、日期与筛选值。',
      'invalid_exclusion_rule' => '来源级排除规则无效，请检查扩展名或相对文件夹路径。',
      'database_unavailable' => '无法读写本地数据库中的自动来源配置。',
      'login_required' => '个性化推荐需要重新登录 ASMR.one。',
      'asmr_one_unavailable' => '无法连接 ASMR.one，请稍后重试。',
      'asmr_one_invalid_response' => 'ASMR.one 返回了无法识别的来源数据。',
      _ => error.message,
    };
  }

  String _playlistSavedSearchMessageFor(bridge.AppError error) {
    return switch (error.code) {
      'login_required' => 'ASMR.one 登录已失效，请重新登录后加载账户来源。',
      'playlist_access_denied' => '当前账号无权访问该播放列表/收藏夹。',
      'playlist_not_found' => '播放列表不存在或当前账号不可见，请刷新后重试。',
      'source_query_invalid' => '来源请求无效，请检查播放列表和搜索规则。',
      'invalid_playlist_source' => '播放列表配置无效，请选择实际 UUID 列表并检查最大页数。',
      'invalid_saved_search_rule' => '搜索规则无效，请检查关键词、页码、Top N 与日期。',
      'saved_search_rule_not_found' => '该搜索规则已不存在，请刷新后重试。',
      'asmr_one_unavailable' => '无法连接 ASMR.one，请稍后重试。',
      'asmr_one_invalid_response' => 'ASMR.one 返回了无法识别的来源数据。',
      'database_unavailable' => '无法读写本地自动来源数据库。',
      _ => error.message,
    };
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

  String _selectionMessageFor(bridge.AppError error) {
    return switch (error.code) {
      'empty_download_selection' => '请至少选择一个文件。',
      'invalid_download_selection' => '选择中包含不属于该作品的文件，请重新选择。',
      'no_audio_format_available' => '该作品没有 MP3、WAV 或 FLAC 音频可选。',
      'invalid_remote_path' ||
      'invalid_remote_tree' => '作品文件树包含不安全或重复的路径，无法制定下载计划。',
      _ => error.message,
    };
  }

  String _downloadMessageFor(bridge.AppError error) {
    return _downloadFailureMessage(error.code, error.message);
  }

  String _downloadFailureMessage(String? code, String rawMessage) {
    return switch (code) {
      'invalid_download_settings' => '请先在设置中配置并保存有效的媒体库根目录和网络盘最终目录。',
      'work_root_exists' => '下载完成前目标 Work Root 已出现，未覆盖现有目录。请检查媒体库后重试。',
      'work_root_not_directory' => '目标 Work Root 同名位置是文件或其他非目录，无法覆盖下载。请移走后重试。',
      'work_root_missing' => '目标 Work Root 已不存在，无法覆盖下载。请重新检查媒体库。',
      'invalid_remote_path' ||
      'invalid_remote_tree' => '作品文件树包含不安全、重复或 Windows 不兼容的路径，下载已拒绝。',
      'empty_download_selection' => '该作品没有可下载的文件。',
      'download_in_progress' => '已有下载任务正在运行，请等待其结束。',
      'download_network_error' || 'download_read_error' => '下载网络连接失败，请检查网络后重试。',
      'download_http_error' => 'ASMR.one 拒绝或无法提供下载文件，请稍后重试。',
      'download_range_error' => '服务器未能按断点位置继续传输，请重试或清理暂存后重新下载。',
      'insufficient_disk_space' ||
      'disk_space_unavailable' => '磁盘剩余空间不足，无法开始下载。请清理空间后重试。',
      'download_stopping' => '下载正在停止，请稍后再继续。',
      'download_not_cleanable' => '当前状态不能清理暂存文件。',
      'staging_cleanup_failed' => '无法清理下载暂存文件，请检查目录权限。',
      'size_mismatch' => '下载文件大小与作品目录不一致，任务已停止。',
      'invalid_library_root' ||
      'invalid_finalize_directory' ||
      'different_volumes' => '媒体库根目录或网络盘最终目录无效，请重新保存设置。',
      'staging_unavailable' ||
      'staging_write_failed' => '无法写入应用临时目录，请检查程序目录权限和磁盘空间。',
      'finalize_unavailable' ||
      'finalize_failed' => '无法写入网络盘最终目录，请检查磁盘空间和目录权限。',
      'overlay_temporary_failed' ||
      'overlay_replace_failed' ||
      'overlay_parent_not_directory' ||
      'overlay_target_not_file' =>
        '无法安全替换目标文件，任务已停止；尚未替换的文件保持不变。请检查目标文件是否被占用或路径冲突。',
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
        message: error.message,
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
          message: '通知发送失败：$error',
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
    await _downloadEventsSubscription?.cancel();
    await _application?.shutdown();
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
    subtitleOnly: config.subtitleOnly,
    ageCategories: config.ageCategories,
    releaseFrom: config.releaseFrom,
    releaseTo: config.releaseTo,
    circles: config.circles,
    voiceActors: config.voiceActors,
    tags: config.tags,
    minRating: config.minRating,
    minSales: _nullableInt(config.minSales),
    exclusionRules: config.exclusionRules
        .map(
          (rule) => ExclusionRuleInputView(
            kind: _exclusionRuleKind(rule.kind),
            value: rule.value,
          ),
        )
        .toList(growable: false),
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
    subtitleOnly: config.subtitleOnly,
    ageCategories: config.ageCategories,
    releaseFrom: config.releaseFrom,
    releaseTo: config.releaseTo,
    circles: config.circles,
    voiceActors: config.voiceActors,
    tags: config.tags,
    minRating: config.minRating,
    minSales: config.minSales,
    exclusionRules: config.exclusionRules
        .map(
          (rule) => bridge.ExclusionRuleInput(
            kind: _bridgeExclusionRuleKind(rule.kind),
            value: rule.value,
          ),
        )
        .toList(growable: false),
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
    reason: item.reason,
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
  };
}

bridge.ExclusionRuleKind _bridgeExclusionRuleKind(ExclusionRuleKind kind) {
  return switch (kind) {
    ExclusionRuleKind.fileExtension => bridge.ExclusionRuleKind.fileExtension,
    ExclusionRuleKind.folderPrefix => bridge.ExclusionRuleKind.folderPrefix,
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
