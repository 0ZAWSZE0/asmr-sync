import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../ui/formatters.dart';

class DownloadTaskCard extends StatelessWidget {
  const DownloadTaskCard({
    super.key,
    required this.controller,
    required this.task,
  });

  final AppController controller;
  final DownloadTaskView task;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = switch (task.state) {
      DownloadTaskState.queued ||
      DownloadTaskState.preparing ||
      DownloadTaskState.downloading ||
      DownloadTaskState.finalizing => true,
      DownloadTaskState.paused ||
      DownloadTaskState.completed ||
      DownloadTaskState.failed ||
      DownloadTaskState.cancelling ||
      DownloadTaskState.cancelled => false,
    };
    final canCleanup =
        task.stagingPath != null &&
        switch (task.state) {
          DownloadTaskState.paused ||
          DownloadTaskState.failed ||
          DownloadTaskState.cancelled => true,
          DownloadTaskState.queued ||
          DownloadTaskState.preparing ||
          DownloadTaskState.downloading ||
          DownloadTaskState.finalizing ||
          DownloadTaskState.cancelling ||
          DownloadTaskState.completed => false,
        };
    return Card(
      key: Key('downloadTask-${task.taskId}'),
      color: theme.colorScheme.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        task.workId,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        task.overlayDownload ? '覆盖下载' : '新 Work Root 下载',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Chip(
                  label: Text(downloadTaskStateLabel(task.state)),
                  visualDensity: VisualDensity.compact,
                  labelStyle: TextStyle(color: _stateColor(theme, task.state)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              key: Key('downloadTaskProgress-${task.taskId}'),
              value: task.overallProgress,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                Text(
                  '${formatByteCount(task.transferredBytes)} / '
                  '${formatByteCount(task.totalBytes)}',
                ),
                Text(
                  '速度 ${formatTransferRate(task.speedBytesPerSecond)}',
                  key: Key('downloadTaskSpeed-${task.taskId}'),
                ),
                Text('文件 ${task.completedFiles} / ${task.totalFiles}'),
                if (task.activeFiles > 0) Text('活动文件 ${task.activeFiles}'),
                if (task.retryAttempt > 0)
                  Text('重试 ${task.retryAttempt} / ${task.maxRetries}'),
              ],
            ),
            if (task.currentFilePath != null) ...[
              const SizedBox(height: 6),
              Text(
                task.currentFilePath!,
                key: Key('downloadTaskCurrentFile-${task.taskId}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (task.errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                task.errorMessage!,
                key: Key('downloadTaskError-${task.taskId}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: task.state == DownloadTaskState.failed
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (active || canCleanup) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (task.state == DownloadTaskState.paused)
                    FilledButton.icon(
                      key: Key('resumeDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.resumeDownload(task.taskId);
                      },
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('继续'),
                    )
                  else if (active)
                    OutlinedButton.icon(
                      key: Key('pauseDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.pauseDownload(task.taskId);
                      },
                      icon: const Icon(Icons.pause),
                      label: const Text('暂停'),
                    ),
                  if (task.state == DownloadTaskState.failed ||
                      task.state == DownloadTaskState.cancelled)
                    FilledButton.icon(
                      key: Key('retryDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.restartDownload(task.taskId);
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试'),
                    ),
                  if (active)
                    TextButton.icon(
                      key: Key('cancelDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.cancelDownload(task.taskId);
                      },
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('取消'),
                    ),
                  if (canCleanup)
                    TextButton.icon(
                      key: Key('cleanupDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.cleanupDownloadStaging(task.taskId);
                      },
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: const Text('清理暂存'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Color _stateColor(ThemeData theme, DownloadTaskState state) {
  return switch (state) {
    DownloadTaskState.completed => Colors.green.shade700,
    DownloadTaskState.failed => theme.colorScheme.error,
    DownloadTaskState.paused ||
    DownloadTaskState.cancelled => theme.colorScheme.onSurfaceVariant,
    DownloadTaskState.finalizing ||
    DownloadTaskState.cancelling => Colors.orange.shade800,
    DownloadTaskState.queued ||
    DownloadTaskState.preparing ||
    DownloadTaskState.downloading => theme.colorScheme.primary,
  };
}
