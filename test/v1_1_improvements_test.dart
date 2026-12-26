import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/main.dart';

class _FakeV11Controller extends AppController {
  _FakeV11Controller(this._state);

  AppState _state;
  String? lastOpenedWorkId;
  final List<String> quickDownloadedIds = <String>[];
  List<String> lastBatchIds = const <String>[];
  int loadMoreSearchCalls = 0;
  final List<AutomaticSourceConfig> savedSources = <AutomaticSourceConfig>[];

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
  void setFinalizeDirectoryDraft(String value) {}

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
  Future<void> submitDiscovery() async {}

  @override
  Future<void> loadMoreSearchResults() async {
    loadMoreSearchCalls++;
    final extra = List<WorkSummaryView>.generate(
      3,
      (index) => WorkSummaryView(
        workId: 'RJ20000$index',
        title: '第二页作品 $index',
        circle: '社团B',
        coverUrl: '',
        hasSubtitle: true,
      ),
    );
    _state = _state.copyWith(
      searchResults: [..._state.searchResults, ...extra],
      searchPage: _state.searchPage + 1,
      searchHasMore: false,
    );
    notifyListeners();
  }

  @override
  Future<void> openWorkResult(String workId) async {
    lastOpenedWorkId = workId;
  }

  @override
  void closeWorkDetail() {}

  @override
  Future<void> startSelectedWorkDownload() async {}

  @override
  Future<void> cancelActiveDownload() async {}

  @override
  Future<bool> quickDownloadWork(String workId) async {
    quickDownloadedIds.add(workId);
    return true;
  }

  @override
  Future<BatchQuickDownloadResult> quickDownloadWorks(
    List<String> workIds,
  ) async {
    lastBatchIds = List<String>.of(workIds);
    return BatchQuickDownloadResult(started: workIds.length, failed: 0);
  }

  @override
  Future<void> saveAutomaticSource(AutomaticSourceConfig config) async {
    savedSources.add(config);
    final updated = [
      for (final existing in _state.automaticSources)
        if (existing.kind == config.kind) config else existing,
      if (!_state.automaticSources.any((e) => e.kind == config.kind)) config,
    ];
    _state = _state.copyWith(automaticSources: updated);
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'Home page shows library storage info, open-library button, task metadata/ETA, and interactive candidates',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? openedFolder;
      const previewCandidate = AutomaticCandidate(
        source: AutomaticSourceKind.popular,
        sourceKey: 'popular-RJ100001',
        sourceLabel: '热门',
        sourceRank: 1,
        workId: 'RJ100001',
        title: '首页候选作品',
        circle: 'CircleA',
        coverUrl: '',
        hasSubtitle: true,
        tags: [],
        voiceActors: [],
        status: AutomaticCandidateStatus.included,
        filterReasons: [],
        excludedFiles: [],
        estimatedSizeBytes: 1024 * 1024 * 100,
        sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
      );
      const activeTask = DownloadTaskView(
        taskId: 'task-active',
        workId: 'RJ100002',
        state: DownloadTaskState.downloading,
        completedFiles: 0,
        totalFiles: 2,
        transferredBytes: 10 * 1024 * 1024,
        totalBytes: 30 * 1024 * 1024,
        currentFileBytes: 10 * 1024 * 1024,
        currentFileSizeBytes: 20 * 1024 * 1024,
        activeFiles: 1,
        retryAttempt: 0,
        maxRetries: 3,
        speedBytesPerSecond: 2 * 1024 * 1024,
      );
      const failedTask = DownloadTaskView(
        taskId: 'task-failed',
        workId: 'RJ100003',
        state: DownloadTaskState.failed,
        completedFiles: 0,
        totalFiles: 1,
        transferredBytes: 0,
        totalBytes: 1024,
        currentFileBytes: 0,
        currentFileSizeBytes: 1024,
        activeFiles: 0,
        retryAttempt: 3,
        maxRetries: 3,
        errorCode: 'download_network_error',
        errorMessage: 'network error',
      );
      final controller = _FakeV11Controller(
        const AppState(
          initialized: true,
          libraryRoot: r'D:\ASMR\Library',
          libraryStorageInfo: LibraryStorageInfo(
            exists: true,
            availableBytes: 50 * 1024 * 1024 * 1024,
            downloadedWorkCount: 42,
          ),
          automaticPreview: AutomaticSourcePreview(
            candidates: [previewCandidate],
            sources: [],
            accountStatus: AccountStatus.authenticated,
            accountUserName: 'tester',
          ),
          downloadTasks: [activeTask, failedTask],
          workMetadataById: {
            'RJ100002': WorkMetadataBrief(
              workId: 'RJ100002',
              title: '活动下载标题',
              coverUrl: '',
            ),
            'RJ100003': WorkMetadataBrief(
              workId: 'RJ100003',
              title: '失败下载标题',
              coverUrl: '',
            ),
          },
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AsmrSyncApp(
          controller: controller,
          openFolder: (path) async {
            openedFolder = path;
          },
        ),
      );
      await tester.pumpAndSettle();

      // Open library button + storage summary.
      expect(find.byKey(const Key('homeLibraryStorageLine')), findsOneWidget);
      expect(find.textContaining('已收录 42 部作品'), findsOneWidget);
      await tester.tap(find.byKey(const Key('homeOpenLibraryButton')));
      await tester.pumpAndSettle();
      expect(openedFolder, r'D:\ASMR\Library');

      // Active task row shows title and ETA, failed card shows title.
      expect(find.textContaining('活动下载标题'), findsOneWidget);
      expect(find.textContaining('剩余约'), findsOneWidget);
      expect(find.textContaining('失败下载标题'), findsOneWidget);

      // Quick download preview candidate from Home.
      await tester.tap(find.byKey(const Key('homeQuickDownload-RJ100001')));
      await tester.pumpAndSettle();
      expect(controller.quickDownloadedIds, ['RJ100001']);
    },
  );

