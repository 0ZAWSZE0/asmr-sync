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
}
