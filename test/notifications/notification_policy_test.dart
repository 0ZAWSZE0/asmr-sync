import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/desktop/desktop_ports.dart';
import 'package:asmr_sync/notifications/notification_policy.dart';

class FixedClock implements Clock {
  FixedClock(this.now);

  DateTime now;

  @override
  DateTime nowUtc() => now;
}

class RecordingDeliveryStore implements NotificationDeliveryStore {
  final Set<String> delivered = <String>{};
  final Set<String> suppressed = <String>{};
  int deliveredMarks = 0;
  int suppressedMarks = 0;

  @override
  Future<bool> contains(String dedupeKey) async =>
      delivered.contains(dedupeKey) || suppressed.contains(dedupeKey);

  @override
  Future<void> markDelivered(String dedupeKey, DateTime atUtc) async {
    deliveredMarks++;
    delivered.add(dedupeKey);
  }

  @override
  Future<void> markSuppressed(String dedupeKey, DateTime atUtc) async {
    suppressedMarks++;
    suppressed.add(dedupeKey);
  }
}

class RecordingNotificationPort implements NotificationPort {
  final List<AppNotification> shown = <AppNotification>[];
  bool failNext = false;

  @override
  Stream<NotificationAction> get actions => const Stream.empty();

  @override
  Future<void> initialize() async {}

  @override
  Future<void> show(AppNotification notification) async {
    if (failNext) {
      failNext = false;
      throw StateError('toast adapter unavailable');
    }
    shown.add(notification);
  }

  @override
  Future<void> dispose() async {}
}

NotificationEvent failureEvent({String taskId = 'task-7'}) {
  return NotificationEvent(
    type: NotificationEventType.downloadFailure,
    dedupeKey: 'failure:task:$taskId',
    title: '下载失败',
    body: '任务 $taskId 下载失败，点击查看详情。',
    target: NotificationTarget.downloads,
  );
}

void main() {
  test('same event key sends at most once', () async {
    final store = RecordingDeliveryStore();
    final port = RecordingNotificationPort();
    final dispatcher = NotificationDispatcher(
      enabled: true,
      clock: FixedClock(DateTime.utc(2026, 11, 16, 1)),
      store: store,
      port: port,
    );

    final first = await dispatcher.show(failureEvent());
    final second = await dispatcher.show(failureEvent());

    expect(first, NotificationDispatchResult.delivered);
    expect(second, NotificationDispatchResult.duplicate);
    expect(port.shown, hasLength(1));
    expect(store.deliveredMarks, 1);
  });

  test(
    'disabled notifications are persisted as suppressed and are not replayed',
    () async {
      final store = RecordingDeliveryStore();
      final port = RecordingNotificationPort();
      final dispatcher = NotificationDispatcher(
        enabled: false,
        clock: FixedClock(DateTime.utc(2026, 11, 16, 1)),
        store: store,
        port: port,
      );

      final disabled = await dispatcher.show(failureEvent());
      expect(disabled, NotificationDispatchResult.disabled);
      expect(port.shown, isEmpty);
      expect(store.suppressed, contains('failure:task:task-7'));

      final enabledDispatcher = NotificationDispatcher(
        enabled: true,
        clock: FixedClock(DateTime.utc(2026, 11, 16, 2)),
        store: store,
        port: port,
      );
      final replay = await enabledDispatcher.show(failureEvent());

      expect(replay, NotificationDispatchResult.duplicate);
      expect(port.shown, isEmpty);
    },
  );

  test(
    'Work completion events are ignored without touching the toast adapter',
    () async {
      final store = RecordingDeliveryStore();
      final port = RecordingNotificationPort();
      final dispatcher = NotificationDispatcher(
        enabled: true,
        clock: FixedClock(DateTime.utc(2026, 11, 16, 1)),
        store: store,
        port: port,
      );

      final result = await dispatcher.show(
        const NotificationEvent(
          type: NotificationEventType.workCompleted,
          dedupeKey: 'work:RJ01700554',
          title: '完成',
          body: 'Work 已完成',
          target: NotificationTarget.downloads,
        ),
      );

      expect(result, NotificationDispatchResult.ignored);
      expect(port.shown, isEmpty);
      expect(store.delivered, isEmpty);
      expect(store.suppressed, isEmpty);
    },
  );

  test('daily summary, download failure, disk space and auth expiry all map to toasts', () async {
    final store = RecordingDeliveryStore();
    final port = RecordingNotificationPort();
    final dispatcher = NotificationDispatcher(
      enabled: true,
      clock: FixedClock(DateTime.utc(2026, 11, 16, 1)),
      store: store,
      port: port,
    );
    final events = [
      const NotificationEvent(
        type: NotificationEventType.dailySummary,
        dedupeKey: 'summary:2026-11-16',
        title: '摘要',
        body: '今日摘要',
        target: NotificationTarget.home,
      ),
      failureEvent(),
      const NotificationEvent(
        type: NotificationEventType.insufficientSpace,
        dedupeKey: 'disk:2026-11-16',
        title: '空间不足',
        body: '磁盘空间不足',
        target: NotificationTarget.settings,
      ),
      const NotificationEvent(
        type: NotificationEventType.authExpired,
        dedupeKey: 'auth:1',
        title: '登录失效',
        body: '请重新登录',
        target: NotificationTarget.account,
      ),
    ];

    for (final event in events) {
      expect(
        await dispatcher.show(event),
        NotificationDispatchResult.delivered,
      );
    }

    expect(port.shown.map((notification) => notification.kind), [
      NotificationKind.dailySummary,
      NotificationKind.downloadFailure,
      NotificationKind.insufficientSpace,
      NotificationKind.authExpired,
    ]);
  });

  test('a failed toast is not marked delivered and can be retried', () async {
    final store = RecordingDeliveryStore();
    final port = RecordingNotificationPort()..failNext = true;
    final dispatcher = NotificationDispatcher(
      enabled: true,
      clock: FixedClock(DateTime.utc(2026, 11, 16, 1)),
      store: store,
      port: port,
    );

    await expectLater(dispatcher.show(failureEvent()), throwsStateError);
    expect(store.delivered, isEmpty);

    final retry = await dispatcher.show(failureEvent());
    expect(retry, NotificationDispatchResult.delivered);
    expect(port.shown, hasLength(1));
  });
}
