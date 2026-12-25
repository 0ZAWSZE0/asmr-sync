import 'dart:io';

import '../app/app_controller.dart';
import 'desktop_ports.dart';

typedef OpenFolderCallback = Future<void> Function(String path);
typedef OpenExternalUrlCallback = Future<void> Function(String url);
typedef ExportDiagnosticsCallback = Future<File> Function({
  required String logsDirectory,
  required String reportContent,
});

Future<void> defaultOpenFolderInExplorer(String path) async {
  final trimmed = path.trim();
  if (trimmed.isEmpty) {
    throw StateError('目录路径为空，无法打开。');
  }
  final directory = Directory(trimmed);
  if (!await directory.exists()) {
    throw StateError('目录不存在：$trimmed');
  }
  await Process.start(
    'explorer.exe',
    <String>[trimmed],
    mode: ProcessStartMode.detached,
  );
}

Future<void> defaultOpenExternalUrl(String url) async {
  final parsed = Uri.tryParse(url.trim());
  if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
    throw StateError('链接无效，仅支持 HTTPS 链接。');
  }
  await Process.start(
    'cmd.exe',
    <String>['/c', 'start', '', parsed.toString()],
    mode: ProcessStartMode.detached,
  );
}

String formatDiagnosticsReport({
  required AppState state,
  required List<LogEntry> logs,
  required String appVersion,
}) {
  final activeCount = state.downloadTasks.where((t) => t.isRunning).length;
  final queuedCount = state.downloadTasks.where((t) => t.isQueued).length;
  final failedCount = state.downloadTasks
      .where((t) => t.state == DownloadTaskState.failed)
      .length;
  final accountLabel = switch (state.accountStatus) {
    AccountStatus.authenticated => '已登录',
    AccountStatus.loginExpired => '登录已失效',
    AccountStatus.loggedOut => '未登录',
  };
  final buffer = StringBuffer()
    ..writeln('ASMR Sync 诊断报告')
    ..writeln('生成时间（UTC）：${DateTime.now().toUtc().toIso8601String()}')
    ..writeln('应用版本：v$appVersion')
    ..writeln('操作系统：${Platform.operatingSystem} ${Platform.operatingSystemVersion}')
    ..writeln(
      '媒体库根目录：${state.libraryRoot.trim().isEmpty ? '未配置' : '已配置'}',
    )
    ..writeln('账号状态：$accountLabel')
    ..writeln('下载任务：活动中 $activeCount · 排队中 $queuedCount · 失败 $failedCount')
    ..writeln('日志条数：${logs.length}')
    ..writeln()
    ..writeln('--- 最近日志 ---');

  for (final entry in logs) {
    final timestamp = entry.occurredAtUtc.toIso8601String();
    final level = entry.level.name.toUpperCase();
    final contextParts = <String>[
      if (entry.workId != null) 'work=${entry.workId}',
      if (entry.taskId != null) 'task=${entry.taskId}',
    ];
    final context = contextParts.isEmpty ? '' : ' [${contextParts.join(' ')}]';
    buffer.writeln(
      '[$timestamp] [$level] ${entry.eventCode}$context ${entry.message}',
    );
  }
  return buffer.toString();
}

Future<File> exportDiagnosticsReportFile({
  required String logsDirectory,
  required String reportContent,
  DateTime? nowUtc,
}) async {
  final trimmed = logsDirectory.trim();
  if (trimmed.isEmpty) {
    throw StateError('日志目录未配置，无法导出诊断报告。');
  }
  final directory = Directory(trimmed);
  await directory.create(recursive: true);
  final timestamp = (nowUtc ?? DateTime.now().toUtc());
  String two(int value) => value.toString().padLeft(2, '0');
  final fileName =
      'asmr-sync-diagnostics-'
      '${timestamp.year}${two(timestamp.month)}${two(timestamp.day)}-'
      '${two(timestamp.hour)}${two(timestamp.minute)}${two(timestamp.second)}.txt';
  final file = File('${directory.path}${Platform.pathSeparator}$fileName');
  await file.writeAsString(reportContent, flush: true);
  return file;
}
