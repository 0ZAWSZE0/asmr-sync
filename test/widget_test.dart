import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/desktop/desktop_ports.dart';
import 'package:asmr_sync/main.dart';
import 'package:asmr_sync/rules/automatic_sources_card.dart';

class FakeAppController extends AppController {
  FakeAppController(this._state);

  AppState _state;
  String? savedLibraryRoot;
  String? savedFinalizeDirectory;
  AutomaticScheduleConfig? savedAutomaticSchedule;
  AutomaticScheduleStatus? syncNowResult;
  int syncNowCalls = 0;
  int? savedMaxConcurrentWorks;
  int? savedFilesPerWork;
  int? savedTimeoutSeconds;
  int? savedSpeedLimit;
  int? savedMaxRetries;
  bool? savedAutoStartEnabled;
  bool? savedNotificationsEnabled;
  int? savedLogRetentionDays;
  List<LogEntry> logsResult = const [];
  int refreshLogsCalls = 0;
  LogLevel? lastLogQueryLevel;
  String? lastLogQueryKeyword;
  String? submittedName;
  String? submittedPassword;
  int logoutCalls = 0;
  ExclusionRuleKind? addedRuleKind;
  String? addedRuleValue;
  String? updatedRuleId;
  ExclusionRuleKind? updatedRuleKind;
  String? updatedRuleValue;
  String? deletedRuleId;
  AutomaticSourceConfig? savedAutomaticSource;
  AutomaticSourcePreview? automaticPreviewResult;
  int previewAutomaticSourcesCalls = 0;
  int refreshAutomaticCandidatesCalls = 0;
  int clearQueuesCalls = 0;
  String? deletedPendingCandidateQueueId;
  String? downloadedAutomaticCandidateQueueId;
  String? pausedDownloadTaskId;
  String? resumedDownloadTaskId;
  String? retriedDownloadTaskId;
  String? cancelledDownloadTaskId;
  String? cleanedDownloadTaskId;
  List<PlaylistOption> playlistOptionsResult = const [];
  List<PlaylistSourceConfig>? savedPlaylistSources;
  SavedSearchRuleInput? createdSavedSearchRule;
  String? updatedSavedSearchRuleId;
  SavedSearchRuleInput? updatedSavedSearchRule;
  String? toggledSavedSearchRuleId;
  bool? toggledSavedSearchRuleEnabled;
  String? deletedSavedSearchRuleId;

  @override
  AppState get state => _state;

  @override
  Future<void> initialize() async {}

  @override
  void setLibraryRootDraft(String value) {
    _state = _state.copyWith(libraryRoot: value);
    notifyListeners();
  }

  @override
  void setFinalizeDirectoryDraft(String value) {
    _state = _state.copyWith(finalizeDirectory: value);
    notifyListeners();
  }

  @override
  void setMaxConcurrentWorksDraft(String value) {
    _state = _state.copyWith(maxConcurrentWorks: int.tryParse(value));
    notifyListeners();
  }

  @override
  void setFilesPerWorkDraft(String value) {
    _state = _state.copyWith(filesPerWork: int.tryParse(value));
    notifyListeners();
  }

  @override
  void setTimeoutSecondsDraft(String value) {
    _state = _state.copyWith(timeoutSeconds: int.tryParse(value));
    notifyListeners();
  }

  @override
  void setSpeedLimitBytesPerSecondDraft(String value) {
    _state = _state.copyWith(speedLimitBytesPerSecond: int.tryParse(value));
    notifyListeners();
  }

  @override
  void setMaxRetriesDraft(String value) {
    _state = _state.copyWith(maxRetries: int.tryParse(value));
    notifyListeners();
  }

  @override
  void setAutoStartEnabledDraft(bool value) {
    _state = _state.copyWith(autoStartEnabled: value);
    notifyListeners();
  }

  @override
  void setNotificationsEnabledDraft(bool value) {
    _state = _state.copyWith(notificationsEnabled: value);
    notifyListeners();
  }

  @override
  void setLogRetentionDaysDraft(int value) {
    _state = _state.copyWith(logRetentionDays: value);
    notifyListeners();
  }

  @override
  void setLogLevelFilterDraft(LogLevel? value) {
    _state = _state.copyWith(
      logLevelFilter: value,
      clearLogLevelFilter: value == null,
    );
    notifyListeners();
  }

  @override
  void setLogKeywordDraft(String value) {
    _state = _state.copyWith(logKeyword: value);
    notifyListeners();
  }

