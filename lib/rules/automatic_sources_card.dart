import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../ui/formatters.dart';
import 'exclusion_rules_editor.dart';

class AutomaticSourcesCard extends StatefulWidget {
  const AutomaticSourcesCard({
    super.key,
    required this.controller,
    required this.state,
    this.fixedKind,
    this.onOpenWork,
  });

  final AppController controller;
  final AppState state;
  final AutomaticSourceKind? fixedKind;
  final Future<void> Function(String workId)? onOpenWork;

  @override
  State<AutomaticSourcesCard> createState() => _AutomaticSourcesCardState();
}

class _AutomaticSourcesCardState extends State<AutomaticSourcesCard> {
  late AutomaticSourceKind _kind;
  late final TextEditingController _topNController;
  late final TextEditingController _pageStartController;
  late final TextEditingController _pageEndController;
  late final TextEditingController _releaseFromController;
  late final TextEditingController _releaseToController;
  late final TextEditingController _circlesController;
  late final TextEditingController _voiceActorsController;
  late final TextEditingController _tagsController;
  late final TextEditingController _minRatingController;
  late final TextEditingController _minSalesController;
  bool _enabled = false;
  bool _subtitleOnly = true;
  Set<String> _ageCategories = <String>{};
  List<ExclusionRuleInputView> _exclusionRules = <ExclusionRuleInputView>[];
  String _loadedSignature = '';
  String _loadedFormSignature = '';
  bool _lastDirty = false;

  String _currentFormSignature() {
    final sortedAges = _ageCategories.toList()..sort();
    return [
      _enabled,
      _topNController.text.trim(),
      _pageStartController.text.trim(),
      _pageEndController.text.trim(),
      _subtitleOnly,
      sortedAges.join('|'),
      _releaseFromController.text.trim(),
      _releaseToController.text.trim(),
      _circlesController.text.trim(),
      _voiceActorsController.text.trim(),
      _tagsController.text.trim(),
      _minRatingController.text.trim(),
      _minSalesController.text.trim(),
      for (final rule in _exclusionRules) '${rule.kind}:${rule.value}',
    ].join(';');
  }

  bool get _isDirty => _currentFormSignature() != _loadedFormSignature;

  void _onFieldChanged() {
    final dirty = _isDirty;
    if (dirty != _lastDirty && mounted) {
      setState(() {
        _lastDirty = dirty;
      });
    }
  }

