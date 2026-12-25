import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/main.dart';
import 'package:asmr_sync/ui/formatters.dart';

class _P0FakeController extends AppController {
  _P0FakeController(this._state);

  AppState _state;
  int syncNowCalls = 0;
  int saveSettingsCalls = 0;

  @override
  AppState get state => _state;

  @override
  Future<void> initialize() async {}

  @override
  void setLibraryRootDraft(String value) {
    _state = _state.copyWith(libraryRoot: value, clearMessages: true);
    notifyListeners();
  }

  @override
  void setFinalizeDirectoryDraft(String value) {}

  @override
  void setSpeedLimitBytesPerSecondDraft(String value) {
    final parsed = int.tryParse(value);
    if (parsed != null) {
      _state = _state.copyWith(
        speedLimitBytesPerSecond: parsed,
        clearMessages: true,
      );
      notifyListeners();
    }
  }

  @override
  Future<void> saveSettings() async {
    saveSettingsCalls++;
    _state = _state.copyWith(busy: false, notice: '设置已保存');
    notifyListeners();
  }

  @override
  Future<void> syncNow() async {
    syncNowCalls++;
  }

  @override
  Future<void> login({required String name, required String password}) async {}

  @override
  Future<void> logout() async {}

  @override
  void setDiscoveryQueryDraft(String value) {}

  @override
  Future<void> submitDiscovery() async {}

  @override
  void setDiscoveryFeed(DiscoveryFeedKind feed) {
    _state = _state.copyWith(discoveryFeed: feed);
    notifyListeners();
  }

  @override
  Future<void> loadRecommendedWorks({bool refresh = false}) async {
    _state = _state.copyWith(recommendedLoginRequired: true);
    notifyListeners();
  }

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
  test('speed limit conversion helpers handle MB/s, KB/s, decimals, and zero',
      () {
    expect(preferredSpeedLimitUnit(0), SpeedLimitUnit.megabytesPerSecond);
    expect(
      preferredSpeedLimitUnit(5 * 1024 * 1024),
      SpeedLimitUnit.megabytesPerSecond,
    );
    expect(
      preferredSpeedLimitUnit(1500 * 1024),
      SpeedLimitUnit.kilobytesPerSecond,
    );
    expect(
      formatSpeedLimitForInput(0, SpeedLimitUnit.megabytesPerSecond),
      '0',
    );
    expect(
      formatSpeedLimitForInput(
        (1.5 * 1024 * 1024).round(),
        SpeedLimitUnit.megabytesPerSecond,
      ),
      '1.5',
    );
    expect(
      parseSpeedLimitInputToBytes('1.5', SpeedLimitUnit.megabytesPerSecond),
      (1.5 * 1024 * 1024).round(),
    );
    expect(
      parseSpeedLimitInputToBytes('512', SpeedLimitUnit.kilobytesPerSecond),
      512 * 1024,
    );
    expect(
      parseSpeedLimitInputToBytes('', SpeedLimitUnit.megabytesPerSecond),
      0,
    );
    expect(
      parseSpeedLimitInputToBytes('-1', SpeedLimitUnit.megabytesPerSecond),
      isNull,
    );
  });

