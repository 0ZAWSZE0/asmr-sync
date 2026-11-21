import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';

class ExclusionRulesEditor extends StatelessWidget {
  const ExclusionRulesEditor({
    super.key,
    required this.rules,
    required this.onChanged,
    this.prefix = 'sourceRule',
    this.emptyMessage = '当前没有额外文件排除规则。',
    this.addButtonKey,
  });

  final List<ExclusionRuleInputView> rules;
  final ValueChanged<List<ExclusionRuleInputView>> onChanged;
  final String prefix;
  final String emptyMessage;
  final Key? addButtonKey;

  Future<void> _addRule(BuildContext context) async {
    final draft = await showDialog<_ExclusionRuleDraft>(
      context: context,
      builder: (context) => _ExclusionRuleDialog(prefix: prefix),
    );
    if (draft == null) {
      return;
    }
    onChanged([
      ...rules,
      ExclusionRuleInputView(kind: draft.kind, value: draft.value),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('来源级排除规则', style: theme.textTheme.titleSmall)),
            OutlinedButton.icon(
              key: addButtonKey ?? Key('${prefix}AddButton'),
              onPressed: () => _addRule(context),
              icon: const Icon(Icons.add),
              label: const Text('新增规则'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (rules.isEmpty)
          Text(
            emptyMessage,
            key: Key('${prefix}Empty'),
            style: theme.textTheme.bodySmall,
          )
        else
          Wrap(
            key: Key('${prefix}Rules'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var index = 0; index < rules.length; index++)
                InputChip(
                  key: Key('${prefix}Chip-$index'),
                  label: Text(_displayRule(rules[index])),
                  onDeleted: () {
                    onChanged([
                      for (var current = 0; current < rules.length; current++)
                        if (current != index) rules[current],
                    ]);
                  },
                ),
            ],
          ),
      ],
    );
  }
}

Future<List<ExclusionRuleInputView>?> showExclusionRulesDialog(
  BuildContext context, {
  required List<ExclusionRuleInputView> rules,
  String prefix = 'playlistSourceRule',
}) {
  var draft = List<ExclusionRuleInputView>.of(rules);
  return showDialog<List<ExclusionRuleInputView>>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('来源级排除规则'),
      content: SizedBox(
        width: 520,
        child: StatefulBuilder(
          builder: (context, setDialogState) => ExclusionRulesEditor(
            rules: draft,
            prefix: prefix,
            onChanged: (value) => setDialogState(() => draft = value),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: Key('${prefix}DialogSaveButton'),
          onPressed: () => Navigator.of(context).pop(draft),
          child: const Text('保存规则'),
        ),
      ],
    ),
  );
}

String _displayRule(ExclusionRuleInputView rule) {
  return switch (rule.kind) {
    ExclusionRuleKind.fileExtension => '.${rule.value}',
    ExclusionRuleKind.folderPrefix => '${rule.value}/',
    ExclusionRuleKind.pathContains => '包含「${rule.value}」',
  };
}

class _ExclusionRuleDraft {
  const _ExclusionRuleDraft({required this.kind, required this.value});

  final ExclusionRuleKind kind;
  final String value;
}

class _ExclusionRuleDialog extends StatefulWidget {
  const _ExclusionRuleDialog({required this.prefix});

  final String prefix;

  @override
  State<_ExclusionRuleDialog> createState() => _ExclusionRuleDialogState();
}

class _ExclusionRuleDialogState extends State<_ExclusionRuleDialog> {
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
          children: [
            DropdownButtonFormField<ExclusionRuleKind>(
              key: Key('${widget.prefix}TypeField'),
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
                DropdownMenuItem(
                  value: ExclusionRuleKind.pathContains,
                  child: Text('名称/路径包含'),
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
              key: Key('${widget.prefix}ValueField'),
              controller: _valueController,
              autofocus: true,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: '规则值',
                hintText: switch (_kind) {
                  ExclusionRuleKind.fileExtension => '例如 .mp3',
                  ExclusionRuleKind.folderPrefix => r'例如 特典\CD2',
                  ExclusionRuleKind.pathContains => '例如 SEなし、特典、台本',
                },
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
          key: Key('${widget.prefix}SaveButton'),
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
    Navigator.of(context).pop(_ExclusionRuleDraft(kind: _kind, value: value));
  }
}
