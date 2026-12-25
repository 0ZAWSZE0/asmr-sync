import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/app/rust_app_controller.dart';

class FakeCandidateQueueGateway implements CandidateQueueGateway {
  FakeCandidateQueueGateway({
    required this.queueResult,
    required this.refreshResult,
    required this.deleteResult,
  });

  List<AutomaticCandidateQueueItem> queueResult;
  AutomaticCandidateRefresh refreshResult;
  List<AutomaticCandidateQueueItem> deleteResult;
  int queueCalls = 0;
  int refreshCalls = 0;
  String? deletedQueueId;
  String? executedQueueId;
  AutomaticCandidateExecution? executeResult;

  @override
  Future<List<AutomaticCandidateQueueItem>> queue() async {
    queueCalls++;
    return queueResult;
  }

  @override
  Future<AutomaticCandidateRefresh> refresh() async {
    refreshCalls++;
    return refreshResult;
  }

  @override
  Future<List<AutomaticCandidateQueueItem>> delete(String queueId) async {
    deletedQueueId = queueId;
    return deleteResult;
  }

  @override
  Future<AutomaticCandidateExecution> execute(String queueId) async {
    executedQueueId = queueId;
    return executeResult ??
        (throw StateError('candidate execution result was not configured'));
  }
}

class FakeDownloadGateway implements DownloadGateway {
  final StreamController<DownloadTaskView> eventsController =
      StreamController<DownloadTaskView>.broadcast();
  bool clearQueuesCalled = false;

  @override
  Future<Stream<DownloadTaskView>> events() async => eventsController.stream;

  @override
  Future<List<DownloadTaskView>> tasks() async => const [];

  @override
  Future<DownloadSelectionPlanView> planAudioPriority(WorkDetailView work) {
    throw UnimplementedError();
  }

  @override
  Future<DownloadTaskView> start(
    WorkDetailView work,
    Set<String> selectedPaths,
  ) {
    throw UnimplementedError();
  }

  @override
  Future<DownloadTaskView> pause(String taskId) {
    throw UnimplementedError();
  }

  @override
  Future<DownloadTaskView> resume(String taskId) {
    throw UnimplementedError();
  }

  @override
  Future<DownloadTaskView> restart(String taskId) {
    throw UnimplementedError();
  }

  @override
  Future<DownloadTaskView> cancel(String taskId) {
    throw UnimplementedError();
  }

  @override
  Future<DownloadTaskView> cleanupStaging(String taskId) {
    throw UnimplementedError();
  }

  @override
  Future<void> clearQueues() async {
    clearQueuesCalled = true;
  }

  @override
  Future<int> clearCompleted() async => 0;
}

DownloadTaskView automaticTask({
  required DownloadTaskState state,
  String? currentFilePath,
  int currentFileBytes = 0,
  int transferredBytes = 0,
  String? errorCode,
  String? errorMessage,
}) {
  return DownloadTaskView(
    taskId: 'task-7',
    workId: 'RJ01700554',
    state: state,
    currentFilePath: currentFilePath,
    completedFiles: 0,
    totalFiles: 2,
    transferredBytes: transferredBytes,
    totalBytes: 1234,
    currentFileBytes: currentFileBytes,
    currentFileSizeBytes: 1000,
    activeFiles: 1,
    retryAttempt: 0,
    maxRetries: 3,
    stagingPath: '/tmp/staging/RJ01700554',
    errorCode: errorCode,
    errorMessage: errorMessage,
  );
}

AutomaticCandidate candidate({
  AutomaticSourceKind source = AutomaticSourceKind.popular,
  String sourceKey = 'popular',
  String sourceLabel = '热门',
  int sourceRank = 0,
  String workId = 'RJ01700554',
}) {
  return AutomaticCandidate(
    source: source,
    sourceKey: sourceKey,
    sourceLabel: sourceLabel,
    sourceRank: sourceRank,
    workId: workId,
    title: 'Fixture candidate',
    circle: 'Fixture circle',
    coverUrl: '',
    hasSubtitle: true,
    releaseDate: '2026-08-29',
    createDate: '2026-10-11',
    ageCategory: 'r15',
    durationSeconds: 603,
    price: 1320,
    downloadCount: 7960,
    rating: 4.87,
    reviewCount: 6,
    tags: const ['fixture-tag'],
    voiceActors: const ['Fixture VA'],
    status: AutomaticCandidateStatus.included,
    filterReasons: const [],
    excludedFiles: const [],
    estimatedSizeBytes: 1234,
    sizeBasis: CandidateSizeBasis.remoteFileTreeTotal,
  );
}

AutomaticCandidateQueueItem pending({
  int queueId = 7,
  String workId = 'RJ01700554',
}) {
  return AutomaticCandidateQueueItem(
    queueId: queueId,
    candidate: candidate(workId: workId),
    status: AutomaticCandidateQueueStatus.pending,
    plannedPaths: const ['disc/track.mp3', 'cover.jpg'],
    plannedCount: 2,
    plannedSizeBytes: 1234,
  );
}

