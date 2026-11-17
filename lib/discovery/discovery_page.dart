import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/bridge_error_messages.dart';
import '../ui/formatters.dart';

class DiscoveryPage extends StatefulWidget {
  const DiscoveryPage({
    super.key,
    required this.controller,
    required this.state,
  });

  final AppController controller;
  final AppState state;

  @override
  State<DiscoveryPage> createState() => _DiscoveryPageState();
}

class _DiscoveryPageState extends State<DiscoveryPage> {
  late final TextEditingController _queryController;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.state.discoveryQuery);
  }

  @override
  void didUpdateWidget(covariant DiscoveryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_queryController.text != widget.state.discoveryQuery) {
      _queryController.value = TextEditingValue(
        text: widget.state.discoveryQuery,
        selection: TextSelection.collapsed(
          offset: widget.state.discoveryQuery.length,
        ),
      );
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = Theme.of(context);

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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('发现作品', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                '输入 RJ/VJ/BJ 编号、ASMR.one 作品链接，或使用标题搜索。',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('discoveryQueryField'),
                      controller: _queryController,
                      enabled: !state.discoveryBusy,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.search),
                        hintText: '例如 RJ01700554、作品链接或“耳舐め”',
                      ),
                      onChanged: widget.controller.setDiscoveryQueryDraft,
                      onSubmitted: (_) => widget.controller.submitDiscovery(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    key: const Key('discoverySubmitButton'),
                    onPressed: state.discoveryBusy
                        ? null
                        : widget.controller.submitDiscovery,
                    icon: state.discoveryBusy
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.travel_explore),
                    label: const Text('查找'),
                  ),
                ],
              ),
              if (state.discoveryError != null) ...[
                const SizedBox(height: 12),
                Text(
                  state.discoveryError!,
                  key: const Key('discoveryError'),
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(child: _buildBody(context, state)),
      ],
    );
  }

  Widget _buildBody(BuildContext context, AppState state) {
    if (state.selectedWork != null) {
      return _WorkDetailPanel(
        controller: widget.controller,
        state: state,
        work: state.selectedWork!,
      );
    }
    if (state.discoverySearchPerformed && state.searchResults.isEmpty) {
      return const _DiscoveryEmptyState();
    }
    if (state.searchResults.isNotEmpty) {
      return _SearchResults(
        controller: widget.controller,
        results: state.searchResults,
      );
    }
    return const _DiscoveryIntro();
  }
}

