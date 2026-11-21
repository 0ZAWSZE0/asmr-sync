import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../ui/formatters.dart';
import 'download_task_card.dart';

enum _DownloadsSubPage { queue, candidates }

class AutomaticCandidateQueuePage extends StatefulWidget {
  const AutomaticCandidateQueuePage({
    super.key,
    required this.controller,
    required this.state,
  });

  final AppController controller;
  final AppState state;

  @override
  State<AutomaticCandidateQueuePage> createState() =>
      _AutomaticCandidateQueuePageState();
}

class _AutomaticCandidateQueuePageState
    extends State<AutomaticCandidateQueuePage> {
  _DownloadsSubPage _subPage = _DownloadsSubPage.queue;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final state = widget.state;
    final theme = Theme.of(context);
    final pendingCandidateCount = state.automaticCandidateQueue
        .where((item) => item.status == AutomaticCandidateQueueStatus.pending)
        .length;
    final activeCandidateCount = state.automaticCandidateQueue
        .where(
          (item) =>
              item.status == AutomaticCandidateQueueStatus.active ||
              item.status == AutomaticCandidateQueueStatus.finalizing,
        )
        .length;
    final historicalCandidateCount =
        state.automaticCandidateQueue.length -
        pendingCandidateCount -
        activeCandidateCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(32, 24, 32, 20),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            border: Border(
              bottom: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('下载管理', style: theme.textTheme.headlineSmall),
                        const SizedBox(height: 4),
                        Text(
                          '查看下载队列、速度与进度；自动同步时会先继续未完成的任务，再按顺序下载待处理作品。',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('syncNowFromQueueButton'),
                        onPressed:
                            state.automaticScheduleBusy ||
                                state.automaticSyncRunning
                            ? null
                            : controller.syncNow,
                        icon: state.automaticSyncRunning
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync),
                        label: Text(
                          state.automaticSyncRunning ? '正在同步' : '立即同步',
                        ),
                      ),
                      FilledButton.icon(
                        key: const Key('refreshAutomaticCandidatesButton'),
                        onPressed:
                            state.automaticCandidateBusy ||
                                state.automaticSyncRunning
                            ? null
                            : controller.refreshAutomaticCandidates,
                        icon: state.automaticCandidateBusy
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh),
                        label: Text(
                          state.automaticCandidateBusy ? '正在刷新' : '刷新自动候选',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: SegmentedButton<_DownloadsSubPage>(
                  key: const Key('downloadsSubPageSwitch'),
                  segments: [
                    ButtonSegment<_DownloadsSubPage>(
                      value: _DownloadsSubPage.queue,
                      icon: const Icon(Icons.downloading_outlined),
                      label: Text('下载队列（${state.downloadTasks.length}）'),
                    ),
                    ButtonSegment<_DownloadsSubPage>(
                      value: _DownloadsSubPage.candidates,
                      icon: const Icon(Icons.playlist_add_check_outlined),
                      label: Text('自动候选（$pendingCandidateCount）'),
                    ),
                  ],
                  selected: <_DownloadsSubPage>{_subPage},
                  onSelectionChanged: (selection) {
                    if (selection.isNotEmpty) {
                      setState(() => _subPage = selection.first);
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.automaticCandidateError != null)
                  _ErrorBanner(
                    key: const Key('automaticCandidateError'),
                    message: state.automaticCandidateError!,
                  ),
                _AutomaticScheduleSummary(state: state),
                const SizedBox(height: 20),
                if (_subPage == _DownloadsSubPage.queue)
                  _DownloadQueueSection(controller: controller, state: state)
                else ...[
                  if (state.automaticCandidateSources.isNotEmpty) ...[
                    _SourceStatusWrap(sources: state.automaticCandidateSources),
                    const SizedBox(height: 20),
                  ],
                _SectionTitle(
                  title: '候选队列',
                  count: state.automaticCandidateQueue.length,
                  description:
                      '待处理 $pendingCandidateCount · 活动中 $activeCandidateCount · '
                      '历史记录 $historicalCandidateCount。自动任务只下载媒体库里还没有的新作品。',
                ),
                const SizedBox(height: 10),
                if (state.automaticCandidateQueue.isEmpty)
                  const _EmptyState(message: '当前没有待处理候选。点击“刷新自动候选”开始规划。')
                else ...[
                  if (pendingCandidateCount == 0)
                    const _EmptyState(message: '当前没有待处理候选；下方保留运行中或历史/终态记录。'),
                  for (final item in state.automaticCandidateQueue) ...[
                    _PendingCandidateCard(
                      item: item,
                      downloadTask: state.downloadTask,
                      actionsEnabled: !state.automaticSyncRunning,
                      onDownload: () => controller.downloadAutomaticCandidate(
                        '${item.queueId}',
                      ),
                      onDelete: () =>
                          controller.deletePendingCandidate('${item.queueId}'),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
                const SizedBox(height: 20),
                _SectionTitle(
                  title: '已跳过',
                  count: state.automaticCandidateSkipped.length,
                  description: '过滤、重复、已下载、无可用音频或规划失败都会保留原因。',
                ),
                const SizedBox(height: 10),
                if (state.automaticCandidateSkipped.isEmpty)
                  const _EmptyState(message: '最近一次刷新还没有跳过记录。')
                else
                  for (final item in state.automaticCandidateSkipped) ...[
                    _SkippedCandidateCard(item: item),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AutomaticScheduleSummary extends StatelessWidget {
  const _AutomaticScheduleSummary({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final schedule = state.automaticScheduleStatus;
    final config = schedule.config;
    final lastRun = schedule.lastRun;
    return Container(
      key: const Key('automaticCandidateBudgetStatus'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '今日自动预算：启动 ${schedule.usage.newWorksStarted} / '
            '${config.maxNewWorksPerDay} 个作品 · 实际下载 '
            '${formatByteCount(schedule.usage.downloadedBytes)} / '
            '${formatByteCount(config.maxDownloadBytesPerDay)}',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            lastRun == null ? '上次自动同步：尚未运行' : '上次结果：${lastRun.message}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (state.automaticScheduleError != null) ...[
            const SizedBox(height: 6),
            Text(
              state.automaticScheduleError!,
              key: const Key('automaticCandidateScheduleError'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}

class _PendingCandidateCard extends StatelessWidget {
  const _PendingCandidateCard({
    required this.item,
    required this.downloadTask,
    required this.actionsEnabled,
    required this.onDownload,
    required this.onDelete,
  });

  final AutomaticCandidateQueueItem item;
  final DownloadTaskView? downloadTask;
  final bool actionsEnabled;
  final VoidCallback onDownload;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final candidate = item.candidate;
    final task = downloadTask?.taskId == item.taskId ? downloadTask : null;
    final pending = item.status == AutomaticCandidateQueueStatus.pending;
    return Card(
      key: Key('pendingCandidate-${item.queueId}'),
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
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SelectableText(
                            candidate.workId,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Chip(
                            label: Text(
                              automaticCandidateQueueDisplayLabel(item.status),
                            ),
                            visualDensity: VisualDensity.compact,
                            labelStyle: TextStyle(
                              color: _candidateStatusColor(theme, item.status),
                            ),
                          ),
                          Chip(
                            label: Text(
                              candidate.sourceLabel.isEmpty
                                  ? automaticSourceLabel(candidate.source)
                                  : candidate.sourceLabel,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          Text(
                            '来源顺序 #${candidate.sourceRank + 1}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(candidate.title, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        candidate.circle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Wrap(
                  spacing: 4,
                  children: [
                    if (pending)
                      FilledButton.icon(
                        key: Key('downloadAutomaticCandidate-${item.queueId}'),
                        onPressed: actionsEnabled ? onDownload : null,
                        icon: const Icon(Icons.download),
                        label: const Text('下载此候选'),
                      ),
                    if (pending)
                      TextButton.icon(
                        key: Key('deletePendingCandidate-${item.queueId}'),
                        onPressed: actionsEnabled ? onDelete : null,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('删除'),
                      ),
                  ],
                ),
              ],
            ),
            if (item.reason != null) ...[
              const SizedBox(height: 10),
              Text(
                localizedCandidateQueueReason(item.reason!),
                key: Key('candidateReason-${item.queueId}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: item.status == AutomaticCandidateQueueStatus.failed
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (task != null) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: task.overallProgress),
              const SizedBox(height: 6),
              Text(
                task.currentFilePath ?? '正在准备下载文件',
                key: Key('candidateCurrentFile-${item.queueId}'),
                style: theme.textTheme.bodySmall,
              ),
              Text(
                '${formatByteCount(task.transferredBytes)} / ${formatByteCount(task.totalBytes)}'
                ' · 当前文件 ${formatByteCount(task.currentFileBytes)} / '
                '${formatByteCount(task.currentFileSizeBytes)}',
                key: Key('candidateProgressBytes-${item.queueId}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _Stat(
                  key: Key('candidatePlannedCount-${item.queueId}'),
                  label: '计划文件',
                  value: '${item.plannedCount} 个',
                ),
                _Stat(
                  key: Key('candidatePlannedSize-${item.queueId}'),
                  label: '预计大小',
                  value: formatByteCount(item.plannedSizeBytes),
                ),
                _Stat(label: 'Queue ID', value: '${item.queueId}'),
              ],
            ),
            if (item.plannedPaths.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '已规划的 Download Selection',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              for (final path in item.plannedPaths.take(6))
                Text(
                  '• $path',
                  key: Key('candidatePlannedPath-${item.queueId}-$path'),
                  style: theme.textTheme.bodySmall,
                ),
              if (item.plannedPaths.length > 6)
                Text(
                  '…另有 ${item.plannedPaths.length - 6} 个文件',
                  style: theme.textTheme.bodySmall,
                ),
            ],
            if (candidate.excludedFiles.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '已由来源/全局排除规则移除 ${candidate.excludedFiles.length} 个文件；它们不在上方计划内。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DownloadQueueSection extends StatelessWidget {
  const _DownloadQueueSection({required this.controller, required this.state});

  final AppController controller;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byId = <String, DownloadTaskView>{
      for (final task in state.downloadTasks) task.taskId: task,
      if (state.downloadTask != null)
        state.downloadTask!.taskId: state.downloadTask!,
    };
    final tasks = byId.values.toList(growable: false)
      ..sort((left, right) {
        final rank = _taskRank(left.state).compareTo(_taskRank(right.state));
        return rank != 0 ? rank : left.taskId.compareTo(right.taskId);
      });
    return Card(
      key: const Key('downloadQueue'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('下载队列（${tasks.length}）', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '手动与自动任务统一显示；暂停后保留暂存，失败后可重试或清理。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (tasks.isEmpty)
              _EmptyState(message: '当前没有下载任务。')
            else
              for (final task in tasks) ...[
                DownloadTaskCard(controller: controller, task: task),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }
}

int _taskRank(DownloadTaskState state) {
  return switch (state) {
    DownloadTaskState.downloading => 0,
    DownloadTaskState.preparing => 1,
    DownloadTaskState.finalizing => 2,
    DownloadTaskState.queued => 3,
    DownloadTaskState.paused => 4,
    DownloadTaskState.cancelling => 5,
    DownloadTaskState.failed => 6,
    DownloadTaskState.cancelled => 7,
    DownloadTaskState.completed => 8,
  };
}

class _SkippedCandidateCard extends StatelessWidget {
  const _SkippedCandidateCard({required this.item});

  final AutomaticCandidateSkip item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final candidate = item.candidate;
    return Card(
      key: Key('skippedCandidate-${candidate.sourceKey}-${candidate.workId}'),
      color: theme.colorScheme.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.skip_next_outlined, color: theme.colorScheme.error),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SelectableText(
                        candidate.workId,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Chip(
                        label: Text(automaticCandidateSkipKindLabel(item.kind)),
                        visualDensity: VisualDensity.compact,
                        labelStyle: TextStyle(color: theme.colorScheme.error),
                      ),
                      Text(
                        candidate.sourceLabel.isEmpty
                            ? automaticSourceLabel(candidate.source)
                            : candidate.sourceLabel,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  Text(candidate.title, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 4),
                  Text(
                    localizedCandidateSkipReason(item),
                    key: Key(
                      'skippedReason-${candidate.sourceKey}-${candidate.workId}',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceStatusWrap extends StatelessWidget {
  const _SourceStatusWrap({required this.sources});

  final List<AutomaticSourceResult> sources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final source in sources)
          Chip(
            key: Key(
              'candidateSource-${source.sourceKey}-${source.state.name}',
            ),
            avatar: Icon(
              source.state == AutomaticSourcePreviewState.ready
                  ? Icons.check_circle_outline
                  : Icons.info_outline,
              size: 18,
            ),
            label: Text(
              '${source.sourceLabel.isEmpty ? automaticSourceLabel(source.kind) : source.sourceLabel}'
              ' · ${automaticSourcePreviewStateLabel(source.state)}'
              ' · ${source.candidateCount}',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.count,
    required this.description,
  });

  final String title;
  final int count;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$title（$count）', style: theme.textTheme.titleLarge),
        const SizedBox(height: 2),
        Text(
          description,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelSmall),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: TextStyle(color: theme.colorScheme.onErrorContainer),
      ),
    );
  }
}

Color _candidateStatusColor(
  ThemeData theme,
  AutomaticCandidateQueueStatus status,
) {
  return switch (status) {
    AutomaticCandidateQueueStatus.failed => theme.colorScheme.error,
    AutomaticCandidateQueueStatus.completed => Colors.green.shade700,
    AutomaticCandidateQueueStatus.finalizing => Colors.orange.shade800,
    AutomaticCandidateQueueStatus.skipped => theme.colorScheme.onSurfaceVariant,
    AutomaticCandidateQueueStatus.pending ||
    AutomaticCandidateQueueStatus.active => theme.colorScheme.primary,
  };
}
