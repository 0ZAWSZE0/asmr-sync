import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/main.dart';

class FakeDiscoveryController extends AppController {
  FakeDiscoveryController(this._state);

  AppState _state;
  String? submittedQuery;
  String? openedWorkId;
  bool detailClosed = false;
  bool downloadStarted = false;
  bool downloadPaused = false;
  bool downloadResumed = false;
  bool downloadRestarted = false;
  bool downloadCancelled = false;
  bool stagingCleaned = false;
  String? toggledFile;
  bool? toggledFileValue;
  String? toggledDirectory;
  bool? toggledDirectoryValue;
  String? toggledExtension;
  bool? toggledExtensionValue;
  bool audioPriorityRequested = false;
  bool resetToGlobalRulesRequested = false;
  bool selectAllRequested = false;
  bool clearSelectionRequested = false;
  int popularLoadCalls = 0;
  int recommendedLoadCalls = 0;
  int allWorksLoadCalls = 0;
  bool lastRefreshFlag = false;

  @override
  AppState get state => _state;

  void setSearchOutcome({
    List<WorkSummaryView> results = const [],
    WorkDetailView? detail,
    String? error,
  }) {
    _state = _state.copyWith(
      discoveryBusy: false,
      discoverySearchPerformed: true,
      searchResults: results,
      selectedWork: detail,
      discoveryError: error,
    );
  }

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
  Future<void> saveSettings() async {}

  @override
  Future<void> login({required String name, required String password}) async {}

  @override
  Future<void> logout() async {}

  @override
  void setDiscoveryQueryDraft(String value) {
    _state = _state.copyWith(discoveryQuery: value);
    notifyListeners();
  }

  @override
  Future<void> submitDiscovery() async {
    submittedQuery = _state.discoveryQuery;
    _state = _state.copyWith(discoveryBusy: true, discoveryError: null);
    notifyListeners();
  }

  @override
  Future<void> openWorkResult(String workId) async {
    openedWorkId = workId;
  }

  @override
  void clearDiscoverySearch() {
    _state = _state.copyWith(
      discoveryQuery: '',
      discoverySearchPerformed: false,
      searchResults: const [],
      clearDiscoveryError: true,
      clearSelectedWork: true,
    );
    notifyListeners();
  }

  @override
  void setDiscoveryFeed(DiscoveryFeedKind feed) {
    _state = _state.copyWith(discoveryFeed: feed);
    notifyListeners();
    if (feed == DiscoveryFeedKind.popular && _state.popularWorks.isEmpty) {
      loadPopularWorks();
    } else if (feed == DiscoveryFeedKind.recommended &&
        _state.recommendedWorks.isEmpty) {
      loadRecommendedWorks();
    } else if (feed == DiscoveryFeedKind.allWorks && _state.allWorks.isEmpty) {
      loadAllWorks();
    }
  }

  @override
  Future<void> setDiscoverySubtitleOnly(bool value) async {
    _state = _state.copyWith(discoverySubtitleOnly: value);
    notifyListeners();
  }

  @override
  Future<void> loadPopularWorks({bool refresh = false}) async {
    popularLoadCalls += 1;
    lastRefreshFlag = refresh;
  }

  @override
  Future<void> loadRecommendedWorks({bool refresh = false}) async {
    recommendedLoadCalls += 1;
    lastRefreshFlag = refresh;
  }

  @override
  Future<void> loadAllWorks({bool refresh = false}) async {
    allWorksLoadCalls += 1;
    lastRefreshFlag = refresh;
  }

  @override
  void resetSelectionToGlobalRules() {
    resetToGlobalRulesRequested = true;
  }

  @override
  void selectAllFiles() {
    selectAllRequested = true;
  }

  @override
  void clearSelectedFiles() {
    clearSelectionRequested = true;
  }

  @override
  void closeWorkDetail() {
    detailClosed = true;
    _state = _state.copyWith(selectedWork: null);
    notifyListeners();
  }

  @override
  void setFileSelected(String path, {required bool selected}) {
    toggledFile = path;
    toggledFileValue = selected;
    notifyListeners();
  }

