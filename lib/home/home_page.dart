import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../download/download_task_card.dart';
import '../ui/formatters.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.controller,
    required this.state,
    required this.onOpenDownloads,
    required this.onOpenDiscover,
  });

  final AppController controller;
  final AppState state;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenDiscover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pendingCandidates = state.automaticCandidateQueue
        .where((item) => item.status == AutomaticCandidateQueueStatus.pending)
        .toList(growable: false);
    final queuedWorkIds = {
      for (final item in pendingCandidates) item.candidate.workId,
    };
    final previewCandidates =
        state.automaticPreview?.candidates
            .where(
              (candidate) =>
                  candidate.status == AutomaticCandidateStatus.included &&
                  !queuedWorkIds.contains(candidate.workId),
            )
            .toList(growable: false) ??
        const <AutomaticCandidate>[];
    final pendingTasks = state.downloadTasks
        .where((task) => task.state == DownloadTaskState.queued)
        .toList(growable: false);
    final activeTasks = state.downloadTasks
        .where((task) {
          return switch (task.state) {
            DownloadTaskState.preparing ||
            DownloadTaskState.downloading ||
            DownloadTaskState.finalizing ||
            DownloadTaskState.cancelling => true,
            DownloadTaskState.queued ||
            DownloadTaskState.paused ||
            DownloadTaskState.completed ||
            DownloadTaskState.failed ||
            DownloadTaskState.cancelled => false,
          };
        })
        .toList(growable: false);
    final failedTasks = state.downloadTasks
        .where((task) => task.state == DownloadTaskState.failed)
        .toList(growable: false);
    return SingleChildScrollView(
      key: const Key('homePage'),
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('首页', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            '查看今天的自动候选与所有下载任务的活动状态。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _SummaryTile(
                key: const Key('homeTodayCandidates'),
                label: '今日候选',
                value: '${pendingCandidates.length + previewCandidates.length}',
                icon: Icons.auto_awesome,
                onTap: onOpenDiscover,
              ),
              _SummaryTile(
                key: const Key('homePendingTasks'),
                label: '待处理任务',
                value: '${pendingTasks.length}',
                icon: Icons.schedule,
                onTap: onOpenDownloads,
              ),
              _SummaryTile(
                key: const Key('homeActiveTasks'),
                label: '活动任务',
                value: '${activeTasks.length}',
                icon: Icons.downloading,
                onTap: onOpenDownloads,
              ),
              _SummaryTile(
                key: const Key('homeFailedTasks'),
                label: '失败任务',
                value: '${failedTasks.length}',
                icon: Icons.error_outline,
                onTap: onOpenDownloads,
              ),
            ],
          ),
          const SizedBox(height: 24),
          _HomeSection(
            title: '今日候选',
            description: '自动来源按推荐顺序产生；已存在的 Work Root 不会重复下载。',
            emptyMessage: '今天还没有候选。可在发现页预览或立即同步。',
            action: TextButton(
              onPressed: onOpenDiscover,
              child: const Text('打开发现'),
            ),
            children: [
              for (final item in pendingCandidates.take(5))
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.movie_filter_outlined),
                  title: Text(
                    '${item.candidate.workId} · ${item.candidate.title}',
                  ),
                  subtitle: Text(
                    '${item.candidate.sourceLabel.isEmpty ? automaticSourceLabel(item.candidate.source) : item.candidate.sourceLabel}'
                    ' · 计划 ${item.plannedCount} 个文件'
                    ' · ${formatByteCount(item.plannedSizeBytes)}',
                  ),
                ),
              for (final candidate in previewCandidates.take(5))
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: Text('${candidate.workId} · ${candidate.title}'),
                  subtitle: Text(
                    '${candidate.sourceLabel.isEmpty ? automaticSourceLabel(candidate.source) : candidate.sourceLabel}'
                    ' · 预计 ${candidate.estimatedSizeBytes == null ? '大小未知' : formatByteCount(candidate.estimatedSizeBytes!)}',
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _HomeTaskSection(
            title: '待处理任务',
            emptyMessage: '没有排队中的下载任务。',
            tasks: pendingTasks,
            controller: controller,
          ),
          const SizedBox(height: 16),
          _HomeTaskSection(
            title: '活动任务',
            emptyMessage: '当前没有活动下载。',
            tasks: activeTasks,
            controller: controller,
          ),
          const SizedBox(height: 16),
          _HomeTaskSection(
            title: '失败任务',
            emptyMessage: '当前没有失败任务。',
            tasks: failedTasks,
            controller: controller,
            showFullCard: true,
          ),
        ],
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 210,
      child: Card(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: theme.textTheme.labelMedium),
                      Text(value, style: theme.textTheme.headlineSmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeSection extends StatelessWidget {
  const _HomeSection({
    required this.title,
    required this.description,
    required this.emptyMessage,
    required this.children,
    this.action,
  });

  final String title;
  final String description;
  final String emptyMessage;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      Text(
                        description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                ?action,
              ],
            ),
            const SizedBox(height: 8),
            if (children.isEmpty)
              Text(
                emptyMessage,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              ...children,
          ],
        ),
      ),
    );
  }
}

class _HomeTaskSection extends StatelessWidget {
  const _HomeTaskSection({
    required this.title,
    required this.emptyMessage,
    required this.tasks,
    required this.controller,
    this.showFullCard = false,
  });

  final String title;
  final String emptyMessage;
  final List<DownloadTaskView> tasks;
  final AppController controller;
  final bool showFullCard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (tasks.isEmpty)
              Text(
                emptyMessage,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else if (showFullCard)
              for (final task in tasks.take(3)) ...[
                DownloadTaskCard(controller: controller, task: task),
                const SizedBox(height: 8),
              ]
            else
              for (final task in tasks.take(5))
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.download_outlined),
                  title: Text(task.workId),
                  subtitle: Text(
                    '${downloadTaskStateLabel(task.state)}'
                    ' · ${formatByteCount(task.transferredBytes)} / '
                    '${formatByteCount(task.totalBytes)}'
                    ' · 速度 ${formatTransferRate(task.speedBytesPerSecond)}',
                  ),
                  trailing: task.state == DownloadTaskState.downloading
                      ? IconButton(
                          tooltip: '暂停',
                          onPressed: () {
                            controller.pauseDownload(task.taskId);
                          },
                          icon: const Icon(Icons.pause),
                        )
                      : null,
                ),
          ],
        ),
      ),
    );
  }
}