void main() {
  test(
    'controller exposes persisted pending and skipped candidate reasons',
    () async {
      final first = pending();
      final refreshed = pending(queueId: 8, workId: 'RJ01700008');
      final skip = AutomaticCandidateSkip(
        candidate: candidate(workId: 'RJ01700009'),
        kind: AutomaticCandidateSkipKind.alreadyDownloaded,
        reason: '媒体库已存在直接子目录。',
      );
      final gateway = FakeCandidateQueueGateway(
        queueResult: [first],
        refreshResult: AutomaticCandidateRefresh(
          pending: [first, refreshed],
          skipped: [skip],
          sources: const [
            AutomaticSourceResult(
              kind: AutomaticSourceKind.popular,
              sourceKey: 'popular',
              sourceLabel: '热门',
              state: AutomaticSourcePreviewState.ready,
              candidateCount: 2,
            ),
          ],
          accountStatus: AccountStatus.loggedOut,
          accountUserName: null,
        ),
        deleteResult: [refreshed],
      );
      final controller = RustAppController(
        candidateQueueGateway: gateway,
        initialState: const AppState(initialized: true),
      );
      addTearDown(controller.dispose);

      await controller.loadAutomaticCandidateQueue();
      expect(gateway.queueCalls, 1);
      expect(controller.state.automaticCandidateQueue, [first]);

      await controller.refreshAutomaticCandidates();
      expect(gateway.refreshCalls, 1);
      expect(controller.state.automaticCandidateQueue.length, 2);
      expect(
        controller.state.automaticCandidateSkipped.single.reason,
        contains('直接子目录'),
      );
      expect(
        controller.state.automaticCandidateSources.single.candidateCount,
        2,
      );
      expect(controller.state.automaticCandidateBusy, isFalse);

      await controller.deletePendingCandidate('7');
      expect(gateway.deletedQueueId, '7');
      expect(controller.state.automaticCandidateQueue, [refreshed]);
    },
  );
  test(
    'controller clears download and automatic candidate records together',
    () async {
      final downloads = FakeDownloadGateway();
      final controller = RustAppController(
        downloadGateway: downloads,
        initialState: AppState(
          initialized: true,
          downloadTasks: [automaticTask(state: DownloadTaskState.completed)],
          automaticCandidateQueue: [pending()],
          automaticCandidateSkipped: [
            AutomaticCandidateSkip(
              candidate: candidate(workId: 'RJ01700009'),
              kind: AutomaticCandidateSkipKind.alreadyDownloaded,
              reason: '媒体库已存在直接子目录。',
            ),
          ],
        ),
      );
      addTearDown(() async {
        await downloads.eventsController.close();
        controller.dispose();
      });

      await controller.clearQueues();

      expect(downloads.clearQueuesCalled, isTrue);
      expect(controller.state.downloadTasks, isEmpty);
      expect(controller.state.downloadTask, isNull);
      expect(controller.state.automaticCandidateQueue, isEmpty);
      expect(controller.state.automaticCandidateSkipped, isEmpty);
      expect(controller.state.queuesClearing, isFalse);
    },
  );

  test('controller executes one candidate and reflects download progress and failure', () async {
    final first = pending();
    final active = AutomaticCandidateQueueItem(
      queueId: first.queueId,
      candidate: first.candidate,
      status: AutomaticCandidateQueueStatus.active,
      plannedPaths: first.plannedPaths,
      plannedCount: first.plannedCount,
      plannedSizeBytes: first.plannedSizeBytes,
      taskId: 'task-7',
    );
    final gateway = FakeCandidateQueueGateway(
      queueResult: [first],
      refreshResult: AutomaticCandidateRefresh(
        pending: [first],
        skipped: const [],
        sources: const [],
        accountStatus: AccountStatus.loggedOut,
        accountUserName: null,
      ),
      deleteResult: const [],
    );
    gateway.executeResult = AutomaticCandidateExecution(
      candidate: active,
      task: automaticTask(
        state: DownloadTaskState.downloading,
        currentFilePath: 'disc/track.mp3',
        currentFileBytes: 400,
        transferredBytes: 400,
      ),
    );
    final downloads = FakeDownloadGateway();
    final controller = RustAppController(
      candidateQueueGateway: gateway,
      downloadGateway: downloads,
      initialState: AppState(
        initialized: true,
        automaticCandidateQueue: [first],
      ),
    );
    addTearDown(() async {
      await downloads.eventsController.close();
      controller.dispose();
    });

    await controller.downloadAutomaticCandidate('7');
    expect(gateway.executedQueueId, '7');
    expect(
      controller.state.automaticCandidateQueue.single.status,
      AutomaticCandidateQueueStatus.active,
    );
    expect(controller.state.downloadTask?.currentFilePath, 'disc/track.mp3');
    expect(controller.state.downloadTask?.currentFileBytes, 400);

    downloads.eventsController.add(
      automaticTask(
        state: DownloadTaskState.finalizing,
        transferredBytes: 1234,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      controller.state.automaticCandidateQueue.single.status,
      AutomaticCandidateQueueStatus.finalizing,
    );

    downloads.eventsController.add(
      automaticTask(
        state: DownloadTaskState.failed,
        errorCode: 'download_http_error',
        errorMessage: 'HTTP 403 for disc/track.mp3',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final failed = controller.state.automaticCandidateQueue.single;
    expect(failed.status, AutomaticCandidateQueueStatus.failed);
    expect(failed.reason, contains('ASMR.one 拒绝'));
    expect(failed.reason, isNot(contains('HTTP 403')));
    expect(controller.state.downloadTask?.errorMessage, contains('HTTP 403'));
  });
}