  testWidgets(
    'Discovery search results support local filter, hide downloaded, batch download, and pagination',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final initialResults = List<WorkSummaryView>.generate(
        11,
        (index) => WorkSummaryView(
          workId: 'RJ10000$index',
          title: '搜索作品 $index',
          circle: index == 0 ? '已下载社团' : '可下载社团',
          coverUrl: '',
          hasSubtitle: true,
          isDownloaded: index == 0,
        ),
      );
      final controller = _FakeV11Controller(
        AppState(
          initialized: true,
          discoveryQuery: '耳舐め',
          discoverySearchPerformed: true,
          searchResults: initialResults,
          searchPage: 1,
          searchHasMore: true,
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pumpAndSettle();
      await tester.tap(find.text('发现'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('searchLocalFilterBar')), findsOneWidget);

      // Hide downloaded removes RJ100000.
      await tester.tap(find.byKey(const Key('searchHideDownloadedChip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('workResult-RJ100000')), findsNothing);
      expect(find.byKey(const Key('workResult-RJ100001')), findsOneWidget);

      // Load next page triggers loadMoreSearchResults.
      final nextPageButton = find.byKey(const Key('discoveryNextPageButton'));
      await tester.ensureVisible(nextPageButton);
      await tester.tap(nextPageButton);
      await tester.pumpAndSettle();
      expect(controller.loadMoreSearchCalls, 1);
      expect(find.byKey(const Key('workResult-RJ200000')), findsOneWidget);

      // Batch select current page & download.
      await tester.tap(find.byKey(const Key('searchBatchModeButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('searchBatchActionBar')), findsOneWidget);
      await tester.tap(find.byKey(const Key('searchBatchSelectPageButton')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('searchBatchDownloadSelectedButton')),
      );
      await tester.pumpAndSettle();
      expect(controller.lastBatchIds, isNotEmpty);
    },
  );

  testWidgets(
    'Rules page shows dirty banner, switch confirmation dialog, date picker buttons, interactive preview, and login CTA',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const candidate = AutomaticCandidate(
        source: AutomaticSourceKind.popular,
        sourceKey: 'popular-RJ300001',
        sourceLabel: '热门',
        sourceRank: 1,
        workId: 'RJ300001',
        title: '规则候选作品',
        circle: 'CircleR',
        coverUrl: '',
        hasSubtitle: true,
        tags: [],
        voiceActors: [],
        status: AutomaticCandidateStatus.included,
        filterReasons: [],
        excludedFiles: [],
        estimatedSizeBytes: 2048,
        sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
      );
      final controller = _FakeV11Controller(
        const AppState(
          initialized: true,
          accountStatus: AccountStatus.loggedOut,
          automaticSources: [
            AutomaticSourceConfig(
              kind: AutomaticSourceKind.popular,
              enabled: true,
              topN: 50,
              pageStart: 1,
              pageEnd: 2,
            ),
            AutomaticSourceConfig(
              kind: AutomaticSourceKind.recommended,
              enabled: false,
              topN: 30,
              pageStart: 1,
              pageEnd: 1,
            ),
          ],
          automaticPreview: AutomaticSourcePreview(
            candidates: [candidate],
            sources: [],
            accountStatus: AccountStatus.loggedOut,
            accountUserName: null,
          ),
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(AsmrSyncApp(controller: controller));
      await tester.pumpAndSettle();
      await tester.tap(find.text('规则'));
      await tester.pumpAndSettle();

      // Switch to 热门与推荐 tab.
      await tester.tap(find.text('热门与推荐'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('pickReleaseFromDateButton')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('pickReleaseToDateButton')), findsOneWidget);

      // Edit Top N to trigger dirty banner.
      await tester.enterText(find.byKey(const Key('automaticTopNField')), '99');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('automaticSourceUnsavedBanner')),
        findsOneWidget,
      );

      // Trying to switch to 推荐来源 opens confirmation dialog.
      await tester.tap(find.text('推荐来源'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('unsavedSourceSwitchDialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('unsavedSourceSaveButton')));
      await tester.pumpAndSettle();
      expect(controller.savedSources.single.topN, 99);

      // Interactive candidate preview actions.
      await tester.tap(find.text('热门来源'));
      await tester.pumpAndSettle();
      final quickDl = find.byKey(
        const Key('candidateQuickDownload-RJ300001'),
      );
      await tester.ensureVisible(quickDl);
      await tester.tap(quickDl);
      await tester.pumpAndSettle();
      expect(controller.quickDownloadedIds, ['RJ300001']);

      // Playlist & Search tab has login CTA when logged out.
      await tester.tap(find.text('播放列表与搜索'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('playlistGoToLoginButton')), findsOneWidget);
      await tester.tap(find.byKey(const Key('playlistGoToLoginButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('libraryRootField')), findsOneWidget);
    },
  );

  testWidgets(
    'Settings page provides open-folder button, storage summary, and removes internal MSIX/smoke copy',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? openedFolder;
      final controller = _FakeV11Controller(
        const AppState(
          initialized: true,
          libraryRoot: r'D:\ASMR\Library',
          libraryStorageInfo: LibraryStorageInfo(
            exists: true,
            availableBytes: 120 * 1024 * 1024 * 1024,
            downloadedWorkCount: 15,
          ),
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AsmrSyncApp(
          controller: controller,
          openFolder: (path) async {
            openedFolder = path;
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('settingsLibraryStorageSummary')),
        findsOneWidget,
      );
      expect(find.textContaining('已收录 15 部作品'), findsOneWidget);

      await tester.tap(find.byKey(const Key('openLibraryRootButton')));
      await tester.pumpAndSettle();
      expect(openedFolder, r'D:\ASMR\Library');

      await tester.tap(find.text('外观与系统'));
      await tester.pumpAndSettle();
      expect(find.textContaining('MSIX'), findsNothing);
      expect(find.textContaining('人工 smoke'), findsNothing);
    },
  );
}
