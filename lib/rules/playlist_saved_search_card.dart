import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import 'automatic_sources_card.dart';
import 'exclusion_rules_editor.dart';

class PlaylistSavedSearchCard extends StatefulWidget {
  const PlaylistSavedSearchCard({
    super.key,
    required this.controller,
    required this.state,
    this.onOpenAccountSettings,
    this.onOpenWork,
  });

  final AppController controller;
  final AppState state;
  final VoidCallback? onOpenAccountSettings;
  final Future<void> Function(String workId)? onOpenWork;

  @override
  State<PlaylistSavedSearchCard> createState() =>
      _PlaylistSavedSearchCardState();
}

class _PlaylistSavedSearchCardState extends State<PlaylistSavedSearchCard> {
  final Map<String, PlaylistSourceConfig> _selected =
      <String, PlaylistSourceConfig>{};
  final Map<String, TextEditingController> _maxPageControllers =
      <String, TextEditingController>{};
  String _loadedPlaylistSignature = '';
  bool _lastPlaylistDirty = false;

  String _currentPlaylistSignature() {
    final ids = _selected.keys.toList()..sort();
    return [
      for (final id in ids)
        '$id|${_maxPageControllers[id]?.text.trim() ?? _selected[id]!.maxPages}|'
            '${_selected[id]!.filters.exclusionRules.map((r) => '${r.kind}:${r.value}').join(',')}',
    ].join(';');
  }

  bool get _isPlaylistDirty =>
      _currentPlaylistSignature() != _loadedPlaylistSignature;