  Future<void> _pickDate(TextEditingController target) async {
    final parsed = DateTime.tryParse(target.text.trim());
    final initial = parsed ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) {
      return;
    }
    String two(int value) => value.toString().padLeft(2, '0');
    target.text = '${picked.year}-${two(picked.month)}-${two(picked.day)}';
  }

  @override
  void initState() {
    super.initState();
    _kind = widget.fixedKind ?? AutomaticSourceKind.popular;
    _topNController = TextEditingController();
    _pageStartController = TextEditingController();
    _pageEndController = TextEditingController();
    _releaseFromController = TextEditingController();
    _releaseToController = TextEditingController();
    _circlesController = TextEditingController();
    _voiceActorsController = TextEditingController();
    _tagsController = TextEditingController();
    _minRatingController = TextEditingController();
    _minSalesController = TextEditingController();
    _loadSelectedSource();
    for (final controller in [
      _topNController,
      _pageStartController,
      _pageEndController,
      _releaseFromController,
      _releaseToController,
      _circlesController,
      _voiceActorsController,
      _tagsController,
      _minRatingController,
      _minSalesController,
    ]) {
      controller.addListener(_onFieldChanged);
    }
  }

  @override
  void didUpdateWidget(covariant AutomaticSourcesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fixedKind != widget.fixedKind) {
      _kind = widget.fixedKind ?? AutomaticSourceKind.popular;
      _loadSelectedSource();
    }
    final config = _configFor(_kind);
    final signature = _signature(config);
    if (signature != _loadedSignature) {
      _loadSelectedSource();
    }
  }

  @override
  void dispose() {
    _topNController.dispose();
    _pageStartController.dispose();
    _pageEndController.dispose();
    _releaseFromController.dispose();
    _releaseToController.dispose();
    _circlesController.dispose();
    _voiceActorsController.dispose();
    _tagsController.dispose();
    _minRatingController.dispose();
    _minSalesController.dispose();
    super.dispose();
  }

  AutomaticSourceConfig _configFor(AutomaticSourceKind kind) {
    return widget.state.automaticSource(kind) ??
        AutomaticSourceConfig(
          kind: kind,
          enabled: false,
          topN: 100,
          pageStart: 1,
          pageEnd: 1,
        );
  }

  String _signature(AutomaticSourceConfig config) {
    return [
      config.enabled,
      config.topN,
      config.pageStart,
      config.pageEnd,
      config.filters.subtitleOnly,
      config.filters.ageCategories.join('|'),
      config.filters.releaseFrom,
      config.filters.releaseTo,
      config.filters.circles.join('|'),
      config.filters.voiceActors.join('|'),
      config.filters.tags.join('|'),
      config.filters.minRating,
      config.filters.minSales,
      for (final rule in config.filters.exclusionRules)
        '${rule.kind}:${rule.value}',
    ].join(';');
  }

  void _loadSelectedSource() {
    final config = _configFor(_kind);
    _topNController.text = config.topN.toString();
    _pageStartController.text = config.pageStart.toString();
    _pageEndController.text = config.pageEnd.toString();
    _releaseFromController.text = config.filters.releaseFrom ?? '';
    _releaseToController.text = config.filters.releaseTo ?? '';
    _circlesController.text = config.filters.circles.join(', ');
    _voiceActorsController.text = config.filters.voiceActors.join(', ');
    _tagsController.text = config.filters.tags.join(', ');
    _minRatingController.text = config.filters.minRating?.toString() ?? '';
    _minSalesController.text = config.filters.minSales?.toString() ?? '';
    _ageCategories = config.filters.ageCategories.toSet();
    _exclusionRules = List<ExclusionRuleInputView>.of(
      config.filters.exclusionRules,
    );
    _enabled = config.enabled;
    _subtitleOnly = config.filters.subtitleOnly;
    _loadedSignature = _signature(config);
    _loadedFormSignature = _currentFormSignature();
    _lastDirty = false;
  }

  Future<void> _selectKind(AutomaticSourceKind kind) async {
    if (_kind == kind) {
      return;
    }
    if (_isDirty) {
      final decision = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('unsavedSourceSwitchDialog'),
          title: const Text('当前来源有未保存的更改'),
          content: const Text('切换来源前是否保存当前修改？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('cancel'),
              child: const Text('取消'),
            ),
            TextButton(
              key: const Key('unsavedSourceDiscardButton'),
              onPressed: () => Navigator.of(dialogContext).pop('discard'),
              child: const Text('放弃并切换'),
            ),
            FilledButton(
              key: const Key('unsavedSourceSaveButton'),
              onPressed: () => Navigator.of(dialogContext).pop('save'),
              child: const Text('保存并切换'),
            ),
          ],
        ),
      );
      if (!mounted || decision == null || decision == 'cancel') {
        return;
      }
      if (decision == 'save') {
        await _save();
        if (!mounted) {
          return;
        }
      }
    }
    setState(() {
      _kind = kind;
      _loadSelectedSource();
    });
  }

  AutomaticSourceConfig _draft({bool? enabled}) {
    final fallback = _configFor(_kind);
    return AutomaticSourceConfig(
      kind: _kind,
      enabled: enabled ?? _enabled,
      topN: int.tryParse(_topNController.text.trim()) ?? fallback.topN,
      pageStart:
          int.tryParse(_pageStartController.text.trim()) ?? fallback.pageStart,
      pageEnd: int.tryParse(_pageEndController.text.trim()) ?? fallback.pageEnd,
      filters: AutomaticSourceFilterConfig(
        subtitleOnly: _subtitleOnly,
        ageCategories: _ageCategories.toList(growable: false),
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
  }

  Future<void> _save() async {
    final saved = _draft();
    await widget.controller.saveAutomaticSource(saved);
    if (!mounted) {
      return;
    }
    if (widget.state.automaticSourcesError == null) {
      setState(() {
        _loadedFormSignature = _currentFormSignature();
        _lastDirty = false;
      });
    }
  }

  void _toggleEnabled(bool enabled) {
    setState(() {
      _enabled = enabled;
    });
    unawaited(widget.controller.saveAutomaticSource(_draft(enabled: enabled)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = widget.state;
    final isRecommended =
        widget.fixedKind == null && _kind == AutomaticSourceKind.recommended;
    final isAllWorks = _kind == AutomaticSourceKind.allWorks;
    return Card(
      key: const Key('automaticSourcesCard'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAllWorks ? '全部作品自动下载规则' : '热门与推荐来源',
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isAllWorks
                            ? '按发布时间倒序扫描 ASMR.one 全部作品；Top N、页码、筛选和排除规则只作用于当前来源。'
                            : '热门与推荐可独立启停。字幕默认开启，日期等不可靠上游参数在本地按响应字段过滤。',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: const Key('automaticSourceEnabledSwitch'),
                  value: _enabled,
                  onChanged: state.automaticSourcesBusy ? null : _toggleEnabled,
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_isDirty) ...[
              Container(
                key: const Key('automaticSourceUnsavedBanner'),
                margin: const EdgeInsets.only(bottom: 14),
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
                        '当前来源有未保存的更改',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    FilledButton.tonal(
                      key: const Key('automaticSourceQuickSaveButton'),
                      onPressed: state.automaticSourcesBusy ? null : _save,
                      child: const Text('立即保存'),
                    ),
                  ],
                ),
              ),
            ],
            if (widget.fixedKind == null)
              SegmentedButton<AutomaticSourceKind>(
                key: const Key('automaticSourceKindSelector'),
                segments: const [
                  ButtonSegment(
                    value: AutomaticSourceKind.popular,
                    icon: Icon(Icons.local_fire_department_outlined),
                    label: Text('热门来源'),
                  ),
                  ButtonSegment(
                    value: AutomaticSourceKind.recommended,
                    icon: Icon(Icons.auto_awesome_outlined),
                    label: Text('推荐来源'),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (selection) =>
                    _selectKind(selection.single),
                showSelectedIcon: false,
              )
            else
              Container(
                key: const Key('allWorksSourceMode'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.library_music_outlined),
                    SizedBox(width: 10),
                    Expanded(child: Text('全部作品来源无需登录；已存在 Work Root 的作品会自动跳过。')),
                  ],
                ),
              ),
            if (isRecommended) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  state.accountStatus == AccountStatus.authenticated
                      ? '个性化推荐使用当前登录账号的站点推荐标识；若会话失效，仅推荐来源暂停，热门仍可预览。'
                      : '个性化推荐必须登录 ASMR.one。不会使用匿名占位 UUID。',
                ),
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 140,
                  child: TextField(
                    key: const Key('automaticTopNField'),
                    controller: _topNController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Top N',
                    ),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    key: const Key('automaticPageStartField'),
                    controller: _pageStartController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '起始页',
                    ),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    key: const Key('automaticPageEndField'),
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
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('automaticSubtitleSwitch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('仅保留带字幕作品'),
              subtitle: const Text('优先依据网站字幕标记筛选，并在本地再次核对字幕文件。'),
              value: _subtitleOnly,
              onChanged: (value) => setState(() => _subtitleOnly = value),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('年龄分级：'),
                for (final age in const ['general', 'r15', 'adult'])
                  FilterChip(
                    key: Key('ageFilter-$age'),
                    label: Text(_ageLabel(age)),
                    selected: _ageCategories.contains(age),
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _ageCategories = {..._ageCategories, age};
                        } else {
                          _ageCategories = {..._ageCategories}..remove(age);
                        }
                      });
                    },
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
                    key: const Key('releaseFromField'),
                    controller: _releaseFromController,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      labelText: '发布日期从',
                      hintText: 'YYYY-MM-DD',
                      suffixIcon: IconButton(
                        key: const Key('pickReleaseFromDateButton'),
                        tooltip: '选择开始日期',
                        onPressed: () => _pickDate(_releaseFromController),
                        icon: const Icon(Icons.calendar_today_outlined, size: 18),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: TextField(
                    key: const Key('releaseToField'),
                    controller: _releaseToController,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      labelText: '发布日期到',
                      hintText: 'YYYY-MM-DD',
                      suffixIcon: IconButton(
                        key: const Key('pickReleaseToDateButton'),
                        tooltip: '选择结束日期',
                        onPressed: () => _pickDate(_releaseToController),
                        icon: const Icon(Icons.calendar_today_outlined, size: 18),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    key: const Key('circleFilterField'),
                    controller: _circlesController,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '社团（逗号分隔）',
                      helperText: '支持名称或上游 ID',
                    ),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    key: const Key('voiceActorFilterField'),
                    controller: _voiceActorsController,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '声优（逗号分隔）',
                      helperText: '支持名称或上游 ID',
                    ),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    key: const Key('tagFilterField'),
                    controller: _tagsController,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '标签（逗号分隔）',
                      helperText: '支持名称或上游 ID',
                    ),
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: TextField(
                    key: const Key('minRatingField'),
                    controller: _minRatingController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '最低评分',
                      helperText: '0 - 5',
                    ),
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: TextField(
                    key: const Key('minSalesField'),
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
            const SizedBox(height: 20),
            Text(
              '与全局排除规则合并使用，仅保存在当前来源；不会修改全局规则。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            ExclusionRulesEditor(
              rules: _exclusionRules,
              prefix: 'sourceExclusionRule',
              addButtonKey: const Key('addSourceExclusionRuleButton'),
              emptyMessage: '当前来源没有额外文件排除规则。',
              onChanged: (rules) {
                setState(() {
                  _exclusionRules = rules;
                });
              },
            ),
            if (state.automaticSourcesError != null) ...[
              const SizedBox(height: 14),
              Text(
                state.automaticSourcesError!,
                key: const Key('automaticSourcesError'),
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton.icon(
                  key: const Key('saveAutomaticSourceButton'),
                  onPressed: state.automaticSourcesBusy ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('保存来源配置'),
                ),
                OutlinedButton.icon(
                  key: const Key('previewAutomaticSourcesButton'),
                  onPressed: state.automaticPreviewBusy
                      ? null
                      : widget.controller.previewAutomaticSources,
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(state.automaticPreviewBusy ? '正在预览…' : '预览候选'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 12),
            Text('候选预览', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '只读预览，不创建下载任务。预计大小仅在取得可靠远程文件树时显示。',
              style: theme.textTheme.bodySmall,
            ),
            if (state.automaticPreviewError != null) ...[
              const SizedBox(height: 12),
              Text(
                state.automaticPreviewError!,
                key: const Key('automaticPreviewError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            AutomaticCandidatePreview(
              preview: state.automaticPreview,
              sourceKinds: widget.fixedKind == null
                  ? const {
                      AutomaticSourceKind.popular,
                      AutomaticSourceKind.recommended,
                    }
                  : {widget.fixedKind!},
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

class AutomaticCandidatePreview extends StatefulWidget {
  const AutomaticCandidatePreview({
    super.key,
    required this.preview,
    this.sourceKinds,
    this.onOpenWork,
    this.onQuickDownload,
    this.quickDownloadingWorkIds = const <String>{},
  });

  static const int pageSize = 10;

  final AutomaticSourcePreview? preview;
  final Set<AutomaticSourceKind>? sourceKinds;
  final Future<void> Function(String workId)? onOpenWork;
  final Future<void> Function(String workId)? onQuickDownload;
  final Set<String> quickDownloadingWorkIds;

  @override
  State<AutomaticCandidatePreview> createState() =>
      _AutomaticCandidatePreviewState();
}

class _AutomaticCandidatePreviewState extends State<AutomaticCandidatePreview> {
  int _pageIndex = 0;

  @override
  void didUpdateWidget(covariant AutomaticCandidatePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preview != widget.preview) {
      _pageIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.preview;
    if (value == null) {
      return Text(
        '保存来源配置后点击“预览候选”。',
        key: const Key('automaticPreviewEmpty'),
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    final theme = Theme.of(context);
    final sourceKinds = widget.sourceKinds;
    final sources = sourceKinds == null
        ? value.sources
        : value.sources
              .where((source) => sourceKinds.contains(source.kind))
              .toList(growable: false);
    final candidates = sourceKinds == null
        ? value.candidates
        : value.candidates
              .where((candidate) => sourceKinds.contains(candidate.source))
              .toList(growable: false);
    final skipped = sourceKinds == null
        ? value.skipped
        : value.skipped
              .where((item) => sourceKinds.contains(item.candidate.source))
              .toList(growable: false);
    final totalPages = candidates.isEmpty
        ? 1
        : (candidates.length + AutomaticCandidatePreview.pageSize - 1) ~/
              AutomaticCandidatePreview.pageSize;
    final currentPage = _pageIndex.clamp(0, totalPages - 1);
    final startIndex = currentPage * AutomaticCandidatePreview.pageSize;
    final endIndex = math.min(
      startIndex + AutomaticCandidatePreview.pageSize,
      candidates.length,
    );
    final pageCandidates = candidates.isEmpty
        ? const <AutomaticCandidate>[]
        : candidates.sublist(startIndex, endIndex);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final source in sources)
              Chip(
                key: Key(
                  'automaticSourceStatus-'
                  '${source.sourceKey.isEmpty ? source.kind.name : source.sourceKey}',
                ),
                avatar: Icon(
                  source.state == AutomaticSourcePreviewState.ready
                      ? Icons.check_circle_outline
                      : Icons.pause_circle_outline,
                  size: 18,
                ),
                label: Text(
                  '${source.sourceLabel.isEmpty ? automaticSourceLabel(source.kind) : source.sourceLabel}：'
                  '${automaticSourcePreviewStateLabel(source.state)}（${source.candidateCount}）',
                ),
              ),
          ],
        ),
        for (final source in sources)
          if (source.message != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                localizedAutomaticSourceMessage(source),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        const SizedBox(height: 12),
        if (candidates.isEmpty && skipped.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text('当前没有可展示的候选。'),
          )
        else ...[
          for (final candidate in pageCandidates) ...[
            _CandidateCard(
              candidate: candidate,
              onOpenWork: widget.onOpenWork,
              onQuickDownload: widget.onQuickDownload,
              quickDownloading: widget.quickDownloadingWorkIds.contains(
                candidate.workId.toUpperCase(),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (totalPages > 1)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Row(
                children: [
                  Text(
                    '第 ${currentPage + 1} / $totalPages 页 · 共 ${candidates.length} 个作品',
                    key: const Key('automaticPreviewPageInfo'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    key: const Key('automaticPreviewPrevPageButton'),
                    onPressed: currentPage > 0
                        ? () => setState(() => _pageIndex = currentPage - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('上一页'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    key: const Key('automaticPreviewNextPageButton'),
                    onPressed: currentPage + 1 < totalPages
                        ? () => setState(() => _pageIndex = currentPage + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('下一页'),
                  ),
                ],
              ),
            ),
        ],
        if (skipped.isNotEmpty) ...[
          const SizedBox(height: 8),
          Card(
            key: const Key('automaticPreviewSkippedSection'),
            color: theme.colorScheme.surfaceContainerLow,
            child: ExpansionTile(
              key: const Key('automaticPreviewSkippedExpansion'),
              leading: Icon(
                Icons.visibility_off_outlined,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              title: Text('已排除 / 跳过（${skipped.length}）'),
              subtitle: const Text('默认折叠，展开后查看未进入可排队候选的作品和原因。'),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in skipped) ...[
                  _SkippedCandidateCard(skip: item),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({
    required this.candidate,
    this.onOpenWork,
    this.onQuickDownload,
    this.quickDownloading = false,
  });

  final AutomaticCandidate candidate;
  final Future<void> Function(String workId)? onOpenWork;
  final Future<void> Function(String workId)? onQuickDownload;
  final bool quickDownloading;

  Future<void> _showDetails(BuildContext context) {
    final theme = Theme.of(context);
    final sourceLabel = candidate.sourceLabel.isEmpty
        ? automaticSourceLabel(candidate.source)
        : candidate.sourceLabel;
    final sizeLabel = candidate.estimatedSizeBytes == null
        ? '预计下载大小暂不可用'
        : '预计下载大小：${formatByteCount(candidate.estimatedSizeBytes!)}'
              '${candidate.sizeBasis == CandidateSizeBasis.plannedSelection ? '（按实际选择计划）' : ''}';
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${candidate.workId} 详情'),
        content: SizedBox(
          width: 760,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(candidate.title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 14),
                _CandidateDetailRow(label: '来源', value: sourceLabel),
                _CandidateDetailRow(label: '社团', value: candidate.circle),
                _CandidateDetailRow(
                  label: '字幕',
                  value: candidate.hasSubtitle ? '站点标记：有字幕' : '站点标记：无字幕',
                ),
                _CandidateDetailRow(
                  label: '站点信息',
                  value: _metadataLine(candidate),
                ),
                _CandidateDetailRow(label: '下载大小', value: sizeLabel),
                if (candidate.filterReasons.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '未通过来源筛选',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final reason in candidate.filterReasons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        localizedCandidateFilterReason(reason),
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                ],
                if (candidate.excludedFiles.isNotEmpty) ...[
                  const Divider(height: 28),
                  Text(
                    '排除文件（${candidate.excludedFiles.length}）',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  for (final file in candidate.excludedFiles)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        '${file.path}\n命中：${file.matchedRules.map(_displayMatchRule).join('、')}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: Key('closeCandidateDetails-${candidate.workId}'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = switch (candidate.status) {
      AutomaticCandidateStatus.included => theme.colorScheme.primary,
      AutomaticCandidateStatus.filtered ||
      AutomaticCandidateStatus.excluded ||
      AutomaticCandidateStatus.evaluationUnavailable => theme.colorScheme.error,
    };
    final sourceLabel = candidate.sourceLabel.isEmpty
        ? automaticSourceLabel(candidate.source)
        : candidate.sourceLabel;
    final sizeLabel = candidate.estimatedSizeBytes == null
        ? '预计下载大小暂不可用'
        : '预计下载大小：${formatByteCount(candidate.estimatedSizeBytes!)}';
    return Card(
      key: Key(
        'automaticCandidate-'
        '${candidate.sourceKey.isEmpty ? candidate.workId : candidate.sourceKey}',
      ),
      color: theme.colorScheme.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                key: Key('candidateCover-${candidate.workId}'),
                width: 56,
                height: 74,
                child: candidate.coverUrl.isEmpty
                    ? ColoredBox(
                        color: theme.colorScheme.surfaceContainerHigh,
                        child: const Icon(Icons.image_not_supported_outlined),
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
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          candidate.workId,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Chip(
                        label: Text(
                          automaticCandidateStatusLabel(candidate.status),
                        ),
                        labelStyle: TextStyle(color: statusColor),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                    '${candidate.circle} · $sourceLabel · '
                    '${candidate.hasSubtitle ? '有字幕' : '无字幕'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (candidate.filterReasons.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      localizedCandidateFilterReason(
                        candidate.filterReasons.first,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.colorScheme.error,
                        fontSize: theme.textTheme.bodySmall?.fontSize,
                      ),
                    ),
                  ],
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 10,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        sizeLabel,
                        key: Key('candidateSize-${candidate.workId}'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (candidate.excludedFiles.isNotEmpty)
                        Text(
                          '排除 ${candidate.excludedFiles.length} 个文件',
                          key: Key(
                            'candidateExcludedSummary-${candidate.workId}',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      TextButton.icon(
                        key: Key('candidateDetails-${candidate.workId}'),
                        onPressed: () => _showDetails(context),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Icon(Icons.info_outline, size: 16),
                        label: const Text('查看详情'),
                      ),
                      if (onOpenWork != null)
                        TextButton.icon(
                          key: Key('candidateOpenWork-${candidate.workId}'),
                          onPressed: () => onOpenWork!(candidate.workId),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          icon: const Icon(Icons.open_in_new, size: 16),
                          label: const Text('在发现页打开'),
                        ),
                      if (onQuickDownload != null)
                        TextButton.icon(
                          key: Key(
                            'candidateQuickDownload-${candidate.workId}',
                          ),
                          onPressed: quickDownloading
                              ? null
                              : () => onQuickDownload!(candidate.workId),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          icon: quickDownloading
                              ? const SizedBox.square(
                                  dimension: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.download_outlined, size: 16),
                          label: const Text('立即下载'),
                        ),
                    ],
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

class _CandidateDetailRow extends StatelessWidget {
  const _CandidateDetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }
}

class _SkippedCandidateCard extends StatelessWidget {
  const _SkippedCandidateCard({required this.skip});

  final AutomaticCandidateSkip skip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final candidate = skip.candidate;
    return Card(
      key: Key('automaticCandidateSkip-${candidate.workId}'),
      color: theme.colorScheme.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                key: Key('skippedCandidateCover-${candidate.workId}'),
                width: 52,
                height: 68,
                child: candidate.coverUrl.isEmpty
                    ? ColoredBox(
                        color: theme.colorScheme.surfaceContainerHigh,
                        child: const Icon(Icons.image_not_supported_outlined),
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
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        candidate.workId,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Chip(
                        label: Text(automaticCandidateSkipKindLabel(skip.kind)),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        labelStyle: TextStyle(color: theme.colorScheme.error),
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
                    localizedCandidateSkipReason(skip),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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

String _ageLabel(String age) {
  return switch (age) {
    'general' => '全年龄',
    'r15' => 'R15',
    'adult' => '成人',
    _ => age,
  };
}

String _metadataLine(AutomaticCandidate candidate) {
  final values = <String>[
    if (candidate.releaseDate != null) '发布 ${candidate.releaseDate}',
    if (candidate.ageCategory != null) '分级 ${candidate.ageCategory}',
    if (candidate.rating != null) '评分 ${candidate.rating!.toStringAsFixed(2)}',
    if (candidate.downloadCount != null) '销量 ${candidate.downloadCount}',
    if (candidate.tags.isNotEmpty) '标签 ${candidate.tags.join(' / ')}',
    if (candidate.voiceActors.isNotEmpty)
      '声优 ${candidate.voiceActors.join(' / ')}',
  ];
  return values.isEmpty ? '站点未提供更多可用元数据。' : values.join(' · ');
}

String _displayMatchRule(ExclusionRuleMatchView rule) {
  return switch (rule.kind) {
    ExclusionRuleKind.fileExtension => '.${rule.value}',
    ExclusionRuleKind.folderPrefix => '${rule.value}/',
    ExclusionRuleKind.pathContains => '包含「${rule.value}」',
  };
}

String? _nullIfBlank(String value) {
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

List<String> _splitValues(String value) {
  return value
      .split(RegExp(r'[,，\n]'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
}