  testWidgets(
      'discovery uses Chinese feed label and navigates unauthenticated users to account settings',
      (tester) async {
    final controller = _P0FakeController(
      const AppState(
        initialized: true,
        accountStatus: AccountStatus.loggedOut,
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('发现'));
    await tester.pump();

    expect(find.text('All works'), findsNothing);
    expect(find.text('全部作品'), findsOneWidget);

    await tester.tap(find.text('推荐作品'));
    await tester.pump();

    expect(find.textContaining('设置 → 目录与账号'), findsOneWidget);
    expect(find.textContaining('「首页」登录'), findsNothing);
    await tester.tap(find.byKey(const Key('discoveryGoToLoginButton')));
    await tester.pump();

    expect(find.text('ASMR.one 账号'), findsOneWidget);
  });

  testWidgets(
      'home shows readiness warnings, status bar, quick sync, and corrected rules link',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = _P0FakeController(
      AppState(
        initialized: true,
        libraryRoot: '',
        accountStatus: AccountStatus.loginExpired,
        automaticScheduleStatus: AutomaticScheduleStatus(
          config: const AutomaticScheduleConfig(
            enabled: true,
            timeOfDay: '03:00',
            timezone: 'Asia/Shanghai',
            maxNewWorksPerDay: 5,
            maxDownloadBytesPerDay: 20 * 1024 * 1024 * 1024,
          ),
          usage: const AutomaticBudgetUsage(
            day: '2026-12-26',
            newWorksStarted: 2,
            downloadedBytes: 2 * 1024 * 1024 * 1024,
          ),
          nextRunAtEpochSeconds:
              DateTime.utc(2026, 12, 26, 19, 0).millisecondsSinceEpoch ~/ 1000,
        ),
        downloadTasks: const [
          DownloadTaskView(
            taskId: 't-1',
            workId: 'RJ01000001',
            state: DownloadTaskState.downloading,
            completedFiles: 0,
            totalFiles: 1,
            transferredBytes: 1024,
            totalBytes: 4096,
            currentFileBytes: 1024,
            currentFileSizeBytes: 4096,
            activeFiles: 1,
            retryAttempt: 0,
            maxRetries: 3,
            speedBytesPerSecond: 2 * 1024 * 1024,
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();

    expect(find.byKey(const Key('homeReadinessCard')), findsOneWidget);
    expect(find.byKey(const Key('homeConfigureLibraryButton')), findsOneWidget);
    expect(find.byKey(const Key('homeReloginButton')), findsOneWidget);
    expect(find.byKey(const Key('homeStatusBar')), findsOneWidget);
    expect(find.byKey(const Key('homeTotalSpeed')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('homeTotalSpeed'))).data,
      contains('2.00 MB/s'),
    );
    expect(find.textContaining('「规则」页预览'), findsOneWidget);

    // Sync now button is disabled while libraryRoot is empty.
    final syncBtn = tester.widget<FilledButton>(
      find.byKey(const Key('homeSyncNowButton')),
    );
    expect(syncBtn.onPressed, isNull);

    // Navigate to rules from empty-state CTA.
    final rulesBtn = find.byKey(const Key('homeOpenRulesButton'));
    await tester.ensureVisible(rulesBtn);
    await tester.tap(rulesBtn);
    await tester.pump();
    expect(find.byKey(const Key('rulesSubPageSwitch')), findsOneWidget);
  });

  testWidgets(
      'settings shows unsaved changes banner, converts MB/s and KB/s, and marks theme auto-save',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = _P0FakeController(
      const AppState(initialized: true, libraryRoot: r'D:\Library'),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(AsmrSyncApp(controller: controller));
    await tester.pump();
    await tester.tap(find.text('设置'));
    await tester.pump();

    expect(find.byKey(const Key('settingsUnsavedBanner')), findsNothing);

    await tester.enterText(find.byKey(const Key('speedLimitField')), '1.5');
    await tester.pump();
    expect(
      controller.state.speedLimitBytesPerSecond,
      (1.5 * 1024 * 1024).round(),
    );
    expect(find.byKey(const Key('settingsUnsavedBanner')), findsOneWidget);

    // Switch unit to KB/s.
    await tester.tap(find.byKey(const Key('speedLimitUnitSelector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('KB/s').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('speedLimitField')), '500');
    await tester.pump();
    expect(controller.state.speedLimitBytesPerSecond, 500 * 1024);

    // Quick save clears unsaved banner.
    await tester.tap(find.byKey(const Key('settingsQuickSaveButton')));
    await tester.pump();
    expect(controller.saveSettingsCalls, 1);
    expect(find.byKey(const Key('settingsUnsavedBanner')), findsNothing);

    // Appearance card shows auto-save chip.
    await tester.tap(find.text('外观与系统'));
    await tester.pump();
    expect(find.byKey(const Key('appearanceAutoSaveChip')), findsOneWidget);
    expect(find.text('即时生效'), findsOneWidget);
  });
}
