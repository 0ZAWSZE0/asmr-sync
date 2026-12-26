import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/bridge_error_messages.dart';
import '../desktop/desktop_actions.dart';
import '../ui/formatters.dart';

class DiscoveryPage extends StatefulWidget {
  const DiscoveryPage({
    super.key,
    required this.controller,
    required this.state,
    this.onOpenAccountSettings,
    this.openExternalUrl,
  });

  final AppController controller;
  final AppState state;
  final VoidCallback? onOpenAccountSettings;
  final OpenExternalUrlCallback? openExternalUrl;

  @override
  State<DiscoveryPage> createState() => _DiscoveryPageState();
}

class _DiscoveryPageState extends State<DiscoveryPage> {
  late final TextEditingController _queryController;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.state.discoveryQuery);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final s = widget.state;
      if (s.discoveryFeed == DiscoveryFeedKind.popular &&
          s.popularWorks.isEmpty &&
          !s.popularBusy &&
          s.popularError == null) {
        widget.controller.loadPopularWorks();
      } else if (s.discoveryFeed == DiscoveryFeedKind.recommended &&
          s.recommendedWorks.isEmpty &&
          !s.recommendedBusy &&
          s.recommendedError == null) {
        widget.controller.loadRecommendedWorks();
      } else if (s.discoveryFeed == DiscoveryFeedKind.allWorks &&
          s.allWorks.isEmpty &&
          !s.allBusy &&
          s.allError == null) {
        widget.controller.loadAllWorks();
      }
    });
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
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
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
              const SizedBox(height: 2),
              Text(
                '输入 RJ/VJ/BJ 编号、ASMR.one 作品链接，或使用标题搜索。',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('discoveryQueryField'),
                      controller: _queryController,
                      enabled: !state.discoveryBusy,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.search),
                        hintText: '例如 RJ01700554、作品链接或“耳舐め”',
                        suffixIcon:
                            state.discoveryQuery.isNotEmpty ||
                                state.discoverySearchPerformed ||
                                state.searchResults.isNotEmpty
                            ? IconButton(
                                key: const Key('discoveryClearButton'),
                                tooltip: '清空搜索并返回发现列表',
                                onPressed: state.discoveryBusy
                                    ? null
                                    : widget.controller.clearDiscoverySearch,
                                icon: const Icon(Icons.clear),
                              )
                            : null,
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
        openExternalUrl: widget.openExternalUrl,
      );
    }
    if (state.discoverySearchPerformed && state.searchResults.isEmpty) {
      return _DiscoveryEmptyState(
        onClearSearch: widget.controller.clearDiscoverySearch,
      );
    }
    if (state.searchResults.isNotEmpty) {
      return _SearchResults(
        controller: widget.controller,
        state: state,
        results: state.searchResults,
        query: state.discoveryQuery,
      );
    }
    return _DiscoveryFeedView(
      controller: widget.controller,
      state: state,
      onOpenAccountSettings: widget.onOpenAccountSettings,
    );
  }
}

class _DiscoveryFeedView extends StatefulWidget {
  const _DiscoveryFeedView({
    required this.controller,
    required this.state,
    this.onOpenAccountSettings,
  });

  final AppController controller;
  final AppState state;
  final VoidCallback? onOpenAccountSettings;

  @override
  State<_DiscoveryFeedView> createState() => _DiscoveryFeedViewState();
}

class _DiscoveryFeedViewState extends State<_DiscoveryFeedView> {
  final TextEditingController _localFilterController = TextEditingController();
  bool _hideDownloaded = false;
  String _localFilterQuery = '';
  bool _batchMode = false;
  final Set<String> _selectedWorkIds = <String>{};

  @override
  void dispose() {
    _localFilterController.dispose();
    super.dispose();
  }

