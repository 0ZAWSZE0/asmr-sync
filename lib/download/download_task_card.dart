import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/bridge_error_messages.dart';
import '../desktop/desktop_actions.dart';
import '../ui/formatters.dart';

class DownloadTaskCard extends StatelessWidget {
  const DownloadTaskCard({
    super.key,
    required this.controller,
    required this.task,
    this.workMetadata,
    this.libraryRoot = '',
    this.onOpenFolder,
  });

  final AppController controller;
  final DownloadTaskView task;
  final WorkMetadataBrief? workMetadata;
  final String libraryRoot;
  final OpenFolderCallback? onOpenFolder;

  Future<void> _openTaskFolder(BuildContext context) async {
    final trimmedRoot = libraryRoot.trim();
    if (trimmedRoot.isEmpty) {
      return;
    }
    final targetPath = '$trimmedRoot${Platform.pathSeparator}${task.workId}';
    final opener = onOpenFolder ?? defaultOpenFolderInExplorer;
    try {
      await opener(targetPath);
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      final message = error is StateError ? error.message : '无法打开作品文件夹：$targetPath';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metadata = workMetadata;
    final hasTitle = metadata != null && metadata.title.trim().isNotEmpty;
    final hasCover = metadata != null && metadata.coverUrl.trim().isNotEmpty;
    final eta = task.state == DownloadTaskState.downloading
        ? formatEta(
            task.totalBytes - task.transferredBytes,
            task.speedBytesPerSecond,
          )
        : null;
    final canOpenFolder =
        task.state == DownloadTaskState.completed &&
        libraryRoot.trim().isNotEmpty;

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
                if (hasCover) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      key: Key('downloadTaskCover-${task.taskId}'),
                      width: 48,
                      height: 48,
                      child: Image.network(
                        metadata.coverUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: theme.colorScheme.surfaceContainerHigh,
                          child: const Icon(
                            Icons.broken_image_outlined,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasTitle) ...[
                        Text(
                          metadata.title,
                          key: Key('downloadTaskTitle-${task.taskId}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 10,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SelectableText(
                              task.workId,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Text(
                              task.overlayDownload ? '覆盖下载' : '新作品下载',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        SelectableText(
                          task.workId,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          task.overlayDownload ? '覆盖下载' : '新作品下载',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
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
                if (eta != null)
                  Text(
                    eta,
                    key: Key('downloadTaskEta-${task.taskId}'),
                    style: TextStyle(color: theme.colorScheme.primary),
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
                downloadFailureMessage(task.errorCode, task.errorMessage ?? ''),
                key: Key('downloadTaskError-${task.taskId}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: task.state == DownloadTaskState.failed
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (task.canResume ||
                task.canPause ||
                task.canRetry ||
                task.canCancel ||
                task.canCleanupStaging ||
                canOpenFolder) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (task.canResume)
                    FilledButton.icon(
                      key: Key('resumeDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.resumeDownload(task.taskId);
                      },
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('继续'),
                    )
                  else if (task.canPause)
                    OutlinedButton.icon(
                      key: Key('pauseDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.pauseDownload(task.taskId);
                      },
                      icon: const Icon(Icons.pause),
                      label: const Text('暂停'),
                    ),
                  if (task.canRetry)
                    FilledButton.icon(
                      key: Key('retryDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.restartDownload(task.taskId);
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试'),
                    ),
                  if (canOpenFolder)
                    OutlinedButton.icon(
                      key: Key('openTaskFolder-${task.taskId}'),
                      onPressed: () => _openTaskFolder(context),
                      icon: const Icon(Icons.folder_open_outlined),
                      label: const Text('打开文件夹'),
                    ),
                  if (task.canCancel)
                    TextButton.icon(
                      key: Key('cancelDownloadTask-${task.taskId}'),
                      onPressed: () {
                        controller.cancelDownload(task.taskId);
                      },
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('取消'),
                    ),
                  if (task.canCleanupStaging)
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
  final isDark = theme.brightness == Brightness.dark;
  return switch (state) {
    DownloadTaskState.completed =>
      isDark ? Colors.green.shade300 : Colors.green.shade700,
    DownloadTaskState.failed => theme.colorScheme.error,
    DownloadTaskState.paused ||
    DownloadTaskState.cancelled => theme.colorScheme.onSurfaceVariant,
    DownloadTaskState.finalizing ||
    DownloadTaskState.cancelling =>
      isDark ? Colors.orange.shade300 : Colors.orange.shade800,
    DownloadTaskState.queued ||
    DownloadTaskState.preparing ||
    DownloadTaskState.downloading => theme.colorScheme.primary,
  };
}
