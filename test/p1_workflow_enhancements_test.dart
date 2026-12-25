import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/desktop/desktop_ports.dart';
import 'package:asmr_sync/download/download_task_card.dart';
import 'package:asmr_sync/main.dart';
import 'package:asmr_sync/ui/formatters.dart';

class _P1FakeController extends AppController {
  _P1FakeController(this._state);

  AppState _state;
  int pauseAllCalls = 0;
  int resumeAllCalls = 0;
  int retryAllFailedCalls = 0;
  int clearCompletedCalls = 0;
  final List<String> quickDownloadedIds = <String>[];
  List<String>? batchDownloadedIds;

  @override
  AppState get state => _state;

  @override
  Future<void> initialize() async {}

  @override
  void setLibraryRootDraft(String value) {}

  @override
  void setFinalizeDirectoryDraft(String value) {}

  @override
  Future<void> saveSettings() async {}

  @override
  Future<void> login({required String name, required String password}) async {}

  @override
  Future<void> logout() async {}

  @override
  void setDiscoveryQueryDraft(String value) {}

  @override
  Future<void> submitDiscovery() async {}

  @override
  Future<void> openWorkResult(String workId) async {}

  @override
  void closeWorkDetail() {}

  @override
  Future<void> startSelectedWorkDownload() async {}

  @override
  Future<void> cancelActiveDownload() async {}

  @override
  Future<void> pauseAllDownloads() async {
    pauseAllCalls++;
  }

  @override
  Future<void> resumeAllDownloads() async {
    resumeAllCalls++;
  }

  @override
  Future<void> retryAllFailedDownloads() async {
    retryAllFailedCalls++;
  }

  @override
  Future<int> clearCompletedDownloads() async {
    clearCompletedCalls++;
    final completed = _state.downloadTasks
        .where((t) => t.state == DownloadTaskState.completed)
        .length;
    _state = _state.copyWith(
      downloadTasks: _state.downloadTasks
          .where((t) => t.state != DownloadTaskState.completed)
          .toList(growable: false),
    );
    notifyListeners();
    return completed;
  }

  @override
  Future<bool> quickDownloadWork(String workId) async {
    quickDownloadedIds.add(workId);
    return true;
  }

  @override
  Future<BatchQuickDownloadResult> quickDownloadWorks(
    List<String> workIds,
  ) async {
    batchDownloadedIds = List<String>.of(workIds);
    return BatchQuickDownloadResult(started: workIds.length, failed: 0);
  }
}

DownloadTaskView _task({
  required String id,
  required String workId,
  required DownloadTaskState state,
  int transferred = 1024,
  int total = 4096,
  int speed = 1024,
}) {
  return DownloadTaskView(
    taskId: id,
    workId: workId,
    state: state,
    completedFiles: state == DownloadTaskState.completed ? 1 : 0,
    totalFiles: 1,
    transferredBytes: state == DownloadTaskState.completed ? total : transferred,
    totalBytes: total,
    currentFileBytes: 0,
    currentFileSizeBytes: total,
    activeFiles: state == DownloadTaskState.downloading ? 1 : 0,
    retryAttempt: 0,
    maxRetries: 3,
    speedBytesPerSecond: speed,
  );
}

