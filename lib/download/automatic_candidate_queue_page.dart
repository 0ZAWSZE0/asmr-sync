import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../desktop/desktop_actions.dart';
import '../ui/formatters.dart';
import 'download_task_card.dart';

enum _DownloadsSubPage { queue, candidates }

enum _DownloadQueueFilter { all, active, paused, failed, completed }

class AutomaticCandidateQueuePage extends StatefulWidget {
  const AutomaticCandidateQueuePage({
    super.key,
    required this.controller,
    required this.state,
    this.onOpenFolder,
  });

  final AppController controller;
  final AppState state;
  final OpenFolderCallback? onOpenFolder;

  @override
  State<AutomaticCandidateQueuePage> createState() =>
      _AutomaticCandidateQueuePageState();
}

class _AutomaticCandidateQueuePageState
    extends State<AutomaticCandidateQueuePage> {
  _DownloadsSubPage _subPage = _DownloadsSubPage.queue;

  Future<void> _confirmClearQueues() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空下载与自动候选队列？'),
        content: const Text(
          '将删除全部下载任务记录和自动候选记录。\n\n'
          '不会删除媒体库中的作品，也不会删除应用 temp 目录中的暂存文件。'
          '正在运行或正在提交的下载不会被强制终止；请先暂停或取消。',
        ),
        actions: [
          TextButton(
            key: const Key('cancelClearQueuesButton'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('confirmClearQueuesButton'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空队列'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await widget.controller.clearQueues();
    if (!mounted) {
      return;
    }
    final error = widget.controller.state.automaticCandidateError;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? '下载队列与自动候选队列已清空。')));
  }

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
    final historicalCandidates = state.automaticCandidateQueue
        .where((item) => !_isOpenCandidateStatus(item.status))
        .toList(growable: false);
    final visibleCandidates =
        state.automaticCandidateQueue
            .where((item) => _isOpenCandidateStatus(item.status))
            .toList(growable: false)
          ..sort((left, right) {
            final rank = _candidateQueueRank(left.status)
                .compareTo(_candidateQueueRank(right.status));
            return rank != 0 ? rank : left.queueId.compareTo(right.queueId);
          });
    final historicalCandidateCount = historicalCandidates.length;
    final visibleCandidateCount = visibleCandidates.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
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
                        const SizedBox(height: 2),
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
                      OutlinedButton.icon(
                        key: const Key('clearQueuesButton'),
                        onPressed:
                            state.queuesClearing ||
                                state.automaticCandidateBusy ||
                                state.automaticSyncRunning
                            ? null
                            : _confirmClearQueues,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                        ),
                        icon: state.queuesClearing
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.delete_sweep_outlined),
                        label: Text(state.queuesClearing ? '正在清空' : '清空队列'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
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
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.automaticCandidateError != null)
                  _ErrorBanner(
                    key: const Key('automaticCandidateError'),
                    message: state.automaticCandidateError!,
                  ),
                _AutomaticScheduleSummary(state: state),
                const SizedBox(height: 14),
                if (_subPage == _DownloadsSubPage.queue)
                  _DownloadQueueSection(
                    controller: controller,
                    state: state,
                    onOpenFolder: widget.onOpenFolder,
                  )
                else ...[
                  if (state.automaticCandidateSources.isNotEmpty) ...[
                    _SourceStatusWrap(sources: state.automaticCandidateSources),
                    const SizedBox(height: 14),
                  ],
                  _SectionTitle(
                    title: '候选队列',
                    count: visibleCandidateCount,
                    description:
                        '待处理 $pendingCandidateCount · 活动中 $activeCandidateCount · '
                        '历史记录 $historicalCandidateCount（已折叠）。'
                        '自动任务只下载媒体库里还没有的新作品。',
                  ),
                  const SizedBox(height: 8),
                  if (visibleCandidateCount == 0)
                    _EmptyState(
                      message: historicalCandidateCount == 0
                          ? '当前没有待处理候选。点击“刷新自动候选”开始规划。'
                          : '当前没有待处理或活动中的候选；历史记录已折叠。',
                    )
                  else
                    _PagedList<AutomaticCandidateQueueItem>(
                      key: const Key('candidateQueuePagedList'),
                      items: visibleCandidates,
                      pageKeyPrefix: 'candidateQueue',
                      unitLabel: '个候选',
                      itemBuilder: (item) =>
                          _candidateCard(controller, state, item),
                    ),
                  if (historicalCandidateCount > 0) ...[
                    const SizedBox(height: 6),
                    _CandidateHistorySection(
                      items: historicalCandidates,
                      itemBuilder: (item) =>
                          _candidateCard(controller, state, item),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _SkippedCandidatesSection(
                    items: state.automaticCandidateSkipped,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Widget _candidateCard(
  AppController controller,
  AppState state,
  AutomaticCandidateQueueItem item,
) {
  return _PendingCandidateCard(
    item: item,
    downloadTask: state.downloadTask,
    actionsEnabled: !state.automaticSyncRunning,
    onDownload: () => controller.downloadAutomaticCandidate('${item.queueId}'),
    onDelete: () => controller.deletePendingCandidate('${item.queueId}'),
  );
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
            lastRun == null
                ? '上次自动同步：尚未运行'
                : '上次结果：${localizedAutomaticRunMessage(lastRun)}',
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
    final sourceLabel = candidate.sourceLabel.isEmpty
        ? automaticSourceLabel(candidate.source)
        : candidate.sourceLabel;
    return Card(
      key: Key('pendingCandidate-${item.queueId}'),
      color: theme.colorScheme.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    key: Key('pendingCandidateCover-${item.queueId}'),
                    width: 56,
                    height: 74,
                    child: candidate.coverUrl.isEmpty
                        ? ColoredBox(
                            color: theme.colorScheme.surfaceContainerHigh,
                            child: const Icon(
                              Icons.image_not_supported_outlined,
                            ),
                          )
                        : Image.network(
                            candidate.coverUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: theme.colorScheme.surfaceContainerHigh,
                              child: const Icon(Icons.broken_image_outlined),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SelectableText(
                            candidate.workId,
                            style: theme.textTheme.titleSmall?.copyWith(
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
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            labelStyle: TextStyle(
                              color: _candidateStatusColor(theme, item.status),
                            ),
                          ),
                          Chip(
                            label: Text(sourceLabel),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        ],
                      ),
                      Text(
                        candidate.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${candidate.circle} · 来源顺序 #${candidate.sourceRank + 1}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 14,
                        runSpacing: 3,
                        children: [
                          Text(
                            '计划 ${item.plannedCount} 个',
                            key: Key('candidatePlannedCount-${item.queueId}'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '大小 ${formatByteCount(item.plannedSizeBytes)}',
                            key: Key('candidatePlannedSize-${item.queueId}'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (candidate.excludedFiles.isNotEmpty)
                            Text(
                              '排除 ${candidate.excludedFiles.length} 个',
                              key: Key(
                                'candidateExcludedCount-${item.queueId}',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (pending) ...[
                  const SizedBox(width: 12),
                  Wrap(
                    spacing: 4,
                    children: [
                      FilledButton.icon(
                        key: Key('downloadAutomaticCandidate-${item.queueId}'),
                        onPressed: actionsEnabled ? onDownload : null,
                        icon: const Icon(Icons.download),
                        label: const Text('下载此候选'),
                      ),
                      TextButton.icon(
                        key: Key('deletePendingCandidate-${item.queueId}'),
                        onPressed: actionsEnabled ? onDelete : null,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('删除'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
            if (item.reason != null) ...[
              const SizedBox(height: 8),
              Text(
                localizedCandidateQueueReason(item.reason!),
                key: Key('candidateReason-${item.queueId}'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: item.status == AutomaticCandidateQueueStatus.failed
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (task != null) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: task.overallProgress),
              const SizedBox(height: 6),
              Text(
                task.currentFilePath ?? '正在准备下载文件',
                key: Key('candidateCurrentFile-${item.queueId}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
            const SizedBox(height: 6),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            ExpansionTile(
              key: Key('candidateDetailsExpansion-${item.queueId}'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.fromLTRB(0, 0, 0, 4),
              visualDensity: VisualDensity.compact,
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text(
                '查看下载详情',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '队列编号 #${item.queueId} · 规划文件 ${item.plannedCount} 个',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              children: [
                if (item.plannedPaths.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '已规划的下载文件列表',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final path in item.plannedPaths)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(
                        '• $path',
                        key: Key('candidatePlannedPath-${item.queueId}-$path'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
                if (candidate.excludedFiles.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '已由来源/全局排除规则移除 ${candidate.excludedFiles.length} 个文件；它们不在上方计划内。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CandidateHistorySection extends StatelessWidget {
  const _CandidateHistorySection({
    required this.items,
    required this.itemBuilder,
  });

  final List<AutomaticCandidateQueueItem> items;
  final Widget Function(AutomaticCandidateQueueItem) itemBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final completedCount = items
        .where((item) => item.status == AutomaticCandidateQueueStatus.completed)
        .length;
    final failedCount = items
        .where((item) => item.status == AutomaticCandidateQueueStatus.failed)
        .length;
    final skippedCount = items
        .where((item) => item.status == AutomaticCandidateQueueStatus.skipped)
        .length;
    return ExpansionTile(
      key: const Key('candidateHistoryExpansion'),
      initiallyExpanded: false,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 8),
      shape: const Border(),
      collapsedShape: const Border(),
      visualDensity: VisualDensity.compact,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: Text('历史记录（${items.length}）', style: theme.textTheme.titleMedium),
      subtitle: Text(
        '已完成 $completedCount · 失败 $failedCount · 已跳过 $skippedCount。展开后分页查看。',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      children: [
        _PagedList<AutomaticCandidateQueueItem>(
          key: const Key('candidateHistoryPagedList'),
          items: items,
          pageKeyPrefix: 'candidateHistory',
          unitLabel: '条记录',
          itemBuilder: itemBuilder,
        ),
      ],
    );
  }
}

class _DownloadQueueSection extends StatefulWidget {
  const _DownloadQueueSection({
    required this.controller,
    required this.state,
    this.onOpenFolder,
  });

  final AppController controller;
  final AppState state;
  final OpenFolderCallback? onOpenFolder;

  @override
  State<_DownloadQueueSection> createState() => _DownloadQueueSectionState();
}

class _DownloadQueueSectionState extends State<_DownloadQueueSection> {
  _DownloadQueueFilter _filter = _DownloadQueueFilter.all;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesFilter(DownloadTaskView task, _DownloadQueueFilter filter) {
    return switch (filter) {
      _DownloadQueueFilter.all => true,
      _DownloadQueueFilter.active =>
        task.state == DownloadTaskState.downloading ||
            task.state == DownloadTaskState.preparing ||
            task.state == DownloadTaskState.finalizing ||
            task.state == DownloadTaskState.queued ||
            task.state == DownloadTaskState.cancelling,
      _DownloadQueueFilter.paused => task.state == DownloadTaskState.paused,
      _DownloadQueueFilter.failed =>
        task.state == DownloadTaskState.failed ||
            task.state == DownloadTaskState.cancelled,
      _DownloadQueueFilter.completed =>
        task.state == DownloadTaskState.completed,
    };
  }

  bool _matchesQuery(DownloadTaskView task, WorkMetadataBrief? metadata) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) {
      return true;
    }
    if (task.workId.toLowerCase().contains(q)) {
      return true;
    }
    final title = metadata?.title.toLowerCase() ?? '';
    return title.contains(q);
  }

  Future<void> _clearCompleted() async {
    final removed = await widget.controller.clearCompletedDownloads();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(removed > 0 ? '已清除 $removed 条已完成记录。' : '没有可清除的已完成记录。'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final state = widget.state;
    final theme = Theme.of(context);
    final byId = <String, DownloadTaskView>{
      for (final task in state.downloadTasks) task.taskId: task,
      if (state.downloadTask != null)
        state.downloadTask!.taskId: state.downloadTask!,
    };
    final allTasks = byId.values.toList(growable: false)
      ..sort((left, right) {
        final rank = _taskRank(left.state).compareTo(_taskRank(right.state));
        return rank != 0 ? rank : left.taskId.compareTo(right.taskId);
      });
    final activeCount = allTasks
        .where((t) => _matchesFilter(t, _DownloadQueueFilter.active))
        .length;
    final pausedCount = allTasks
        .where((t) => _matchesFilter(t, _DownloadQueueFilter.paused))
        .length;
    final failedCount = allTasks
        .where((t) => _matchesFilter(t, _DownloadQueueFilter.failed))
        .length;
    final completedCount = allTasks
        .where((t) => _matchesFilter(t, _DownloadQueueFilter.completed))
        .length;
    final canPauseAny = allTasks.any((t) => t.canPause);
    final canResumeAny = allTasks.any((t) => t.canResume);
    final canRetryAny = allTasks.any((t) => t.canRetry);
    final filteredTasks = allTasks.where((task) {
      if (!_matchesFilter(task, _filter)) {
        return false;
      }
      return _matchesQuery(task, resolveTaskWorkMetadata(state, task.workId));
    }).toList(growable: false);

    return Card(
      key: const Key('downloadQueue'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '下载队列（${allTasks.length}）',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '手动与自动任务统一显示；暂停后保留暂存，失败后可重试或清理。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    key: const Key('downloadQueueSearchField'),
                    controller: _searchController,
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.search, size: 18),
                      hintText: '按作品 ID 或标题筛选',
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: '清空筛选',
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(Icons.clear, size: 16),
                            )
                          : null,
                    ),
                    onChanged: (value) => setState(() => _searchQuery = value),
                  ),
                ),
              ],
            ),
            if (allTasks.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                key: const Key('downloadQueueFilterBar'),
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    key: const Key('queueFilter-all'),
                    label: Text('全部 (${allTasks.length})'),
                    selected: _filter == _DownloadQueueFilter.all,
                    onSelected: (_) =>
                        setState(() => _filter = _DownloadQueueFilter.all),
                  ),
                  ChoiceChip(
                    key: const Key('queueFilter-active'),
                    label: Text('进行中 ($activeCount)'),
                    selected: _filter == _DownloadQueueFilter.active,
                    onSelected: (_) =>
                        setState(() => _filter = _DownloadQueueFilter.active),
                  ),
                  ChoiceChip(
                    key: const Key('queueFilter-paused'),
                    label: Text('已暂停 ($pausedCount)'),
                    selected: _filter == _DownloadQueueFilter.paused,
                    onSelected: (_) =>
                        setState(() => _filter = _DownloadQueueFilter.paused),
                  ),
                  ChoiceChip(
                    key: const Key('queueFilter-failed'),
                    label: Text('失败/已取消 ($failedCount)'),
                    selected: _filter == _DownloadQueueFilter.failed,
                    onSelected: (_) =>
                        setState(() => _filter = _DownloadQueueFilter.failed),
                  ),
                  ChoiceChip(
                    key: const Key('queueFilter-completed'),
                    label: Text('已完成 ($completedCount)'),
                    selected: _filter == _DownloadQueueFilter.completed,
                    onSelected: (_) => setState(
                      () => _filter = _DownloadQueueFilter.completed,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                key: const Key('downloadQueueBatchActions'),
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    key: const Key('pauseAllDownloadsButton'),
                    onPressed: canPauseAny ? controller.pauseAllDownloads : null,
                    icon: const Icon(Icons.pause_circle_outline, size: 18),
                    label: const Text('全部暂停'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('resumeAllDownloadsButton'),
                    onPressed:
                        canResumeAny ? controller.resumeAllDownloads : null,
                    icon: const Icon(Icons.play_circle_outline, size: 18),
                    label: const Text('全部继续'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('retryAllFailedDownloadsButton'),
                    onPressed:
                        canRetryAny ? controller.retryAllFailedDownloads : null,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('重试全部失败'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('clearCompletedDownloadsButton'),
                    onPressed: completedCount > 0 ? _clearCompleted : null,
                    icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                    label: const Text('清除已完成'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            if (allTasks.isEmpty)
              _EmptyState(message: '当前没有下载任务。')
            else if (filteredTasks.isEmpty)
              _EmptyState(message: '没有符合当前筛选条件的下载任务。')
            else
              _PagedList<DownloadTaskView>(
                key: Key(
                  'downloadQueuePagedList-${_filter.name}-${_searchQuery.trim()}',
                ),
                items: filteredTasks,
                pageKeyPrefix: 'downloadQueue',
                unitLabel: '个任务',
                itemBuilder: (task) => DownloadTaskCard(
                  controller: controller,
                  task: task,
                  workMetadata: resolveTaskWorkMetadata(state, task.workId),
                  libraryRoot: state.libraryRoot,
                  onOpenFolder: widget.onOpenFolder,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

bool _isOpenCandidateStatus(AutomaticCandidateQueueStatus status) {
  return switch (status) {
    AutomaticCandidateQueueStatus.pending ||
    AutomaticCandidateQueueStatus.active ||
    AutomaticCandidateQueueStatus.finalizing => true,
    AutomaticCandidateQueueStatus.completed ||
    AutomaticCandidateQueueStatus.failed ||
    AutomaticCandidateQueueStatus.skipped => false,
  };
}

int _candidateQueueRank(AutomaticCandidateQueueStatus status) {
  return switch (status) {
    AutomaticCandidateQueueStatus.active => 0,
    AutomaticCandidateQueueStatus.finalizing => 1,
    AutomaticCandidateQueueStatus.pending => 2,
    AutomaticCandidateQueueStatus.completed ||
    AutomaticCandidateQueueStatus.failed ||
    AutomaticCandidateQueueStatus.skipped => 3,
  };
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

class _SkippedCandidatesSection extends StatelessWidget {
  const _SkippedCandidatesSection({required this.items});

  final List<AutomaticCandidateSkip> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpansionTile(
      key: const Key('skippedCandidatesExpansion'),
      initiallyExpanded: false,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 8),
      shape: const Border(),
      collapsedShape: const Border(),
      visualDensity: VisualDensity.compact,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: Text('已跳过（${items.length}）', style: theme.textTheme.titleLarge),
      subtitle: Text(
        '过滤、重复、已下载、无可用音频或规划失败都会保留原因。',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      children: [
        if (items.isEmpty)
          const _EmptyState(message: '最近一次刷新还没有跳过记录。')
        else
          _PagedList<AutomaticCandidateSkip>(
            key: const Key('skippedCandidatesPagedList'),
            items: items,
            pageKeyPrefix: 'skippedCandidates',
            unitLabel: '条跳过记录',
            itemBuilder: (item) => _SkippedCandidateCard(item: item),
          ),
      ],
    );
  }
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

class _PagedList<T> extends StatefulWidget {
  const _PagedList({
    super.key,
    required this.items,
    required this.pageKeyPrefix,
    required this.unitLabel,
    required this.itemBuilder,
    this.pageSize = 10,
  }) : assert(pageSize > 0);

  final List<T> items;
  final String pageKeyPrefix;
  final String unitLabel;
  final Widget Function(T item) itemBuilder;
  final int pageSize;

  @override
  State<_PagedList<T>> createState() => _PagedListState<T>();
}

class _PagedListState<T> extends State<_PagedList<T>> {
  final GlobalKey _anchorKey = GlobalKey();
  int _pageIndex = 0;

  int get _totalPages => _pageCount(widget.items.length, widget.pageSize);

  @override
  void didUpdateWidget(covariant _PagedList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final lastPageIndex = _totalPages - 1;
    if (_pageIndex > lastPageIndex) {
      _pageIndex = lastPageIndex;
    }
  }

  void _goToPage(int pageIndex) {
    if (pageIndex == _pageIndex) {
      return;
    }
    setState(() => _pageIndex = pageIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final anchorContext = _anchorKey.currentContext;
      if (anchorContext != null) {
        Scrollable.ensureVisible(
          anchorContext,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: 0.02,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final totalPages = _totalPages;
    final currentPage = _pageIndex.clamp(0, totalPages - 1);
    final startIndex = currentPage * widget.pageSize;
    final endIndex = (startIndex + widget.pageSize).clamp(
      0,
      widget.items.length,
    );
    final pageItems = widget.items.sublist(startIndex, endIndex);
    return Column(
      key: _anchorKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < pageItems.length; index++) ...[
          widget.itemBuilder(pageItems[index]),
          if (index < pageItems.length - 1) const SizedBox(height: 8),
        ],
        if (totalPages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Text(
                  '第 ${currentPage + 1} / $totalPages 页 · 共 ${widget.items.length} ${widget.unitLabel}',
                  key: Key('${widget.pageKeyPrefix}PageInfo'),
                  style: theme.textTheme.bodySmall,
                ),
                const Spacer(),
                OutlinedButton.icon(
                  key: Key('${widget.pageKeyPrefix}PrevPageButton'),
                  onPressed: currentPage > 0
                      ? () => _goToPage(currentPage - 1)
                      : null,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('上一页'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: Key('${widget.pageKeyPrefix}NextPageButton'),
                  onPressed: currentPage + 1 < totalPages
                      ? () => _goToPage(currentPage + 1)
                      : null,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.chevron_right),
                  label: const Text('下一页'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

int _pageCount(int itemCount, int pageSize) {
  if (itemCount == 0) {
    return 1;
  }
  return (itemCount + pageSize - 1) ~/ pageSize;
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
  final isDark = theme.brightness == Brightness.dark;
  return switch (status) {
    AutomaticCandidateQueueStatus.failed => theme.colorScheme.error,
    AutomaticCandidateQueueStatus.completed =>
      isDark ? Colors.green.shade300 : Colors.green.shade700,
    AutomaticCandidateQueueStatus.finalizing =>
      isDark ? Colors.orange.shade300 : Colors.orange.shade800,
    AutomaticCandidateQueueStatus.skipped => theme.colorScheme.onSurfaceVariant,
    AutomaticCandidateQueueStatus.pending ||
    AutomaticCandidateQueueStatus.active => theme.colorScheme.primary,
  };
}
