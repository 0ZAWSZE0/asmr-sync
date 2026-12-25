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
    final previewCandidates =
        state.automaticPreview?.candidates.toList(growable: false) ??
        const <AutomaticCandidate>[];
    final queuedTasks = state.downloadTasks
        .where((task) => task.isQueued)
        .toList(growable: false);
    final activeTasks = state.downloadTasks
        .where((task) => task.isRunning)
        .toList(growable: false);
    final failedTasks = state.downloadTasks
        .where((task) => task.state == DownloadTaskState.failed)
        .toList(growable: false);
    return SingleChildScrollView(
      key: const Key('homePage'),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('首页', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 2),
          Text(
            '查看今天的自动候选与所有下载任务的活动状态。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _SummaryTile(
                key: const Key('homeTodayCandidates'),
                label: '今日候选',
                value: '${previewCandidates.length}',
                valueKey: const Key('homeTodayCandidatesValue'),
                icon: Icons.auto_awesome,
                onTap: onOpenDiscover,
              ),
              _SummaryTile(
                key: const Key('homePendingTasks'),
                label: '待处理',
                value: '${pendingCandidates.length + queuedTasks.length}',
                valueKey: const Key('homePendingTasksValue'),
                icon: Icons.schedule,
                onTap: onOpenDownloads,
              ),
              _SummaryTile(
                key: const Key('homeActiveTasks'),
                label: '活动任务',
                value: '${activeTasks.length}',
                valueKey: const Key('homeActiveTasksValue'),
                icon: Icons.downloading,
                onTap: onOpenDownloads,
              ),
              _SummaryTile(
                key: const Key('homeFailedTasks'),
                label: '失败任务',
                value: '${failedTasks.length}',
                valueKey: const Key('homeFailedTasksValue'),
                icon: Icons.error_outline,
                onTap: onOpenDownloads,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _HomeSection(
            title: '今日候选',
            description: '按来源顺序自动挑选；媒体库里已经下载过的作品不会重复下载。',
            emptyMessage: '今天还没有候选。可在发现页预览或立即同步。',
            action: TextButton(
              onPressed: onOpenDiscover,
              child: const Text('打开发现'),
            ),
            children: [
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
          const SizedBox(height: 12),
          _HomeSection(
            title: '待处理候选',
            description: '候选跨天保留；此处不再计入“今日候选”。',
            emptyMessage: '没有待处理的自动候选。',
            action: TextButton(
              onPressed: onOpenDownloads,
              child: const Text('打开下载管理'),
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
            ],
          ),
          const SizedBox(height: 12),
          _HomeTaskSection(
            title: '排队中的下载',
            emptyMessage: '没有排队中的下载任务。',
            tasks: queuedTasks,
            controller: controller,
          ),
          const SizedBox(height: 12),
          _HomeTaskSection(
            title: '活动任务',
            emptyMessage: '当前没有活动下载。',
            tasks: activeTasks,
            controller: controller,
          ),
          const SizedBox(height: 12),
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
    this.valueKey,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 190,
      child: Card(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: theme.textTheme.labelMedium),
                      Text(
                        value,
                        key: valueKey,
                        style: theme.textTheme.titleLarge,
                      ),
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
        padding: const EdgeInsets.all(14),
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
            const SizedBox(height: 6),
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
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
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
                const SizedBox(height: 6),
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