  List<WorkSummaryView> _filterWorks(List<WorkSummaryView> works) {
    final query = _localFilterQuery.trim().toLowerCase();
    return works.where((work) {
      if (_hideDownloaded && work.isDownloaded) {
        return false;
      }
      if (query.isEmpty) {
        return true;
      }
      return work.workId.toLowerCase().contains(query) ||
          work.title.toLowerCase().contains(query) ||
          work.circle.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  void _toggleWorkSelected(String workId) {
    final key = workId.toUpperCase();
    setState(() {
      if (!_selectedWorkIds.remove(key)) {
        _selectedWorkIds.add(key);
      }
    });
  }

  Future<void> _downloadSelectedBatch() async {
    if (_selectedWorkIds.isEmpty) {
      return;
    }
    final result = await widget.controller.quickDownloadWorks(
      _selectedWorkIds.toList(growable: false),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _selectedWorkIds.clear();
      _batchMode = false;
    });
    final message = result.failed > 0
        ? '批量下载：已加入 ${result.started} 个，失败 ${result.failed} 个。'
        : '批量下载：已将 ${result.started} 个作品加入队列（音频优先）。';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _quickDownloadOne(String workId) async {
    final ok = await widget.controller.quickDownloadWork(workId);
    if (!mounted) {
      return;
    }
    final message = ok
        ? '已将 $workId 加入下载队列（音频优先）。'
        : (widget.controller.state.downloadError ?? '一键下载 $workId 失败。');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final state = widget.state;
    final theme = Theme.of(context);
    final feed = state.discoveryFeed;
    final rawWorks = switch (feed) {
      DiscoveryFeedKind.popular => state.popularWorks,
      DiscoveryFeedKind.recommended => state.recommendedWorks,
      DiscoveryFeedKind.allWorks => state.allWorks,
    };
    final works = _filterWorks(rawWorks);
    final busy = switch (feed) {
      DiscoveryFeedKind.popular => state.popularBusy,
      DiscoveryFeedKind.recommended => state.recommendedBusy,
      DiscoveryFeedKind.allWorks => state.allBusy,
    };
    final hasMore = switch (feed) {
      DiscoveryFeedKind.popular => state.popularHasMore,
      DiscoveryFeedKind.recommended => state.recommendedHasMore,
      DiscoveryFeedKind.allWorks => state.allHasMore,
    };
    final error = switch (feed) {
      DiscoveryFeedKind.popular => state.popularError,
      DiscoveryFeedKind.recommended => state.recommendedError,
      DiscoveryFeedKind.allWorks => state.allError,
    };
    final needsLogin =
        feed == DiscoveryFeedKind.recommended &&
        (state.recommendedLoginRequired ||
            (state.accountStatus != AccountStatus.authenticated &&
                rawWorks.isEmpty &&
                error == null));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<DiscoveryFeedKind>(
                    key: const Key('discoveryFeedSwitch'),
                    segments: const [
                      ButtonSegment<DiscoveryFeedKind>(
                        value: DiscoveryFeedKind.popular,
                        icon: Icon(Icons.local_fire_department_outlined),
                        label: Text('热门作品'),
                      ),
                      ButtonSegment<DiscoveryFeedKind>(
                        value: DiscoveryFeedKind.recommended,
                        icon: Icon(Icons.recommend_outlined),
                        label: Text('推荐作品'),
                      ),
                      ButtonSegment<DiscoveryFeedKind>(
                        value: DiscoveryFeedKind.allWorks,
                        icon: Icon(Icons.library_music_outlined),
                        label: Text('全部作品'),
                      ),
                    ],
                    selected: <DiscoveryFeedKind>{feed},
                    onSelectionChanged: (selection) {
                      if (selection.isNotEmpty) {
                        controller.setDiscoveryFeed(selection.first);
                      }
                    },
                  ),
                  FilterChip(
                    key: const Key('discoverySubtitleOnlyChip'),
                    label: const Text('仅看带字幕'),
                    selected: state.discoverySubtitleOnly,
                    onSelected: busy
                        ? null
                        : (selected) =>
                              controller.setDiscoverySubtitleOnly(selected),
                  ),
                ],
              ),
              OutlinedButton.icon(
                key: const Key('discoveryFeedRefreshButton'),
                onPressed: busy ? null : _refreshFeed,
                icon: busy && rawWorks.isEmpty
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
                label: const Text('刷新'),
              ),
            ],
          ),
        ),
        if (rawWorks.isNotEmpty)
          Padding(
            key: const Key('discoveryLocalFilterBar'),
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  key: const Key('discoveryHideDownloadedChip'),
                  label: const Text('隐藏已下载'),
                  selected: _hideDownloaded,
                  onSelected: (selected) {
                    setState(() => _hideDownloaded = selected);
                  },
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    key: const Key('discoveryLocalFilterField'),
                    controller: _localFilterController,
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.filter_list, size: 18),
                      hintText: '筛选当前列表（标题/社团/RJ号）',
                      suffixIcon: _localFilterQuery.isNotEmpty
                          ? IconButton(
                              tooltip: '清空筛选',
                              onPressed: () {
                                _localFilterController.clear();
                                setState(() => _localFilterQuery = '');
                              },
                              icon: const Icon(Icons.clear, size: 16),
                            )
                          : null,
                    ),
                    onChanged: (value) =>
                        setState(() => _localFilterQuery = value),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('discoveryBatchModeButton'),
                  onPressed: () {
                    setState(() {
                      _batchMode = !_batchMode;
                      if (!_batchMode) {
                        _selectedWorkIds.clear();
                      }
                    });
                  },
                  icon: Icon(
                    _batchMode ? Icons.close : Icons.checklist_outlined,
                    size: 18,
                  ),
                  label: Text(_batchMode ? '退出批量' : '批量选择'),
                ),
              ],
            ),
          ),
        if (_batchMode && works.isNotEmpty)
          Container(
            key: const Key('discoveryBatchActionBar'),
            margin: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '已选 ${_selectedWorkIds.length} 个作品',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
                TextButton(
                  key: const Key('batchSelectPageButton'),
                  onPressed: () {
                    setState(() {
                      for (final work in works.take(10)) {
                        _selectedWorkIds.add(work.workId.toUpperCase());
                      }
                    });
                  },
                  child: const Text('全选当前页'),
                ),
                TextButton(
                  key: const Key('batchClearSelectionButton'),
                  onPressed: () => setState(_selectedWorkIds.clear),
                  child: const Text('清空选择'),
                ),
                FilledButton.icon(
                  key: const Key('batchDownloadSelectedButton'),
                  onPressed: _selectedWorkIds.isEmpty
                      ? null
                      : _downloadSelectedBatch,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('批量下载（音频优先）'),
                ),
              ],
            ),
          ),
        Expanded(
          child: _buildFeedBody(
            context,
            theme: theme,
            feed: feed,
            works: works,
            rawEmpty: rawWorks.isEmpty,
            busy: busy,
            hasMore: hasMore,
            error: error,
            needsLogin: needsLogin,
          ),
        ),
      ],
    );
  }

  void _refreshFeed() {
    switch (widget.state.discoveryFeed) {
      case DiscoveryFeedKind.popular:
        widget.controller.loadPopularWorks(refresh: true);
      case DiscoveryFeedKind.recommended:
        widget.controller.loadRecommendedWorks(refresh: true);
      case DiscoveryFeedKind.allWorks:
        widget.controller.loadAllWorks(refresh: true);
    }
  }

  Future<void> _loadNextFeedPage() {
    return switch (widget.state.discoveryFeed) {
      DiscoveryFeedKind.popular => widget.controller.loadPopularWorks(),
      DiscoveryFeedKind.recommended =>
        widget.controller.loadRecommendedWorks(),
      DiscoveryFeedKind.allWorks => widget.controller.loadAllWorks(),
    };
  }

  Widget _buildFeedBody(
    BuildContext context, {
    required ThemeData theme,
    required DiscoveryFeedKind feed,
    required List<WorkSummaryView> works,
    required bool rawEmpty,
    required bool busy,
    required bool hasMore,
    required String? error,
    required bool needsLogin,
  }) {
    final feedName = _discoveryFeedName(feed);
    if (busy && rawEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (needsLogin && rawEmpty) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 14),
                Text('登录后查看个性化推荐', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(
                  '请先在「设置 → 目录与账号」登录 ASMR.one 账号，即可获取与网站同步的推荐作品列表。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (widget.onOpenAccountSettings != null)
                      FilledButton.icon(
                        key: const Key('discoveryGoToLoginButton'),
                        onPressed: widget.onOpenAccountSettings,
                        icon: const Icon(Icons.login),
                        label: const Text('前往登录'),
                      ),
                    OutlinedButton.icon(
                      onPressed: _refreshFeed,
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试加载'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (error != null && rawEmpty) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  size: 56,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 14),
                Text('无法加载$feedName', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _refreshFeed,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (works.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inbox_outlined,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                rawEmpty ? '暂无$feedName' : '没有符合当前筛选条件的作品',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: rawEmpty
                    ? _refreshFeed
                    : () {
                        _localFilterController.clear();
                        setState(() {
                          _hideDownloaded = false;
                          _localFilterQuery = '';
                        });
                      },
                icon: Icon(rawEmpty ? Icons.refresh : Icons.filter_alt_off),
                label: Text(rawEmpty ? '重新加载' : '清除筛选'),
              ),
            ],
          ),
        ),
      );
    }

    return _PaginatedWorkList(
      key: ValueKey(
        'discoveryFeed-${feed.name}-${widget.state.discoverySubtitleOnly}-$_hideDownloaded-${_localFilterQuery.trim()}',
      ),
      resetKey:
          '${feed.name}-${widget.state.discoverySubtitleOnly}-$_hideDownloaded-${_localFilterQuery.trim()}',
      works: works,
      busy: busy,
      hasMore: hasMore,
      error: error,
      onLoadMore: _loadNextFeedPage,
      onOpenWork: widget.controller.openWorkResult,
      batchMode: _batchMode,
      selectedWorkIds: _selectedWorkIds,
      onToggleSelect: _toggleWorkSelected,
      quickDownloadingWorkIds: widget.state.quickDownloadingWorkIds,
      onQuickDownload: _quickDownloadOne,
      padding: const EdgeInsets.fromLTRB(24, 2, 24, 20),
    );
  }
}

