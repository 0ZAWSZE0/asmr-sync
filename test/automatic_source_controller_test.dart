import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/app/rust_app_controller.dart';

class FakeAutomaticSourceGateway implements AutomaticSourceGateway {
  AutomaticSourceConfig? savedConfig;
  AutomaticSourcePreview? previewResult;
  Object? error;

  @override
  Future<List<AutomaticSourceConfig>> save(AutomaticSourceConfig config) async {
    final failure = error;
    if (failure != null) {
      throw failure;
    }
    savedConfig = config;
    return [config];
  }

  @override
  Future<AutomaticSourcePreview> preview() async {
    final failure = error;
    if (failure != null) {
      throw failure;
    }
    return previewResult ??
        const AutomaticSourcePreview(
          candidates: [],
          sources: [],
          accountStatus: AccountStatus.loggedOut,
          accountUserName: null,
        );
  }
}

AutomaticSourceConfig sourceConfig({
  AutomaticSourceKind kind = AutomaticSourceKind.popular,
  bool enabled = true,
}) {
  return AutomaticSourceConfig(
    kind: kind,
    enabled: enabled,
    topN: 30,
    pageStart: 2,
    pageEnd: 3,
    filters: const AutomaticSourceFilterConfig(
      subtitleOnly: true,
      ageCategories: ['r15'],
      releaseFrom: '2026-01-01',
      releaseTo: '2026-12-31',
      circles: ['Fixture circle'],
      voiceActors: ['Fixture VA'],
      tags: ['Fixture tag'],
      minRating: 4.5,
      minSales: 1000,
      exclusionRules: [],
    ),
  );
}

void main() {
  test('controller saves source edits and independent enabled state', () async {
    final gateway = FakeAutomaticSourceGateway();
    final controller = RustAppController(
      automaticSourceGateway: gateway,
      initialState: const AppState(initialized: true),
    );
    addTearDown(controller.dispose);

    final edited = sourceConfig();
    await controller.saveAutomaticSource(edited);

    expect(gateway.savedConfig, edited);
    expect(controller.state.automaticSources.single.enabled, isTrue);
    expect(controller.state.automaticSources.single.topN, 30);
    expect(controller.state.automaticSourcesBusy, isFalse);

    final disabled = edited.copyWith(enabled: false);
    await controller.saveAutomaticSource(disabled);

    expect(controller.state.automaticSources.single.enabled, isFalse);
    expect(controller.state.automaticSources.single.topN, 30);
  });

  test('controller exposes preview candidates and recommendation login-required state', () async {
    final gateway = FakeAutomaticSourceGateway()
      ..previewResult = const AutomaticSourcePreview(
        candidates: [
          AutomaticCandidate(
            source: AutomaticSourceKind.popular,
            sourceRank: 1,
            workId: 'RJ01700554',
            title: 'Preview fixture',
            circle: 'Fixture circle',
            coverUrl: 'https://fixture.invalid/cover.jpg',
            hasSubtitle: true,
            releaseDate: '2026-08-29',
            createDate: '2026-10-11',
            ageCategory: 'r15',
            durationSeconds: 603,
            price: 1320,
            downloadCount: 7960,
            rating: 4.87,
            reviewCount: 6,
            tags: ['耳舐め'],
            voiceActors: ['Fixture VA'],
            status: AutomaticCandidateStatus.included,
            filterReasons: [],
            excludedFiles: [],
            estimatedSizeBytes: null,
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
        accountStatus: AccountStatus.loginExpired,
        accountUserName: null,
      );
    final controller = RustAppController(
      automaticSourceGateway: gateway,
      initialState: const AppState(initialized: true),
    );
    addTearDown(controller.dispose);

    await controller.previewAutomaticSources();

    expect(
      controller.state.automaticPreview?.candidates.single.workId,
      'RJ01700554',
    );
    expect(
      controller.state.automaticPreview?.sources.last.state,
      AutomaticSourcePreviewState.loginRequired,
    );
    expect(controller.state.accountStatus, AccountStatus.loginExpired);
    expect(controller.state.automaticPreviewBusy, isFalse);
    expect(controller.state.automaticPreviewError, isNull);
  });
}