  @override
  void setDirectorySelected(String path, {required bool selected}) {
    toggledDirectory = path;
    toggledDirectoryValue = selected;
    notifyListeners();
  }

  @override
  void setExtensionSelected(String extension, {required bool selected}) {
    toggledExtension = extension;
    toggledExtensionValue = selected;
    notifyListeners();
  }

  @override
  Future<void> useAudioPrioritySelection() async {
    audioPriorityRequested = true;
    notifyListeners();
  }

  @override
  Future<void> startSelectedWorkDownload() async {
    downloadStarted = true;
    notifyListeners();
  }

  @override
  Future<void> pauseActiveDownload() async {
    downloadPaused = true;
    notifyListeners();
  }

  @override
  Future<void> resumeActiveDownload() async {
    downloadResumed = true;
    notifyListeners();
  }

  @override
  Future<void> restartActiveDownload() async {
    downloadRestarted = true;
    notifyListeners();
  }

  @override
  Future<void> cancelActiveDownload() async {
    downloadCancelled = true;
    notifyListeners();
  }

  @override
  Future<void> cleanupActiveDownloadStaging() async {
    stagingCleaned = true;
    notifyListeners();
  }
}

const summary = WorkSummaryView(
  workId: 'RJ01700554',
  title: 'こだわりが強すぎる耳舐め',
  circle: 'HONEY NOIR',
  coverUrl: '',
  hasSubtitle: true,
);

const detail = WorkDetailView(
  workId: 'RJ01700554',
  title: 'こだわりが強すぎる耳舐め',
  circle: 'HONEY NOIR',
  coverUrl: '',
  hasSubtitle: true,
  fileCount: 3,
  totalSizeBytes: 175237780,
  tree: [
    RemoteFileView(
      path: '01_本編',
      name: '01_本編',
      depth: 0,
      isDirectory: true,
      sizeBytes: 0,
    ),
    RemoteFileView(
      path: '01_本編/01_耳舐め.mp3',
      name: '01_耳舐め.mp3',
      depth: 1,
      isDirectory: false,
      sizeBytes: 174990996,
    ),
    RemoteFileView(
      path: '特典.txt',
      name: '特典.txt',
      depth: 0,
      isDirectory: false,
      sizeBytes: 246784,
    ),
  ],
);

List<WorkSummaryView> makeSummaries(String prefix, int count) {
  return [
    for (var index = 1; index <= count; index += 1)
      WorkSummaryView(
        workId: '$prefix${index.toString().padLeft(4, '0')}',
        title: '$prefix 作品 $index',
        circle: '$prefix 社团',
        coverUrl: '',
        hasSubtitle: index.isEven,
      ),
  ];
}

