import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/rules/automatic_sources_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('automatic candidate preview paginates 10 works per page', (
    tester,
  ) async {
    final candidates = List<AutomaticCandidate>.generate(
      12,
      (index) => AutomaticCandidate(
        workId: 'RJ0100${(index + 1).toString().padLeft(4, '0')}',
        title: '候选作品 ${index + 1}',
        circle: '社团',
        coverUrl: '',
        hasSubtitle: false,
        source: AutomaticSourceKind.popular,
        sourceRank: index + 1,
        tags: const [],
        voiceActors: const [],
        status: AutomaticCandidateStatus.included,
        filterReasons: const [],
        excludedFiles: const [],
        sizeBasis: CandidateSizeBasis.unavailable,
      ),
    );
    final preview = AutomaticSourcePreview(
      sources: const [
        AutomaticSourceResult(
          kind: AutomaticSourceKind.popular,
          sourceKey: 'popular',
          sourceLabel: '热门',
          state: AutomaticSourcePreviewState.ready,
          candidateCount: 12,
        ),
      ],
      candidates: candidates,
      skipped: const [],
      accountStatus: AccountStatus.loggedOut,
      accountUserName: null,
    );

    await tester.binding.setSurfaceSize(const Size(1280, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AutomaticCandidatePreview(preview: preview),
          ),
        ),
      ),
    );

    expect(find.text('第 1 / 2 页 · 共 12 个作品'), findsOneWidget);
    expect(find.text('候选作品 1'), findsOneWidget);
    expect(find.text('候选作品 10'), findsOneWidget);
    expect(find.text('候选作品 11'), findsNothing);

    final nextButton = find.byKey(const Key('automaticPreviewNextPageButton'));
    await tester.ensureVisible(nextButton);
    await tester.pump();
    await tester.tap(nextButton);
    await tester.pump();

    expect(find.text('第 2 / 2 页 · 共 12 个作品'), findsOneWidget);
    expect(find.text('候选作品 1'), findsNothing);
    expect(find.text('候选作品 11'), findsOneWidget);
    expect(find.text('候选作品 12'), findsOneWidget);

    final prevButton = find.byKey(const Key('automaticPreviewPrevPageButton'));
    await tester.ensureVisible(prevButton);
    await tester.pump();
    await tester.tap(prevButton);
    await tester.pump();

    expect(find.text('第 1 / 2 页 · 共 12 个作品'), findsOneWidget);
    expect(find.text('候选作品 1'), findsOneWidget);
  });
}
