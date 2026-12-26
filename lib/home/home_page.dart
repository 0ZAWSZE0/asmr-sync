import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../desktop/desktop_actions.dart';
import '../download/download_task_card.dart';
import '../ui/formatters.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.controller,
    required this.state,
    required this.onOpenDownloads,
    required this.onOpenDiscover,
    this.onOpenAccountSettings,
    this.onOpenRules,
    this.onOpenFolder,
    this.onOpenWork,
  });

  final AppController controller;
  final AppState state;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenDiscover;
  final VoidCallback? onOpenAccountSettings;
  final VoidCallback? onOpenRules;
  final OpenFolderCallback? onOpenFolder;
  final Future<void> Function(String workId)? onOpenWork;

  Future<void> _openLibraryFolder(BuildContext context) async {
    final path = state.libraryRoot.trim();
    if (path.isEmpty) {
      return;
    }
    try {
      await (onOpenFolder ?? defaultOpenFolderInExplorer)(path);
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('无法打开媒体库目录：$error')));
    }
  }

  Future<void> _quickDownloadCandidate(
    BuildContext context,
    String workId,
  ) async {
    final ok = await controller.quickDownloadWork(workId);
    if (!context.mounted) {
      return;
    }
    final message = ok
        ? '已将 $workId 加入下载队列（音频优先）。'
        : (controller.state.downloadError ?? '一键下载 $workId 失败。');
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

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
    final schedule = state.automaticScheduleStatus;
    final config = schedule.config;
    final syncDisabled =
        state.automaticScheduleBusy ||
        state.automaticSyncRunning ||
        state.libraryRoot.trim().isEmpty;
    final totalActiveSpeed = activeTasks
        .where((task) => task.state == DownloadTaskState.downloading)
        .fold<int>(0, (sum, task) => sum + task.speedBytesPerSecond);
    final needsLibrarySetup = state.libraryRoot.trim().isEmpty;
    final isLoginExpired = state.accountStatus == AccountStatus.loginExpired;
    final isLoggedOut = state.accountStatus == AccountStatus.loggedOut;
    final showReadinessCard =
        needsLibrarySetup || isLoginExpired || isLoggedOut;

    return SingleChildScrollView(
      key: const Key('homePage'),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('首页', style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 2),
                  Text(
                    '查看今天的自动候选与所有下载任务的活动状态。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('homeSyncNowButton'),
                    onPressed: syncDisabled ? null : controller.syncNow,
                    icon: state.automaticSyncRunning
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync),
                    label: Text(state.automaticSyncRunning ? '正在同步' : '立即同步'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('homeQuickDiscoverButton'),
                    onPressed: onOpenDiscover,
                    icon: const Icon(Icons.search),
                    label: const Text('查找作品'),
                  ),
                  if (state.libraryRoot.trim().isNotEmpty)
                    OutlinedButton.icon(
                      key: const Key('homeOpenLibraryButton'),
                      onPressed: () => _openLibraryFolder(context),
                      icon: const Icon(Icons.folder_open_outlined),
                      label: const Text('打开媒体库'),
                    ),
                ],
              ),
            ],
          ),
          if (showReadinessCard) ...[
            const SizedBox(height: 12),
            _ReadinessCard(
              needsLibrarySetup: needsLibrarySetup,
              isLoginExpired: isLoginExpired,
              isLoggedOut: isLoggedOut,
              onOpenAccountSettings: onOpenAccountSettings,
            ),
          ],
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
                onTap: onOpenRules ?? onOpenDiscover,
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
          _OperationalStatusCard(
            schedule: schedule,
            config: config,
            hasActiveDownloading: activeTasks.any(
              (task) => task.state == DownloadTaskState.downloading,
            ),
            totalActiveSpeed: totalActiveSpeed,
            libraryStorageInfo: state.libraryStorageInfo,
          ),
          const SizedBox(height: 12),
          _HomeSection(
            title: '今日候选',
            description: '按来源顺序自动挑选；媒体库里已经下载过的作品不会重复下载。',
            emptyMessage: '今天还没有候选预览。可在「规则」页预览自动来源，或点击上方「立即同步」。',
            action: TextButton(
              key: const Key('homeOpenRulesButton'),
              onPressed: onOpenRules ?? onOpenDiscover,
              child: const Text('前往规则'),
            ),
            children: [
              for (final candidate in previewCandidates.take(5))
                ListTile(
                  key: Key('homePreviewCandidate-${candidate.workId}'),
                  dense: true,
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: Text('${candidate.workId} · ${candidate.title}'),
                  subtitle: Text(
                    '${candidate.sourceLabel.isEmpty ? automaticSourceLabel(candidate.source) : candidate.sourceLabel}'
                    ' · 预计 ${candidate.estimatedSizeBytes == null ? '大小未知' : formatByteCount(candidate.estimatedSizeBytes!)}',
                  ),
                  onTap: onOpenWork == null
                      ? null
                      : () => onOpenWork!(candidate.workId),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: Key('homeQuickDownload-${candidate.workId}'),
                        tooltip: '一键下载（音频优先）',
                        onPressed:
                            state.quickDownloadingWorkIds.contains(
                              candidate.workId.toUpperCase(),
                            )
                            ? null
                            : () => _quickDownloadCandidate(
                                context,
                                candidate.workId,
                              ),
                        icon: state.quickDownloadingWorkIds.contains(
                          candidate.workId.toUpperCase(),
                        )
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_outlined, size: 18),
                      ),
                      if (onOpenWork != null) const Icon(Icons.chevron_right),
                    ],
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
                  key: Key('homePendingCandidate-${item.candidate.workId}'),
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
                  onTap: onOpenWork == null
                      ? null
                      : () => onOpenWork!(item.candidate.workId),
                  trailing: onOpenWork == null
                      ? null
                      : const Icon(Icons.chevron_right),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _HomeTaskSection(
            title: '排队中的下载',
            emptyMessage: '没有排队中的下载任务。',
            tasks: queuedTasks,
            controller: controller,
            state: state,
            onOpenDownloads: onOpenDownloads,
            onOpenFolder: onOpenFolder,
          ),
          const SizedBox(height: 12),
          _HomeTaskSection(
            title: '活动任务',
            emptyMessage: '当前没有活动下载。',
            tasks: activeTasks,
            controller: controller,
            state: state,
            onOpenDownloads: onOpenDownloads,
            onOpenFolder: onOpenFolder,
          ),
          const SizedBox(height: 12),
          _HomeTaskSection(
            title: '失败任务',
            emptyMessage: '当前没有失败任务。',
            tasks: failedTasks,
            controller: controller,
            state: state,
            onOpenDownloads: onOpenDownloads,
            onOpenFolder: onOpenFolder,
            showFullCard: true,
          ),
        ],
      ),
    );
  }
}