class _PaginatedWorkList extends StatefulWidget {
  const _PaginatedWorkList({
    super.key,
    required this.resetKey,
    required this.works,
    required this.busy,
    required this.hasMore,
    required this.error,
    required this.onLoadMore,
    required this.onOpenWork,
    required this.padding,
    this.batchMode = false,
    this.selectedWorkIds = const <String>{},
    this.onToggleSelect,
    this.quickDownloadingWorkIds = const <String>{},
    this.onQuickDownload,
  });

  final Object resetKey;
  final List<WorkSummaryView> works;
  final bool busy;
  final bool hasMore;
  final String? error;
  final Future<void> Function()? onLoadMore;
  final Future<void> Function(String workId) onOpenWork;
  final EdgeInsets padding;
  final bool batchMode;
  final Set<String> selectedWorkIds;
  final ValueChanged<String>? onToggleSelect;
  final Set<String> quickDownloadingWorkIds;
  final ValueChanged<String>? onQuickDownload;

  @override
  State<_PaginatedWorkList> createState() => _PaginatedWorkListState();
}

class _PaginatedWorkListState extends State<_PaginatedWorkList> {
  static const int _pageSize = 10;

  final ScrollController _scrollController = ScrollController();
  int _pageIndex = 0;
  bool _pendingNextPage = false;

  int get _pageCount =>
      widget.works.isEmpty ? 0 : ((widget.works.length - 1) ~/ _pageSize) + 1;

