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

  testWidgets(
    'candidate preview keeps long exclusion details behind a dialog',
    (tester) async {
      const excludedPath = '01/03/03_本編/04_特典/非常长的排除文件路径/声优访谈与字幕附加文件.txt';
      final candidate = AutomaticCandidate(
        workId: 'RJ01716098',
        title: '简洁展示候选作品',
        circle: '社团',
        coverUrl: '',
        hasSubtitle: true,
        source: AutomaticSourceKind.recommended,
        sourceLabel: '推荐',
        sourceRank: 1,
        tags: const ['标签'],
        voiceActors: const ['声优'],
        status: AutomaticCandidateStatus.included,
        filterReasons: const [],
        excludedFiles: const [
          CandidateExcludedFileView(
            path: excludedPath,
            matchedRules: [
              ExclusionRuleMatchView(
                kind: ExclusionRuleKind.fileExtension,
                value: 'txt',
              ),
            ],
          ),
        ],
        estimatedSizeBytes: 1024 * 1024,
        sizeBasis: CandidateSizeBasis.plannedSelection,
      );
      final preview = AutomaticSourcePreview(
        sources: const [
          AutomaticSourceResult(
            kind: AutomaticSourceKind.recommended,
            sourceKey: 'recommended',
            sourceLabel: '推荐',
            state: AutomaticSourcePreviewState.ready,
            candidateCount: 1,
          ),
        ],
        candidates: [candidate],
        skipped: const [],
        accountStatus: AccountStatus.loggedOut,
        accountUserName: null,
      );

      await tester.binding.setSurfaceSize(const Size(1280, 900));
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

      expect(find.text('排除 1 个文件'), findsOneWidget);
      expect(find.textContaining(excludedPath), findsNothing);

      await tester.tap(find.byKey(const Key('candidateDetails-RJ01716098')));
      await tester.pumpAndSettle();

      expect(find.text('RJ01716098 详情'), findsOneWidget);
      expect(find.textContaining(excludedPath), findsOneWidget);
    },
  );

  testWidgets('skipped candidates stay collapsed and keep their covers', (
    tester,
  ) async {
    final skippedCandidate = AutomaticCandidate(
      workId: 'RJ01723457',
      title: '已经存在的作品',
      circle: '社团',
      coverUrl: '',
      hasSubtitle: true,
      source: AutomaticSourceKind.recommended,
      sourceLabel: '推荐',
      sourceRank: 1,
      tags: const [],
      voiceActors: const [],
      status: AutomaticCandidateStatus.included,
      filterReasons: const [],
      excludedFiles: const [],
      sizeBasis: CandidateSizeBasis.unavailable,
    );
    final preview = AutomaticSourcePreview(
      sources: const [
        AutomaticSourceResult(
          kind: AutomaticSourceKind.recommended,
          sourceKey: 'recommended',
          sourceLabel: '推荐',
          state: AutomaticSourcePreviewState.ready,
          candidateCount: 1,
        ),
      ],
      candidates: const [],
      skipped: [
        AutomaticCandidateSkip(
          candidate: skippedCandidate,
          kind: AutomaticCandidateSkipKind.alreadyDownloaded,
          reason: '媒体库根目录的直接子目录已经存在。',
        ),
      ],
      accountStatus: AccountStatus.loggedOut,
      accountUserName: null,
    );

    await tester.binding.setSurfaceSize(const Size(1280, 900));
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

    expect(find.text('已排除 / 跳过（1）'), findsOneWidget);
    expect(
      find.byKey(const Key('skippedCandidateCover-RJ01723457')),
      findsNothing,
    );
    expect(find.text('媒体库根目录的直接子目录已经存在。'), findsNothing);

    await tester.tap(find.text('已排除 / 跳过（1）'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('skippedCandidateCover-RJ01723457')),
      findsOneWidget,
    );
    expect(find.text('媒体库根目录的直接子目录已经存在。'), findsOneWidget);
  });
}