class _ReadinessCard extends StatelessWidget {
  const _ReadinessCard({
    required this.needsLibrarySetup,
    required this.isLoginExpired,
    required this.isLoggedOut,
    this.onOpenAccountSettings,
  });

  final bool needsLibrarySetup;
  final bool isLoginExpired;
  final bool isLoggedOut;
  final VoidCallback? onOpenAccountSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasError = needsLibrarySetup || isLoginExpired;
    final containerColor = hasError
        ? theme.colorScheme.errorContainer.withValues(alpha: 0.65)
        : theme.colorScheme.secondaryContainer.withValues(alpha: 0.65);
    final foregroundColor = hasError
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onSecondaryContainer;

    return Card(
      key: const Key('homeReadinessCard'),
      color: containerColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (needsLibrarySetup)
              _ReadinessRow(
                icon: Icons.folder_off_outlined,
                color: theme.colorScheme.error,
                textColor: foregroundColor,
                message: '尚未配置媒体库根目录，无法开始下载。',
                action: FilledButton.tonal(
                  key: const Key('homeConfigureLibraryButton'),
                  onPressed: onOpenAccountSettings,
                  child: const Text('前往配置'),
                ),
              ),
            if (needsLibrarySetup && (isLoginExpired || isLoggedOut))
              const SizedBox(height: 8),
            if (isLoginExpired)
              _ReadinessRow(
                icon: Icons.lock_clock_outlined,
                color: theme.colorScheme.error,
                textColor: foregroundColor,
                message: 'ASMR.one 登录已失效，个性化推荐与个人播放列表已暂停。',
                action: FilledButton.tonal(
                  key: const Key('homeReloginButton'),
                  onPressed: onOpenAccountSettings,
                  child: const Text('重新登录'),
                ),
              )
            else if (isLoggedOut)
              _ReadinessRow(
                icon: Icons.account_circle_outlined,
                color: theme.colorScheme.primary,
                textColor: foregroundColor,
                message: '尚未登录 ASMR.one 账号（热门与全部作品可用，登录后可同步推荐与播放列表）。',
                action: OutlinedButton(
                  key: const Key('homeLoginButton'),
                  onPressed: onOpenAccountSettings,
                  child: const Text('前往登录'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReadinessRow extends StatelessWidget {
  const _ReadinessRow({
    required this.icon,
    required this.color,
    required this.textColor,
    required this.message,
    required this.action,
  });

  final IconData icon;
  final Color color;
  final Color textColor;
  final String message;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: textColor,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 12),
        action,
      ],
    );
  }
}

class _OperationalStatusCard extends StatelessWidget {
  const _OperationalStatusCard({
    required this.schedule,
    required this.config,
    required this.hasActiveDownloading,
    required this.totalActiveSpeed,
    this.libraryStorageInfo,
  });

