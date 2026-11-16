// ignore_for_file: prefer_initializing_formals

import '../desktop/desktop_ports.dart';

abstract interface class Clock {
  DateTime nowUtc();
}

class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime nowUtc() => DateTime.now().toUtc();
}

enum NotificationEventType {
  dailySummary,
  downloadFailure,
  insufficientSpace,
  authExpired,
  workCompleted,
}

class NotificationEvent {
  const NotificationEvent({
    required this.type,
    required this.dedupeKey,
    required this.title,
    required this.body,
    required this.target,
    this.payload,
  });

  final NotificationEventType type;
  final String dedupeKey;
  final String title;
  final String body;
  final NotificationTarget target;
  final String? payload;

  NotificationKind get kind => switch (type) {
    NotificationEventType.dailySummary => NotificationKind.dailySummary,
    NotificationEventType.downloadFailure => NotificationKind.downloadFailure,
    NotificationEventType.insufficientSpace =>
      NotificationKind.insufficientSpace,
    NotificationEventType.authExpired => NotificationKind.authExpired,
    NotificationEventType.workCompleted => NotificationKind.downloadFailure,
  };

  AppNotification toAppNotification() {
    return AppNotification(
      dedupeKey: dedupeKey,
      kind: kind,
      title: title,
      body: body,
      target: target,
      payload: payload,
    );
  }
}

enum NotificationDispatchResult { delivered, disabled, duplicate, ignored }

abstract interface class NotificationDeliveryStore {
  Future<bool> contains(String dedupeKey);

  Future<void> markDelivered(String dedupeKey, DateTime atUtc);

  Future<void> markSuppressed(String dedupeKey, DateTime atUtc);
}

class NotificationDispatcher {
  NotificationDispatcher({
    required bool enabled,
    required Clock clock,
    required NotificationDeliveryStore store,
    required NotificationPort port,
  }) : _enabled = enabled,
       _clock = clock,
       _store = store,
       _port = port;

  bool _enabled;
  final Clock _clock;
  final NotificationDeliveryStore _store;
  final NotificationPort _port;

  set enabled(bool value) {
    _enabled = value;
  }

  Future<NotificationDispatchResult> show(NotificationEvent event) async {
    if (event.type == NotificationEventType.workCompleted) {
      return NotificationDispatchResult.ignored;
    }
    if (await _store.contains(event.dedupeKey)) {
      return NotificationDispatchResult.duplicate;
    }
    final now = _clock.nowUtc();
    if (!_enabled) {
      await _store.markSuppressed(event.dedupeKey, now);
      return NotificationDispatchResult.disabled;
    }
    await _port.show(event.toAppNotification());
    await _store.markDelivered(event.dedupeKey, now);
    return NotificationDispatchResult.delivered;
  }
}
