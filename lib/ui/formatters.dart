import '../app/app_controller.dart';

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