  final AutomaticScheduleStatus schedule;
  final AutomaticScheduleConfig config;
  final bool hasActiveDownloading;
  final int totalActiveSpeed;
  final LibraryStorageInfo? libraryStorageInfo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final workRatio = config.maxNewWorksPerDay > 0
        ? schedule.usage.newWorksStarted / config.maxNewWorksPerDay
        : 0.0;
    final byteRatio = config.maxDownloadBytesPerDay > 0
        ? schedule.usage.downloadedBytes / config.maxDownloadBytesPerDay
        : 0.0;
    final progress = math.max(workRatio, byteRatio).clamp(0.0, 1.0);
    final nextRunLabel = config.enabled
        ? formatScheduleTime(schedule.nextRunAtEpochSeconds, config.timezone)
        : '已停用';

    return Card(
      key: const Key('homeStatusBar'),
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 20,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  '今日预算：启动 ${schedule.usage.newWorksStarted} / '
                  '${config.maxNewWorksPerDay} 个作品 · 实际下载 '
                  '${formatByteCount(schedule.usage.downloadedBytes)} / '
                  '${formatByteCount(config.maxDownloadBytesPerDay)}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '下次定时同步：$nextRunLabel',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (hasActiveDownloading)
                  Text(
                    '当前总速度：${formatTransferRate(totalActiveSpeed)}',
                    key: const Key('homeTotalSpeed'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress),
            if (libraryStorageInfo?.exists == true) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.storage_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '媒体库已收录 ${libraryStorageInfo!.downloadedWorkCount} 部作品'
                      '${libraryStorageInfo!.availableBytes != null ? ' · 磁盘剩余 ${formatByteCount(libraryStorageInfo!.availableBytes!)}' : ''}',
                      key: const Key('homeLibraryStorageLine'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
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
    required this.state,
    required this.onOpenDownloads,
    this.onOpenFolder,
    this.showFullCard = false,
  });

  final String title;
  final String emptyMessage;
  final List<DownloadTaskView> tasks;
  final AppController controller;
  final AppState state;
  final VoidCallback onOpenDownloads;
  final OpenFolderCallback? onOpenFolder;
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
                DownloadTaskCard(
                  controller: controller,
                  task: task,
                  workMetadata: resolveTaskWorkMetadata(state, task.workId),
                  libraryRoot: state.libraryRoot,
                  onOpenFolder: onOpenFolder,
                ),
                const SizedBox(height: 6),
              ]
            else
              for (final task in tasks.take(5))
                Builder(
                  builder: (context) {
                    final metadata = resolveTaskWorkMetadata(
                      state,
                      task.workId,
                    );
                    final eta =
                        task.state == DownloadTaskState.downloading
                        ? formatEta(
                            task.totalBytes - task.transferredBytes,
                            task.speedBytesPerSecond,
                          )
                        : null;
                    return ListTile(
                      key: Key('homeTaskRow-${task.taskId}'),
                      dense: true,
                      leading: const Icon(Icons.download_outlined),
                      title: Text(
                        metadata == null
                            ? task.workId
                            : '${task.workId} · ${metadata.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${downloadTaskStateLabel(task.state)}'
                        ' · ${formatByteCount(task.transferredBytes)} / '
                        '${formatByteCount(task.totalBytes)}'
                        ' · 速度 ${formatTransferRate(task.speedBytesPerSecond)}'
                        '${eta != null ? ' · $eta' : ''}',
                      ),
                      onTap: onOpenDownloads,
                      trailing: task.state == DownloadTaskState.downloading
                          ? IconButton(
                              tooltip: '暂停',
                              onPressed: () {
                                controller.pauseDownload(task.taskId);
                              },
                              icon: const Icon(Icons.pause),
                            )
                          : const Icon(Icons.chevron_right),
                    );
                  },
                ),
          ],
        ),
      ),
    );
  }
}