  void _onMaxPagesChanged() {
    final dirty = _isPlaylistDirty;
    if (dirty != _lastPlaylistDirty && mounted) {
      setState(() {
        _lastPlaylistDirty = dirty;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _loadSavedPlaylists();
  }

  @override
  void didUpdateWidget(covariant PlaylistSavedSearchCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSaved = _playlistSourceSignature(oldWidget.state.playlistSources);
    final newSaved = _playlistSourceSignature(widget.state.playlistSources);
    if (newSaved != oldSaved) {
      _loadSavedPlaylists();
    }
    _ensureOptionControllers();
  }

  @override
  void dispose() {
    for (final controller in _maxPageControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _loadSavedPlaylists() {
    _selected
      ..clear()
      ..addEntries(
        widget.state.playlistSources.map(
          (source) => MapEntry(source.playlistId, source),
        ),
      );
    _loadedPlaylistSignature = _playlistSourceSignature(
      widget.state.playlistSources,
    );
    _ensureOptionControllers();
    _loadedPlaylistSignature = _currentPlaylistSignature();
    _lastPlaylistDirty = false;
  }

  void _ensureOptionControllers() {
    for (final source in _selected.values) {
      _controllerFor(source.playlistId, source.maxPages);
    }
    for (final option in widget.state.playlistOptions) {
      final selected = _selected[option.playlistId];
      _controllerFor(option.playlistId, selected?.maxPages ?? 1);
    }
  }

  TextEditingController _controllerFor(String id, int value) {
    return _maxPageControllers.putIfAbsent(id, () {
      final controller = TextEditingController(text: value.toString());
      controller.addListener(_onMaxPagesChanged);
      return controller;
    });
  }

  void _togglePlaylist(PlaylistOption option, bool selected) {
    setState(() {
      if (selected) {
        _selected[option.playlistId] = PlaylistSourceConfig(
          playlistId: option.playlistId,
          nameSnapshot: option.name,
          maxPages:
              int.tryParse(_controllerFor(option.playlistId, 1).text.trim()) ??
              1,
        );
      } else {
        _selected.remove(option.playlistId);
      }
    });
  }

  Future<void> _editPlaylistExclusions(String playlistId) async {
    final source = _selected[playlistId];
    if (source == null) {
      return;
    }
    final rules = await showExclusionRulesDialog(
      context,
      rules: source.filters.exclusionRules,
      prefix: 'playlistSourceExclusionRule',
    );
    if (rules == null || !mounted) {
      return;
    }
    setState(() {
      _selected[playlistId] = source.copyWith(
        filters: source.filters.copyWith(exclusionRules: rules),
      );
    });
  }

  Future<void> _savePlaylistSources() async {
    final ordered = <PlaylistSourceConfig>[];
    for (final option in widget.state.playlistOptions) {
      final source = _selected[option.playlistId];
      if (source != null) {
        ordered.add(
          source.copyWith(
            nameSnapshot: option.name,
            maxPages:
                int.tryParse(
                  _controllerFor(
                    option.playlistId,
                    source.maxPages,
                  ).text.trim(),
                ) ??
                source.maxPages,
          ),
        );
      }
    }
    for (final source in _selected.values) {
      if (!widget.state.playlistOptions.any(
        (option) => option.playlistId == source.playlistId,
      )) {
        ordered.add(
          source.copyWith(
            maxPages:
                int.tryParse(
                  _controllerFor(
                    source.playlistId,
                    source.maxPages,
                  ).text.trim(),
                ) ??
                source.maxPages,
          ),
        );
      }
    }
    await widget.controller.savePlaylistSources(ordered);
    if (!mounted) {
      return;
    }
    if (widget.state.playlistSourcesError == null) {
      setState(() {
        _loadedPlaylistSignature = _currentPlaylistSignature();
        _lastPlaylistDirty = false;
      });
    }
  }

  Future<void> _editSavedSearchRule([SavedSearchRule? rule]) async {
    final input = await showDialog<SavedSearchRuleInput>(
      context: context,
      builder: (context) => _SavedSearchRuleDialog(rule: rule),
    );
    if (input == null || !mounted) {
      return;
    }
    if (rule == null) {
      await widget.controller.createSavedSearchRule(input);
    } else {
      await widget.controller.updateSavedSearchRule(rule.id, input);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = widget.state;
    final options = state.playlistOptions;
    final visiblePlaylistIds = <String>{
      ...options.map((option) => option.playlistId),
      ..._selected.keys,
    };
    return Card(
      key: const Key('playlistSavedSearchCard'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('播放列表与保存搜索', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '播放列表/收藏夹是账户来源；保存搜索在本地 SQLite 管理并调用公开搜索。预览只读，不创建下载或候选队列。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('播放列表/收藏夹来源', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        '可选择 0 个或多个账号可见列表，并为每个来源设置最大页数。',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('loadPlaylistsButton'),
                  onPressed:
                      state.accountStatus != AccountStatus.authenticated ||
                          state.playlistOptionsBusy
                      ? null
                      : widget.controller.loadPlaylists,
                  icon: const Icon(Icons.refresh),
                  label: Text(state.playlistOptionsBusy ? '正在加载…' : '刷新列表'),
                ),
              ],
            ),
            if (state.accountStatus != AccountStatus.authenticated) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('playlistLoginPrompt'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('登录后可加载账号可见的播放列表/收藏夹；当前已保存的选择不会被清除。'),
                    if (widget.onOpenAccountSettings != null)
                      FilledButton.tonalIcon(
                        key: const Key('playlistGoToLoginButton'),
                        onPressed: widget.onOpenAccountSettings,
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('前往登录'),
                      ),
                  ],
                ),
              ),
            ],
            if (_isPlaylistDirty) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('playlistSourcesUnsavedBanner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.edit_note_outlined,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '播放列表选择有未保存的更改',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    FilledButton.tonal(
                      key: const Key('playlistSourcesQuickSaveButton'),
                      onPressed: state.playlistSourcesBusy
                          ? null
                          : _savePlaylistSources,
                      child: const Text('立即保存'),
                    ),
                  ],
                ),
              ),
            ],
            if (state.playlistOptionsError != null) ...[
              const SizedBox(height: 10),
              Text(
                state.playlistOptionsError!,
                key: const Key('playlistOptionsError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            if (options.isNotEmpty) ...[
              const SizedBox(height: 14),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var index = 0; index < options.length; index++) ...[
                      if (index > 0) const Divider(height: 1),
                      _PlaylistOptionRow(
                        key: Key(
                          'playlistOptionRow-${options[index].playlistId}',
                        ),
                        option: options[index],
                        selected: _selected.containsKey(
                          options[index].playlistId,
                        ),
                        maxPagesController: _controllerFor(
                          options[index].playlistId,
                          _selected[options[index].playlistId]?.maxPages ?? 1,
                        ),
                        enabled: !state.playlistSourcesBusy,
                        exclusionRuleCount:
                            _selected[options[index].playlistId]
                                ?.filters
                                .exclusionRules
                                .length ??
                            0,
                        onEditExclusions: () =>
                            _editPlaylistExclusions(options[index].playlistId),
                        onSelected: (selected) =>
                            _togglePlaylist(options[index], selected),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_selected.isEmpty)
              Text(
                '未选择播放列表/收藏夹。可保存空选择并继续使用公开搜索。',
                key: const Key('emptyPlaylistSources'),
                style: theme.textTheme.bodySmall,
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in visiblePlaylistIds)
                    if (_selected.containsKey(id))
                      InputChip(
                        key: Key(
                          'playlistSelected-${_selected[id]!.playlistId}',
                        ),
                        onPressed: state.playlistSourcesBusy
                            ? null
                            : () => _editPlaylistExclusions(id),
                        label: Text(
                          '${_playlistDisplayName(_selected[id]!.nameSnapshot, options.where((option) => option.playlistId == id).firstOrNull?.isSystem ?? _selected[id]!.nameSnapshot.startsWith('__SYS_PLAYLIST_'))} · 排除 ${_selected[id]!.filters.exclusionRules.length}',
                        ),
                      ),
                ],
              ),
            if (state.playlistSourcesError != null) ...[
              const SizedBox(height: 10),
              Text(
                state.playlistSourcesError!,
                key: const Key('playlistSourcesError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const Key('savePlaylistSourcesButton'),
                onPressed: state.playlistSourcesBusy
                    ? null
                    : _savePlaylistSources,
                icon: const Icon(Icons.save_outlined),
                label: const Text('保存播放列表选择'),
              ),
            ),
            const SizedBox(height: 26),
            const Divider(),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('保存搜索规则', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        '默认按最新收录排序；支持关键词、社团、声优、标签、日期范围、Top N 与页码范围。',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  key: const Key('addSavedSearchRuleButton'),
                  onPressed: state.savedSearchRulesBusy
                      ? null
                      : () => _editSavedSearchRule(),
                  icon: const Icon(Icons.add),
                  label: const Text('新增搜索规则'),
                ),
              ],
            ),
            if (state.savedSearchRulesError != null) ...[
              const SizedBox(height: 10),
              Text(
                state.savedSearchRulesError!,
                key: const Key('savedSearchRulesError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            if (state.savedSearchRules.isEmpty)
              Text(
                '尚未创建保存搜索规则。',
                key: const Key('emptySavedSearchRules'),
                style: theme.textTheme.bodySmall,
              )
            else
              Card(
                key: const Key('savedSearchRulesList'),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (
                      var index = 0;
                      index < state.savedSearchRules.length;
                      index++
                    ) ...[
                      if (index > 0) const Divider(height: 1),
                      _SavedSearchRuleRow(
                        rule: state.savedSearchRules[index],
                        busy: state.savedSearchRulesBusy,
                        onToggle: (enabled) =>
                            widget.controller.setSavedSearchRuleEnabled(
                              state.savedSearchRules[index].id,
                              enabled,
                            ),
                        onEdit: () =>
                            _editSavedSearchRule(state.savedSearchRules[index]),
                        onDelete: () => widget.controller.deleteSavedSearchRule(
                          state.savedSearchRules[index].id,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                OutlinedButton.icon(
                  key: const Key('previewPlaylistSavedSearchButton'),
                  onPressed: state.automaticPreviewBusy
                      ? null
                      : widget.controller.previewAutomaticSources,
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(
                    state.automaticPreviewBusy ? '正在预览…' : '预览播放列表与搜索候选',
                  ),
                ),
                if (state.accountStatus != AccountStatus.authenticated)
                  Text(
                    '播放列表来源会显示登录提示；公开保存搜索仍可独立预览。',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
            if (state.automaticPreviewError != null) ...[
              const SizedBox(height: 10),
              Text(
                state.automaticPreviewError!,
                key: const Key('playlistSavedSearchPreviewError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            AutomaticCandidatePreview(
              preview: state.automaticPreview,
              sourceKinds: const {
                AutomaticSourceKind.playlist,
                AutomaticSourceKind.savedSearch,
              },
              onOpenWork: widget.onOpenWork,
              quickDownloadingWorkIds: state.quickDownloadingWorkIds,
              onQuickDownload: (workId) async {
                final ok = await widget.controller.quickDownloadWork(workId);
                if (!context.mounted) {
                  return;
                }
                final message = ok
                    ? '已将 $workId 加入下载队列（音频优先）。'
                    : (widget.controller.state.downloadError ??
                          '一键下载 $workId 失败。');
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(message)));
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistOptionRow extends StatelessWidget {
  const _PlaylistOptionRow({
    super.key,
    required this.option,
    required this.selected,
    required this.maxPagesController,
    required this.enabled,
    required this.exclusionRuleCount,
    required this.onEditExclusions,
    required this.onSelected,
  });

  final PlaylistOption option;
  final bool selected;
  final TextEditingController maxPagesController;
  final bool enabled;
  final int exclusionRuleCount;
  final VoidCallback onEditExclusions;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: CheckboxListTile(
              key: Key('playlistOption-${option.playlistId}'),
              contentPadding: EdgeInsets.zero,
              value: selected,
              onChanged: enabled ? (value) => onSelected(value ?? false) : null,
              title: Text(_playlistDisplayName(option.name, option.isSystem)),
              subtitle: Text(
                option.isSystem
                    ? '系统内置列表（列表 ID：${option.playlistId}）'
                    : '列表 ID ${option.playlistId}',
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 130,
            child: TextField(
              key: Key('playlistMaxPages-${option.playlistId}'),
              controller: maxPagesController,
              enabled: enabled && selected,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: '最大页数',
                helperText: '1 - 1000',
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            key: Key('playlistExclusionRules-${option.playlistId}'),
            onPressed: enabled && selected ? onEditExclusions : null,
            icon: const Icon(Icons.filter_alt_outlined, size: 18),
            label: Text('排除 $exclusionRuleCount'),
          ),
        ],
      ),
    );
  }
}

class _SavedSearchRuleRow extends StatelessWidget {
  const _SavedSearchRuleRow({
    required this.rule,
    required this.busy,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final SavedSearchRule rule;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: Key('savedSearchRule-${rule.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      title: Text(rule.name),
      subtitle: Text(_savedSearchSummary(rule)),
      leading: Switch(
        key: Key('savedSearchEnabled-${rule.id}'),
        value: rule.enabled,
        onChanged: busy ? null : onToggle,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('editSavedSearchRule-${rule.id}'),
            tooltip: '编辑搜索规则',
            onPressed: busy ? null : onEdit,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            key: Key('deleteSavedSearchRule-${rule.id}'),
            tooltip: '删除搜索规则',
            onPressed: busy ? null : onDelete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }
}

class _SavedSearchRuleDialog extends StatefulWidget {
  const _SavedSearchRuleDialog({this.rule});

  final SavedSearchRule? rule;

  @override
  State<_SavedSearchRuleDialog> createState() => _SavedSearchRuleDialogState();
}

class _SavedSearchRuleDialogState extends State<_SavedSearchRuleDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _keywordsController;
  late final TextEditingController _circlesController;
  late final TextEditingController _voiceActorsController;
  late final TextEditingController _tagsController;
  late final TextEditingController _releaseFromController;
  late final TextEditingController _releaseToController;
  late final TextEditingController _topNController;
  late final TextEditingController _pageStartController;
  late final TextEditingController _pageEndController;
  late final TextEditingController _ageCategoriesController;
  late final TextEditingController _minRatingController;
  late final TextEditingController _minSalesController;
  late List<ExclusionRuleInputView> _exclusionRules;
  late bool _subtitleOnly;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    final filters = rule?.filters ?? const AutomaticSourceFilterConfig();
    _nameController = TextEditingController(text: rule?.name ?? '');
    _keywordsController = TextEditingController(
      text: rule?.keywords.join(', ') ?? '',
    );
    _circlesController = TextEditingController(
      text: filters.circles.join(', '),
    );
    _voiceActorsController = TextEditingController(
      text: filters.voiceActors.join(', '),
    );
    _tagsController = TextEditingController(text: filters.tags.join(', '));
    _releaseFromController = TextEditingController(
      text: filters.releaseFrom ?? '',
    );
    _releaseToController = TextEditingController(text: filters.releaseTo ?? '');
    _topNController = TextEditingController(
      text: (rule?.topN ?? 100).toString(),
    );
    _pageStartController = TextEditingController(
      text: (rule?.pageStart ?? 1).toString(),
    );
    _pageEndController = TextEditingController(
      text: (rule?.pageEnd ?? 1).toString(),
    );
    _ageCategoriesController = TextEditingController(
      text: filters.ageCategories.join(', '),
    );
    _minRatingController = TextEditingController(
      text: filters.minRating?.toString() ?? '',
    );
    _minSalesController = TextEditingController(
      text: filters.minSales?.toString() ?? '',
    );
    _exclusionRules = List<ExclusionRuleInputView>.of(filters.exclusionRules);
    _subtitleOnly = filters.subtitleOnly;
  }

  @override
  void dispose() {
    for (final controller in [
      _nameController,
      _keywordsController,
      _circlesController,
      _voiceActorsController,
      _tagsController,
      _releaseFromController,
      _releaseToController,
      _topNController,
      _pageStartController,
      _pageEndController,
      _ageCategoriesController,
      _minRatingController,
      _minSalesController,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.rule;
    return AlertDialog(
      title: Text(existing == null ? '新增保存搜索规则' : '编辑保存搜索规则'),
      content: SizedBox(
        width: 760,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('savedSearchNameField'),
                controller: _nameController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '规则名称',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('savedSearchKeywordsField'),
                controller: _keywordsController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '关键词（逗号或换行分隔）',
                  helperText: '与社团、声优、标签组合为一次 GET 搜索；当前不支持输入 \$ 操作符。',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 230,
                    child: TextField(
                      key: const Key('savedSearchCircleField'),
                      controller: _circlesController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '社团（逗号分隔）',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 230,
                    child: TextField(
                      key: const Key('savedSearchVoiceActorField'),
                      controller: _voiceActorsController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '声优（逗号分隔）',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 230,
                    child: TextField(
                      key: const Key('savedSearchTagField'),
                      controller: _tagsController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '标签（逗号分隔）',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 190,
                    child: TextField(
                      key: const Key('savedSearchReleaseFromField'),
                      controller: _releaseFromController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '发布日期从',
                        hintText: 'YYYY-MM-DD',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: TextField(
                      key: const Key('savedSearchReleaseToField'),
                      controller: _releaseToController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '发布日期到',
                        hintText: 'YYYY-MM-DD',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: TextField(
                      key: const Key('savedSearchTopNField'),
                      controller: _topNController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: 'Top N',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: TextField(
                      key: const Key('savedSearchPageStartField'),
                      controller: _pageStartController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '起始页',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: TextField(
                      key: const Key('savedSearchPageEndField'),
                      controller: _pageEndController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '结束页',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 230,
                    child: TextField(
                      key: const Key('savedSearchAgeCategoriesField'),
                      controller: _ageCategoriesController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '年龄分级（逗号分隔）',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: TextField(
                      key: const Key('savedSearchMinRatingField'),
                      controller: _minRatingController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '最低评分',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: TextField(
                      key: const Key('savedSearchMinSalesField'),
                      controller: _minSalesController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '最低销量',
                      ),
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                key: const Key('savedSearchSubtitleSwitch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('仅保留带字幕作品'),
                subtitle: const Text('请求参数与本地 has_subtitle 复核同时生效。'),
                value: _subtitleOnly,
                onChanged: (value) => setState(() => _subtitleOnly = value),
              ),
              const SizedBox(height: 8),
              ExclusionRulesEditor(
                rules: _exclusionRules,
                prefix: 'savedSearchExclusionRule',
                emptyMessage: '该保存搜索没有额外文件排除规则。',
                onChanged: (rules) {
                  setState(() {
                    _exclusionRules = rules;
                  });
                },
              ),
              Text(
                '默认按最新收录（create_date 降序）读取；日期范围在本地复核。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('saveSavedSearchRuleButton'),
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      return;
    }
    final input = SavedSearchRuleInput(
      name: name,
      enabled: widget.rule?.enabled ?? true,
      keywords: _splitValues(_keywordsController.text),
      topN: int.tryParse(_topNController.text.trim()) ?? 100,
      pageStart: int.tryParse(_pageStartController.text.trim()) ?? 1,
      pageEnd: int.tryParse(_pageEndController.text.trim()) ?? 1,
      filters: AutomaticSourceFilterConfig(
        subtitleOnly: _subtitleOnly,
        ageCategories: _splitValues(_ageCategoriesController.text),
        releaseFrom: _nullIfBlank(_releaseFromController.text),
        releaseTo: _nullIfBlank(_releaseToController.text),
        circles: _splitValues(_circlesController.text),
        voiceActors: _splitValues(_voiceActorsController.text),
        tags: _splitValues(_tagsController.text),
        minRating: double.tryParse(_minRatingController.text.trim()),
        minSales: int.tryParse(_minSalesController.text.trim()),
        exclusionRules: List<ExclusionRuleInputView>.unmodifiable(
          _exclusionRules,
        ),
      ),
    );
    Navigator.of(context).pop(input);
  }
}

String _playlistDisplayName(String name, bool isSystem) {
  return switch (name) {
    '__SYS_PLAYLIST_MARKED' => '标记收藏（系统）',
    '__SYS_PLAYLIST_LIKED' => '喜欢收藏（系统）',
    _ when isSystem && name.startsWith('__SYS_PLAYLIST_') => '未知系统列表（$name）',
    _ => name,
  };
}

String _savedSearchSummary(SavedSearchRule rule) {
  final filters = rule.filters;
  final criteria = <String>[
    if (rule.keywords.isNotEmpty) '关键词 ${rule.keywords.join(' / ')}',
    if (filters.circles.isNotEmpty) '社团 ${filters.circles.join(' / ')}',
    if (filters.voiceActors.isNotEmpty) '声优 ${filters.voiceActors.join(' / ')}',
    if (filters.tags.isNotEmpty) '标签 ${filters.tags.join(' / ')}',
    if (filters.releaseFrom != null || filters.releaseTo != null)
      '发布 ${filters.releaseFrom ?? '不限'} 至 ${filters.releaseTo ?? '不限'}',
  ];
  return '${criteria.isEmpty ? '无条件' : criteria.join(' · ')}'
      ' · Top ${rule.topN} · 第 ${rule.pageStart}-${rule.pageEnd} 页';
}

String _playlistSourceSignature(List<PlaylistSourceConfig> sources) {
  return sources
      .map(
        (source) =>
            '${source.playlistId}:${source.nameSnapshot}:${source.maxPages}:${source.filters.hashCode}',
      )
      .join('|');
}

List<String> _splitValues(String value) {
  return value
      .split(RegExp(r'[,，\n]'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
}

String? _nullIfBlank(String value) {
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