void main() {
  test('formatEta handles seconds, minutes, hours, and non-positive values',
      () {
    expect(formatEta(0, 1000), isNull);
    expect(formatEta(1000, 0), isNull);
    expect(formatEta(45 * 1024, 1024), '剩余约 45 秒');
    expect(formatEta(120 * 1024, 1024), '剩余约 2 分钟');
    expect(formatEta(125 * 1024, 1024), '剩余约 2 分 5 秒');
    expect(formatEta(3600 * 1024, 1024), '剩余约 1 小时');
    expect(formatEta(3900 * 1024, 1024), '剩余约 1 小时 5 分');
  });

  test('resolveTaskWorkMetadata resolves cached and feed metadata', () {
    const state = AppState(
      workMetadataById: {
        'RJ01000001': WorkMetadataBrief(
          workId: 'RJ01000001',
          title: 'Cached Title',
          coverUrl: '',
        ),
      },
      popularWorks: [
        WorkSummaryView(
          workId: 'RJ01000002',
          title: 'Popular Title',
          circle: 'Circle',
          coverUrl: '',
          hasSubtitle: true,
        ),
      ],
    );
    expect(resolveTaskWorkMetadata(state, 'rj01000001')?.title, 'Cached Title');
    expect(
      resolveTaskWorkMetadata(state, 'RJ01000002')?.title,
      'Popular Title',
    );
    expect(resolveTaskWorkMetadata(state, 'RJ99999999'), isNull);
  });

  testWidgets(
      'DownloadTaskCard shows title, ETA, clean label, and open folder action',
      (tester) async {
    final controller = _P1FakeController(const AppState(initialized: true));
    addTearDown(controller.dispose);
    String? openedPath;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              DownloadTaskCard(
                controller: controller,
                task: _task(
                  id: 't-dl',
                  workId: 'RJ01000010',
                  state: DownloadTaskState.downloading,
                  transferred: 1024,
                  total: 11 * 1024,
                  speed: 1024,
                ),
                workMetadata: const WorkMetadataBrief(
                  workId: 'RJ01000010',
                  title: '正在下载的作品标题',
                  coverUrl: '',
                ),
                libraryRoot: r'D:\Library',
              ),
              DownloadTaskCard(
                controller: controller,
                task: _task(
                  id: 't-done',
                  workId: 'RJ01000011',
                  state: DownloadTaskState.completed,
                ),
                libraryRoot: r'D:\Library',
                onOpenFolder: (path) async {
                  openedPath = path;
                },
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('正在下载的作品标题'), findsOneWidget);
    expect(find.text('新作品下载'), findsWidgets);
    expect(find.textContaining('Work Root'), findsNothing);
    expect(find.byKey(const Key('downloadTaskEta-t-dl')), findsOneWidget);
    expect(find.text('剩余约 10 秒'), findsOneWidget);

    await tester.tap(find.byKey(const Key('openTaskFolder-t-done')));
    await tester.pump();
    expect(openedPath, r'D:\Library\RJ01000011');
  });

  testWidgets(
      'download queue supports filter chips, search, and batch actions',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = _P1FakeController(
      AppState(
        initialized: true,
        libraryRoot: r'D:\Library',
        accountStatus: AccountStatus.authenticated,
        workMetadataById: const {
          'RJ01000001': WorkMetadataBrief(
            workId: 'RJ01000001',
            title: 'Alpha Track',
            coverUrl: '',
          ),
        },
        downloadTasks: [
          _task(
            id: 't1',
            workId: 'RJ01000001',
            state: DownloadTaskState.downloading,
          ),
          _task(
            id: 't2',
            workId: 'RJ01000002',
            state: DownloadTaskState.paused,
          ),
          _task(
            id: 't3',
            workId: 'RJ01000003',
            state: DownloadTaskState.failed,
          ),
          _task(
            id: 't4',
            workId: 'RJ01000004',
            state: DownloadTaskState.completed,
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();

    // NavigationRail shows badge count (active t1 + failed t3 = 2).
    expect(find.byKey(const Key('downloadsNavBadge')), findsOneWidget);
    expect(find.text('2'), findsWidgets);

    await tester.tap(find.text('下载'));
    await tester.pump();

    // Filter to failed only.
    await tester.tap(find.byKey(const Key('queueFilter-failed')));
    await tester.pump();
    expect(find.byKey(const Key('downloadTask-t3')), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-t1')), findsNothing);

    // Search by title.
    await tester.tap(find.byKey(const Key('queueFilter-all')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('downloadQueueSearchField')),
      'Alpha',
    );
    await tester.pump();
    expect(find.byKey(const Key('downloadTask-t1')), findsOneWidget);
    expect(find.byKey(const Key('downloadTask-t2')), findsNothing);

    // Clear search and test batch actions.
    await tester.enterText(
      find.byKey(const Key('downloadQueueSearchField')),
      '',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('pauseAllDownloadsButton')));
    await tester.tap(find.byKey(const Key('resumeAllDownloadsButton')));
    await tester.tap(find.byKey(const Key('retryAllFailedDownloadsButton')));
    await tester.tap(find.byKey(const Key('clearCompletedDownloadsButton')));
    await tester.pump();

    expect(controller.pauseAllCalls, 1);
    expect(controller.resumeAllCalls, 1);
    expect(controller.retryAllFailedCalls, 1);
    expect(controller.clearCompletedCalls, 1);
    expect(find.byKey(const Key('downloadTask-t4')), findsNothing);
  });

  testWidgets(
      'discovery supports local filters, quick download, batch select, and external link',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? openedUrl;
    final controller = _P1FakeController(
      const AppState(
        initialized: true,
        libraryRoot: r'D:\Library',
        accountStatus: AccountStatus.authenticated,
        popularWorks: [
          WorkSummaryView(
            workId: 'RJ01000020',
            title: 'Unowned Rain',
            circle: 'CircleA',
            coverUrl: '',
            hasSubtitle: true,
            isDownloaded: false,
          ),
          WorkSummaryView(
            workId: 'RJ01000021',
            title: 'Owned Ocean',
            circle: 'CircleB',
            coverUrl: '',
            hasSubtitle: true,
            isDownloaded: true,
          ),
        ],
        selectedWork: WorkDetailView(
          workId: 'RJ01000020',
          title: 'Unowned Rain',
          circle: 'CircleA',
          coverUrl: '',
          hasSubtitle: true,
          fileCount: 1,
          totalSizeBytes: 1024,
          tree: [],
        ),
      ),
    );
    addTearDown(controller.dispose);

    // First verify work detail external link.
    await tester.pumpWidget(
      AsmrSyncApp(
        controller: controller,
        openExternalUrl: (url) async {
          openedUrl = url;
        },
      ),
    );
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    await tester.tap(find.byKey(const Key('openWorkInBrowserButton')));
    await tester.pump();
    expect(openedUrl, 'https://asmr.one/work/RJ01000020');

    // Now test discovery feed list filters, quick download, and batch mode.
    final feedController = _P1FakeController(
      const AppState(
        initialized: true,
        libraryRoot: r'D:\Library',
        accountStatus: AccountStatus.authenticated,
        popularWorks: [
          WorkSummaryView(
            workId: 'RJ01000020',
            title: 'Unowned Rain',
            circle: 'CircleA',
            coverUrl: '',
            hasSubtitle: true,
            isDownloaded: false,
          ),
          WorkSummaryView(
            workId: 'RJ01000021',
            title: 'Owned Ocean',
            circle: 'CircleB',
            coverUrl: '',
            hasSubtitle: true,
            isDownloaded: true,
          ),
        ],
      ),
    );
    addTearDown(feedController.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: feedController));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    // Hide downloaded filter.
    await tester.tap(find.byKey(const Key('discoveryHideDownloadedChip')));
    await tester.pump();
    expect(find.text('Unowned Rain'), findsOneWidget);
    expect(find.text('Owned Ocean'), findsNothing);

    // Quick download button.
    await tester.tap(find.byKey(const Key('quickDownloadWork-RJ01000020')));
    await tester.pump();
    expect(feedController.quickDownloadedIds, ['RJ01000020']);

    // Local text filter.
    await tester.tap(find.byKey(const Key('discoveryHideDownloadedChip')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('discoveryLocalFilterField')),
      'Ocean',
    );
    await tester.pump();
    expect(find.text('Owned Ocean'), findsOneWidget);
    expect(find.text('Unowned Rain'), findsNothing);

    // Clear filter and enter batch mode.
    await tester.enterText(
      find.byKey(const Key('discoveryLocalFilterField')),
      '',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('discoveryBatchModeButton')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('batchSelectPageButton')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('batchDownloadSelectedButton')));
    await tester.pump();

    expect(feedController.batchDownloadedIds, ['RJ01000020', 'RJ01000021']);
  });

  testWidgets('logs page supports open folder, export file, and copy summary',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    String? openedFolder;
    String? exportedReport;
    final controller = _P1FakeController(
      AppState(
        initialized: true,
        libraryRoot: '',
        logsDirectory: r'D:\ASMR\data\logs',
        logs: [
          LogEntry(
            id: 7,
            occurredAtUtc: DateTime.utc(2026, 12, 26, 1, 0),
            level: LogLevel.warning,
            eventCode: 'retry_scheduled',
            message: '临时网络波动，准备重试。',
            workId: 'RJ01000099',
            taskId: 'task-7',
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      AsmrSyncApp(
        controller: controller,
        openFolder: (path) async {
          openedFolder = path;
        },
        onExportDiagnostics: ({
          required String logsDirectory,
          required String reportContent,
        }) async {
          exportedReport = reportContent;
          return File('$logsDirectory\\diag.txt');
        },
      ),
    );
    await tester.pump();

    // Missing libraryRoot triggers settings badge.
    final badge = tester.widget<Badge>(
      find.byKey(const Key('settingsUpdateBadge')),
    );
    expect(badge.isLabelVisible, isTrue);

    await tester.tap(find.text('设置'));
    await tester.pump();
    await tester.tap(find.text('日志与诊断'));
    await tester.pump();

    expect(find.textContaining('作品 RJ01000099'), findsOneWidget);
    expect(find.textContaining('任务 task-7'), findsOneWidget);

    await tester.tap(find.byKey(const Key('openLogsDirectoryButton')));
    await tester.pump();
    expect(openedFolder, r'D:\ASMR\data\logs');

    await tester.tap(find.byKey(const Key('exportLogsButton')));
    await tester.pump();
    expect(exportedReport, contains('retry_scheduled'));
    expect(exportedReport, contains('RJ01000099'));

    await tester.tap(find.byKey(const Key('copyLogsButton')));
    await tester.pump();
    expect(copiedText, contains('ASMR Sync 诊断报告'));
    expect(copiedText, contains('临时网络波动'));
  });
}