class _DiscoveryIntro extends StatelessWidget {
  const _DiscoveryIntro();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.manage_search,
                size: 64,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text('查找后先预览完整文件树', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                '本页只读取作品目录，不会创建下载任务或写入媒体库。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiscoveryEmptyState extends StatelessWidget {
  const _DiscoveryEmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('没有找到匹配的作品', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text('请尝试更短的标题关键词，或直接输入作品 ID / 链接。'),
          ],
        ),
      ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.controller, required this.results});

  final AppController controller;
  final List<WorkSummaryView> results;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 20, 32, 8),
          child: Text(
            '搜索结果 · ${results.length} 个作品',
            style: theme.textTheme.titleMedium,
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(32, 8, 32, 32),
            itemCount: results.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final work = results[index];
              return Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('workResult-${work.workId}'),
                  onTap: () => controller.openWorkResult(work.workId),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _CoverImage(url: work.coverUrl, width: 84, height: 84),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                work.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Text('社团：'),
                                  Expanded(
                                    child: Text(
                                      work.circle,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Text(
                                    work.workId,
                                    style: theme.textTheme.labelLarge,
                                  ),
                                  const SizedBox(width: 10),
                                  _SubtitleBadge(hasSubtitle: work.hasSubtitle),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _WorkDetailPanel extends StatelessWidget {
  const _WorkDetailPanel({
    required this.controller,
    required this.state,
    required this.work,
  });

  final AppController controller;
  final AppState state;
  final WorkDetailView work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: controller.closeWorkDetail,
              icon: const Icon(Icons.arrow_back),
              label: const Text('返回'),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 286,
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _CoverImage(
                          url: work.coverUrl,
                          width: 286,
                          height: 286,
                        ),
                        const SizedBox(height: 18),
                        Text(
                          work.title,
                          key: const Key('workDetailTitle'),
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 12),
                        _MetadataRow(label: '社团', value: work.circle),
                        _MetadataRow(label: '作品 ID', value: work.workId),
                        Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 8),
                          child: _SubtitleBadge(hasSubtitle: work.hasSubtitle),
                        ),
                        _MetadataRow(
                          label: '文件数量',
                          value: '${work.fileCount} 个',
                        ),
                        _MetadataRow(
                          label: '总大小',
                          value: formatByteCount(work.totalSizeBytes),
                        ),
                        const SizedBox(height: 18),
                        _DownloadPanel(
                          controller: controller,
                          state: state,
                          work: work,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.account_tree_outlined,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '远程文件树',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  const Spacer(),
                                  Text(
                                    '已选 ${state.selectedFileCount} / '
                                    '${work.fileCount} 个文件',
                                    key: const Key('selectionSummary'),
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '按扩展名',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  for (final extension
                                      in _availableFileExtensions(work))
                                    FilterChip(
                                      key: Key('selectionExtension-$extension'),
                                      label: Text('.$extension'),
                                      selected: _extensionFullySelected(
                                        state,
                                        work,
                                        extension,
                                      ),
                                      onSelected: _selectionLocked(state)
                                          ? null
                                          : (selected) =>
                                                controller.setExtensionSelected(
                                                  extension,
                                                  selected: selected,
                                                ),
                                    ),
                                  OutlinedButton.icon(
                                    key: const Key('audioPriorityButton'),
                                    onPressed:
                                        _selectionLocked(state) ||
                                            state.selectionBusy
                                        ? null
                                        : controller.useAudioPrioritySelection,
                                    icon: state.selectionBusy
                                        ? const SizedBox.square(
                                            dimension: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.audiotrack),
                                    label: const Text('按音频优先级选择'),
                                  ),
                                ],
                              ),
                              if (state.selectionError != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  state.selectionError!,
                                  key: const Key('selectionError'),
                                  style: TextStyle(
                                    color: theme.colorScheme.error,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: ListView.builder(
                            key: const Key('remoteTree'),
                            itemCount: work.tree.length,
                            itemBuilder: (context, index) {
                              final entry = work.tree[index];
                              return _RemoteTreeRow(
                                controller: controller,
                                state: state,
                                work: work,
                                entry: entry,
                                locked: _selectionLocked(state),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DownloadPanel extends StatelessWidget {
  const _DownloadPanel({
    required this.controller,
    required this.state,
    required this.work,
  });

  final AppController controller;
  final AppState state;
  final WorkDetailView work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final globalTask = state.downloadTask;
    final task = globalTask?.workId.toUpperCase() == work.workId.toUpperCase()
        ? globalTask
        : null;
    final overlayDownload = task?.overlayDownload ?? false;
    final active = task?.isActive ?? false;
    final otherWorkActive = globalTask?.isActive == true && task == null;
    final emptySelection = state.selectionReady && state.selectedFileCount == 0;
    final disabled =
        state.downloadStarting ||
        active ||
        otherWorkActive ||
        state.selectionBusy ||
        emptySelection;
    final statusColor = switch (task?.state) {
      DownloadTaskState.completed => theme.colorScheme.primary,
      DownloadTaskState.paused => theme.colorScheme.tertiary,
      DownloadTaskState.failed ||
      DownloadTaskState.cancelled => theme.colorScheme.error,
      _ => theme.colorScheme.onSurfaceVariant,
    };

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.download_for_offline_outlined, color: statusColor),
                const SizedBox(width: 8),
                Text(
                  overlayDownload ? '覆盖下载' : '下载',
                  key: const Key('downloadModeTitle'),
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              overlayDownload
                  ? '目标 Work Root 已存在。仅替换本次选中的文件，未选文件和文件夹保持不变。'
                  : '只下载当前选中的文件。全部选中文件成功后会原子提交为 Work Root。',
              key: const Key('downloadModeDescription'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Text(
              '已选 ${state.selectedFileCount} / ${work.fileCount} 个文件',
              key: const Key('downloadSelectionCount'),
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 3),
            Text(
              '选中大小 ${formatByteCount(state.selectedSizeBytes)}',
              key: const Key('downloadSelectionSize'),
              style: theme.textTheme.bodySmall,
            ),
            if (otherWorkActive) ...[
              const SizedBox(height: 10),
              Text(
                '其他作品正在下载，暂停或完成该任务后才能下载当前作品。',
                key: const Key('otherWorkDownloadActive'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.tertiary,
                ),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('downloadWorkButton'),
              onPressed: disabled ? null : controller.startSelectedWorkDownload,
              icon: state.downloadStarting
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download),
              label: Text(
                active
                    ? (overlayDownload ? '正在覆盖下载' : '正在下载')
                    : (overlayDownload ? '覆盖选中文件' : '下载选中文件'),
              ),
            ),
            if (task != null) ...[
              const SizedBox(height: 16),
              Text(
                '已完成 ${task.completedFiles} / ${task.totalFiles} 个文件',
                key: const Key('downloadFileCount'),
                style: theme.textTheme.labelLarge,
              ),
              if (task.activeFiles > 0) ...[
                const SizedBox(height: 3),
                Text(
                  '正在并行下载 ${task.activeFiles} 个文件',
                  key: const Key('downloadActiveFiles'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (task.retryAttempt > 0) ...[
                const SizedBox(height: 3),
                Text(
                  '已重试 ${task.retryAttempt} / ${task.maxRetries} 次',
                  key: const Key('downloadRetryCount'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 6),
              LinearProgressIndicator(
                key: const Key('downloadOverallProgress'),
                value: task.overallProgress,
              ),
              const SizedBox(height: 6),
              Text(
                '${formatByteCount(task.transferredBytes)} / '
                '${formatByteCount(task.totalBytes)}',
                key: const Key('downloadOverallBytes'),
                style: theme.textTheme.bodySmall,
              ),
              if (task.currentFilePath != null) ...[
                const SizedBox(height: 12),
                Text('当前文件', style: theme.textTheme.labelSmall),
                const SizedBox(height: 3),
                Text(
                  task.currentFilePath!,
                  key: const Key('downloadCurrentFile'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  key: const Key('downloadFileProgress'),
                  value: task.currentFileProgress,
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatByteCount(task.currentFileBytes)} / '
                  '${formatByteCount(task.currentFileSizeBytes)}',
                  key: const Key('downloadCurrentFileBytes'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (task.state == DownloadTaskState.completed) ...[
                const SizedBox(height: 12),
                Text(
                  overlayDownload
                      ? '覆盖下载完成，本次选中文件已替换，未选内容保持不变。'
                      : '下载完成，Work Root 已提交到媒体库。',
                  key: const Key('downloadCompleted'),
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
              ],
              if (active && task.state != DownloadTaskState.cancelling) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('pauseDownloadButton'),
                      onPressed: controller.pauseActiveDownload,
                      icon: const Icon(Icons.pause_circle_outline),
                      label: const Text('暂停下载'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('cancelDownloadButton'),
                      onPressed: controller.cancelActiveDownload,
                      icon: const Icon(Icons.cancel_outlined),
                      label: const Text('取消下载'),
                    ),
                  ],
                ),
              ],
              if (task.state == DownloadTaskState.cancelling) ...[
                const SizedBox(height: 10),
                const Text('正在取消，已完成的暂存文件会保留。'),
              ],
              if (task.state == DownloadTaskState.paused) ...[
                const SizedBox(height: 10),
                Text(
                  '下载已暂停，可从暂存文件继续。',
                  key: const Key('downloadPausedMessage'),
                  style: TextStyle(color: theme.colorScheme.tertiary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('resumeDownloadButton'),
                      onPressed: controller.resumeActiveDownload,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('继续下载'),
                    ),
                    if (task.stagingPath != null)
                      OutlinedButton.icon(
                        key: const Key('cleanupDownloadStagingButton'),
                        onPressed: controller.cleanupActiveDownloadStaging,
                        icon: const Icon(Icons.cleaning_services_outlined),
                        label: const Text('清理暂存'),
                      ),
                  ],
                ),
              ],
              if (task.state == DownloadTaskState.failed ||
                  task.state == DownloadTaskState.cancelled) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('restartDownloadButton'),
                      onPressed: controller.restartActiveDownload,
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试下载'),
                    ),
                    if (task.stagingPath != null)
                      OutlinedButton.icon(
                        key: const Key('cleanupDownloadStagingButton'),
                        onPressed: controller.cleanupActiveDownloadStaging,
                        icon: const Icon(Icons.cleaning_services_outlined),
                        label: const Text('清理暂存'),
                      ),
                  ],
                ),
              ],
            ],
            if (state.downloadError != null) ...[
              const SizedBox(height: 12),
              Text(
                state.downloadError!,
                key: const Key('downloadError'),
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ] else if (task != null &&
                task.canRetry &&
                task.errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                downloadFailureMessage(task.errorCode, task.errorMessage ?? ''),
                key: const Key('downloadError'),
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            if (task != null && task.canCleanupStaging) ...[
              const SizedBox(height: 8),
              SelectableText(
                '可恢复暂存：${task.stagingPath}',
                key: const Key('downloadStagingPath'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RemoteTreeRow extends StatelessWidget {
  const _RemoteTreeRow({
    required this.controller,
    required this.state,
    required this.work,
    required this.entry,
    required this.locked,
  });

  final AppController controller;
  final AppState state;
  final WorkDetailView work;
  final RemoteFileView entry;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedPaths = state.selectedPaths;
    final descendantFiles = entry.isDirectory
        ? _descendantFilePaths(work, entry.path)
        : const <String>[];
    final selectedDescendants = descendantFiles
        .where((path) => _isPathSelected(selectedPaths, path))
        .length;
    final bool? selectionValue = entry.isDirectory
        ? selectedDescendants == 0
              ? false
              : selectedDescendants == descendantFiles.length
              ? true
              : null
        : _isPathSelected(selectedPaths, entry.path);
    final exclusionMatches = entry.isDirectory
        ? const <ExclusionRuleMatchView>[]
        : state.excludedRulesFor(entry.path);
    final isTemporaryOverride =
        exclusionMatches.isNotEmpty && selectionValue == true;
    final matchedRuleLabel = exclusionMatches.map(_formatRule).join('、');
    return Padding(
      padding: EdgeInsets.only(
        left: 14 + (entry.depth.clamp(0, 24) * 20),
        right: 14,
      ),
      child: Container(
        key: ValueKey('remoteTreeRow-${entry.path}'),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          children: [
            Checkbox(
              key: Key(
                entry.isDirectory
                    ? 'selectionFolder-${entry.path}'
                    : 'selectionFile-${entry.path}',
              ),
              value: selectionValue,
              tristate: entry.isDirectory,
              onChanged: locked
                  ? null
                  : (value) {
                      if (entry.isDirectory) {
                        controller.setDirectorySelected(
                          entry.path,
                          selected: value ?? true,
                        );
                      } else {
                        controller.setFileSelected(
                          entry.path,
                          selected: value ?? false,
                        );
                      }
                    },
            ),
            Icon(
              entry.isDirectory
                  ? Icons.folder_outlined
                  : Icons.insert_drive_file_outlined,
              size: 19,
              color: entry.isDirectory
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: entry.path,
                    child: Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (exclusionMatches.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      isTemporaryOverride
                          ? '临时覆盖 · 命中规则：$matchedRuleLabel'
                          : '已排除 · 命中规则：$matchedRuleLabel',
                      key: Key('excludedFileIndicator-${entry.path}'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isTemporaryOverride
                            ? theme.colorScheme.tertiary
                            : theme.colorScheme.error,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              entry.isDirectory ? '文件夹' : formatByteCount(entry.sizeBytes),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

String _formatRule(ExclusionRuleMatchView rule) {
  return switch (rule.kind) {
    ExclusionRuleKind.fileExtension => '.${rule.value}',
    ExclusionRuleKind.folderPrefix => '${rule.value}/',
  };
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }
}

class _SubtitleBadge extends StatelessWidget {
  const _SubtitleBadge({required this.hasSubtitle});

  final bool hasSubtitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = hasSubtitle ? colorScheme.primary : colorScheme.outline;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        child: Text(
          hasSubtitle ? '含中文字幕' : '无字幕',
          style: TextStyle(color: color, fontSize: 12),
        ),
      ),
    );
  }
}

class _CoverImage extends StatelessWidget {
  const _CoverImage({
    required this.url,
    required this.width,
    required this.height,
  });

  final String url;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(Icons.music_note_outlined, color: colorScheme.outline),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: width,
        height: height,
        child: url.trim().isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

bool _selectionLocked(AppState state) {
  return state.downloadStarting ||
      state.selectionBusy ||
      (state.downloadTask?.isActive ?? false);
}

List<String> _availableFileExtensions(WorkDetailView work) {
  final extensions = <String>{};
  for (final entry in work.tree) {
    if (entry.isDirectory) {
      continue;
    }
    final extension = _fileExtension(entry.name);
    if (extension != null) {
      extensions.add(extension);
    }
  }
  final ordered = extensions.toList(growable: false)..sort();
  return ordered;
}

bool _extensionFullySelected(
  AppState state,
  WorkDetailView work,
  String extension,
) {
  final matching = work.tree
      .where(
        (entry) =>
            !entry.isDirectory && _fileExtension(entry.name) == extension,
      )
      .map((entry) => entry.path)
      .toList(growable: false);
  return matching.isNotEmpty &&
      matching.every((path) => _isPathSelected(state.selectedPaths, path));
}

String? _fileExtension(String name) {
  final separator = name.lastIndexOf('.');
  if (separator <= 0 || separator == name.length - 1) {
    return null;
  }
  return name.substring(separator + 1).toLowerCase();
}

bool _isPathSelected(Set<String> selectedPaths, String path) {
  final key = _pathKey(path);
  return selectedPaths.any((selectedPath) => _pathKey(selectedPath) == key);
}

String _pathKey(String path) {
  return path.replaceAll('\\', '/').toLowerCase();
}

List<String> _descendantFilePaths(WorkDetailView work, String directoryPath) {
  final prefix = '${_pathKey(directoryPath)}/';
  return work.tree
      .where(
        (entry) =>
            !entry.isDirectory && _pathKey(entry.path).startsWith(prefix),
      )
      .map((entry) => entry.path)
      .toList(growable: false);
}
