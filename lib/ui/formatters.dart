import '../app/app_controller.dart';

final RegExp _technicalErrorDetailPattern = RegExp(
  r'\s*[（(]\s*(?:错误码|error\s*code)\s*[：:]\s*[^）)]+\s*[）)]',
  caseSensitive: false,
);

String stripTechnicalErrorDetails(String message) {
  return message.replaceAll(_technicalErrorDetailPattern, '').trim();
}

String formatByteCount(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex += 1;
  }
  return '${value.toStringAsFixed(value >= 10 ? 1 : 2)} ${units[unitIndex]}';
}

String formatTransferRate(int bytesPerSecond) {
  return '${formatByteCount(bytesPerSecond)}/s';
}

String automaticSourceLabel(AutomaticSourceKind kind) {
  return switch (kind) {
    AutomaticSourceKind.popular => '热门',
    AutomaticSourceKind.recommended => '推荐',
    AutomaticSourceKind.allWorks => '全部作品',
    AutomaticSourceKind.playlist => '播放列表',
    AutomaticSourceKind.savedSearch => '保存搜索',
  };
}

String downloadTaskStateLabel(DownloadTaskState state) {
  return switch (state) {
    DownloadTaskState.queued => '排队中',
    DownloadTaskState.preparing => '准备中',
    DownloadTaskState.downloading => '下载中',
    DownloadTaskState.paused => '已暂停',
    DownloadTaskState.finalizing => '正在提交',
    DownloadTaskState.completed => '已完成',
    DownloadTaskState.failed => '失败',
    DownloadTaskState.cancelling => '正在取消',
    DownloadTaskState.cancelled => '已取消',
  };
}

String automaticSourcePreviewStateLabel(AutomaticSourcePreviewState state) {
  return switch (state) {
    AutomaticSourcePreviewState.disabled => '已禁用',
    AutomaticSourcePreviewState.ready => '可用',
    AutomaticSourcePreviewState.loginRequired => '需要登录',
    AutomaticSourcePreviewState.unavailable => '暂不可用',
  };
}

String automaticCandidateStatusLabel(AutomaticCandidateStatus status) {
  return switch (status) {
    AutomaticCandidateStatus.included => '匹配',
    AutomaticCandidateStatus.filtered => '已过滤',
    AutomaticCandidateStatus.excluded => '已排除',
    AutomaticCandidateStatus.evaluationUnavailable => '排除未判断',
  };
}

String automaticCandidateSkipKindLabel(AutomaticCandidateSkipKind kind) {
  return switch (kind) {
    AutomaticCandidateSkipKind.filtered => '已过滤',
    AutomaticCandidateSkipKind.excluded => '排除后无可用音频',
    AutomaticCandidateSkipKind.noAudioFormat => '无音频格式',
    AutomaticCandidateSkipKind.duplicate => '重复或已在队列',
    AutomaticCandidateSkipKind.alreadyDownloaded => '已下载',
    AutomaticCandidateSkipKind.libraryUnavailable => '无法检查媒体库',
    AutomaticCandidateSkipKind.planningUnavailable => '规划失败',
  };
}

String automaticCandidateQueueStatusLabel(
  AutomaticCandidateQueueStatus status,
) {
  return switch (status) {
    AutomaticCandidateQueueStatus.pending => '待处理',
    AutomaticCandidateQueueStatus.active => '下载中',
    AutomaticCandidateQueueStatus.finalizing => '正在提交',
    AutomaticCandidateQueueStatus.completed => '已完成',
    AutomaticCandidateQueueStatus.failed => '失败',
    AutomaticCandidateQueueStatus.skipped => '已跳过',
  };
}

String automaticCandidateQueueDisplayLabel(
  AutomaticCandidateQueueStatus status,
) {
  final label = automaticCandidateQueueStatusLabel(status);
  return switch (status) {
    AutomaticCandidateQueueStatus.pending => label,
    AutomaticCandidateQueueStatus.active ||
    AutomaticCandidateQueueStatus.finalizing => '活动 · $label',
    AutomaticCandidateQueueStatus.completed ||
    AutomaticCandidateQueueStatus.failed ||
    AutomaticCandidateQueueStatus.skipped => '历史 · $label',
  };
}

