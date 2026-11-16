import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/main.dart';

class FakeAppController extends AppController {
  FakeAppController(this._state);

  AppState _state;
  String? savedLibraryRoot;
  String? savedFinalizeDirectory;
  String? submittedName;
  String? submittedPassword;
  int logoutCalls = 0;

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
