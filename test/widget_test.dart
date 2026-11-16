import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/main.dart';

class FakeAppController extends AppController {
  FakeAppController(this._state);

  AppState _state;
  String? savedLibraryRoot;
  String? savedFinalizeDirectory;
  int? savedMaxConcurrentWorks;
  int? savedFilesPerWork;
  int? savedTimeoutSeconds;
  int? savedSpeedLimit;
  int? savedMaxRetries;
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
  Future<void> saveSettings() async {
    savedLibraryRoot = _state.libraryRoot;
    savedFinalizeDirectory = _state.finalizeDirectory;
    savedMaxConcurrentWorks = _state.maxConcurrentWorks;
    savedFilesPerWork = _state.filesPerWork;
    savedTimeoutSeconds = _state.timeoutSeconds;
    savedSpeedLimit = _state.speedLimitBytesPerSecond;
    savedMaxRetries = _state.maxRetries;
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
}

void main() {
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
      subtitleOnly: true,
      releaseFrom: '2026-01-01',
      releaseTo: '2026-12-31',
      circles: ['Fixture circle'],
      voiceActors: ['Fixture VA'],
      tags: ['Fixture tag'],
      minRating: 4.5,
      minSales: 1000,
    );
    const recommended = AutomaticSourceConfig(
      kind: AutomaticSourceKind.recommended,
      enabled: false,
      topN: 100,
      pageStart: 1,
      pageEnd: 1,
      subtitleOnly: true,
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
    expect(find.text('大小未知（候选列表无可靠大小）'), findsOneWidget);
    expect(find.text('个性化推荐需要有效登录。'), findsOneWidget);
    expect(find.byKey(const Key('candidateDownloadButton')), findsNothing);
  });

  testWidgets('user can review and save Library Root and finalize settings', (
    tester,
  ) async {
    final controller = FakeAppController(
      const AppState(
        initialized: true,
        libraryRoot: r'D:\Media\ASMR',
        finalizeDirectory: r'D:\Media\ASMR-finalize',
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();

    expect(find.text('ASMR Sync'), findsOneWidget);
    expect(find.text('媒体库根目录'), findsOneWidget);
    expect(find.text('网络盘最终目录'), findsOneWidget);
    expect(find.text(r'D:\Media\ASMR'), findsOneWidget);
    expect(find.text(r'D:\Media\ASMR-finalize'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('libraryRootField')),
      r'E:\Kikoeru',
    );
    await tester.enterText(
      find.byKey(const Key('finalizeDirectoryField')),
      r'E:\Kikoeru-finalize',
    );
    final saveButton = find.byKey(const Key('saveSettingsButton'));
    await tester.ensureVisible(saveButton);
    await tester.pump();
    tester.widget<FilledButton>(saveButton).onPressed!();
    await tester.pump();

    expect(controller.savedLibraryRoot, r'E:\Kikoeru');
    expect(controller.savedFinalizeDirectory, r'E:\Kikoeru-finalize');
    expect(find.text('设置已保存'), findsOneWidget);
  });

  testWidgets('user can configure and save download resource limits', (
    tester,
  ) async {
    final controller = FakeAppController(const AppState(initialized: true));
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();

    expect(find.text('下载资源限制'), findsOneWidget);
    expect(find.textContaining('每个文件固定使用单连接'), findsOneWidget);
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
    await tester.enterText(find.byKey(const Key('speedLimitField')), '1500000');
    await tester.enterText(find.byKey(const Key('maxRetriesField')), '4');
    final saveButton = find.byKey(const Key('saveSettingsButton'));
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();

    expect(controller.savedMaxConcurrentWorks, 2);
    expect(controller.savedFilesPerWork, 3);
    expect(controller.savedTimeoutSeconds, 45);
    expect(controller.savedSpeedLimit, 1500000);
    expect(controller.savedMaxRetries, 4);
  });

  testWidgets('logged-out user can submit ASMR.one credentials', (
    tester,
  ) async {
    final controller = FakeAppController(const AppState(initialized: true));
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();

    expect(find.text('ASMR.one 账号'), findsOneWidget);
    expect(find.text('未登录'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('accountNameField')), 'alice');
    await tester.enterText(
      find.byKey(const Key('accountPasswordField')),
      'correct horse battery staple',
    );
    await tester.tap(find.byKey(const Key('loginButton')));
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
}