String localizedAutomaticSourceMessage(AutomaticSourceResult source) {
  final message = source.message;
  if (message != null) {
    final sanitized = stripTechnicalErrorDetails(message);
    if (containsChinese(sanitized)) {
      return sanitized;
    }
  }
  return '${automaticSourceLabel(source.kind)}来源暂不可用，请稍后重试。';
}

String localizedCandidateSkipReason(AutomaticCandidateSkip skip) {
  final sanitized = stripTechnicalErrorDetails(skip.reason);
  if (containsChinese(sanitized)) {
    return sanitized;
  }
  return '${automaticCandidateSkipKindLabel(skip.kind)}，请查看相关配置后重试。';
}

String localizedCandidateQueueReason(String reason) {
  final sanitized = stripTechnicalErrorDetails(reason);
  return containsChinese(sanitized) ? sanitized : '候选任务未完成，请查看下载详情。';
}

String localizedCandidateFilterReason(CandidateFilterReasonView reason) {
  final sanitized = stripTechnicalErrorDetails(reason.message);
  return containsChinese(sanitized) ? sanitized : '该作品未通过来源筛选。';
}

String localizedAutomaticRunMessage(AutomaticSyncRunSummary run) {
  final sanitized = stripTechnicalErrorDetails(run.message);
  if (containsChinese(sanitized)) {
    return sanitized;
  }
  return switch (run.status) {
    AutomaticSyncRunStatus.completed => '自动同步已完成。',
    AutomaticSyncRunStatus.budgetExhausted => '今日自动同步额度已用完，剩余候选已保留。',
    AutomaticSyncRunStatus.paused => '自动同步已暂停，请检查下载任务。',
    AutomaticSyncRunStatus.failed => '自动同步未完成，请稍后重试。',
  };
}

bool containsChinese(String value) {
  return RegExp(r'[\u4e00-\u9fff]').hasMatch(value);
}

String formatScheduleTime(int? epochSeconds, String timezone) {
  if (epochSeconds == null) {
    return '尚未安排';
  }
  final offsetHours = timezone == 'UTC' ? 0 : 8;
  final local = DateTime.fromMillisecondsSinceEpoch(
    epochSeconds * 1000,
    isUtc: true,
  ).add(Duration(hours: offsetHours));
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)} ($timezone)';
}

enum SpeedLimitUnit { kilobytesPerSecond, megabytesPerSecond }

int speedLimitUnitBytes(SpeedLimitUnit unit) {
  return switch (unit) {
    SpeedLimitUnit.kilobytesPerSecond => 1024,
    SpeedLimitUnit.megabytesPerSecond => 1024 * 1024,
  };
}

SpeedLimitUnit preferredSpeedLimitUnit(int bytesPerSecond) {
  if (bytesPerSecond <= 0 || bytesPerSecond % (1024 * 1024) == 0) {
    return SpeedLimitUnit.megabytesPerSecond;
  }
  return SpeedLimitUnit.kilobytesPerSecond;
}

String formatSpeedLimitForInput(int bytesPerSecond, SpeedLimitUnit unit) {
  if (bytesPerSecond <= 0) {
    return '0';
  }
  final value = bytesPerSecond / speedLimitUnitBytes(unit);
  if (value == value.roundToDouble()) {
    return value.round().toString();
  }
  final formatted = value.toStringAsFixed(2);
  return formatted.replaceFirst(RegExp(r'\.?0+$'), '');
}

int? parseSpeedLimitInputToBytes(String raw, SpeedLimitUnit unit) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return 0;
  }
  final parsed = double.tryParse(trimmed);
  if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed < 0) {
    return null;
  }
  return (parsed * speedLimitUnitBytes(unit)).round();
}

String? formatEta(int remainingBytes, int bytesPerSecond) {
  if (remainingBytes <= 0 || bytesPerSecond <= 0) {
    return null;
  }
  final totalSeconds = (remainingBytes / bytesPerSecond).ceil();
  if (totalSeconds < 60) {
    return '剩余约 $totalSeconds 秒';
  }
  final totalMinutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  if (totalMinutes < 60) {
    return seconds == 0
        ? '剩余约 $totalMinutes 分钟'
        : '剩余约 $totalMinutes 分 $seconds 秒';
  }
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  return minutes == 0
      ? '剩余约 $hours 小时'
      : '剩余约 $hours 小时 $minutes 分';
}
