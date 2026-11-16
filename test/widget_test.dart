import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/main.dart';

class FakeAppController extends AppController {
  FakeAppController(this._state);

  AppState _state;
  String? savedLibraryRoot;
  String? savedFinalizeDirectory;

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
  Future<void> saveSettings() async {
    savedLibraryRoot = _state.libraryRoot;
    savedFinalizeDirectory = _state.finalizeDirectory;
    _state = _state.copyWith(notice: '设置已保存');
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
}

void main() {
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
    await tester.tap(find.text('设置'));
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
    await tester.tap(find.text('保存设置'));
    await tester.pump();

    expect(controller.savedLibraryRoot, r'E:\Kikoeru');
    expect(controller.savedFinalizeDirectory, r'E:\Kikoeru-finalize');
    expect(find.text('设置已保存'), findsOneWidget);
  });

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