  @override
  void didUpdateWidget(covariant _PaginatedWorkList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetKey != widget.resetKey) {
      _pageIndex = 0;
      _pendingNextPage = false;
      return;
    }
    if (_pendingNextPage && widget.works.length > oldWidget.works.length) {
      _pageIndex += 1;
      _pendingNextPage = false;
    } else if (_pendingNextPage &&
        !widget.busy &&
        widget.works.length == oldWidget.works.length) {
      _pendingNextPage = false;
    }
    final lastPage = _pageCount == 0 ? 0 : _pageCount - 1;
    if (_pageIndex > lastPage) {
      _pageIndex = lastPage;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _goToPage(int pageIndex) {
    setState(() => _pageIndex = pageIndex);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    });
  }

  void _goPrevious() {
    if (widget.busy || _pageIndex == 0) {
      return;
    }
    _goToPage(_pageIndex - 1);
  }

  Future<void> _goNext() async {
    if (widget.busy || _pendingNextPage) {
      return;
    }
    if (_pageIndex + 1 < _pageCount) {
      _goToPage(_pageIndex + 1);
      return;
    }
    if (!widget.hasMore || widget.onLoadMore == null) {
      return;
    }
    var threw = false;
    setState(() => _pendingNextPage = true);
    try {
      await widget.onLoadMore!();
    } catch (_) {
      threw = true;
      rethrow;
    } finally {
      if (mounted && threw && _pendingNextPage) {
        setState(() => _pendingNextPage = false);
      } else if (mounted && _pendingNextPage) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pendingNextPage) {
            setState(() {
              _pendingNextPage = false;
              final lastPage = _pageCount == 0 ? 0 : _pageCount - 1;
              if (_pageIndex < lastPage) {
                _pageIndex += 1;
              }
            });
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final start = _pageIndex * _pageSize;
    final proposedEnd = start + _pageSize;
    final end = proposedEnd < widget.works.length
        ? proposedEnd
        : widget.works.length;
    final visibleWorks = start < end
        ? widget.works.sublist(start, end)
        : const <WorkSummaryView>[];
    final showPagination = _pageCount > 1 || widget.hasMore;
    final canGoNext =
        !widget.busy &&
        !_pendingNextPage &&
        (_pageIndex + 1 < _pageCount ||
            (widget.hasMore && widget.onLoadMore != null));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView.separated(
            controller: _scrollController,
            padding: widget.padding,
            itemCount: visibleWorks.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final work = visibleWorks[index];
              final upperWorkId = work.workId.toUpperCase();
              return _WorkSummaryCard(
                work: work,
                batchMode: widget.batchMode,
                selected: widget.selectedWorkIds.contains(upperWorkId),
                onToggleSelect: widget.onToggleSelect == null
                    ? null
                    : () => widget.onToggleSelect!(work.workId),
                quickDownloading: widget.quickDownloadingWorkIds.contains(
                  upperWorkId,
                ),
                onQuickDownload: widget.onQuickDownload == null
                    ? null
                    : () => widget.onQuickDownload!(work.workId),
                onTap: () {
                  if (widget.batchMode && widget.onToggleSelect != null) {
                    widget.onToggleSelect!(work.workId);
                  } else {
                    widget.onOpenWork(work.workId);
                  }
                },
              );
            },
          ),
        ),
        if (showPagination)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 12),
            child: Column(
              children: [
                if (widget.error != null) ...[
                  Text(
                    widget.error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  const SizedBox(height: 6),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      key: const Key('discoveryPreviousPageButton'),
                      tooltip: '上一页',
                      onPressed: widget.busy || _pageIndex == 0
                          ? null
                          : _goPrevious,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      '第 ${_pageIndex + 1} / $_pageCount${widget.hasMore ? '+' : ''} 页'
                      ' · 每页 $_pageSize 个',
                      key: const Key('discoveryPaginationLabel'),
                      style: theme.textTheme.labelLarge,
                    ),
                    IconButton(
                      key: const Key('discoveryNextPageButton'),
                      tooltip: '下一页',
                      onPressed: canGoNext ? _goNext : null,
                      icon: widget.busy || _pendingNextPage
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Text(
                  '第 ${start + 1}-$end 个 · 已加载 ${widget.works.length} 个',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

String _discoveryFeedName(DiscoveryFeedKind feed) {
  return switch (feed) {
    DiscoveryFeedKind.popular => '热门作品',
    DiscoveryFeedKind.recommended => '推荐作品',
    DiscoveryFeedKind.allWorks => '全部作品',
  };
}

class _DiscoveryEmptyState extends StatelessWidget {
  const _DiscoveryEmptyState({required this.onClearSearch});

  final VoidCallback onClearSearch;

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
            const Text('请尝试更短的标题关键词，或直接输入作品 ID / 链接。'),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onClearSearch,
              icon: const Icon(Icons.arrow_back),
              label: const Text('返回发现列表'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchResults extends StatefulWidget {
  const _SearchResults({
    required this.controller,
    required this.state,
    required this.results,
    required this.query,
  });

  final AppController controller;
  final AppState state;
  final List<WorkSummaryView> results;
  final String query;

  @override
  State<_SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<_SearchResults> {
  final TextEditingController _localFilterController = TextEditingController();
  bool _hideDownloaded = false;
  String _localFilterQuery = '';
  bool _batchMode = false;
  final Set<String> _selectedWorkIds = <String>{};

  @override
  void didUpdateWidget(covariant _SearchResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _localFilterController.clear();
      _hideDownloaded = false;
      _localFilterQuery = '';
      _batchMode = false;
      _selectedWorkIds.clear();
    }
  }

  @override
  void dispose() {
    _localFilterController.dispose();
    super.dispose();
  }

  List<WorkSummaryView> _filterWorks(List<WorkSummaryView> works) {
    final query = _localFilterQuery.trim().toLowerCase();
    return works.where((work) {
      if (_hideDownloaded && work.isDownloaded) {
        return false;
      }
      if (query.isEmpty) {
        return true;
      }
      return work.workId.toLowerCase().contains(query) ||
          work.title.toLowerCase().contains(query) ||
          work.circle.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  void _toggleWorkSelected(String workId) {
    final key = workId.toUpperCase();
    setState(() {
      if (!_selectedWorkIds.remove(key)) {
        _selectedWorkIds.add(key);
      }
    });
  }

  Future<void> _downloadSelectedBatch() async {
    if (_selectedWorkIds.isEmpty) {
      return;
    }
    final result = await widget.controller.quickDownloadWorks(
      _selectedWorkIds.toList(growable: false),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _selectedWorkIds.clear();
      _batchMode = false;
    });
    final message = result.failed > 0
        ? '批量下载：已加入 ${result.started} 个，失败 ${result.failed} 个。'
        : '批量下载：已将 ${result.started} 个作品加入队列（音频优先）。';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _quickDownloadOne(String workId) async {
    final ok = await widget.controller.quickDownloadWork(workId);
    if (!mounted) {
      return;
    }
    final message = ok
        ? '已将 $workId 加入下载队列（音频优先）。'
        : (widget.controller.state.downloadError ?? '一键下载 $workId 失败。');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filteredWorks = _filterWorks(widget.results);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 20, 32, 8),
          child: Row(
            children: [
              Text(
                '搜索结果 · ${widget.results.length} 个作品',
                style: theme.textTheme.titleMedium,
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: widget.controller.clearDiscoverySearch,
                icon: const Icon(Icons.arrow_back),
                label: const Text('返回发现列表'),
              ),
            ],
          ),
        ),
        if (widget.results.isNotEmpty)
          Padding(
            key: const Key('searchLocalFilterBar'),
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 8),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  key: const Key('searchHideDownloadedChip'),
                  label: const Text('隐藏已下载'),
                  selected: _hideDownloaded,
                  onSelected: (selected) {
                    setState(() => _hideDownloaded = selected);
                  },
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    key: const Key('searchLocalFilterField'),
                    controller: _localFilterController,
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.filter_list, size: 18),
                      hintText: '筛选当前结果（标题/社团/RJ号）',
                      suffixIcon: _localFilterQuery.isNotEmpty
                          ? IconButton(
                              tooltip: '清空筛选',
                              onPressed: () {
                                _localFilterController.clear();
                                setState(() => _localFilterQuery = '');
                              },
                              icon: const Icon(Icons.clear, size: 16),
                            )
                          : null,
                    ),
                    onChanged: (value) =>
                        setState(() => _localFilterQuery = value),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('searchBatchModeButton'),
                  onPressed: () {
                    setState(() {
                      _batchMode = !_batchMode;
                      if (!_batchMode) {
                        _selectedWorkIds.clear();
                      }
                    });
                  },
                  icon: Icon(
                    _batchMode ? Icons.close : Icons.checklist_outlined,
                    size: 18,
                  ),
                  label: Text(_batchMode ? '退出批量' : '批量选择'),
                ),
              ],
            ),
          ),
        if (_batchMode && filteredWorks.isNotEmpty)
          Container(
            key: const Key('searchBatchActionBar'),
            margin: const EdgeInsets.fromLTRB(32, 0, 32, 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '已选 ${_selectedWorkIds.length} 个作品',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
                TextButton(
                  key: const Key('searchBatchSelectPageButton'),
                  onPressed: () {
                    setState(() {
                      for (final work in filteredWorks.take(10)) {
                        _selectedWorkIds.add(work.workId.toUpperCase());
                      }
                    });
                  },
                  child: const Text('全选当前页'),
                ),
                TextButton(
                  key: const Key('searchBatchClearSelectionButton'),
                  onPressed: () => setState(_selectedWorkIds.clear),
                  child: const Text('清空选择'),
                ),
                FilledButton.icon(
                  key: const Key('searchBatchDownloadSelectedButton'),
                  onPressed: _selectedWorkIds.isEmpty
                      ? null
                      : _downloadSelectedBatch,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('批量下载（音频优先）'),
                ),
              ],
            ),
          ),
        Expanded(
          child: widget.results.isNotEmpty && filteredWorks.isEmpty
              ? Center(
                  child: Text(
                    '没有符合当前筛选条件的作品。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : _PaginatedWorkList(
                  resetKey:
                      '${widget.query}|$_hideDownloaded|$_localFilterQuery',
                  works: filteredWorks,
                  busy: widget.state.searchLoadingMore,
                  hasMore: widget.state.searchHasMore,
                  error: widget.state.discoveryError,
                  onLoadMore: widget.controller.loadMoreSearchResults,
                  onOpenWork: widget.controller.openWorkResult,
                  batchMode: _batchMode,
                  selectedWorkIds: _selectedWorkIds,
                  onToggleSelect: _toggleWorkSelected,
                  quickDownloadingWorkIds: widget.state.quickDownloadingWorkIds,
                  onQuickDownload: _quickDownloadOne,
                  padding: const EdgeInsets.fromLTRB(32, 8, 32, 32),
                ),
        ),
      ],
    );
  }
}

