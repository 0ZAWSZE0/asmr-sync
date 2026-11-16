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
  void closeWorkDetail() {
    detailClosed = true;
    _state = _state.copyWith(selectedWork: null);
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

    await tester.enterText(
      find.byKey(const Key('discoveryQueryField')),
      '耳舐め',
    );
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
          .getTopLeft(
            find.byKey(const Key('remoteTreeRow-01_本編/01_耳舐め.mp3')),
          )
          .dx;
      expect(nestedFileX, greaterThan(folderX));
    },
  );

  testWidgets('catalog errors are visible in the discovery page', (
    tester,
  ) async {
    final controller = FakeDiscoveryController(
      const AppState(initialized: true),
    );
    addTearDown(controller.dispose);
    controller.setSearchOutcome(
      error: '未找到该作品，请检查作品 ID 或链接。',
    );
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
}