  @override
  Future<void> refreshLogs({bool reset = true}) async {
    refreshLogsCalls++;
    lastLogQueryLevel = _state.logLevelFilter;
    lastLogQueryKeyword = _state.logKeyword;
    _state = _state.copyWith(
      logs: logsResult,
      clearLogsNextCursor: true,
      clearLogsError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> loadMoreLogs() async {}

  @override
  void setAutomaticScheduleEnabledDraft(bool value) {
    _setScheduleConfig(
      _state.automaticScheduleStatus.config.copyWith(enabled: value),
    );
  }

  @override
  void setAutomaticScheduleTimeDraft(String value) {
    _setScheduleConfig(
      _state.automaticScheduleStatus.config.copyWith(timeOfDay: value),
    );
  }

  @override
  void setAutomaticScheduleTimezoneDraft(String value) {
    _setScheduleConfig(
      _state.automaticScheduleStatus.config.copyWith(timezone: value),
    );
  }

  @override
  void setAutomaticScheduleMaxWorksDraft(String value) {
    final parsed = int.tryParse(value);
    if (parsed != null) {
      _setScheduleConfig(
        _state.automaticScheduleStatus.config.copyWith(
          maxNewWorksPerDay: parsed,
        ),
      );
    }
  }

  @override
  void setAutomaticScheduleMaxGigabytesDraft(String value) {
    final parsed = double.tryParse(value.replaceAll(',', '.'));
    if (parsed != null) {
      _setScheduleConfig(
        _state.automaticScheduleStatus.config.copyWith(
          maxDownloadBytesPerDay: (parsed * 1024 * 1024 * 1024).round(),
        ),
      );
    }
  }

  void _setScheduleConfig(AutomaticScheduleConfig config) {
    _state = _state.copyWith(
      automaticScheduleStatus: AutomaticScheduleStatus(
        config: config,
        nextRunAtEpochSeconds:
            _state.automaticScheduleStatus.nextRunAtEpochSeconds,
        lastRun: _state.automaticScheduleStatus.lastRun,
        usage: _state.automaticScheduleStatus.usage,
      ),
    );
    notifyListeners();
  }

  @override
  Future<void> saveAutomaticSchedule() async {
    final config = _state.automaticScheduleStatus.config;
    savedAutomaticSchedule = config;
    _state = _state.copyWith(
      automaticScheduleStatus: AutomaticScheduleStatus(
        config: config,
        nextRunAtEpochSeconds:
            _state.automaticScheduleStatus.nextRunAtEpochSeconds,
        lastRun: _state.automaticScheduleStatus.lastRun,
        usage: _state.automaticScheduleStatus.usage,
      ),
      notice: '自动同步设置已保存',
      clearAutomaticScheduleError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> syncNow() async {
    syncNowCalls++;
    _state = _state.copyWith(
      automaticScheduleStatus: syncNowResult ?? _state.automaticScheduleStatus,
      automaticSyncRunning: false,
      clearAutomaticScheduleError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> saveSettings() async {
    savedLibraryRoot = _state.libraryRoot;
    savedFinalizeDirectory = _state.finalizeDirectory;
    savedMaxConcurrentWorks = _state.maxConcurrentWorks;
    savedFilesPerWork = _state.filesPerWork;
    savedTimeoutSeconds = _state.timeoutSeconds;
    savedSpeedLimit = _state.speedLimitBytesPerSecond;
    savedMaxRetries = _state.maxRetries;
    savedAutoStartEnabled = _state.autoStartEnabled;
    savedNotificationsEnabled = _state.notificationsEnabled;
    savedLogRetentionDays = _state.logRetentionDays;
    _state = _state.copyWith(notice: '设置已保存');
    notifyListeners();
  }

  @override
  Future<void> login({required String name, required String password}) async {
    submittedName = name;
    submittedPassword = password;
    _state = _state.copyWith(
      accountStatus: AccountStatus.authenticated,
      accountUserName: name,
      clearMessages: true,
    );
    notifyListeners();
  }

  @override
  Future<void> logout() async {
    logoutCalls++;
    _state = _state.copyWith(
      accountStatus: AccountStatus.loggedOut,
      clearAccountUserName: true,
      clearMessages: true,
    );
    notifyListeners();
  }

  @override
  void setDiscoveryQueryDraft(String value) {
    _state = _state.copyWith(discoveryQuery: value);
    notifyListeners();
  }

  @override
  Future<void> submitDiscovery() async {}

  @override
  Future<void> openWorkResult(String workId) async {}

  @override
  void closeWorkDetail() {}

  @override
  Future<void> startSelectedWorkDownload() async {}

  @override
  Future<void> pauseDownload(String taskId) async {
    pausedDownloadTaskId = taskId;
  }

  @override
  Future<void> resumeDownload(String taskId) async {
    resumedDownloadTaskId = taskId;
  }

  @override
  Future<void> restartDownload(String taskId) async {
    retriedDownloadTaskId = taskId;
  }

  @override
  Future<void> cancelDownload(String taskId) async {
    cancelledDownloadTaskId = taskId;
  }

  @override
  Future<void> cleanupDownloadStaging(String taskId) async {
    cleanedDownloadTaskId = taskId;
  }

  @override
  Future<void> cancelActiveDownload() async {}

  @override
  Future<void> addExclusionRule({
    required ExclusionRuleKind kind,
    required String value,
  }) async {
    addedRuleKind = kind;
    addedRuleValue = value;
    _state = _state.copyWith(
      exclusionRules: [
        ..._state.exclusionRules,
        ExclusionRuleView(
          id: '${_state.exclusionRules.length + 1}',
          kind: kind,
          value: value.trim().replaceFirst(RegExp(r'^\.+'), '').toLowerCase(),
        ),
      ],
    );
    notifyListeners();
  }

  @override
  Future<void> updateExclusionRule({
    required String id,
    required ExclusionRuleKind kind,
    required String value,
  }) async {
    updatedRuleId = id;
    updatedRuleKind = kind;
    updatedRuleValue = value;
    _state = _state.copyWith(
      exclusionRules: [
        for (final rule in _state.exclusionRules)
          if (rule.id == id)
            ExclusionRuleView(
              id: id,
              kind: kind,
              value: value
                  .trim()
                  .replaceFirst(RegExp(r'^\.+'), '')
                  .toLowerCase(),
            )
          else
            rule,
      ],
    );
    notifyListeners();
  }

  @override
  Future<void> deleteExclusionRule(String id) async {
    deletedRuleId = id;
    _state = _state.copyWith(
      exclusionRules: _state.exclusionRules
          .where((rule) => rule.id != id)
          .toList(growable: false),
    );
    notifyListeners();
  }

  @override
  Future<void> saveAutomaticSource(AutomaticSourceConfig config) async {
    savedAutomaticSource = config;
    _state = _state.copyWith(
      automaticSources: [
        for (final source in _state.automaticSources)
          if (source.kind == config.kind) config else source,
        if (!_state.automaticSources.any(
          (source) => source.kind == config.kind,
        ))
          config,
      ],
    );
    notifyListeners();
  }

  @override
  Future<void> previewAutomaticSources() async {
    previewAutomaticSourcesCalls++;
    final preview = automaticPreviewResult;
    if (preview != null) {
      _state = _state.copyWith(automaticPreview: preview);
      notifyListeners();
    }
  }

  @override
  Future<void> refreshAutomaticCandidates() async {
    refreshAutomaticCandidatesCalls++;
    notifyListeners();
  }

  @override
  Future<void> clearQueues() async {
    clearQueuesCalls++;
    _state = _state.copyWith(
      downloadTasks: const <DownloadTaskView>[],
      clearDownloadTask: true,
      automaticCandidateQueue: const <AutomaticCandidateQueueItem>[],
      automaticCandidateSkipped: const <AutomaticCandidateSkip>[],
      automaticCandidateSources: const <AutomaticSourceResult>[],
      queuesClearing: false,
      clearAutomaticCandidateError: true,
      clearDownloadError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> deletePendingCandidate(String queueId) async {
    deletedPendingCandidateQueueId = queueId;
    _state = _state.copyWith(
      automaticCandidateQueue: _state.automaticCandidateQueue
          .where((item) => '${item.queueId}' != queueId)
          .toList(growable: false),
    );
    notifyListeners();
  }

  @override
  Future<void> downloadAutomaticCandidate(String queueId) async {
    downloadedAutomaticCandidateQueueId = queueId;
    _state = _state.copyWith(
      automaticCandidateQueue: [
        for (final item in _state.automaticCandidateQueue)
          if ('${item.queueId}' == queueId)
            item.copyWith(
              status: AutomaticCandidateQueueStatus.active,
              taskId: 'automatic-task-$queueId',
            )
          else
            item,
      ],
      downloadTask: DownloadTaskView(
        taskId: 'automatic-task-$queueId',
        workId: 'RJ01700555',
        state: DownloadTaskState.downloading,
        currentFilePath: 'track.mp3',
        completedFiles: 0,
        totalFiles: 1,
        transferredBytes: 512,
        totalBytes: 1024,
        currentFileBytes: 512,
        currentFileSizeBytes: 1024,
        activeFiles: 1,
        retryAttempt: 0,
        maxRetries: 3,
        stagingPath: r'D:\ASMR Sync\temp\RJ01700555',
      ),
    );
    notifyListeners();
  }

  @override
  Future<void> loadPlaylists() async {
    _state = _state.copyWith(
      playlistOptions: playlistOptionsResult,
      clearPlaylistOptionsError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> savePlaylistSources(List<PlaylistSourceConfig> sources) async {
    savedPlaylistSources = sources;
    _state = _state.copyWith(
      playlistSources: sources,
      clearPlaylistSourcesError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> createSavedSearchRule(SavedSearchRuleInput input) async {
    createdSavedSearchRule = input;
    final rule = SavedSearchRule(
      id: '${_state.savedSearchRules.length + 1}',
      name: input.name,
      enabled: input.enabled,
      keywords: input.keywords,
      topN: input.topN,
      pageStart: input.pageStart,
      pageEnd: input.pageEnd,
      filters: input.filters,
    );
    _state = _state.copyWith(
      savedSearchRules: [..._state.savedSearchRules, rule],
      clearSavedSearchRulesError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> updateSavedSearchRule(
    String id,
    SavedSearchRuleInput input,
  ) async {
    updatedSavedSearchRuleId = id;
    updatedSavedSearchRule = input;
    _state = _state.copyWith(
      savedSearchRules: [
        for (final rule in _state.savedSearchRules)
          if (rule.id == id)
            SavedSearchRule(
              id: id,
              name: input.name,
              enabled: input.enabled,
              keywords: input.keywords,
              topN: input.topN,
              pageStart: input.pageStart,
              pageEnd: input.pageEnd,
              filters: input.filters,
            )
          else
            rule,
      ],
      clearSavedSearchRulesError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> setSavedSearchRuleEnabled(String id, bool enabled) async {
    toggledSavedSearchRuleId = id;
    toggledSavedSearchRuleEnabled = enabled;
    _state = _state.copyWith(
      savedSearchRules: [
        for (final rule in _state.savedSearchRules)
          if (rule.id == id)
            SavedSearchRule(
              id: rule.id,
              name: rule.name,
              enabled: enabled,
              keywords: rule.keywords,
              topN: rule.topN,
              pageStart: rule.pageStart,
              pageEnd: rule.pageEnd,
              filters: rule.filters,
            )
          else
            rule,
      ],
      clearSavedSearchRulesError: true,
    );
    notifyListeners();
  }

  @override
  Future<void> deleteSavedSearchRule(String id) async {
    deletedSavedSearchRuleId = id;
    _state = _state.copyWith(
      savedSearchRules: _state.savedSearchRules
          .where((rule) => rule.id != id)
          .toList(growable: false),
      clearSavedSearchRulesError: true,
    );
    notifyListeners();
  }
}

DownloadTaskView downloadTaskFixture({
  required String taskId,
  required String workId,
  required DownloadTaskState state,
  int transferredBytes = 0,
  int totalBytes = 4096,
  int speedBytesPerSecond = 0,
  String? errorCode,
  String? errorMessage,
  String? stagingPath,
}) {
  return DownloadTaskView(
    taskId: taskId,
    workId: workId,
    state: state,
    currentFilePath: state == DownloadTaskState.downloading
        ? 'disc/track.mp3'
        : null,
    completedFiles: 0,
    totalFiles: 2,
    transferredBytes: transferredBytes,
    totalBytes: totalBytes,
    currentFileBytes: transferredBytes,
    currentFileSizeBytes: totalBytes,
    activeFiles: state == DownloadTaskState.downloading ? 1 : 0,
    retryAttempt: 0,
    maxRetries: 3,
    speedBytesPerSecond: speedBytesPerSecond,
    errorCode: errorCode,
    errorMessage: errorMessage,
    stagingPath: stagingPath,
  );
}

void main() {
  testWidgets('desktop typography uses a readable Chinese UI font and size', (
    tester,
  ) async {
    final controller = FakeAppController(const AppState(initialized: true));
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme?.textTheme.bodySmall?.fontFamily, 'Microsoft YaHei UI');
    expect(
      app.theme?.textTheme.bodySmall?.fontFamilyFallback,
      contains('Microsoft YaHei'),
    );
    expect(app.theme?.visualDensity, VisualDensity.compact);
    expect(app.theme?.textTheme.bodySmall?.fontSize, greaterThanOrEqualTo(13));
    expect(app.theme?.textTheme.bodyMedium?.fontSize, greaterThanOrEqualTo(15));
    expect(
      app.theme?.textTheme.labelMedium?.fontSize,
      greaterThanOrEqualTo(13),
    );
  });

  testWidgets('home is the default page and summarizes operational work', (
    tester,
  ) async {
    final candidate = AutomaticCandidate(
      source: AutomaticSourceKind.popular,
      sourceRank: 0,
      workId: 'RJ01000001',
      title: '今日候选作品',
      circle: 'Fixture circle',
      coverUrl: '',
      hasSubtitle: true,
      tags: [],
      voiceActors: [],
      status: AutomaticCandidateStatus.included,
      filterReasons: [],
      excludedFiles: [],
      estimatedSizeBytes: 4096,
      sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
    );
    final previewCandidate = AutomaticCandidate(
      source: AutomaticSourceKind.popular,
      sourceRank: 1,
      workId: 'RJ01000005',
      title: '仅计入今日候选',
      circle: 'Fixture circle',
      coverUrl: '',
      hasSubtitle: true,
      tags: [],
      voiceActors: [],
      status: AutomaticCandidateStatus.included,
      filterReasons: [],
      excludedFiles: [],
      estimatedSizeBytes: 2048,
      sizeBasis: CandidateSizeBasis.plannedSelection,
    );
    final controller = FakeAppController(
      AppState(
        initialized: true,
        automaticPreview: AutomaticSourcePreview(
          candidates: [previewCandidate],
          sources: const [],
          accountStatus: AccountStatus.loggedOut,
          accountUserName: null,
        ),
        automaticCandidateQueue: [
          AutomaticCandidateQueueItem(
            queueId: 1,
            candidate: candidate,
            status: AutomaticCandidateQueueStatus.pending,
            plannedPaths: const ['track.mp3'],
            plannedCount: 1,
            plannedSizeBytes: 4096,
          ),
        ],
        downloadTasks: [
          downloadTaskFixture(
            taskId: 'queued-1',
            workId: 'RJ01000002',
            state: DownloadTaskState.queued,
          ),
          downloadTaskFixture(
            taskId: 'active-1',
            workId: 'RJ01000003',
            state: DownloadTaskState.downloading,
            transferredBytes: 1024,
            speedBytesPerSecond: 2048,
          ),
          downloadTaskFixture(
            taskId: 'failed-1',
            workId: 'RJ01000004',
            state: DownloadTaskState.failed,
            errorCode: 'download_http_error',
            errorMessage: '下载失败。',
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();

    expect(find.byKey(const Key('homePage')), findsOneWidget);
    expect(find.text('今日候选'), findsWidgets);
    expect(find.text('待处理'), findsWidgets);
    expect(find.text('活动任务'), findsWidgets);
    expect(find.text('失败任务'), findsWidgets);
    expect(find.byKey(const Key('homeTodayCandidates')), findsOneWidget);
    expect(find.byKey(const Key('homePendingTasks')), findsOneWidget);
    expect(find.byKey(const Key('homeActiveTasks')), findsOneWidget);
    expect(find.byKey(const Key('homeFailedTasks')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('homeTodayCandidatesValue')))
          .data,
      '1',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('homePendingTasksValue'))).data,
      '2',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('homeActiveTasksValue'))).data,
      '1',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('homeFailedTasksValue'))).data,
      '1',
    );
    expect(find.textContaining('RJ01000001'), findsWidgets);
    expect(find.textContaining('RJ01000002'), findsWidgets);
    expect(find.textContaining('RJ01000003'), findsWidgets);
    expect(find.textContaining('RJ01000004'), findsWidgets);
  });

  testWidgets('downloads page exposes queue speed progress and task controls', (
    tester,
  ) async {
    final controller = FakeAppController(
      AppState(
        initialized: true,
        downloadTasks: [
          downloadTaskFixture(
            taskId: 'active-1',
            workId: 'RJ01000010',
            state: DownloadTaskState.downloading,
            transferredBytes: 2048,
            totalBytes: 4096,
            speedBytesPerSecond: 2048,
          ),
          downloadTaskFixture(
            taskId: 'paused-1',
            workId: 'RJ01000011',
            state: DownloadTaskState.paused,
            stagingPath: r'D:\ASMR Sync\temp\RJ01000011',
          ),
          downloadTaskFixture(
            taskId: 'failed-1',
            workId: 'RJ01000012',
            state: DownloadTaskState.failed,
            errorCode: 'download_http_error',
            errorMessage: '下载失败，已保留暂存文件。',
            stagingPath: r'D:\ASMR Sync\temp\RJ01000012',
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('下载'));
    await tester.pump();

    expect(find.byKey(const Key('downloadQueue')), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-active-1')), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-paused-1')), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-failed-1')), findsOneWidget);
    expect(find.textContaining('2.00 KB/s'), findsOneWidget);
    expect(
      find.byKey(const Key('downloadTaskProgress-active-1')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('pauseDownloadTask-active-1')), findsOneWidget);
    expect(
      find.byKey(const Key('cancelDownloadTask-active-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('resumeDownloadTask-paused-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('cleanupDownloadTask-paused-1')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('retryDownloadTask-failed-1')), findsOneWidget);
    expect(
      find.byKey(const Key('cleanupDownloadTask-failed-1')),
      findsOneWidget,
    );

    final pauseButton = find.byKey(const Key('pauseDownloadTask-active-1'));
    await tester.ensureVisible(pauseButton);
    await tester.tap(pauseButton);
    final resumeButton = find.byKey(const Key('resumeDownloadTask-paused-1'));
    await tester.ensureVisible(resumeButton);
    await tester.tap(resumeButton);
    final retryButton = find.byKey(const Key('retryDownloadTask-failed-1'));
    await tester.ensureVisible(retryButton);
    await tester.tap(retryButton);
    await tester.pump();

    expect(controller.pausedDownloadTaskId, 'active-1');
    expect(controller.resumedDownloadTaskId, 'paused-1');
    expect(controller.retriedDownloadTaskId, 'failed-1');
  });

  testWidgets('download queue paginates tasks ten per page', (tester) async {
    final tasks = List<DownloadTaskView>.generate(
      12,
      (index) => downloadTaskFixture(
        taskId: 'task-${(index + 1).toString().padLeft(2, '0')}',
        workId: 'RJ0100${(index + 100).toString().padLeft(4, '0')}',
        state: DownloadTaskState.queued,
      ),
    );
    final controller = FakeAppController(
      AppState(initialized: true, downloadTasks: tasks),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('下载'));
    await tester.pump();

    expect(find.text('第 1 / 2 页 · 共 12 个任务'), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-task-01')), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-task-10')), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-task-11')), findsNothing);
    expect(find.byKey(const Key('downloadTask-task-12')), findsNothing);

    final nextButton = find.byKey(const Key('downloadQueueNextPageButton'));
    await tester.ensureVisible(nextButton);
    await tester.tap(nextButton);
    await tester.pumpAndSettle();

    expect(find.text('第 2 / 2 页 · 共 12 个任务'), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-task-01')), findsNothing);
    expect(find.byKey(const Key('downloadTask-task-11')), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-task-12')), findsOneWidget);
  });

  testWidgets(
    'automatic candidate queue shows open work and paginates pending candidates',
    (tester) async {
      AutomaticCandidate candidate(int index) {
        return AutomaticCandidate(
          source: AutomaticSourceKind.popular,
          sourceKey: 'popular',
          sourceLabel: '热门',
          sourceRank: index,
          workId: 'RJ02${index.toString().padLeft(6, '0')}',
          title: '分页候选 $index',
          circle: 'Fixture circle',
          coverUrl: '',
          hasSubtitle: true,
          tags: const [],
          voiceActors: const [],
          status: AutomaticCandidateStatus.included,
          filterReasons: const [],
          excludedFiles: const [],
          estimatedSizeBytes: 1024,
          sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
        );
      }

      AutomaticCandidateQueueItem item(
        int queueId,
        AutomaticCandidateQueueStatus status,
      ) {
        return AutomaticCandidateQueueItem(
          queueId: queueId,
          candidate: candidate(queueId),
          status: status,
          plannedPaths: const ['track.mp3'],
          plannedCount: 1,
          plannedSizeBytes: 1024,
        );
      }

      final queue = <AutomaticCandidateQueueItem>[
        item(100, AutomaticCandidateQueueStatus.completed),
        for (var index = 1; index <= 12; index++)
          item(index, AutomaticCandidateQueueStatus.pending),
        item(101, AutomaticCandidateQueueStatus.failed),
        item(102, AutomaticCandidateQueueStatus.skipped),
      ];
      final controller = FakeAppController(
        AppState(initialized: true, automaticCandidateQueue: queue),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('下载'));
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('downloadsSubPageSwitch')),
          matching: find.textContaining('自动候选'),
        ),
      );
      await tester.pump();

      expect(find.text('候选队列（12）'), findsOneWidget);
      expect(find.text('历史记录（3）'), findsOneWidget);
      expect(find.text('第 1 / 2 页 · 共 12 个候选'), findsOneWidget);
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-10')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-11')),
        findsNothing,
      );
      expect(find.byKey(const Key('pendingCandidate-100')), findsNothing);

      final nextButton = find.byKey(const Key('candidateQueueNextPageButton'));
      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();

      expect(find.text('第 2 / 2 页 · 共 12 个候选'), findsOneWidget);
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-11')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-12')),
        findsOneWidget,
      );

      final historyExpansion = find.byKey(
        const Key('candidateHistoryExpansion'),
      );
      await tester.ensureVisible(historyExpansion);
      await tester.tap(historyExpansion);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('pendingCandidate-100')), findsOneWidget);
      expect(find.byKey(const Key('pendingCandidate-101')), findsOneWidget);
      expect(find.byKey(const Key('pendingCandidate-102')), findsOneWidget);
    },
  );

  testWidgets('download task errors never render raw upstream English', (
    tester,
  ) async {
    final controller = FakeAppController(
      AppState(
        initialized: true,
        downloadTasks: [
          downloadTaskFixture(
            taskId: 'unknown-error',
            workId: 'RJ01000013',
            state: DownloadTaskState.failed,
            errorCode: 'unknown_download_failure',
            errorMessage: 'HTTP 403 for disc/track.mp3',
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('下载'));
    await tester.pump();

    expect(find.text('操作失败，请稍后重试。'), findsWidgets);
    expect(find.textContaining('unknown_download_failure'), findsNothing);
    expect(find.textContaining('HTTP 403'), findsNothing);
    expect(find.textContaining('disc/track.mp3'), findsNothing);
  });

  testWidgets('preview source and skip messages use Chinese fallbacks', (
    tester,
  ) async {
    const candidate = AutomaticCandidate(
      source: AutomaticSourceKind.popular,
      sourceKey: 'popular',
      sourceLabel: '热门',
      sourceRank: 1,
      workId: 'RJ01000020',
      title: 'English fallback candidate',
      circle: 'Fixture circle',
      coverUrl: '',
      hasSubtitle: true,
      tags: [],
      voiceActors: [],
      status: AutomaticCandidateStatus.included,
      filterReasons: [],
      excludedFiles: [],
      sizeBasis: CandidateSizeBasis.unavailable,
    );
    const preview = AutomaticSourcePreview(
      candidates: [],
      skipped: [
        AutomaticCandidateSkip(
          candidate: candidate,
          kind: AutomaticCandidateSkipKind.planningUnavailable,
          reason: 'remote tree request failed with HTTP 503',
        ),
      ],
      sources: [
        AutomaticSourceResult(
          kind: AutomaticSourceKind.popular,
          sourceKey: 'popular',
          sourceLabel: '热门',
          state: AutomaticSourcePreviewState.unavailable,
          errorCode: 'asmr_one_unavailable',
          message: 'connection refused by upstream',
          candidateCount: 1,
        ),
      ],
      accountStatus: AccountStatus.loggedOut,
      accountUserName: null,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AutomaticCandidatePreview(preview: preview),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('asmr_one_unavailable'), findsNothing);
    expect(find.textContaining('热门来源暂不可用'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsNothing);
    expect(find.textContaining('connection refused'), findsNothing);
    expect(find.textContaining('规划失败'), findsNothing);

    await tester.tap(find.textContaining('已排除 / 跳过'));
    await tester.pumpAndSettle();

    expect(find.textContaining('规划失败'), findsWidgets);
  });

  testWidgets('user can add, edit, and delete global exclusion rules', (
    tester,
  ) async {
    final controller = FakeAppController(
      const AppState(
        initialized: true,
        exclusionRules: [
          ExclusionRuleView(
            id: '1',
            kind: ExclusionRuleKind.fileExtension,
            value: 'txt',
          ),
          ExclusionRuleView(
            id: '2',
            kind: ExclusionRuleKind.folderPrefix,
            value: 'extras',
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('规则'));
    await tester.pump();

    expect(find.text('全局排除规则'), findsOneWidget);
    expect(find.text('.txt'), findsOneWidget);
    expect(find.text('extras/'), findsOneWidget);

    await tester.tap(find.byKey(const Key('addExclusionRuleButton')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('exclusionRuleValueField')),
      '.VTT',
    );
    await tester.tap(find.byKey(const Key('saveExclusionRuleButton')));
    await tester.pumpAndSettle();
    expect(controller.addedRuleKind, ExclusionRuleKind.fileExtension);
    expect(controller.addedRuleValue, '.VTT');
    expect(find.text('.vtt'), findsOneWidget);

    await tester.tap(find.byKey(const Key('editExclusionRule-1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('exclusionRuleValueField')),
      '.FLAC',
    );
    await tester.tap(find.byKey(const Key('saveExclusionRuleButton')));
    await tester.pumpAndSettle();
    expect(controller.updatedRuleId, '1');
    expect(controller.updatedRuleKind, ExclusionRuleKind.fileExtension);
    expect(controller.updatedRuleValue, '.FLAC');

    await tester.tap(find.byKey(const Key('deleteExclusionRule-2')));
    await tester.pumpAndSettle();
    expect(controller.deletedRuleId, '2');
    expect(find.text('extras/'), findsNothing);
  });

  testWidgets('rules page configures popular source and previews candidates', (
    tester,
  ) async {
    const popular = AutomaticSourceConfig(
      kind: AutomaticSourceKind.popular,
      enabled: true,
      topN: 100,
      pageStart: 1,
      pageEnd: 1,
      filters: AutomaticSourceFilterConfig(
        subtitleOnly: true,
        releaseFrom: '2026-01-01',
        releaseTo: '2026-12-31',
        circles: ['Fixture circle'],
        voiceActors: ['Fixture VA'],
        tags: ['Fixture tag'],
        minRating: 4.5,
        minSales: 1000,
      ),
    );
    const recommended = AutomaticSourceConfig(
      kind: AutomaticSourceKind.recommended,
      enabled: false,
      topN: 100,
      pageStart: 1,
      pageEnd: 1,
      filters: AutomaticSourceFilterConfig(subtitleOnly: true),
    );
    final controller =
        FakeAppController(
            const AppState(
              initialized: true,
              automaticSources: [popular, recommended],
            ),
          )
          ..automaticPreviewResult = const AutomaticSourcePreview(
            candidates: [
              AutomaticCandidate(
                source: AutomaticSourceKind.popular,
                sourceRank: 1,
                workId: 'RJ01700554',
                title: '候选预览作品',
                circle: 'Fixture circle',
                coverUrl: '',
                hasSubtitle: true,
                releaseDate: '2026-08-29',
                ageCategory: 'r15',
                downloadCount: 7960,
                rating: 4.87,
                tags: ['Fixture tag'],
                voiceActors: ['Fixture VA'],
                status: AutomaticCandidateStatus.filtered,
                filterReasons: [
                  CandidateFilterReasonView(
                    kind: CandidateFilterKind.sales,
                    message: '销量低于来源门槛。',
                  ),
                ],
                excludedFiles: [],
                sizeBasis: CandidateSizeBasis.unavailable,
              ),
            ],
            sources: [
              AutomaticSourceResult(
                kind: AutomaticSourceKind.popular,
                state: AutomaticSourcePreviewState.ready,
                candidateCount: 1,
              ),
              AutomaticSourceResult(
                kind: AutomaticSourceKind.recommended,
                state: AutomaticSourcePreviewState.loginRequired,
                message: '个性化推荐需要有效登录。',
                candidateCount: 0,
              ),
            ],
            accountStatus: AccountStatus.loggedOut,
            accountUserName: null,
          );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('规则'));
    await tester.pump();
    await tester.tap(find.text('热门与推荐'));
    await tester.pump();

    final sourceCard = find.byKey(const Key('automaticSourcesCard'));
    await tester.ensureVisible(sourceCard);
    await tester.pump();
    expect(find.text('热门与推荐来源'), findsOneWidget);
    expect(find.byKey(const Key('automaticTopNField')), findsOneWidget);
    expect(find.byKey(const Key('automaticPageStartField')), findsOneWidget);
    expect(find.byKey(const Key('automaticPageEndField')), findsOneWidget);
    expect(find.byKey(const Key('automaticSubtitleSwitch')), findsOneWidget);
    expect(
      find.byKey(const Key('addSourceExclusionRuleButton')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('automaticSourceEnabledSwitch')));
    await tester.pump();
    expect(controller.savedAutomaticSource?.enabled, isFalse);

    final previewButton = find.byKey(
      const Key('previewAutomaticSourcesButton'),
    );
    await tester.ensureVisible(previewButton);
    await tester.tap(previewButton);
    await tester.pump();

    expect(controller.previewAutomaticSourcesCalls, 1);
    expect(find.text('RJ01700554'), findsOneWidget);
    expect(find.text('候选预览作品'), findsOneWidget);
    expect(find.text('销量低于来源门槛。'), findsOneWidget);
    expect(find.text('预计下载大小暂不可用'), findsOneWidget);
    expect(find.text('个性化推荐需要有效登录。'), findsOneWidget);
    expect(find.byKey(const Key('candidateDownloadButton')), findsNothing);
  });

  testWidgets('rules page configures the dedicated all works source', (
    tester,
  ) async {
    const allWorks = AutomaticSourceConfig(
      kind: AutomaticSourceKind.allWorks,
      enabled: false,
      topN: 100,
      pageStart: 1,
      pageEnd: 1,
      filters: AutomaticSourceFilterConfig(subtitleOnly: true),
    );
    final controller = FakeAppController(
      const AppState(initialized: true, automaticSources: [allWorks]),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('规则'));
    await tester.pump();
    expect(find.text('全部作品'), findsOneWidget);

    await tester.tap(find.text('全部作品'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('allWorksAutomaticSourcesCard')),
      findsOneWidget,
    );
    expect(find.text('全部作品自动下载规则'), findsOneWidget);
    expect(find.byKey(const Key('allWorksSourceMode')), findsOneWidget);
    expect(find.byKey(const Key('automaticSourceKindSelector')), findsNothing);
    expect(find.byKey(const Key('automaticTopNField')), findsOneWidget);
    expect(find.byKey(const Key('automaticSubtitleSwitch')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('automaticTopNField')), '25');
    final saveButton = find.byKey(const Key('saveAutomaticSourceButton'));
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();

    expect(controller.savedAutomaticSource?.kind, AutomaticSourceKind.allWorks);
    expect(controller.savedAutomaticSource?.topN, 25);
  });

  testWidgets('user can review and save Library Root settings', (tester) async {
    final controller = FakeAppController(
      const AppState(initialized: true, libraryRoot: r'D:\Media\ASMR'),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('设置'));
    await tester.pump();

    expect(find.text('目录与账号'), findsOneWidget);
    expect(find.text('媒体库根目录'), findsOneWidget);
    expect(find.byKey(const Key('finalizeDirectoryField')), findsNothing);
    expect(find.text(r'D:\Media\ASMR'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('libraryRootField')),
      r'E:\Kikoeru',
    );
    final saveButton = find.byKey(const Key('saveSettingsButton'));
    await tester.ensureVisible(saveButton);
    await tester.pump();
    tester.widget<FilledButton>(saveButton).onPressed!();
    await tester.pump();

    expect(controller.savedLibraryRoot, r'E:\Kikoeru');
    expect(find.text('设置已保存'), findsOneWidget);
  });

  testWidgets('directory picker button populates Library Root field', (
    tester,
  ) async {
    final controller = FakeAppController(
      const AppState(initialized: true, libraryRoot: r'D:\Media\ASMR'),
    );
    addTearDown(controller.dispose);
    String? receivedInitial;

    await tester.pumpWidget(
      AsmrSyncApp(
        controller: controller,
        pickDirectory: (initial) async {
          receivedInitial = initial;
          return r'F:\Kikoeru\Picked';
        },
      ),
    );
    await tester.pump();
    await tester.tap(find.text('设置'));
    await tester.pump();

    await tester.tap(find.byKey(const Key('pickLibraryRootButton')));
    await tester.pump();

    expect(receivedInitial, r'D:\Media\ASMR');
    expect(find.text(r'F:\Kikoeru\Picked'), findsOneWidget);

    final saveButton = find.byKey(const Key('saveSettingsButton'));
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();
    expect(controller.savedLibraryRoot, r'F:\Kikoeru\Picked');
  });

  testWidgets('user can configure and save download resource limits', (
    tester,
  ) async {
    final controller = FakeAppController(const AppState(initialized: true));
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('设置'));
    await tester.pump();

    expect(find.text('下载资源限制'), findsOneWidget);
    expect(find.textContaining('默认同时下载 1 个作品'), findsOneWidget);
    expect(find.byKey(const Key('maxConcurrentWorksField')), findsOneWidget);
    expect(find.byKey(const Key('filesPerWorkField')), findsOneWidget);
    expect(find.byKey(const Key('downloadTimeoutField')), findsOneWidget);
    expect(find.byKey(const Key('speedLimitField')), findsOneWidget);
    expect(find.byKey(const Key('maxRetriesField')), findsOneWidget);

    final maxConcurrentField = find.byKey(const Key('maxConcurrentWorksField'));
    await tester.ensureVisible(maxConcurrentField);
    await tester.enterText(maxConcurrentField, '2');
    await tester.enterText(find.byKey(const Key('filesPerWorkField')), '3');
    await tester.enterText(find.byKey(const Key('downloadTimeoutField')), '45');
    await tester.enterText(find.byKey(const Key('speedLimitField')), '2');
    await tester.enterText(find.byKey(const Key('maxRetriesField')), '4');
    final saveButton = find.byKey(const Key('saveSettingsButton'));
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();

    expect(controller.savedMaxConcurrentWorks, 2);
    expect(controller.savedFilesPerWork, 3);
    expect(controller.savedTimeoutSeconds, 45);
    expect(controller.savedSpeedLimit, 2 * 1024 * 1024);
    expect(controller.savedMaxRetries, 4);
  });

  testWidgets('logged-out user can submit ASMR.one credentials', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = FakeAppController(const AppState(initialized: true));
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('设置'));
    await tester.pump();

    expect(find.text('ASMR.one 账号'), findsOneWidget);
    expect(find.text('未登录'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('accountNameField')), 'alice');
    await tester.enterText(
      find.byKey(const Key('accountPasswordField')),
      'correct horse battery staple',
    );
    final loginButton = find.byKey(const Key('loginButton'));
    await tester.ensureVisible(loginButton);
    await tester.pump();
    await tester.tap(loginButton);
    await tester.pump();

    expect(controller.submittedName, 'alice');
    expect(controller.submittedPassword, 'correct horse battery staple');
    expect(find.text('已登录：alice'), findsOneWidget);
    expect(find.byKey(const Key('logoutButton')), findsOneWidget);
    expect(find.byKey(const Key('accountPasswordField')), findsNothing);
  });

  testWidgets('authenticated user can log out', (tester) async {
    final controller = FakeAppController(
      const AppState(
        initialized: true,
        accountStatus: AccountStatus.authenticated,
        accountUserName: 'alice',
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('设置'));
    await tester.pump();

    expect(find.text('已登录：alice'), findsOneWidget);
    await tester.tap(find.byKey(const Key('logoutButton')));
    await tester.pump();

    expect(controller.logoutCalls, 1);
    expect(find.text('未登录'), findsOneWidget);
    expect(find.byKey(const Key('loginButton')), findsOneWidget);
  });

  testWidgets(
    'expired session is shown as login required with account errors',
    (tester) async {
      final controller = FakeAppController(
        const AppState(
          initialized: true,
          accountStatus: AccountStatus.loginExpired,
          accountError: '登录已失效，请重新登录。',
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('设置'));
      await tester.pump();

      expect(find.text('登录已失效，请重新登录。'), findsOneWidget);
      expect(find.byKey(const Key('accountNameField')), findsOneWidget);
      expect(find.byKey(const Key('accountPasswordField')), findsOneWidget);
      expect(find.byKey(const Key('loginButton')), findsOneWidget);
    },
  );

  testWidgets(
    'startup storage failure is shown instead of the settings shell',
    (tester) async {
      final controller = FakeAppController(
        const AppState(startupError: '无法启动 ASMR Sync：无法写入应用数据或临时目录。'),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();

      expect(find.text('应用无法启动'), findsOneWidget);
      expect(find.textContaining('无法写入应用数据或临时目录'), findsOneWidget);
      expect(find.byKey(const Key('libraryRootField')), findsNothing);
    },
  );
  testWidgets(
    'rules page has usable logged-out and empty playlist saved-search states',
    (tester) async {
      final controller = FakeAppController(const AppState(initialized: true));
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('规则'));
      await tester.pump();
      await tester.tap(find.text('播放列表与搜索'));
      await tester.pump();

      final card = find.byKey(const Key('playlistSavedSearchCard'));
      await tester.ensureVisible(card);
      await tester.pump();
      expect(find.text('播放列表与保存搜索'), findsOneWidget);
      expect(find.textContaining('登录后可加载账号可见'), findsOneWidget);
      expect(find.byKey(const Key('emptyPlaylistSources')), findsOneWidget);
      expect(find.byKey(const Key('emptySavedSearchRules')), findsOneWidget);
      expect(
        find.byKey(const Key('previewPlaylistSavedSearchButton')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'user selects playlists with per-source max pages and manages saved searches',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const marked = PlaylistOption(
        playlistId: '00000000-0000-0000-0000-000000000001',
        name: '__SYS_PLAYLIST_MARKED',
        isSystem: true,
      );
      const normal = PlaylistOption(
        playlistId: '00000000-0000-0000-0000-000000000002',
        name: 'Fixture playlist',
        isSystem: false,
      );
      const existingRule = SavedSearchRule(
        id: '7',
        name: '社团新作',
        enabled: true,
        keywords: ['耳舐め'],
        topN: 20,
        pageStart: 1,
        pageEnd: 2,
        filters: AutomaticSourceFilterConfig(
          circles: ['HONEY NOIR'],
          voiceActors: ['Fixture VA'],
          tags: ['耳舐め'],
        ),
      );
      final controller = FakeAppController(
        const AppState(
          initialized: true,
          accountStatus: AccountStatus.authenticated,
          accountUserName: 'alice',
          savedSearchRules: [existingRule],
        ),
      )..playlistOptionsResult = const [marked, normal];
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('规则'));
      await tester.pump();
      await tester.tap(find.text('播放列表与搜索'));
      await tester.pump();

      final card = find.byKey(const Key('playlistSavedSearchCard'));
      await tester.ensureVisible(card);
      await tester.pump();
      await tester.tap(find.byKey(const Key('loadPlaylistsButton')));
      await tester.pumpAndSettle();

      expect(find.text('标记收藏（系统）'), findsOneWidget);
      expect(find.text('喜欢收藏（系统）'), findsNothing);
      await tester.tap(
        find.byKey(
          const Key('playlistOption-00000000-0000-0000-0000-000000000001'),
        ),
      );
      await tester.pump();
      final maxPages = find.byKey(
        const Key('playlistMaxPages-00000000-0000-0000-0000-000000000001'),
      );
      await tester.ensureVisible(maxPages);
      await tester.enterText(maxPages, '4');
      final playlistRules = find.byKey(
        const Key(
          'playlistExclusionRules-00000000-0000-0000-0000-000000000001',
        ),
      );
      await tester.ensureVisible(playlistRules);
      await tester.tap(playlistRules);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('playlistSourceExclusionRuleAddButton')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('playlistSourceExclusionRuleValueField')),
        'wav',
      );
      await tester.tap(
        find.byKey(const Key('playlistSourceExclusionRuleSaveButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('playlistSourceExclusionRuleDialogSaveButton')),
      );
      await tester.pumpAndSettle();
      final savePlaylists = find.byKey(const Key('savePlaylistSourcesButton'));
      await tester.ensureVisible(savePlaylists);
      await tester.tap(savePlaylists);
      await tester.pumpAndSettle();

      expect(controller.savedPlaylistSources, hasLength(1));
      expect(
        controller.savedPlaylistSources!.single.playlistId,
        marked.playlistId,
      );
      expect(controller.savedPlaylistSources!.single.maxPages, 4);
      expect(
        controller
            .savedPlaylistSources!
            .single
            .filters
            .exclusionRules
            .single
            .value,
        'wav',
      );
      expect(
        controller.savedPlaylistSources!.single.nameSnapshot,
        '__SYS_PLAYLIST_MARKED',
      );

      final enabledSwitch = find.byKey(const Key('savedSearchEnabled-7'));
      await tester.ensureVisible(enabledSwitch);
      await tester.tap(enabledSwitch);
      await tester.pumpAndSettle();
      expect(controller.toggledSavedSearchRuleId, '7');
      expect(controller.toggledSavedSearchRuleEnabled, isFalse);

      final editRule = find.byKey(const Key('editSavedSearchRule-7'));
      await tester.ensureVisible(editRule);
      await tester.tap(editRule);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('savedSearchNameField')),
        '编辑后的搜索',
      );
      final savedSearchAddRule = find.byKey(
        const Key('savedSearchExclusionRuleAddButton'),
      );
      await tester.ensureVisible(savedSearchAddRule);
      await tester.pump();
      await tester.tap(savedSearchAddRule);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('savedSearchExclusionRuleValueField')),
        'cover',
      );
      await tester.tap(
        find.byKey(const Key('savedSearchExclusionRuleSaveButton')),
      );
      await tester.pumpAndSettle();
      final saveSavedSearch = find.byKey(
        const Key('saveSavedSearchRuleButton'),
      );
      await tester.ensureVisible(saveSavedSearch);
      await tester.tap(saveSavedSearch);
      await tester.pumpAndSettle();
      expect(controller.updatedSavedSearchRuleId, '7');
      expect(controller.updatedSavedSearchRule?.name, '编辑后的搜索');
      expect(
        controller.updatedSavedSearchRule?.filters.exclusionRules.single.value,
        'cover',
      );

      final deleteRule = find.byKey(const Key('deleteSavedSearchRule-7'));
      await tester.ensureVisible(deleteRule);
      await tester.tap(deleteRule);
      await tester.pumpAndSettle();
      expect(controller.deletedSavedSearchRuleId, '7');
      expect(find.byKey(const Key('emptySavedSearchRules')), findsOneWidget);

      final addRule = find.byKey(const Key('addSavedSearchRuleButton'));
      await tester.ensureVisible(addRule);
      await tester.tap(addRule);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('savedSearchNameField')),
        '新建搜索',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchKeywordsField')),
        '耳舐め, KU100',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchCircleField')),
        'HONEY NOIR',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchVoiceActorField')),
        'Fixture VA',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchTagField')),
        '耳舐め',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchReleaseFromField')),
        '2026-01-01',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchReleaseToField')),
        '2026-12-31',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchTopNField')),
        '30',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchPageStartField')),
        '1',
      );
      await tester.enterText(
        find.byKey(const Key('savedSearchPageEndField')),
        '3',
      );
      final saveRule = find.byKey(const Key('saveSavedSearchRuleButton'));
      await tester.ensureVisible(saveRule);
      await tester.tap(saveRule);
      await tester.pumpAndSettle();
      expect(controller.createdSavedSearchRule?.name, '新建搜索');
      expect(controller.createdSavedSearchRule?.keywords, ['耳舐め', 'KU100']);
      expect(controller.createdSavedSearchRule?.topN, 30);
      expect(controller.createdSavedSearchRule?.pageEnd, 3);
      expect(
        controller.createdSavedSearchRule?.filters.releaseFrom,
        '2026-01-01',
      );

      final preview = find.byKey(const Key('previewPlaylistSavedSearchButton'));
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pump();
      expect(controller.previewAutomaticSourcesCalls, 1);
    },
  );

  testWidgets(
    'download page shows planned queue, skip reasons, refresh, delete, and per-candidate download',
    (tester) async {
      final candidate = AutomaticCandidate(
        source: AutomaticSourceKind.popular,
        sourceKey: 'popular',
        sourceLabel: '热门',
        sourceRank: 0,
        workId: 'RJ01700554',
        title: '持久化候选作品',
        circle: 'Fixture circle',
        coverUrl: '',
        hasSubtitle: true,
        releaseDate: '2026-08-29',
        ageCategory: 'r15',
        downloadCount: 7960,
        rating: 4.87,
        tags: const ['Fixture tag'],
        voiceActors: const ['Fixture VA'],
        status: AutomaticCandidateStatus.included,
        filterReasons: const [],
        excludedFiles: const [],
        estimatedSizeBytes: 1234,
        sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
      );
      final controller = FakeAppController(
        AppState(
          initialized: true,
          automaticCandidateQueue: [
            AutomaticCandidateQueueItem(
              queueId: 7,
              candidate: candidate,
              status: AutomaticCandidateQueueStatus.pending,
              plannedPaths: const ['disc/track.mp3', 'cover.jpg'],
              plannedCount: 2,
              plannedSizeBytes: 1234,
            ),
          ],
          automaticCandidateSkipped: [
            AutomaticCandidateSkip(
              candidate: candidate,
              kind: AutomaticCandidateSkipKind.alreadyDownloaded,
              reason: '媒体库根目录已存在该 Work 的直接子目录。',
            ),
          ],
          automaticCandidateSources: const [
            AutomaticSourceResult(
              kind: AutomaticSourceKind.popular,
              sourceKey: 'popular',
              sourceLabel: '热门',
              state: AutomaticSourcePreviewState.ready,
              candidateCount: 1,
            ),
          ],
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('下载'));
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('downloadsSubPageSwitch')),
          matching: find.textContaining('自动候选'),
        ),
      );
      await tester.pump();

      expect(find.textContaining('待处理 1'), findsOneWidget);
      expect(
        find.byKey(const Key('automaticCandidateBudgetStatus')),
        findsOneWidget,
      );
      expect(find.textContaining('0 / 5'), findsOneWidget);
      expect(find.byKey(const Key('pendingCandidate-7')), findsOneWidget);
      expect(find.text('RJ01700554'), findsOneWidget);
      expect(find.text('持久化候选作品'), findsOneWidget);
      expect(find.byKey(const Key('candidatePlannedCount-7')), findsOneWidget);
      expect(find.text('计划 2 个'), findsOneWidget);
      expect(find.byKey(const Key('candidatePlannedSize-7')), findsOneWidget);
      expect(find.byKey(const Key('pendingCandidateCover-7')), findsOneWidget);
      expect(
        find.byKey(const Key('candidatePlannedPath-7-disc/track.mp3')),
        findsNothing,
      );
      expect(find.text('已跳过（1）'), findsOneWidget);
      expect(
        find.byKey(const Key('skippedCandidate-popular-RJ01700554')),
        findsNothing,
      );

      final candidateDetails = find.byKey(
        const Key('candidateDetailsExpansion-7'),
      );
      await tester.ensureVisible(candidateDetails);
      await tester.tap(candidateDetails);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('candidatePlannedPath-7-disc/track.mp3')),
        findsOneWidget,
      );

      final skippedExpansion = find.byKey(
        const Key('skippedCandidatesExpansion'),
      );
      await tester.ensureVisible(skippedExpansion);
      await tester.tap(skippedExpansion);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('skippedCandidate-popular-RJ01700554')),
        findsOneWidget,
      );
      expect(find.text('已下载'), findsOneWidget);
      expect(find.text('媒体库根目录已存在该 Work 的直接子目录。'), findsOneWidget);
      expect(find.text('开始下载'), findsNothing);
      expect(find.byKey(const Key('downloadWorkButton')), findsNothing);
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-7')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('refreshAutomaticCandidatesButton')),
      );
      await tester.pump();
      expect(controller.refreshAutomaticCandidatesCalls, 1);

      final deleteButton = find.byKey(const Key('deletePendingCandidate-7'));
      await tester.ensureVisible(deleteButton);
      await tester.tap(deleteButton);
      await tester.pump();
      expect(controller.deletedPendingCandidateQueueId, '7');
      expect(find.byKey(const Key('pendingCandidate-7')), findsNothing);
    },
  );

