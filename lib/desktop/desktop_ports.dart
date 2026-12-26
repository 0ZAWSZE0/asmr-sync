import 'dart:async';

enum TrayCommand { open, syncNow, pauseAll, resumeAll, checkUpdates, quit }

enum NotificationKind {
  dailySummary,
  downloadFailure,
  insufficientSpace,
  authExpired,
  updateAvailable,
}

enum NotificationTarget { home, downloads, settings, account, updates }

class AppNotification {
  const AppNotification({
    required this.dedupeKey,
    required this.kind,
    required this.title,
    required this.body,
    required this.target,
    this.payload,
  });

  final String dedupeKey;
  final NotificationKind kind;
  final String title;
  final String body;
  final NotificationTarget target;
  final String? payload;
}

class NotificationAction {
  const NotificationAction({required this.target, this.payload});

  final NotificationTarget target;
  final String? payload;
}

abstract interface class WindowPort {
  Future<void> initialize({required Future<void> Function() onCloseRequested});

  Future<void> hide();

  Future<void> showAndFocus();

  Future<void> close();

  Future<void> dispose();
}

abstract interface class TrayPort {
  Stream<TrayCommand> get commands;

  Future<void> initialize();

  Future<void> updateTooltip(String tooltip);

  Future<void> dispose();
}

abstract interface class NotificationPort {
  Stream<NotificationAction> get actions;

  Future<void> initialize();

  Future<void> show(AppNotification notification);

  Future<void> dispose();
}

enum AutoStartEffectiveState {
  unknown,
  enabled,
  disabled,
  blocked,
  unavailable,
}

class AutoStartStatus {
  const AutoStartStatus({
    required this.desiredEnabled,
    required this.effectiveEnabled,
    required this.state,
    required this.message,
  });

  final bool desiredEnabled;
  final bool effectiveEnabled;
  final AutoStartEffectiveState state;
  final String message;
}

abstract interface class AutoStartPort {
  Future<AutoStartStatus> reconcile({
    required bool desiredEnabled,
    required String executablePath,
  });

  Future<AutoStartStatus> setEnabled({
    required bool enabled,
    required String executablePath,
  });
}

enum LogLevel { debug, info, warning, error }

class LogEntry {
  const LogEntry({
    required this.id,
    required this.occurredAtUtc,
    required this.level,
    required this.eventCode,
    required this.message,
    this.taskId,
    this.workId,
  });

  final int id;
  final DateTime occurredAtUtc;
  final LogLevel level;
  final String eventCode;
  final String message;
  final String? taskId;
  final String? workId;
}

class LogQuery {
  const LogQuery({
    this.minimumLevel,
    this.eventCode,
    this.keyword,
    this.cursor,
    this.limit = 200,
  });

  final LogLevel? minimumLevel;
  final String? eventCode;
  final String? keyword;
  final int? cursor;
  final int limit;
}

class LogPage {
  const LogPage({required this.entries, this.nextCursor});

  final List<LogEntry> entries;
  final int? nextCursor;
}

abstract interface class LogRepository {
  Future<LogPage> query(LogQuery query);

  Future<int> applyRetention(int days);

  Future<void> flush();
}

abstract interface class DesktopLifecycle {
  Future<void> shutdown();

  Future<void> syncNow();

  Future<void> pauseAllDownloads();

  Future<void> resumeAllDownloads();
}
