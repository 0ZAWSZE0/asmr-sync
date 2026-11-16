import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';

class AutomaticSourcesCard extends StatefulWidget {
  const AutomaticSourcesCard({
    super.key,
    required this.controller,
    required this.state,
  });

  final AppController controller;
  final AppState state;

  @override
  State<AutomaticSourcesCard> createState() => _AutomaticSourcesCardState();
}

class _AutomaticSourcesCardState extends State<AutomaticSourcesCard> {
  AutomaticSourceKind _kind = AutomaticSourceKind.popular;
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

  @override
  void initState() {
    super.initState();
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
  }

  @override
  void didUpdateWidget(covariant AutomaticSourcesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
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
          subtitleOnly: true,
        );
  }

  String _signature(AutomaticSourceConfig config) {
    return [
      config.enabled,
      config.topN,
      config.pageStart,
      config.pageEnd,
      config.subtitleOnly,
      config.ageCategories.join('|'),
      config.releaseFrom,
      config.releaseTo,
      config.circles.join('|'),
      config.voiceActors.join('|'),
      config.tags.join('|'),
      config.minRating,
      config.minSales,
      for (final rule in config.exclusionRules) '${rule.kind}:${rule.value}',
    ].join(';');
  }

  void _loadSelectedSource() {
    final config = _configFor(_kind);
    _topNController.text = config.topN.toString();
    _pageStartController.text = config.pageStart.toString();
    _pageEndController.text = config.pageEnd.toString();
    _releaseFromController.text = config.releaseFrom ?? '';
    _releaseToController.text = config.releaseTo ?? '';
    _circlesController.text = config.circles.join(', ');
    _voiceActorsController.text = config.voiceActors.join(', ');
    _tagsController.text = config.tags.join(', ');
    _minRatingController.text = config.minRating?.toString() ?? '';
    _minSalesController.text = config.minSales?.toString() ?? '';
    _ageCategories = config.ageCategories.toSet();
    _exclusionRules = List<ExclusionRuleInputView>.of(config.exclusionRules);
    _enabled = config.enabled;
    _subtitleOnly = config.subtitleOnly;
    _loadedSignature = _signature(config);
  }

  void _selectKind(AutomaticSourceKind kind) {
    if (_kind == kind) {
      return;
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
    );
  }

  Future<void> _save() async {
    await widget.controller.saveAutomaticSource(_draft());
  }

  void _toggleEnabled(bool enabled) {
    setState(() {
      _enabled = enabled;
    });
    unawaited(widget.controller.saveAutomaticSource(_draft(enabled: enabled)));
  }

  Future<void> _addExclusionRule() async {
    final draft = await showDialog<_SourceRuleDraft>(
      context: context,
      builder: (context) => const _SourceExclusionRuleDialog(),
    );
    if (draft == null || !mounted) {
      return;
    }
    setState(() {
      _exclusionRules = [
        ..._exclusionRules,
        ExclusionRuleInputView(kind: draft.kind, value: draft.value),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = widget.state;
    final isRecommended = _kind == AutomaticSourceKind.recommended;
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
                      Text('热门与推荐来源', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        '热门与推荐可独立启停。字幕默认开启，日期等不可靠上游参数在本地按响应字段过滤。',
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
              onSelectionChanged: (selection) => _selectKind(selection.single),
              showSelectedIcon: false,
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
              subtitle: const Text('使用站点 has_subtitle 标记；本地会再次校验。'),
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
                    key: const Key('releaseToField'),
                    controller: _releaseToController,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '发布日期到',
                      hintText: 'YYYY-MM-DD',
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
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('来源级排除规则', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        '与全局排除规则合并使用，仅保存在当前来源；不会修改全局规则。',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('addSourceExclusionRuleButton'),
                  onPressed: _addExclusionRule,
                  icon: const Icon(Icons.add),
                  label: const Text('新增来源规则'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_exclusionRules.isEmpty)
              Text(
                '当前来源没有额外文件排除规则。',
                key: const Key('emptySourceExclusionRules'),
                style: theme.textTheme.bodySmall,
              )
            else
              Wrap(
                key: const Key('sourceExclusionRules'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var index = 0; index < _exclusionRules.length; index++)
                    InputChip(
                      label: Text(_displayInputRule(_exclusionRules[index])),
                      onDeleted: () {
                        setState(() {
                          _exclusionRules = [
                            for (
                              var current = 0;
                              current < _exclusionRules.length;
                              current++
                            )
                              if (current != index) _exclusionRules[current],
                          ];
                        });
                      },
                    ),
                ],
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
              sourceKinds: const {
                AutomaticSourceKind.popular,
                AutomaticSourceKind.recommended,
              },
            ),
          ],
        ),
      ),
    );
  }
}

class AutomaticCandidatePreview extends StatelessWidget {
  const AutomaticCandidatePreview({
    super.key,
    required this.preview,
    this.sourceKinds,
  });

  final AutomaticSourcePreview? preview;
  final Set<AutomaticSourceKind>? sourceKinds;