class _WorkSummaryCard extends StatelessWidget {
  const _WorkSummaryCard({
    required this.work,
    required this.onTap,
    this.batchMode = false,
    this.selected = false,
    this.onToggleSelect,
    this.quickDownloading = false,
    this.onQuickDownload,
  });

  final WorkSummaryView work;
  final VoidCallback onTap;
  final bool batchMode;
  final bool selected;
  final VoidCallback? onToggleSelect;
  final bool quickDownloading;
  final VoidCallback? onQuickDownload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('workResult-${work.workId}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (batchMode) ...[
                Checkbox(
                  key: Key('selectDiscoveryWork-${work.workId}'),
                  value: selected,
                  onChanged: (_) => onToggleSelect?.call(),
                ),
                const SizedBox(width: 4),
              ],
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
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(work.workId, style: theme.textTheme.labelLarge),
                        _SubtitleBadge(hasSubtitle: work.hasSubtitle),
                        if (work.isDownloaded)
                          _DownloadedBadge(
                            key: Key('workDownloadedBadge-${work.workId}'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!batchMode && onQuickDownload != null) ...[
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  key: Key('quickDownloadWork-${work.workId}'),
                  tooltip: '按音频优先级一键下载',
                  onPressed: quickDownloading ? null : onQuickDownload,
                  icon: quickDownloading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_outlined),
                ),
              ],
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkDetailPanel extends StatefulWidget {
  const _WorkDetailPanel({
    required this.controller,
    required this.state,
    required this.work,
    this.openExternalUrl,
  });

  final AppController controller;
  final AppState state;
  final WorkDetailView work;
  final OpenExternalUrlCallback? openExternalUrl;

  @override
  State<_WorkDetailPanel> createState() => _WorkDetailPanelState();
}