  testWidgets('clear queues requires confirmation and clears both queues', (
    tester,
  ) async {
    final candidate = AutomaticCandidate(
      source: AutomaticSourceKind.popular,
      sourceKey: 'popular',
      sourceLabel: '热门',
      sourceRank: 0,
      workId: 'RJ01700554',
      title: '待清空候选',
      circle: 'Fixture circle',
      coverUrl: '',
      hasSubtitle: true,
      tags: const [],
      voiceActors: const [],
      status: AutomaticCandidateStatus.included,
      filterReasons: const [],
      excludedFiles: const [],
      estimatedSizeBytes: 1234,
      sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
    );
    final controller = FakeAppController(
      AppState(
        initialized: true,
        downloadTasks: [
          downloadTaskFixture(
            taskId: 'task-clear',
            workId: 'RJ01700554',
            state: DownloadTaskState.completed,
          ),
        ],
        automaticCandidateQueue: [
          AutomaticCandidateQueueItem(
            queueId: 8,
            candidate: candidate,
            status: AutomaticCandidateQueueStatus.pending,
            plannedPaths: const ['disc/track.mp3'],
            plannedCount: 1,
            plannedSizeBytes: 1234,
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('下载'));
    await tester.pump();

    final clearButton = find.byKey(const Key('clearQueuesButton'));
    expect(clearButton, findsOneWidget);
    await tester.tap(clearButton);
    await tester.pumpAndSettle();
    expect(find.text('清空下载与自动候选队列？'), findsOneWidget);

    await tester.tap(find.byKey(const Key('confirmClearQueuesButton')));
    await tester.pumpAndSettle();

    expect(controller.clearQueuesCalls, 1);
    expect(controller.state.downloadTasks, isEmpty);
    expect(controller.state.automaticCandidateQueue, isEmpty);
    expect(find.text('当前没有下载任务。'), findsOneWidget);
  });

  testWidgets('candidate card starts only the selected automatic Work', (
    tester,
  ) async {
    final candidate = AutomaticCandidate(
      source: AutomaticSourceKind.popular,
      sourceKey: 'popular',
      sourceLabel: '热门',
      sourceRank: 0,
      workId: 'RJ01700555',
      title: '单次执行候选',
      circle: 'Fixture circle',
      coverUrl: '',
      hasSubtitle: true,
      tags: [],
      voiceActors: [],
      status: AutomaticCandidateStatus.included,
      filterReasons: [],
      excludedFiles: [],
      estimatedSizeBytes: 1024,
      sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
    );
    final controller = FakeAppController(
      AppState(
        initialized: true,
        automaticCandidateQueue: [
          AutomaticCandidateQueueItem(
            queueId: 8,
            candidate: candidate,
            status: AutomaticCandidateQueueStatus.pending,
            plannedPaths: const ['track.mp3'],
            plannedCount: 1,
            plannedSizeBytes: 1024,
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('下载'));
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('downloadsSubPageSwitch')),
        matching: find.textContaining('自动候选'),
      ),
    );
    await tester.pump();

    final button = find.byKey(const Key('downloadAutomaticCandidate-8'));
    expect(button, findsOneWidget);
    expect(find.text('下载此候选'), findsOneWidget);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();

    expect(controller.downloadedAutomaticCandidateQueueId, '8');
    expect(find.text('活动 · 下载中'), findsOneWidget);
    expect(find.byKey(const Key('candidateProgressBytes-8')), findsOneWidget);
    expect(find.byKey(const Key('downloadAutomaticCandidate-8')), findsNothing);
  });

  testWidgets(
    'download candidate queue counts only pending work as pending while keeping history',
    (tester) async {
      AutomaticCandidate candidate(String workId, String title) {
        return AutomaticCandidate(
          source: AutomaticSourceKind.popular,
          sourceKey: 'popular',
          sourceLabel: '热门',
          sourceRank: 0,
          workId: workId,
          title: title,
          circle: 'Fixture circle',
          coverUrl: '',
          hasSubtitle: true,
          tags: const [],
          voiceActors: const [],
          status: AutomaticCandidateStatus.included,
          filterReasons: const [],
          excludedFiles: const [],
          estimatedSizeBytes: 1024,
          sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
        );
      }

      AutomaticCandidateQueueItem item(
        int queueId,
        AutomaticCandidateQueueStatus status,
      ) {
        return AutomaticCandidateQueueItem(
          queueId: queueId,
          candidate: candidate('RJ0170100$queueId', '候选 $queueId'),
          status: status,
          plannedPaths: const ['track.mp3'],
          plannedCount: 1,
          plannedSizeBytes: 1024,
        );
      }

      final controller = FakeAppController(
        AppState(
          initialized: true,
          automaticCandidateQueue: [
            item(1, AutomaticCandidateQueueStatus.pending),
            item(2, AutomaticCandidateQueueStatus.active),
            item(3, AutomaticCandidateQueueStatus.completed),
            item(4, AutomaticCandidateQueueStatus.failed),
          ],
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('下载'));
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('downloadsSubPageSwitch')),
          matching: find.textContaining('自动候选'),
        ),
      );
      await tester.pump();

      expect(find.text('候选队列（2）'), findsOneWidget);
      expect(find.textContaining('待处理 1'), findsOneWidget);
      expect(find.text('活动 · 下载中'), findsOneWidget);
      expect(find.text('历史记录（2）'), findsOneWidget);
      expect(find.text('历史 · 已完成'), findsNothing);
      expect(find.text('历史 · 失败'), findsNothing);
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-2')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-3')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('downloadAutomaticCandidate-4')),
        findsNothing,
      );

