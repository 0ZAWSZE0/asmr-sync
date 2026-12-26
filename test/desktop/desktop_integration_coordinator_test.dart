import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/desktop/desktop_integration_coordinator.dart';
import 'package:asmr_sync/desktop/desktop_ports.dart';

class FakeWindowPort implements WindowPort {
  Future<void> Function()? onCloseRequested;
  int initializeCalls = 0;
  int hideCalls = 0;
  int showAndFocusCalls = 0;
  int closeCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> initialize({
    required Future<void> Function() onCloseRequested,
  }) async {
    initializeCalls++;
    this.onCloseRequested = onCloseRequested;
  }

  Future<void> requestClose() async {
    await onCloseRequested?.call();
  }

  @override
  Future<void> hide() async {
    hideCalls++;
  }

  @override
  Future<void> showAndFocus() async {
    showAndFocusCalls++;
  }

  @override
  Future<void> close() async {
    closeCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

class FakeTrayPort implements TrayPort {
  FakeTrayPort([this.events]);

  final List<String>? events;
  final StreamController<TrayCommand> controller =
      StreamController<TrayCommand>.broadcast();
  int initializeCalls = 0;
  int disposeCalls = 0;
  bool failInitialize = false;
  final List<String> tooltips = <String>[];

  @override
  Stream<TrayCommand> get commands => controller.stream;

  @override
  Future<void> initialize() async {
    initializeCalls++;
    if (failInitialize) {
      throw StateError('tray unavailable');
    }
  }

  @override
  Future<void> updateTooltip(String tooltip) async {
    tooltips.add(tooltip);
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    events?.add('disposeTray');
    await controller.close();
  }

  void send(TrayCommand command) {
    controller.add(command);
  }
}

class FakeNotificationPort implements NotificationPort {
  FakeNotificationPort([this.events]);

  final List<String>? events;
  final StreamController<NotificationAction> controller =
      StreamController<NotificationAction>.broadcast();
  int initializeCalls = 0;
  int disposeCalls = 0;

  @override
  Stream<NotificationAction> get actions => controller.stream;

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  Future<void> show(AppNotification notification) async {}

  void sendAction(NotificationAction action) {
    controller.add(action);
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    events?.add('disposeNotifications');
    await controller.close();
  }
}

class FakeDesktopLifecycle implements DesktopLifecycle {
  FakeDesktopLifecycle([this.events]);

  final List<String>? events;
  int shutdownCalls = 0;
  int syncNowCalls = 0;
  int pauseAllCalls = 0;
  int resumeAllCalls = 0;

  @override
  Future<void> shutdown() async {
    shutdownCalls++;
    events?.add('shutdown');
    if (shutdownCompleter != null) {
      await shutdownCompleter!.future;
    }
  }

  Completer<void>? shutdownCompleter;

  @override
  Future<void> syncNow() async {
    syncNowCalls++;
    events?.add('syncNow');
  }

  @override
  Future<void> pauseAllDownloads() async {
    pauseAllCalls++;
    events?.add('pauseAll');
  }

  @override
  Future<void> resumeAllDownloads() async {
    resumeAllCalls++;
    events?.add('resumeAll');
  }
}

class FakeLogRepository implements LogRepository {
  FakeLogRepository([this.events]);

  final List<String>? events;
  int flushCalls = 0;

  @override
  Future<void> flush() async {
    flushCalls++;
    events?.add('flushLogs');
  }

  @override
  Future<LogPage> query(LogQuery query) async => const LogPage(entries: []);

  @override
  Future<int> applyRetention(int days) async => days;
}

DesktopIntegrationCoordinator coordinator({
  required FakeWindowPort window,
  required FakeTrayPort tray,
  required FakeNotificationPort notifications,
  required FakeDesktopLifecycle lifecycle,
  required FakeLogRepository logs,
  Future<void> Function()? onCheckForUpdates,
  void Function(NotificationAction action)? onNotificationAction,
}) {
  return DesktopIntegrationCoordinator(
    window: window,
    tray: tray,
    notifications: notifications,
    lifecycle: lifecycle,
    logs: logs,
    executablePath: r'C:\Program Files\ASMR Sync\asmr_sync.exe',
    onCheckForUpdates: onCheckForUpdates,
    onNotificationAction: onNotificationAction,
  );
}

void main() {
  test(
    'window close request hides to tray without shutting down work',
    () async {
      final window = FakeWindowPort();
      final tray = FakeTrayPort();
      final notifications = FakeNotificationPort();
      final lifecycle = FakeDesktopLifecycle();
      final logs = FakeLogRepository();
      final subject = coordinator(
        window: window,
        tray: tray,
        notifications: notifications,
        lifecycle: lifecycle,
        logs: logs,
      );

      await subject.initialize();
      await window.requestClose();

      expect(window.initializeCalls, 1);
      expect(tray.initializeCalls, 1);
      expect(notifications.initializeCalls, 1);
      expect(window.hideCalls, 1);
      expect(window.closeCalls, 0);
      expect(lifecycle.shutdownCalls, 0);
      expect(logs.flushCalls, 0);
    },
  );

  test(
    'tray open and sync commands target the window and lifecycle seams',
    () async {
      final window = FakeWindowPort();
      final tray = FakeTrayPort();
      final notifications = FakeNotificationPort();
      final lifecycle = FakeDesktopLifecycle();
      final logs = FakeLogRepository();
      final subject = coordinator(
        window: window,
        tray: tray,
        notifications: notifications,
        lifecycle: lifecycle,
        logs: logs,
      );

      await subject.initialize();
      tray.send(TrayCommand.open);
      tray.send(TrayCommand.syncNow);
      await pumpEventQueue();

      expect(window.showAndFocusCalls, 1);
      expect(lifecycle.syncNowCalls, 1);
      expect(lifecycle.shutdownCalls, 0);
    },
  );

  test('explicit quit is idempotent, shuts down work first, then releases UI resources', () async {
    final events = <String>[];
    final window = FakeWindowPort();
    final tray = FakeTrayPort(events);
    final notifications = FakeNotificationPort(events);
    final lifecycle = FakeDesktopLifecycle(events);
    lifecycle.shutdownCompleter = Completer<void>();
    final logs = FakeLogRepository(events);
    final subject = coordinator(
      window: window,
      tray: tray,
      notifications: notifications,
      lifecycle: lifecycle,
      logs: logs,
    );

    await subject.initialize();
    final firstQuit = subject.quit();
    final secondQuit = subject.quit();
    await pumpEventQueue();

    expect(lifecycle.shutdownCalls, 1);
    expect(window.closeCalls, 0);
    lifecycle.shutdownCompleter!.complete();
    await Future.wait([firstQuit, secondQuit]);

    expect(events, [
      'shutdown',
      'flushLogs',
      'disposeTray',
      'disposeNotifications',
    ]);
    expect(logs.flushCalls, 1);
    expect(tray.disposeCalls, 1);
    expect(notifications.disposeCalls, 1);
    expect(window.closeCalls, 1);

    await window.requestClose();
    expect(window.hideCalls, 0);
  });

  test(
    'toast activation only shows and focuses the existing app window',
    () async {
      final window = FakeWindowPort();
      final tray = FakeTrayPort();
      final notifications = FakeNotificationPort();
      final lifecycle = FakeDesktopLifecycle();
      final logs = FakeLogRepository();
      final subject = coordinator(
        window: window,
        tray: tray,
        notifications: notifications,
        lifecycle: lifecycle,
        logs: logs,
      );

      await subject.initialize();
      notifications.sendAction(
        const NotificationAction(
          target: NotificationTarget.downloads,
          payload: 'task-7',
        ),
      );
      await pumpEventQueue();

      expect(window.showAndFocusCalls, 1);
      expect(lifecycle.shutdownCalls, 0);
    },
  );

  test('tray initialization failure releases the close hook instead of hiding invisibly', () async {
    final window = FakeWindowPort();
    final tray = FakeTrayPort()..failInitialize = true;
    final notifications = FakeNotificationPort();
    final lifecycle = FakeDesktopLifecycle();
    final logs = FakeLogRepository();
    final subject = coordinator(
      window: window,
      tray: tray,
      notifications: notifications,
      lifecycle: lifecycle,
      logs: logs,
    );

    await expectLater(subject.initialize(), throwsStateError);

    expect(window.disposeCalls, 1);
    expect(tray.disposeCalls, 1);
    expect(notifications.disposeCalls, 1);
  });

  test(
    'tray pauseAll, resumeAll, checkUpdates, tooltip dedupe, and notification action routing work',
    () async {
      final window = FakeWindowPort();
      final tray = FakeTrayPort();
      final notifications = FakeNotificationPort();
      final lifecycle = FakeDesktopLifecycle();
      final logs = FakeLogRepository();
      var updateCheckCalls = 0;
      NotificationAction? routedAction;
      final subject = coordinator(
        window: window,
        tray: tray,
        notifications: notifications,
        lifecycle: lifecycle,
        logs: logs,
        onCheckForUpdates: () async {
          updateCheckCalls++;
        },
        onNotificationAction: (action) {
          routedAction = action;
        },
      );

      await subject.initialize();
      tray.send(TrayCommand.pauseAll);
      tray.send(TrayCommand.resumeAll);
      tray.send(TrayCommand.checkUpdates);
      notifications.sendAction(
        const NotificationAction(target: NotificationTarget.updates),
      );
      await pumpEventQueue();

      expect(lifecycle.pauseAllCalls, 1);
      expect(lifecycle.resumeAllCalls, 1);
      expect(updateCheckCalls, 1);
      expect(window.showAndFocusCalls, 2);
      expect(routedAction?.target, NotificationTarget.updates);

      await subject.updateTrayStatus('ASMR Sync · 下载中 1 个');
      await subject.updateTrayStatus('ASMR Sync · 下载中 1 个');
      await subject.updateTrayStatus('ASMR Sync');
      expect(tray.tooltips, ['ASMR Sync · 下载中 1 个', 'ASMR Sync']);
    },
  );

  test('formatTrayTooltip summarizes active, queued, failed, and update states within limit', () {
    expect(formatTrayTooltip(state: const AppState()), 'ASMR Sync');
    expect(
      formatTrayTooltip(
        state: const AppState(),
        availableUpdateVersion: '1.1.0',
      ),
      'ASMR Sync · 发现新版本 v1.1.0',
    );
    const downloading = DownloadTaskView(
      taskId: 't1',
      workId: 'RJ001',
      state: DownloadTaskState.downloading,
      completedFiles: 0,
      totalFiles: 1,
      transferredBytes: 10,
      totalBytes: 100,
      currentFileBytes: 10,
      currentFileSizeBytes: 100,
      activeFiles: 1,
      retryAttempt: 0,
      maxRetries: 3,
      speedBytesPerSecond: 1024 * 1024,
    );
    expect(
      formatTrayTooltip(
        state: const AppState(downloadTasks: [downloading]),
        availableUpdateVersion: '1.1.0',
      ),
      contains('下载中 1 个'),
    );
    final longVersion = '9' * 200;
    expect(
      formatTrayTooltip(
        state: const AppState(),
        availableUpdateVersion: longVersion,
      ).length,
      lessThanOrEqualTo(120),
    );
  });
}