class _WorkDetailPanelState extends State<_WorkDetailPanel> {
  bool _hideExcludedFiles = false;
  final Set<String> _collapsedDirectoryKeys = <String>{};

  @override
  void didUpdateWidget(covariant _WorkDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.work.workId != widget.work.workId) {
      _hideExcludedFiles = false;
      _collapsedDirectoryKeys.clear();
    }
  }

  bool _isHiddenByCollapsedAncestor(RemoteFileView entry) {
    if (_collapsedDirectoryKeys.isEmpty) {
      return false;
    }
    final key = _pathKey(entry.path);
    return _collapsedDirectoryKeys.any((dirKey) => key.startsWith('$dirKey/'));
  }

  void _toggleDirectoryCollapsed(String path) {
    final key = _pathKey(path);
    setState(() {
      if (!_collapsedDirectoryKeys.remove(key)) {
        _collapsedDirectoryKeys.add(key);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final state = widget.state;
    final work = widget.work;
    final theme = Theme.of(context);
    final directoryKeys = work.tree
        .where((entry) => entry.isDirectory)
        .map((entry) => _pathKey(entry.path))
        .toSet();
    final hasDirectories = directoryKeys.isNotEmpty;
    final allCollapsed =
        hasDirectories && directoryKeys.every(_collapsedDirectoryKeys.contains);
    final excludedFilesCount = work.tree
        .where(
          (entry) =>
              !entry.isDirectory &&
              state.excludedRulesFor(entry.path).isNotEmpty,
        )
        .length;
    final overrideFilesCount = work.tree
        .where(
          (entry) =>
              !entry.isDirectory &&
              state.excludedRulesFor(entry.path).isNotEmpty &&
              _isPathSelected(state.selectedPaths, entry.path),
        )
        .length;
    final baseEntries = _hideExcludedFiles
        ? _visibleTreeEntries(state, work)
        : work.tree;
    final visibleEntries = baseEntries
        .where((entry) => !_isHiddenByCollapsedAncestor(entry))
        .toList(growable: false);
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
                        const SizedBox(height: 12),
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
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          key: const Key('openWorkInBrowserButton'),
                          onPressed: () async {
                            final url = 'https://asmr.one/work/${work.workId}';
                            final opener =
                                widget.openExternalUrl ?? defaultOpenExternalUrl;
                            try {
                              await opener(url);
                            } catch (_) {
                              if (!context.mounted) {
                                return;
                              }
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('无法打开浏览器，请稍后重试。'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: const Text('在 ASMR.one 打开'),
                        ),
                        const SizedBox(height: 12),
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
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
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
                                    ],
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (hasDirectories) ...[
                                        TextButton.icon(
                                          key: const Key(
                                            'toggleCollapseAllButton',
                                          ),
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                            minimumSize: const Size(0, 28),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                          ),
                                          onPressed: () {
                                            setState(() {
                                              if (allCollapsed) {
                                                _collapsedDirectoryKeys.clear();
                                              } else {
                                                _collapsedDirectoryKeys.addAll(
                                                  directoryKeys,
                                                );
                                              }
                                            });
                                          },
                                          icon: Icon(
                                            allCollapsed
                                                ? Icons.unfold_more
                                                : Icons.unfold_less,
                                            size: 16,
                                          ),
                                          label: Text(
                                            allCollapsed ? '全部展开' : '全部折叠',
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                      ],
                                      Text(
                                        '已选 ${state.selectedFileCount} / '
                                        '${work.fileCount} 个文件',
                                        key: const Key('selectionSummary'),
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _ManualExclusionSummaryBar(
                                rules: state.exclusionRules,
                                excludedCount: excludedFilesCount,
                                overrideCount: overrideFilesCount,
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '按扩展名',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  for (final extension
                                      in _availableFileExtensions(work))
                                    _ExtensionSelectionChip(
                                      extension: extension,
                                      selected: _extensionFullySelected(
                                        state,
                                        work,
                                        extension,
                                      ),
                                      hasExcludedFiles: _extensionHasExcluded(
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
                                    key: const Key('resetToGlobalRulesButton'),
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      minimumSize: const Size(0, 30),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                    ),
                                    onPressed:
                                        _selectionLocked(state) ||
                                            state.selectionBusy
                                        ? null
                                        : controller
                                              .resetSelectionToGlobalRules,
                                    icon: const Icon(
                                      Icons.restart_alt,
                                      size: 16,
                                    ),
                                    label: const Text('按全局规则重置'),
                                  ),
                                  OutlinedButton.icon(
                                    key: const Key('audioPriorityButton'),
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      minimumSize: const Size(0, 30),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                    ),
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
                                        : const Icon(
                                            Icons.audiotrack,
                                            size: 16,
                                          ),
                                    label: const Text('音频优先 + 全局排除'),
                                  ),
                                  TextButton(
                                    key: const Key('selectAllFilesButton'),
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      minimumSize: const Size(0, 30),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                    ),
                                    onPressed:
                                        _selectionLocked(state) ||
                                            state.selectionBusy
                                        ? null
                                        : controller.selectAllFiles,
                                    child: const Text('全选'),
                                  ),
                                  TextButton(
                                    key: const Key('clearSelectionButton'),
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      minimumSize: const Size(0, 30),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                    ),
                                    onPressed:
                                        _selectionLocked(state) ||
                                            state.selectionBusy
                                        ? null
                                        : controller.clearSelectedFiles,
                                    child: const Text('清空'),
                                  ),
                                  if (excludedFilesCount > 0)
                                    FilterChip(
                                      key: const Key('hideExcludedFilesChip'),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      label: const Text('隐藏已排除'),
                                      selected: _hideExcludedFiles,
                                      onSelected: (selected) {
                                        setState(() {
                                          _hideExcludedFiles = selected;
                                        });
                                      },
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
                            itemCount: visibleEntries.length,
                            itemBuilder: (context, index) {
                              final entry = visibleEntries[index];
                              return _RemoteTreeRow(
                                controller: controller,
                                state: state,
                                work: work,
                                entry: entry,
                                locked: _selectionLocked(state),
                                isCollapsed:
                                    entry.isDirectory &&
                                    _collapsedDirectoryKeys.contains(
                                      _pathKey(entry.path),
                                    ),
                                onToggleCollapse: entry.isDirectory
                                    ? () =>
                                          _toggleDirectoryCollapsed(entry.path)
                                    : null,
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
    final workIdUpper = work.workId.toUpperCase();
    DownloadTaskView? task;
    for (final candidate in state.downloadTasks) {
      if (candidate.workId.toUpperCase() == workIdUpper) {
        task = candidate;
      }
    }
    if (task == null &&
        state.downloadTask?.workId.toUpperCase() == workIdUpper) {
      task = state.downloadTask;
    }
    final isGlobalTask = task != null && state.downloadTask?.taskId == task.taskId;
    final overlayDownload = task?.overlayDownload ?? false;
    final active = task?.isActive ?? false;
    final otherWorkActive =
        !active &&
        (state.downloadTasks.any(
              (candidate) =>
                  candidate.isActive &&
                  candidate.workId.toUpperCase() != workIdUpper,
            ) ||
            (state.downloadTask?.isActive == true &&
                state.downloadTask!.workId.toUpperCase() != workIdUpper));
    final emptySelection = state.selectionReady && state.selectedFileCount == 0;
    final disabled =
        state.downloadStarting ||
        active ||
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
                  ? '本地已有该作品文件夹：本次只会更新/替换选中的文件，未选中的原有文件会完整保留。'
                  : '只下载当前选中的文件；全部下载完成后会一次性移入媒体库，避免留下半成品文件。',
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
                '当前有其他作品正在下载，点击后将自动加入下载队列。',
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
                    ? (task?.state == DownloadTaskState.queued
                          ? '已加入队列'
                          : (overlayDownload ? '正在覆盖下载' : '正在下载'))
                    : otherWorkActive
                    ? (overlayDownload ? '加入覆盖队列' : '加入下载队列')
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
                      ? '覆盖下载完成，本次选中文件已替换，未选内容已完整保留。'
                      : '下载完成，作品已保存到媒体库。',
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
                    if (task.canPause)
                      OutlinedButton.icon(
                        key: const Key('pauseDownloadButton'),
                        onPressed: () {
                          if (isGlobalTask) {
                            controller.pauseActiveDownload();
                          } else {
                            controller.pauseDownload(task!.taskId);
                          }
                        },
                        icon: const Icon(Icons.pause_circle_outline),
                        label: const Text('暂停下载'),
                      ),
                    OutlinedButton.icon(
                      key: const Key('cancelDownloadButton'),
                      onPressed: () {
                        if (isGlobalTask) {
                          controller.cancelActiveDownload();
                        } else {
                          controller.cancelDownload(task!.taskId);
                        }
                      },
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
                      onPressed: () {
                        if (isGlobalTask) {
                          controller.resumeActiveDownload();
                        } else {
                          controller.resumeDownload(task!.taskId);
                        }
                      },
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('继续下载'),
                    ),
                    if (task.stagingPath != null)
                      OutlinedButton.icon(
                        key: const Key('cleanupDownloadStagingButton'),
                        onPressed: () {
                          if (isGlobalTask) {
                            controller.cleanupActiveDownloadStaging();
                          } else {
                            controller.cleanupDownloadStaging(task!.taskId);
                          }
                        },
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
                      onPressed: () {
                        if (isGlobalTask) {
                          controller.restartActiveDownload();
                        } else {
                          controller.restartDownload(task!.taskId);
                        }
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试下载'),
                    ),
                    if (task.stagingPath != null)
                      OutlinedButton.icon(
                        key: const Key('cleanupDownloadStagingButton'),
                        onPressed: () {
                          if (isGlobalTask) {
                            controller.cleanupActiveDownloadStaging();
                          } else {
                            controller.cleanupDownloadStaging(task!.taskId);
                          }
                        },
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
    this.isCollapsed = false,
    this.onToggleCollapse,
  });

  final AppController controller;
  final AppState state;
  final WorkDetailView work;
  final RemoteFileView entry;
  final bool locked;
  final bool isCollapsed;
  final VoidCallback? onToggleCollapse;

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
    final isActivelyExcluded =
        exclusionMatches.isNotEmpty && !isTemporaryOverride;
    final excludedDescendants = entry.isDirectory
        ? descendantFiles
              .where(
                (path) =>
                    state.excludedRulesFor(path).isNotEmpty &&
                    !_isPathSelected(selectedPaths, path),
              )
              .length
        : 0;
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
            if (entry.isDirectory)
              SizedBox(
                width: 28,
                height: 28,
                child: IconButton(
                  key: Key('toggleFolder-${entry.path}'),
                  padding: EdgeInsets.zero,
                  iconSize: 20,
                  tooltip: isCollapsed ? '展开文件夹' : '折叠文件夹',
                  onPressed: onToggleCollapse,
                  icon: Icon(
                    isCollapsed ? Icons.chevron_right : Icons.expand_more,
                  ),
                ),
              )
            else
              const SizedBox(width: 28),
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
                      style: isActivelyExcluded
                          ? TextStyle(
                              color: theme.colorScheme.onSurfaceVariant,
                              decoration: TextDecoration.lineThrough,
                            )
                          : null,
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
              entry.isDirectory
                  ? (excludedDescendants > 0
                        ? '文件夹 · 含 $excludedDescendants 个已排除'
                        : '文件夹')
                  : formatByteCount(entry.sizeBytes),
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
    ExclusionRuleKind.pathContains => '包含「${rule.value}」',
  };
}

String _formatGlobalRule(ExclusionRuleView rule) {
  return switch (rule.kind) {
    ExclusionRuleKind.fileExtension => '.${rule.value}',
    ExclusionRuleKind.folderPrefix => '${rule.value}/',
    ExclusionRuleKind.pathContains => '包含「${rule.value}」',
  };
}

class _ManualExclusionSummaryBar extends StatelessWidget {
  const _ManualExclusionSummaryBar({
    required this.rules,
    required this.excludedCount,
    required this.overrideCount,
  });

  final List<ExclusionRuleView> rules;
  final int excludedCount;
  final int overrideCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasRules = rules.isNotEmpty;
    final rulesText = rules.map(_formatGlobalRule).join('、');
    final summaryText = !hasRules
        ? '未配置全局排除规则（可在「规则」页配置）。'
        : excludedCount == 0
        ? '全局排除（$rulesText）：本作品未命中任何文件'
        : overrideCount > 0
        ? '全局排除（$rulesText）：命中 $excludedCount 个文件，已临时覆盖勾选 $overrideCount 个'
        : '全局排除（$rulesText）：已默认排除 $excludedCount 个文件';

    return Container(
      key: const Key('manualExclusionSummary'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: hasRules && excludedCount > 0
            ? theme.colorScheme.secondaryContainer.withValues(alpha: 0.45)
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            hasRules
                ? Icons.filter_alt_outlined
                : Icons.filter_alt_off_outlined,
            size: 16,
            color: hasRules
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              summaryText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExtensionSelectionChip extends StatelessWidget {
  const _ExtensionSelectionChip({
    required this.extension,
    required this.selected,
    required this.hasExcludedFiles,
    required this.onSelected,
  });

  final String extension;
  final bool selected;
  final bool hasExcludedFiles;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) {
    final chip = FilterChip(
      key: Key('selectionExtension-$extension'),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      avatar: hasExcludedFiles
          ? Icon(
              Icons.block,
              size: 15,
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.error,
            )
          : null,
      label: Text('.$extension'),
      selected: selected,
      onSelected: onSelected,
    );
    if (!hasExcludedFiles) {
      return chip;
    }
    return Tooltip(message: '命中全局排除规则，点击可临时覆盖勾选', child: chip);
  }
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

class _DownloadedBadge extends StatelessWidget {
  const _DownloadedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.brightness == Brightness.dark
        ? Colors.green.shade300
        : Colors.green.shade700;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.download_done, size: 14, color: color),
            const SizedBox(width: 4),
            Text('已下载', style: TextStyle(color: color, fontSize: 12)),
          ],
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

bool _extensionHasExcluded(
  AppState state,
  WorkDetailView work,
  String extension,
) {
  return work.tree.any(
    (entry) =>
        !entry.isDirectory &&
        _fileExtension(entry.name) == extension &&
        state.excludedRulesFor(entry.path).isNotEmpty,
  );
}

List<RemoteFileView> _visibleTreeEntries(AppState state, WorkDetailView work) {
  bool isFileVisible(RemoteFileView entry) {
    return state.excludedRulesFor(entry.path).isEmpty ||
        _isPathSelected(state.selectedPaths, entry.path);
  }

  return work.tree
      .where((entry) {
        if (!entry.isDirectory) {
          return isFileVisible(entry);
        }
        final prefix = '${_pathKey(entry.path)}/';
        return work.tree.any(
          (candidate) =>
              !candidate.isDirectory &&
              _pathKey(candidate.path).startsWith(prefix) &&
              isFileVisible(candidate),
        );
      })
      .toList(growable: false);
}