      final historyExpansion = find.byKey(
        const Key('candidateHistoryExpansion'),
      );
      await tester.ensureVisible(historyExpansion);
      await tester.tap(historyExpansion);
      await tester.pumpAndSettle();

      expect(find.text('历史 · 已完成'), findsOneWidget);
      expect(find.text('历史 · 失败'), findsOneWidget);
    },
  );

  testWidgets('user can configure and save the daily automatic schedule', (
    tester,
  ) async {
    final controller = FakeAppController(
      const AppState(
        initialized: true,
        automaticScheduleStatus: AutomaticScheduleStatus(
          config: AutomaticScheduleConfig(
            enabled: true,
            timeOfDay: '03:00',
            timezone: 'Asia/Shanghai',
            maxNewWorksPerDay: 5,
            maxDownloadBytesPerDay: 20 * 1024 * 1024 * 1024,
          ),
          usage: AutomaticBudgetUsage(
            day: '2026-11-16',
            newWorksStarted: 0,
            downloadedBytes: 0,
          ),
        ),
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('设置'));
    await tester.pump();
    await tester.tap(find.text('自动同步'));
    await tester.pump();

    expect(find.text('自动同步调度与预算'), findsOneWidget);
    final timeField = find.byKey(const Key('automaticScheduleTimeField'));
    await tester.ensureVisible(timeField);
    await tester.enterText(timeField, '04:15');
    await tester.enterText(
      find.byKey(const Key('automaticScheduleTimezoneField')),
      'Asia/Shanghai',
    );
    await tester.enterText(
      find.byKey(const Key('automaticScheduleMaxWorksField')),
      '2',
    );
    await tester.enterText(
      find.byKey(const Key('automaticScheduleMaxGigabytesField')),
      '8',
    );
    final saveButton = find.byKey(const Key('saveAutomaticScheduleButton'));
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();

    expect(controller.savedAutomaticSchedule?.timeOfDay, '04:15');
    expect(controller.savedAutomaticSchedule?.timezone, 'Asia/Shanghai');
    expect(controller.savedAutomaticSchedule?.maxNewWorksPerDay, 2);
    expect(
      controller.savedAutomaticSchedule?.maxDownloadBytesPerDay,
      8 * 1024 * 1024 * 1024,
    );
  });

  testWidgets(
    'schedule card shows budget, empty last run, and sync now result',
    (tester) async {
      final controller = FakeAppController(
        const AppState(
          initialized: true,
          automaticScheduleStatus: AutomaticScheduleStatus(
            config: AutomaticScheduleConfig(
              enabled: true,
              timeOfDay: '03:00',
              timezone: 'Asia/Shanghai',
              maxNewWorksPerDay: 5,
              maxDownloadBytesPerDay: 20 * 1024 * 1024 * 1024,
            ),
            usage: AutomaticBudgetUsage(
              day: '2026-11-16',
              newWorksStarted: 1,
              downloadedBytes: 9,
            ),
          ),
        ),
      );
      controller.syncNowResult = const AutomaticScheduleStatus(
        config: AutomaticScheduleConfig(
          enabled: true,
          timeOfDay: '03:00',
          timezone: 'Asia/Shanghai',
          maxNewWorksPerDay: 5,
          maxDownloadBytesPerDay: 20 * 1024 * 1024 * 1024,
        ),
        usage: AutomaticBudgetUsage(
          day: '2026-11-16',
          newWorksStarted: 2,
          downloadedBytes: 18,
        ),
        lastRun: AutomaticSyncRunSummary(
          trigger: AutomaticSyncTrigger.syncNow,
          status: AutomaticSyncRunStatus.completed,
          startedAtEpochSeconds: 1794792600,
          finishedAtEpochSeconds: 1794792610,
          resumedTasks: 0,
          startedNewWorks: 1,
          skippedCandidates: 0,
          message:
              '自动同步完成：恢复 0 个任务，启动 1 个新自动作品'
              '（错误码：automatic_sync_finished）。',
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('设置'));
      await tester.pump();
      await tester.tap(find.text('自动同步'));
      await tester.pump();

      expect(find.byKey(const Key('automaticBudgetUsage')), findsOneWidget);
      expect(find.textContaining('启动 1 / 5'), findsOneWidget);
      expect(find.textContaining('9 B / 20.0 GB'), findsOneWidget);
      expect(find.byKey(const Key('automaticLastRunEmpty')), findsOneWidget);

      final syncButton = find.byKey(const Key('syncNowButton'));
      await tester.ensureVisible(syncButton);
      await tester.tap(syncButton);
      await tester.pump();

      expect(controller.syncNowCalls, 1);
      expect(find.textContaining('启动 2 / 5'), findsOneWidget);
      expect(find.textContaining('18 B / 20.0 GB'), findsOneWidget);
      expect(
        controller.state.automaticScheduleStatus.lastRun?.message,
        contains('automatic_sync_finished'),
      );
      expect(find.text('自动同步完成：恢复 0 个任务，启动 1 个新自动作品。'), findsOneWidget);
      expect(find.textContaining('automatic_sync_finished'), findsNothing);
    },
  );

  testWidgets('schedule errors remain visible and actionable', (tester) async {
    final controller = FakeAppController(
      const AppState(
        initialized: true,
        automaticScheduleStatus: AutomaticScheduleStatus(
          config: AutomaticScheduleConfig(
            enabled: true,
            timeOfDay: '03:00',
            timezone: 'Asia/Shanghai',
            maxNewWorksPerDay: 5,
            maxDownloadBytesPerDay: 20 * 1024 * 1024 * 1024,
          ),
          usage: AutomaticBudgetUsage(
            day: '2026-11-16',
            newWorksStarted: 0,
            downloadedBytes: 0,
          ),
        ),
        automaticScheduleError: '自动同步失败：无法连接 ASMR.one，请稍后重试。',
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('设置'));
    await tester.pump();
    await tester.tap(find.text('自动同步'));
    await tester.pump();

    expect(find.byKey(const Key('automaticScheduleError')), findsOneWidget);
    expect(find.textContaining('无法连接 ASMR.one'), findsOneWidget);
  });

  testWidgets('settings switch themes and update the native title bar', (
    tester,
  ) async {
    final controller = FakeAppController(const AppState(initialized: true));
    final persistedModes = <ThemeMode>[];
    final windowDarkModes = <bool>[];
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      AsmrSyncApp(
        controller: controller,
        initialThemeMode: ThemeMode.light,
        onThemeModeChanged: (mode) async {
          persistedModes.add(mode);
        },
        onWindowDarkModeChanged: (darkMode) async {
          windowDarkModes.add(darkMode);
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(windowDarkModes.last, isFalse);

    await tester.tap(find.text('设置'));
    await tester.pump();
    await tester.tap(find.text('外观与系统'));
    await tester.pump();

    final themeSwitch = find.byKey(const Key('themeModeSwitch'));
    expect(themeSwitch, findsOneWidget);
    await tester.tap(
      find.descendant(of: themeSwitch, matching: find.text('深色')),
    );
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(app.theme?.brightness, Brightness.light);
    expect(app.darkTheme?.brightness, Brightness.dark);
    expect(persistedModes.last, ThemeMode.dark);
    expect(windowDarkModes.last, isTrue);
  });

  testWidgets(
    'settings expose Windows integration controls and diagnostic logs',
    (tester) async {
      final controller = FakeAppController(
        const AppState(
          initialized: true,
          logsDirectory: r'D:\ASMR Sync\data\logs',
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('设置'));
      await tester.pump();
      await tester.tap(find.text('外观与系统'));
      await tester.pump();

      expect(find.byKey(const Key('autoStartEnabledSwitch')), findsOneWidget);
      expect(
        find.byKey(const Key('notificationsEnabledSwitch')),
        findsOneWidget,
      );

      final autoStartSwitch = find.byKey(const Key('autoStartEnabledSwitch'));
      await tester.ensureVisible(autoStartSwitch);
      await tester.tap(autoStartSwitch);
      await tester.pump();
      final notificationsSwitch = find.byKey(
        const Key('notificationsEnabledSwitch'),
      );
      await tester.ensureVisible(notificationsSwitch);
      await tester.tap(notificationsSwitch);
      await tester.pump();
      final retentionField = find.byKey(const Key('logRetentionDaysField'));
      await tester.ensureVisible(retentionField);
      await tester.enterText(retentionField, '7');
      final saveButton = find.byKey(const Key('saveDesktopIntegrationButton'));
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pump();

      expect(controller.savedAutoStartEnabled, isFalse);
      expect(controller.savedNotificationsEnabled, isFalse);
      expect(controller.savedLogRetentionDays, 7);

      await tester.tap(find.text('日志与诊断'));
      await tester.pump();
      expect(find.byKey(const Key('logsEmptyState')), findsOneWidget);

      controller.logsResult = [
        LogEntry(
          id: 42,
          occurredAtUtc: DateTime.utc(2026, 11, 16, 8, 30),
          level: LogLevel.error,
          eventCode: 'download_failed',
          message: '下载失败，已保留暂存文件。',
          taskId: 'task-42',
          workId: 'RJ01700554',
        ),
      ];
      final logLevelFilter = find.byKey(const Key('logLevelFilter'));
      await tester.ensureVisible(logLevelFilter);
      await tester.tap(logLevelFilter);
      await tester.pumpAndSettle();
      await tester.tap(find.text('错误').last);
      await tester.pumpAndSettle();
      final keywordField = find.byKey(const Key('logKeywordField'));
      await tester.ensureVisible(keywordField);
      await tester.enterText(keywordField, 'RJ01700554');
      final refreshButton = find.byKey(const Key('refreshLogsButton'));
      await tester.ensureVisible(refreshButton);
      await tester.tap(refreshButton);
      await tester.pumpAndSettle();

      expect(controller.refreshLogsCalls, 1);
      expect(controller.lastLogQueryLevel, LogLevel.error);
      expect(controller.lastLogQueryKeyword, 'RJ01700554');
      expect(find.byKey(const Key('logEntry-42')), findsOneWidget);
      expect(find.text('下载失败，已保留暂存文件。'), findsOneWidget);
    },
  );
}