  @override
  Widget build(BuildContext context) {
    final value = preview;
    if (value == null) {
      return Text(
        '保存来源配置后点击“预览候选”。',
        key: const Key('automaticPreviewEmpty'),
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    final theme = Theme.of(context);
    final sources = sourceKinds == null
        ? value.sources
        : value.sources
              .where((source) => sourceKinds!.contains(source.kind))
              .toList(growable: false);
    final candidates = sourceKinds == null
        ? value.candidates
        : value.candidates
              .where((candidate) => sourceKinds!.contains(candidate.source))
              .toList(growable: false);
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
                  '${source.sourceLabel.isEmpty ? _sourceLabel(source.kind) : source.sourceLabel}：'
                  '${_previewStateLabel(source.state)}（${source.candidateCount}）',
                ),
              ),
          ],
        ),
        for (final source in sources)
          if (source.message != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                source.message!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        const SizedBox(height: 12),
        if (candidates.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text('当前没有可展示的候选。'),
          )
        else
          for (final candidate in candidates) ...[
            _CandidateCard(candidate: candidate),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({required this.candidate});

  final AutomaticCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = switch (candidate.status) {
      AutomaticCandidateStatus.included => theme.colorScheme.primary,
      AutomaticCandidateStatus.filtered ||
      AutomaticCandidateStatus.excluded ||
      AutomaticCandidateStatus.evaluationUnavailable => theme.colorScheme.error,
    };
    return Card(
      key: Key(
        'automaticCandidate-'
        '${candidate.sourceKey.isEmpty ? candidate.workId : candidate.sourceKey}',
      ),
      color: theme.colorScheme.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 72,
                height: 96,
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
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          candidate.workId,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Chip(
                        label: Text(_candidateStatusLabel(candidate.status)),
                        labelStyle: TextStyle(color: statusColor),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  Text(candidate.title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(candidate.circle),
                      Chip(
                        label: Text(
                          candidate.sourceLabel.isEmpty
                              ? _sourceLabel(candidate.source)
                              : candidate.sourceLabel,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      Chip(
                        label: Text(
                          candidate.hasSubtitle ? '站点标记：有字幕' : '站点标记：无字幕',
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _metadataLine(candidate),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    candidate.estimatedSizeBytes == null
                        ? '大小未知（候选列表无可靠大小）'
                        : '预计大小：${_formatBytes(candidate.estimatedSizeBytes!)}'
                              '（远程文件树总计，未扣除排除项）',
                    key: Key('candidateSize-${candidate.workId}'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final reason in candidate.filterReasons)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        reason.message,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  if (candidate.excludedFiles.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '命中的来源/全局排除规则：',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    for (final file in candidate.excludedFiles)
                      Text(
                        '${file.path}  ←  '
                        '${file.matchedRules.map(_displayMatchRule).join('、')}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceRuleDraft {
  const _SourceRuleDraft({required this.kind, required this.value});

  final ExclusionRuleKind kind;
  final String value;
}

class _SourceExclusionRuleDialog extends StatefulWidget {
  const _SourceExclusionRuleDialog();

  @override
  State<_SourceExclusionRuleDialog> createState() =>
      _SourceExclusionRuleDialogState();
}

class _SourceExclusionRuleDialogState
    extends State<_SourceExclusionRuleDialog> {
  final TextEditingController _valueController = TextEditingController();
  ExclusionRuleKind _kind = ExclusionRuleKind.fileExtension;

  @override
  void dispose() {
    _valueController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新增来源级排除规则'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<ExclusionRuleKind>(
              key: const Key('sourceRuleTypeField'),
              initialValue: _kind,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: '规则类型',
              ),
              items: const [
                DropdownMenuItem(
                  value: ExclusionRuleKind.fileExtension,
                  child: Text('扩展名'),
                ),
                DropdownMenuItem(
                  value: ExclusionRuleKind.folderPrefix,
                  child: Text('文件夹前缀'),
                ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _kind = value);
                }
              },
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('sourceRuleValueField'),
              controller: _valueController,
              autofocus: true,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: '规则值',
                hintText: _kind == ExclusionRuleKind.fileExtension
                    ? '例如 .mp3'
                    : r'例如 特典\CD2',
              ),
              onSubmitted: (_) => _save(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('saveSourceRuleButton'),
          onPressed: _save,
          child: const Text('添加'),
        ),
      ],
    );
  }

  void _save() {
    final value = _valueController.text.trim();
    if (value.isEmpty) {
      return;
    }
    Navigator.of(context).pop(_SourceRuleDraft(kind: _kind, value: value));
  }
}

String _sourceLabel(AutomaticSourceKind kind) {
  return switch (kind) {
    AutomaticSourceKind.popular => '热门',
    AutomaticSourceKind.recommended => '推荐',
    AutomaticSourceKind.playlist => '播放列表',
    AutomaticSourceKind.savedSearch => '保存搜索',
  };
}

String _previewStateLabel(AutomaticSourcePreviewState state) {
  return switch (state) {
    AutomaticSourcePreviewState.disabled => '已禁用',
    AutomaticSourcePreviewState.ready => '可用',
    AutomaticSourcePreviewState.loginRequired => '需要登录',
    AutomaticSourcePreviewState.unavailable => '暂不可用',
  };
}

String _candidateStatusLabel(AutomaticCandidateStatus status) {
  return switch (status) {
    AutomaticCandidateStatus.included => '匹配',
    AutomaticCandidateStatus.filtered => '已过滤',
    AutomaticCandidateStatus.excluded => '已排除',
    AutomaticCandidateStatus.evaluationUnavailable => '排除未判断',
  };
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

String _formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  final units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }
  return '${value.toStringAsFixed(value >= 10 ? 1 : 2)} ${units[unitIndex]}';
}

String _displayInputRule(ExclusionRuleInputView rule) {
  return switch (rule.kind) {
    ExclusionRuleKind.fileExtension => '.${rule.value}',
    ExclusionRuleKind.folderPrefix => '${rule.value}/',
  };
}

String _displayMatchRule(ExclusionRuleMatchView rule) {
  return switch (rule.kind) {
    ExclusionRuleKind.fileExtension => '.${rule.value}',
    ExclusionRuleKind.folderPrefix => '${rule.value}/',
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
