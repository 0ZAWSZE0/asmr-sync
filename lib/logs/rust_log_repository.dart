import '../desktop/desktop_ports.dart';
import '../src/rust/api.dart' as bridge;

class RustLogRepository implements LogRepository {
  bridge.ApplicationApi? _application;

  void attach(bridge.ApplicationApi application) {
    _application = application;
  }

  bridge.ApplicationApi get _requiredApplication {
    final application = _application;
    if (application == null) {
      throw StateError('Rust 日志仓库尚未连接应用。');
    }
    return application;
  }

  @override
  Future<LogPage> query(LogQuery query) async {
    final page = await _requiredApplication.queryLogs(
      query: bridge.LogQueryView(
        minimumLevel: query.minimumLevel == null
            ? null
            : _bridgeLevel(query.minimumLevel!),
        eventCode: query.eventCode,
        keyword: query.keyword,
        cursor: query.cursor,
        limit: query.limit,
      ),
    );
    return LogPage(
      entries: page.entries
          .map(
            (entry) => LogEntry(
              id: entry.id,
              occurredAtUtc: DateTime.fromMillisecondsSinceEpoch(
                entry.occurredAtEpochSeconds * 1000,
                isUtc: true,
              ),
              level: _logLevel(entry.level),
              eventCode: entry.eventCode,
              message: entry.message,
              taskId: entry.taskId,
              workId: entry.workId,
            ),
          )
          .toList(growable: false),
      nextCursor: page.nextCursor,
    );
  }

  @override
  Future<int> applyRetention(int days) async {
    await _requiredApplication.applyLogRetention(days: days);
    return days;
  }

  @override
  Future<void> flush() => _requiredApplication.flushLogs();
}

bridge.LogLevelView _bridgeLevel(LogLevel level) {
  return switch (level) {
    LogLevel.debug => bridge.LogLevelView.debug,
    LogLevel.info => bridge.LogLevelView.info,
    LogLevel.warning => bridge.LogLevelView.warning,
    LogLevel.error => bridge.LogLevelView.error,
  };
}

LogLevel _logLevel(bridge.LogLevelView level) {
  return switch (level) {
    bridge.LogLevelView.debug => LogLevel.debug,
    bridge.LogLevelView.info => LogLevel.info,
    bridge.LogLevelView.warning => LogLevel.warning,
    bridge.LogLevelView.error => LogLevel.error,
  };
}