void main() {
  testWidgets('user can search by title and select a work result', (
    tester,
  ) async {
    final controller = FakeDiscoveryController(
      const AppState(initialized: true),
    );
    addTearDown(controller.dispose);
    controller.setSearchOutcome(results: [summary]);
    controller.setDiscoveryQueryDraft('');

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    await tester.enterText(find.byKey(const Key('discoveryQueryField')), '耳舐め');
    await tester.tap(find.byKey(const Key('discoverySubmitButton')));
    await tester.pump();

    expect(controller.submittedQuery, '耳舐め');
    expect(find.text('こだわりが強すぎる耳舐め'), findsOneWidget);
    expect(find.text('HONEY NOIR'), findsOneWidget);
    expect(find.text('RJ01700554'), findsWidgets);

    await tester.tap(find.byKey(const Key('workResult-RJ01700554')));
    await tester.pump();
    expect(controller.openedWorkId, 'RJ01700554');
  });

  testWidgets('empty search results show an actionable empty state', (
    tester,
  ) async {
    final controller = FakeDiscoveryController(
      const AppState(initialized: true),
    );
    addTearDown(controller.dispose);
    controller.setSearchOutcome(results: []);
    controller.setDiscoveryQueryDraft('');

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('discoveryQueryField')),
      '不存在的标题',
    );
    await tester.tap(find.byKey(const Key('discoverySubmitButton')));
    await tester.pump();

    expect(find.text('没有找到匹配的作品'), findsOneWidget);
  });

  testWidgets(
    'work detail shows metadata, sizes, and an indented Remote File Tree',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = FakeDiscoveryController(
        const AppState(initialized: true, selectedWork: detail),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('发现'));
      await tester.pump();

      expect(find.text('こだわりが強すぎる耳舐め'), findsOneWidget);
      expect(find.text('HONEY NOIR'), findsOneWidget);
      expect(find.text('RJ01700554'), findsWidgets);
      expect(find.text('含中文字幕'), findsOneWidget);
      expect(find.textContaining('3 个文件'), findsWidgets);
      expect(find.textContaining('167.1 MB'), findsWidgets);
      expect(find.text('01_本編'), findsOneWidget);
      expect(find.text('01_耳舐め.mp3'), findsOneWidget);
      expect(find.text('特典.txt'), findsOneWidget);

      final folderX = tester
          .getTopLeft(find.byKey(const Key('remoteTreeRow-01_本編')))
          .dx;
      final nestedFileX = tester
          .getTopLeft(find.byKey(const Key('remoteTreeRow-01_本編/01_耳舐め.mp3')))
          .dx;
      expect(nestedFileX, greaterThan(folderX));
    },
  );

  testWidgets(
    'manual picker shows selected totals and routes file, folder, extension, and audio actions',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = FakeDiscoveryController(
        const AppState(
          initialized: true,
          selectedWork: detail,
          selectedPaths: {'01_本編/01_耳舐め.mp3', '特典.txt'},
          selectionReady: true,
          selectedFileCount: 2,
          selectedSizeBytes: 175237780,
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('发现'));
      await tester.pump();

      expect(
        tester.widget<Text>(find.byKey(const Key('selectionSummary'))).data,
        contains('已选 2 / 3 个文件'),
      );
      expect(find.textContaining('167.1 MB'), findsWidgets);
      expect(find.byKey(const Key('selectionFolder-01_本編')), findsOneWidget);
      expect(
        find.byKey(const Key('selectionFile-01_本編/01_耳舐め.mp3')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('selectionFile-01_本編/01_耳舐め.mp3')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('selectionFolder-01_本編')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('selectionExtension-mp3')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('audioPriorityButton')));
      await tester.pump();

      expect(controller.toggledFile, '01_本編/01_耳舐め.mp3');
      expect(controller.toggledDirectory, '01_本編');
      expect(controller.toggledExtension, 'mp3');
      expect(controller.audioPriorityRequested, isTrue);
    },
  );

  testWidgets(
    'manual picker keeps excluded files visible with matching-rule markers',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = FakeDiscoveryController(
        const AppState(
          initialized: true,
          selectedWork: detail,
          selectedPaths: {'01_本編/01_耳舐め.mp3', '特典.txt'},
          selectionReady: true,
          selectedFileCount: 2,
          selectedSizeBytes: 175237780,
          excludedFileRules: {
            '特典.txt': [
              ExclusionRuleMatchView(
                kind: ExclusionRuleKind.fileExtension,
                value: 'txt',
              ),
            ],
          },
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('发现'));
      await tester.pump();

      expect(find.text('特典.txt'), findsOneWidget);
      expect(
        find.byKey(const Key('excludedFileIndicator-特典.txt')),
        findsOneWidget,
      );
      expect(find.textContaining('临时覆盖'), findsOneWidget);
      expect(find.textContaining('命中规则：.txt'), findsOneWidget);
    },
  );

  testWidgets('work detail offers a whole-work download action', (
    tester,
  ) async {
    final controller = FakeDiscoveryController(
      const AppState(initialized: true, selectedWork: detail),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();
    final downloadButton = find.byKey(const Key('downloadWorkButton'));
    await tester.ensureVisible(downloadButton);
    await tester.tap(downloadButton);
    await tester.pump();

    expect(controller.downloadStarted, isTrue);
  });

  testWidgets(
    'download progress shows overall, file, current path, and bytes',
    (tester) async {
      const task = DownloadTaskView(
        taskId: 'task-1',
        workId: 'RJ01700554',
        state: DownloadTaskState.downloading,
        currentFilePath: '01_本編/01_耳舐め.mp3',
        completedFiles: 1,
        totalFiles: 3,
        transferredBytes: 12,
        totalBytes: 16,
        currentFileBytes: 3,
        currentFileSizeBytes: 5,
        activeFiles: 1,
        retryAttempt: 0,
        maxRetries: 3,
      );
      final controller = FakeDiscoveryController(
        const AppState(
          initialized: true,
          selectedWork: detail,
          downloadTask: task,
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('发现'));
      await tester.pump();

      expect(find.byKey(const Key('downloadOverallProgress')), findsOneWidget);
      expect(find.byKey(const Key('downloadFileProgress')), findsOneWidget);
      expect(find.text('已完成 1 / 3 个文件'), findsOneWidget);
      expect(find.text('12 B / 16 B'), findsOneWidget);
      expect(find.text('3 B / 5 B'), findsOneWidget);
      expect(find.text('01_本編/01_耳舐め.mp3'), findsOneWidget);
      expect(find.byKey(const Key('cancelDownloadButton')), findsOneWidget);
    },
  );

  testWidgets('work detail ignores an unrelated completed download task', (
    tester,
  ) async {
    const unrelatedTask = DownloadTaskView(
      taskId: 'task-other',
      workId: 'RJ01723457',
      state: DownloadTaskState.completed,
      completedFiles: 33,
      totalFiles: 33,
      transferredBytes: 674,
      totalBytes: 674,
      currentFileBytes: 0,
      currentFileSizeBytes: 0,
      activeFiles: 0,
      retryAttempt: 0,
      maxRetries: 3,
    );
    final controller = FakeDiscoveryController(
      const AppState(
        initialized: true,
        selectedWork: detail,
        downloadTask: unrelatedTask,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    expect(find.byKey(const Key('downloadOverallProgress')), findsNothing);
    expect(find.byKey(const Key('downloadCompleted')), findsNothing);
    expect(find.byKey(const Key('downloadWorkButton')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('downloadModeTitle'))).data,
      '下载',
    );
  });

  testWidgets(
    'work detail allows queuing a second work while another download is active',
    (tester) async {
      const unrelatedTask = DownloadTaskView(
        taskId: 'task-other',
        workId: 'RJ01723457',
        state: DownloadTaskState.downloading,
        completedFiles: 1,
        totalFiles: 33,
        transferredBytes: 12,
        totalBytes: 674,
        currentFileBytes: 3,
        currentFileSizeBytes: 5,
        activeFiles: 1,
        retryAttempt: 0,
        maxRetries: 3,
      );
      final controller = FakeDiscoveryController(
        const AppState(
          initialized: true,
          selectedWork: detail,
          downloadTask: unrelatedTask,
          downloadTasks: [unrelatedTask],
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('发现'));
      await tester.pump();

      expect(find.byKey(const Key('otherWorkDownloadActive')), findsOneWidget);
      expect(find.text('加入下载队列'), findsOneWidget);
      expect(find.byKey(const Key('downloadOverallProgress')), findsNothing);
      final button = tester.widget<FilledButton>(
        find.byKey(const Key('downloadWorkButton')),
      );
      expect(button.onPressed, isNotNull);

      final downloadButton = find.byKey(const Key('downloadWorkButton'));
      await tester.ensureVisible(downloadButton);
      await tester.pump();
      await tester.tap(downloadButton);
      await tester.pump();
      expect(controller.downloadStarted, isTrue);
    },
  );

  testWidgets(
    'overlay download clearly identifies the existing Work Root and keeps controls',
    (tester) async {
      const task = DownloadTaskView(
        taskId: 'task-overlay',
        workId: 'RJ01700554',
        overlayDownload: true,
        state: DownloadTaskState.downloading,
        currentFilePath: '01_本編/01_耳舐め.mp3',
        completedFiles: 0,
        totalFiles: 1,
        transferredBytes: 1,
        totalBytes: 5,
        currentFileBytes: 1,
        currentFileSizeBytes: 5,
        activeFiles: 1,
        retryAttempt: 0,
        maxRetries: 3,
      );
      final controller = FakeDiscoveryController(
        const AppState(
          initialized: true,
          selectedWork: detail,
          downloadTask: task,
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('发现'));
      await tester.pump();

      expect(find.text('覆盖下载'), findsWidgets);
      expect(find.textContaining('本地已有该作品文件夹'), findsOneWidget);
      expect(find.byKey(const Key('pauseDownloadButton')), findsOneWidget);
      expect(find.byKey(const Key('cancelDownloadButton')), findsOneWidget);
    },
  );

  testWidgets('download failures show an actionable message and staging path', (
    tester,
  ) async {
    const task = DownloadTaskView(
      taskId: 'task-1',
      workId: 'RJ01700554',
      state: DownloadTaskState.failed,
      currentFilePath: '01_本編/01_耳舐め.mp3',
      completedFiles: 1,
      totalFiles: 3,
      transferredBytes: 12,
      totalBytes: 16,
      currentFileBytes: 3,
      currentFileSizeBytes: 5,
      activeFiles: 0,
      retryAttempt: 3,
      maxRetries: 3,
      stagingPath: r'D:\ASMR Sync\temp\RJ01700554',
      errorCode: 'download_http_error',
      errorMessage: 'ASMR.one 拒绝或无法提供下载文件，请稍后重试。',
    );
    final controller = FakeDiscoveryController(
      const AppState(
        initialized: true,
        selectedWork: detail,
        downloadTask: task,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    expect(find.byKey(const Key('downloadError')), findsOneWidget);
    expect(find.text('ASMR.one 拒绝或无法提供下载文件，请稍后重试。'), findsOneWidget);
    expect(find.textContaining(r'可恢复暂存：D:\ASMR Sync\temp'), findsOneWidget);
  });

  testWidgets('paused download offers resume and explicit staging cleanup', (
    tester,
  ) async {
    const task = DownloadTaskView(
      taskId: 'task-1',
      workId: 'RJ01700554',
      overlayDownload: true,
      state: DownloadTaskState.paused,
      completedFiles: 1,
      totalFiles: 3,
      transferredBytes: 12,
      totalBytes: 16,
      currentFileBytes: 0,
      currentFileSizeBytes: 0,
      activeFiles: 0,
      retryAttempt: 0,
      maxRetries: 3,
      stagingPath: r'D:\ASMR Sync\temp\RJ01700554',
      errorCode: 'download_paused',
      errorMessage: '下载已暂停，可从暂存文件继续。',
    );
    final controller = FakeDiscoveryController(
      const AppState(
        initialized: true,
        selectedWork: detail,
        downloadTask: task,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    expect(find.byKey(const Key('pauseDownloadButton')), findsNothing);
    expect(find.text('覆盖下载'), findsOneWidget);
    expect(find.textContaining('本地已有该作品文件夹'), findsOneWidget);
    expect(find.byKey(const Key('resumeDownloadButton')), findsOneWidget);
    expect(
      find.byKey(const Key('cleanupDownloadStagingButton')),
      findsOneWidget,
    );
    expect(find.text('下载已暂停，可从暂存文件继续。'), findsOneWidget);

    final resumeButton = find.byKey(const Key('resumeDownloadButton'));
    await tester.ensureVisible(resumeButton);
    await tester.pump();
    await tester.tap(resumeButton);
    await tester.pump();
    final pauseCleanup = find.byKey(const Key('cleanupDownloadStagingButton'));
    await tester.ensureVisible(pauseCleanup);
    await tester.pump();
    await tester.tap(pauseCleanup);
    await tester.pump();
    expect(controller.downloadResumed, isTrue);
    expect(controller.stagingCleaned, isTrue);
  });

  testWidgets('failed download offers restart and staging cleanup', (
    tester,
  ) async {
    const task = DownloadTaskView(
      taskId: 'task-1',
      workId: 'RJ01700554',
      state: DownloadTaskState.failed,
      completedFiles: 1,
      totalFiles: 3,
      transferredBytes: 12,
      totalBytes: 16,
      currentFileBytes: 0,
      currentFileSizeBytes: 0,
      activeFiles: 0,
      retryAttempt: 3,
      maxRetries: 3,
      stagingPath: r'D:\ASMR Sync\temp\RJ01700554',
      errorCode: 'download_http_error',
      errorMessage: 'ASMR.one 拒绝或无法提供下载文件，请稍后重试。',
    );
    final controller = FakeDiscoveryController(
      const AppState(
        initialized: true,
        selectedWork: detail,
        downloadTask: task,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    expect(find.byKey(const Key('restartDownloadButton')), findsOneWidget);
    expect(
      find.byKey(const Key('cleanupDownloadStagingButton')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('downloadRetryCount')), findsOneWidget);

    final restartButton = find.byKey(const Key('restartDownloadButton'));
    await tester.ensureVisible(restartButton);
    await tester.pump();
    await tester.tap(restartButton);
    await tester.pump();
    final failedCleanup = find.byKey(const Key('cleanupDownloadStagingButton'));
    await tester.ensureVisible(failedCleanup);
    await tester.pump();
    await tester.tap(failedCleanup);
    await tester.pump();
    expect(controller.downloadRestarted, isTrue);
    expect(controller.stagingCleaned, isTrue);
  });

  testWidgets('catalog errors are visible in the discovery page', (
    tester,
  ) async {
    final controller = FakeDiscoveryController(
      const AppState(initialized: true),
    );
    addTearDown(controller.dispose);
    controller.setSearchOutcome(error: '未找到该作品，请检查作品 ID 或链接。');
    controller.setDiscoveryQueryDraft('');

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('discoveryQueryField')),
      'RJ00000001',
    );
    await tester.tap(find.byKey(const Key('discoverySubmitButton')));
    await tester.pump();

    expect(find.byKey(const Key('discoveryError')), findsOneWidget);
    expect(find.text('未找到该作品，请检查作品 ID 或链接。'), findsOneWidget);
  });

  testWidgets('discovery page displays popular, recommended, and all works', (
    tester,
  ) async {
    const popularWork = WorkSummaryView(
      workId: 'RJ01000001',
      title: '热门作品示例',
      circle: '热门社团',
      coverUrl: '',
      hasSubtitle: true,
      isDownloaded: true,
    );
    const recommendedWork = WorkSummaryView(
      workId: 'RJ02000002',
      title: '推荐作品示例',
      circle: '推荐社团',
      coverUrl: '',
      hasSubtitle: false,
    );
    const allWork = WorkSummaryView(
      workId: 'RJ03000003',
      title: '全部作品示例',
      circle: '全部社团',
      coverUrl: '',
      hasSubtitle: true,
    );
    final controller = FakeDiscoveryController(
      const AppState(
        initialized: true,
        accountStatus: AccountStatus.authenticated,
        accountUserName: 'tester',
        popularWorks: [popularWork],
        popularPage: 1,
        popularHasMore: true,
        recommendedWorks: [recommendedWork],
        recommendedPage: 1,
        recommendedHasMore: false,
        allWorks: [allWork],
        allPage: 1,
        allHasMore: false,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    expect(find.text('热门作品'), findsOneWidget);
    expect(find.text('推荐作品'), findsOneWidget);
    expect(find.text('全部作品'), findsOneWidget);
    expect(
      tester.getCenter(find.text('全部作品')).dx,
      greaterThan(tester.getCenter(find.text('推荐作品')).dx),
    );
    expect(find.text('热门作品示例'), findsOneWidget);
    expect(
      find.byKey(const Key('workDownloadedBadge-RJ01000001')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('discoveryPaginationLabel')), findsOneWidget);

    await tester.tap(find.byKey(const Key('discoveryNextPageButton')));
    await tester.pump();
    expect(controller.popularLoadCalls, 1);

    await tester.tap(find.text('推荐作品'));
    await tester.pump();
    expect(find.text('推荐作品示例'), findsOneWidget);
    expect(
      find.byKey(const Key('workDownloadedBadge-RJ02000002')),
      findsNothing,
    );

    await tester.tap(find.text('全部作品'));
    await tester.pump();
    expect(find.text('全部作品示例'), findsOneWidget);
    expect(controller.allWorksLoadCalls, 0);
  });

  testWidgets('all works tab loads the feed on first selection', (
    tester,
  ) async {
    final controller = FakeDiscoveryController(
      const AppState(
        initialized: true,
        popularWorks: [
          WorkSummaryView(
            workId: 'RJ01000001',
            title: '热门作品示例',
            circle: '热门社团',
            coverUrl: '',
            hasSubtitle: false,
          ),
        ],
        popularPage: 1,
        popularHasMore: false,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();
    await tester.tap(find.text('全部作品'));
    await tester.pump();

    expect(controller.allWorksLoadCalls, 1);
  });

  testWidgets('popular, recommended, and all works lists paginate locally', (
    tester,
  ) async {
    final popularWorks = makeSummaries('热门', 15);
    final recommendedWorks = makeSummaries('推荐', 15);
    final allWorks = makeSummaries('全部', 15);
    final controller = FakeDiscoveryController(
      AppState(
        initialized: true,
        accountStatus: AccountStatus.authenticated,
        popularWorks: popularWorks,
        popularPage: 1,
        popularHasMore: false,
        recommendedWorks: recommendedWorks,
        recommendedPage: 1,
        recommendedHasMore: false,
        allWorks: allWorks,
        allPage: 1,
        allHasMore: false,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    void expectSecondPage(String prefix) {
      expect(find.text('$prefix 作品 1'), findsNothing);
      expect(find.text('$prefix 作品 11'), findsOneWidget);
      expect(find.textContaining('第 2 / 2 页'), findsOneWidget);
    }

    final firstPageTop = tester
        .getTopLeft(find.byKey(const Key('workResult-热门0001')))
        .dy;
    await tester.drag(find.byType(ListView).last, const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discoveryNextPageButton')));
    await tester.pumpAndSettle();
    expectSecondPage('热门');
    expect(
      tester.getTopLeft(find.byKey(const Key('workResult-热门0011'))).dy,
      closeTo(firstPageTop, 1),
    );

    await tester.tap(find.text('推荐作品'));
    await tester.pump();
    expect(find.text('推荐 作品 1'), findsOneWidget);
    await tester.tap(find.byKey(const Key('discoveryNextPageButton')));
    await tester.pump();
    expectSecondPage('推荐');

    await tester.tap(find.text('全部作品'));
    await tester.pump();
    expect(find.text('全部 作品 1'), findsOneWidget);
    await tester.tap(find.byKey(const Key('discoveryNextPageButton')));
    await tester.pump();
    expectSecondPage('全部');
  });

  testWidgets('search results use the same pagination controls', (
    tester,
  ) async {
    final results = makeSummaries('搜索', 15);
    final controller = FakeDiscoveryController(
      const AppState(initialized: true),
    );
    addTearDown(controller.dispose);
    controller.setSearchOutcome(results: results);
    controller.setDiscoveryQueryDraft('分页搜索');

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    expect(find.text('搜索 作品 1'), findsOneWidget);
    expect(find.textContaining('第 1 / 2 页'), findsOneWidget);

    await tester.tap(find.byKey(const Key('discoveryNextPageButton')));
    await tester.pump();

    expect(find.text('搜索 作品 1'), findsNothing);
    expect(find.text('搜索 作品 11'), findsOneWidget);
    expect(find.textContaining('第 2 / 2 页'), findsOneWidget);
  });

  testWidgets(
    'recommended tab prompts for login when user is not authenticated',
    (tester) async {
      final controller = FakeDiscoveryController(
        const AppState(
          initialized: true,
          discoveryFeed: DiscoveryFeedKind.recommended,
          recommendedLoginRequired: true,
          popularWorks: [
            WorkSummaryView(
              workId: 'RJ01000001',
              title: '热门作品示例',
              circle: '热门社团',
              coverUrl: '',
              hasSubtitle: false,
            ),
          ],
          popularPage: 1,
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('发现'));
      await tester.pump();

      expect(find.text('登录后查看个性化推荐'), findsOneWidget);
    },
  );

  testWidgets(
    'manual picker shows global exclusion summary, quick actions, and hide-excluded toggle',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const detail = WorkDetailView(
        workId: 'RJ01700554',
        title: '测试作品',
        circle: '社团',
        coverUrl: '',
        hasSubtitle: true,
        fileCount: 3,
        totalSizeBytes: 300,
        tree: [
          RemoteFileView(
            path: 'audio',
            name: 'audio',
            depth: 0,
            isDirectory: true,
            sizeBytes: 0,
          ),
          RemoteFileView(
            path: 'audio/track.mp3',
            name: 'track.mp3',
            depth: 1,
            isDirectory: false,
            sizeBytes: 100,
          ),
          RemoteFileView(
            path: 'audio/track.wav',
            name: 'track.wav',
            depth: 1,
            isDirectory: false,
            sizeBytes: 100,
          ),
          RemoteFileView(
            path: 'bonus/note.txt',
            name: 'note.txt',
            depth: 0,
            isDirectory: false,
            sizeBytes: 100,
          ),
        ],
      );
      final controller = FakeDiscoveryController(
        const AppState(
          initialized: true,
          selectedWork: detail,
          selectedPaths: {'audio/track.mp3', 'bonus/note.txt'},
          selectedFileCount: 2,
          selectedSizeBytes: 200,
          exclusionRules: [
            ExclusionRuleView(
              id: '1',
              kind: ExclusionRuleKind.fileExtension,
              value: 'wav',
            ),
          ],
          excludedFileRules: {
            'audio/track.wav': [
              ExclusionRuleMatchView(
                kind: ExclusionRuleKind.fileExtension,
                value: 'wav',
              ),
            ],
          },
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pump();
      await tester.tap(find.text('发现'));
      await tester.pump();

      expect(find.byKey(const Key('manualExclusionSummary')), findsOneWidget);
      expect(find.textContaining('全局排除（.wav）：已默认排除 1 个文件'), findsOneWidget);
      expect(find.text('文件夹 · 含 1 个已排除'), findsOneWidget);
      expect(find.text('track.wav'), findsOneWidget);

      await tester.tap(find.byKey(const Key('hideExcludedFilesChip')));
      await tester.pump();
      expect(find.text('track.wav'), findsNothing);
      expect(find.text('track.mp3'), findsOneWidget);

      await tester.tap(find.byKey(const Key('resetToGlobalRulesButton')));
      await tester.tap(find.byKey(const Key('selectAllFilesButton')));
      await tester.tap(find.byKey(const Key('clearSelectionButton')));
      await tester.pump();

      expect(controller.resetToGlobalRulesRequested, isTrue);
      expect(controller.selectAllRequested, isTrue);
      expect(controller.clearSelectionRequested, isTrue);
    },
  );

  testWidgets('remote file tree folders can be collapsed and expanded', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = FakeDiscoveryController(
      const AppState(initialized: true, selectedWork: detail),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    expect(find.text('01_耳舐め.mp3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('toggleFolder-01_本編')));
    await tester.pump();
    expect(find.text('01_耳舐め.mp3'), findsNothing);
    expect(find.text('特典.txt'), findsOneWidget);

    await tester.tap(find.byKey(const Key('toggleFolder-01_本編')));
    await tester.pump();
    expect(find.text('01_耳舐め.mp3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('toggleCollapseAllButton')));
    await tester.pump();
    expect(find.text('01_耳舐め.mp3'), findsNothing);
    expect(find.text('全部展开'), findsOneWidget);

    await tester.tap(find.byKey(const Key('toggleCollapseAllButton')));
    await tester.pump();
    expect(find.text('01_耳舐め.mp3'), findsOneWidget);
  });
}
