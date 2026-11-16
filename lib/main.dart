import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'app/app_controller.dart';
import 'desktop/desktop_integration_coordinator.dart';
import 'desktop/desktop_ports.dart';
import 'desktop/windows_adapters.dart';
import 'logs/rust_log_repository.dart';
import 'app/rust_app_controller.dart';
import 'discovery/discovery_page.dart';
import 'download/automatic_candidate_queue_page.dart';
import 'home/home_page.dart';
import 'rules/automatic_sources_card.dart';
import 'rules/playlist_saved_search_card.dart';
import 'ui/formatters.dart';

const String _uiFontFamily = 'Microsoft YaHei UI';
const List<String> _uiFontFallbacks = <String>[
  'Microsoft YaHei',
  'Segoe UI',
  'Noto Sans CJK SC',
];

ThemeData _buildAppTheme() {
  final base = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF356859),
      brightness: Brightness.light,
    ),
    useMaterial3: true,
    visualDensity: VisualDensity.standard,
    fontFamily: _uiFontFamily,
    fontFamilyFallback: _uiFontFallbacks,
  );
  final textTheme = base.textTheme.copyWith(
    headlineMedium: base.textTheme.headlineMedium?.copyWith(
      fontSize: 30,
      height: 1.25,
      fontWeight: FontWeight.w600,
    ),
    headlineSmall: base.textTheme.headlineSmall?.copyWith(
      fontSize: 27,
      height: 1.25,
      fontWeight: FontWeight.w600,
    ),
    titleLarge: base.textTheme.titleLarge?.copyWith(
      fontSize: 22,
      height: 1.3,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: base.textTheme.titleMedium?.copyWith(
      fontSize: 17,
      height: 1.35,
      fontWeight: FontWeight.w600,
    ),
    titleSmall: base.textTheme.titleSmall?.copyWith(
      fontSize: 15.5,
      height: 1.35,
      fontWeight: FontWeight.w600,
    ),
    bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 17, height: 1.45),
    bodyMedium: base.textTheme.bodyMedium?.copyWith(
      fontSize: 15.5,
      height: 1.45,
    ),
    bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 13.5, height: 1.45),
    labelLarge: base.textTheme.labelLarge?.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
    ),
    labelMedium: base.textTheme.labelMedium?.copyWith(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
    ),
    labelSmall: base.textTheme.labelSmall?.copyWith(
      fontSize: 12.5,
      height: 1.35,
    ),
  );
  return base.copyWith(
    textTheme: textTheme,
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      hintStyle: textTheme.bodyMedium,
      helperStyle: textTheme.bodySmall,
      labelStyle: textTheme.bodyMedium,
      errorStyle: textTheme.bodySmall?.copyWith(color: base.colorScheme.error),
    ),
  );
}

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  final programDirectory = File(Platform.resolvedExecutable).parent.path;
  final notifications = FlutterLocalNotificationsAdapter(
    iconPath:
        '$programDirectory${Platform.pathSeparator}data${Platform.pathSeparator}'
        'flutter_assets${Platform.pathSeparator}assets${Platform.pathSeparator}app_icon.ico',
  );
  final logs = RustLogRepository();
  final controller = RustAppController(
    autoStartPort: NativeApiAutoStartAdapter(),
    notificationPort: notifications,
    logRepository: logs,
  );
  final desktopIntegration = DesktopIntegrationCoordinator(
    window: WindowsWindowAdapter(),
    tray: WindowsTrayAdapter(
      iconPath:
          '$programDirectory${Platform.pathSeparator}data${Platform.pathSeparator}'
          'flutter_assets${Platform.pathSeparator}assets${Platform.pathSeparator}tray_icon.png',
    ),
    notifications: notifications,
    lifecycle: controller,
    logs: logs,
    executablePath: Platform.resolvedExecutable,
    startHidden: args.contains('--autostart'),
  );
  runApp(
    AsmrSyncApp(controller: controller, desktopIntegration: desktopIntegration),
  );
}

class AsmrSyncApp extends StatefulWidget {
  const AsmrSyncApp({
    super.key,
    required this.controller,
    this.desktopIntegration,
  });

  final AppController controller;
  final DesktopIntegrationCoordinator? desktopIntegration;

  @override
  State<AsmrSyncApp> createState() => _AsmrSyncAppState();
}

class _AsmrSyncAppState extends State<AsmrSyncApp> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _initialize();
  }

  Future<void> _initialize() async {
    await widget.controller.initialize();
    await widget.desktopIntegration?.initialize();
  }

  @override
  void didUpdateWidget(covariant AsmrSyncApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _initialize();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ASMR Sync',
      debugShowCheckedModeBanner: false,
      theme: _buildAppTheme(),
      home: _AppHome(controller: widget.controller),
    );
  }
}

class _AppHome extends StatefulWidget {
  const _AppHome({required this.controller});

  final AppController controller;

  @override
  State<_AppHome> createState() => _AppHomeState();
}

class _AppHomeState extends State<_AppHome> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    if (state.startupError != null) {
      return _StartupError(message: state.startupError!);
    }
    if (!state.initialized) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('正在初始化 ASMR Sync…'),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (index) {
              setState(() {
                _selectedIndex = index;
              });
            },
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: Text('首页'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore),
                label: Text('发现'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.download_outlined),
                selectedIcon: Icon(Icons.download),
                label: Text('下载'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.rule_outlined),
                selectedIcon: Icon(Icons.rule),
                label: Text('规则'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: Text('设置'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: switch (_selectedIndex) {
              0 => HomePage(
                controller: widget.controller,
                state: state,
                onOpenDownloads: () {
                  setState(() {
                    _selectedIndex = 2;
                  });
                },
                onOpenDiscover: () {
                  setState(() {
                    _selectedIndex = 1;
                  });
                },
              ),
              1 => DiscoveryPage(controller: widget.controller, state: state),
              2 => AutomaticCandidateQueuePage(
                controller: widget.controller,
                state: state,
              ),
              3 => _RulesPage(controller: widget.controller, state: state),
              4 => _SettingsPage(controller: widget.controller, state: state),
              _ => HomePage(
                controller: widget.controller,
                state: state,
                onOpenDownloads: () {},
                onOpenDiscover: () {},
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '应用无法启动',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  Text(message),
                  const SizedBox(height: 16),
                  const Text('请确认程序目录中的 data 和 temp 文件夹可写后重新启动。'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RulesPage extends StatefulWidget {
  const _RulesPage({required this.controller, required this.state});

  final AppController controller;
  final AppState state;

  @override
  State<_RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<_RulesPage> {
  Future<void> _editRule([ExclusionRuleView? rule]) async {
    final draft = await showDialog<_RuleDraft>(
      context: context,
      builder: (context) => _ExclusionRuleDialog(rule: rule),
    );
    if (draft == null || !mounted) {
      return;
    }
    if (rule == null) {
      await widget.controller.addExclusionRule(
        kind: draft.kind,
        value: draft.value,
      );
    } else {
      await widget.controller.updateExclusionRule(
        id: rule.id,
        kind: draft.kind,
        value: draft.value,
      );
    }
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
              Text('规则', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text('管理适用于自动与手动下载的全局文件排除规则。', style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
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
                                      '全局排除规则',
                                      style: theme.textTheme.titleLarge,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '扩展名按 Windows 大小写不敏感匹配；文件夹前缀只匹配 Work Root 内的相对路径。手动选择时可临时覆盖。',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              FilledButton.icon(
                                key: const Key('addExclusionRuleButton'),
                                onPressed: state.rulesBusy ? null : _editRule,
                                icon: const Icon(Icons.add),
                                label: const Text('新增规则'),
                              ),
                            ],
                          ),
                          if (state.rulesError != null) ...[
                            const SizedBox(height: 14),
                            Text(
                              state.rulesError!,
                              key: const Key('rulesError'),
                              style: TextStyle(
                                color: theme.colorScheme.error,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          if (state.exclusionRules.isEmpty)
                            Container(
                              key: const Key('emptyExclusionRules'),
                              padding: const EdgeInsets.symmetric(vertical: 36),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '尚未配置排除规则，默认选择将包含所有文件。',
                                style: theme.textTheme.bodyMedium,
                              ),
                            )
                          else
                            Card(
                              key: const Key('exclusionRulesList'),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  for (
                                    var index = 0;
                                    index < state.exclusionRules.length;
                                    index++
                                  ) ...<Widget>[
                                    if (index > 0) const Divider(height: 1),
                                    _ExclusionRuleRow(
                                      rule: state.exclusionRules[index],
                                      busy: state.rulesBusy,
                                      onEdit: _editRule,
                                      onDelete:
                                          widget.controller.deleteExclusionRule,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  AutomaticSourcesCard(
                    controller: widget.controller,
                    state: widget.state,
                  ),
                  const SizedBox(height: 24),
                  PlaylistSavedSearchCard(
                    controller: widget.controller,
                    state: widget.state,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ExclusionRuleRow extends StatelessWidget {
  const _ExclusionRuleRow({
    required this.rule,
    required this.busy,
    required this.onEdit,
    required this.onDelete,
  });

  final ExclusionRuleView rule;
  final bool busy;
  final ValueChanged<ExclusionRuleView> onEdit;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final typeLabel = switch (rule.kind) {
      ExclusionRuleKind.fileExtension => '扩展名',
      ExclusionRuleKind.folderPrefix => '文件夹前缀',
    };
    final displayValue = switch (rule.kind) {
      ExclusionRuleKind.fileExtension => '.${rule.value}',
      ExclusionRuleKind.folderPrefix => '${rule.value}/',
    };
    return ListTile(
      key: Key('exclusionRuleRow-${rule.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      leading: Icon(
        rule.kind == ExclusionRuleKind.fileExtension
            ? Icons.description_outlined
            : Icons.folder_off_outlined,
        color: theme.colorScheme.primary,
      ),
      title: Row(
        children: [
          Chip(label: Text(typeLabel), visualDensity: VisualDensity.compact),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              displayValue,
              style: theme.textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      subtitle: Text(
        rule.kind == ExclusionRuleKind.fileExtension
            ? '排除所有使用该扩展名的文件。'
            : '排除该相对文件夹及其所有后代文件。',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('editExclusionRule-${rule.id}'),
            tooltip: '编辑规则',
            onPressed: busy ? null : () => onEdit(rule),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            key: Key('deleteExclusionRule-${rule.id}'),
            tooltip: '删除规则',
            onPressed: busy ? null : () => onDelete(rule.id),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }
}

class _RuleDraft {
  const _RuleDraft({required this.kind, required this.value});

  final ExclusionRuleKind kind;
  final String value;
}

class _ExclusionRuleDialog extends StatefulWidget {
  const _ExclusionRuleDialog({this.rule});

  final ExclusionRuleView? rule;

  @override
  State<_ExclusionRuleDialog> createState() => _ExclusionRuleDialogState();
}

class _ExclusionRuleDialogState extends State<_ExclusionRuleDialog> {
  late final TextEditingController _valueController;
  late ExclusionRuleKind _kind;

  @override
  void initState() {
    super.initState();
    _kind = widget.rule?.kind ?? ExclusionRuleKind.fileExtension;
    _valueController = TextEditingController(
      text: widget.rule == null ? '' : _displayValue(widget.rule!),
    );
  }

  @override
  void dispose() {
    _valueController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.rule == null ? '新增排除规则' : '编辑排除规则'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<ExclusionRuleKind>(
              key: const Key('exclusionRuleTypeField'),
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
            const SizedBox(height: 16),
            TextField(
              key: const Key('exclusionRuleValueField'),
              controller: _valueController,
              autofocus: true,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: '规则值',
                hintText: _kind == ExclusionRuleKind.fileExtension
                    ? '例如 .mp3'
                    : r'例如 特典\CD2',
                helperText: _kind == ExclusionRuleKind.fileExtension
                    ? '可带前导点，保存后会统一为小写扩展名。'
                    : '只允许 Work Root 内相对路径，不接受绝对路径或 ..。',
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
          key: const Key('saveExclusionRuleButton'),
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }

  void _save() {
    final value = _valueController.text.trim();
    if (value.isEmpty) {
      return;
    }
    Navigator.of(context).pop(_RuleDraft(kind: _kind, value: value));
  }
}

String _displayValue(ExclusionRuleView rule) {
  return switch (rule.kind) {
    ExclusionRuleKind.fileExtension => '.${rule.value}',
    ExclusionRuleKind.folderPrefix => '${rule.value}/',
  };
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({required this.controller, required this.state});

  final AppController controller;
  final AppState state;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  late final TextEditingController _accountNameController;
  late final TextEditingController _accountPasswordController;
  late final TextEditingController _libraryRootController;
  late final TextEditingController _finalizeDirectoryController;
  late final TextEditingController _maxConcurrentWorksController;
  late final TextEditingController _filesPerWorkController;
  late final TextEditingController _timeoutSecondsController;
  late final TextEditingController _speedLimitController;
  late final TextEditingController _maxRetriesController;
  late final TextEditingController _automaticScheduleTimeController;
  late final TextEditingController _automaticScheduleTimezoneController;
  late final TextEditingController _automaticScheduleMaxWorksController;
  late final TextEditingController _automaticScheduleMaxGigabytesController;
  late final TextEditingController _logRetentionController;
  late final TextEditingController _logKeywordController;

  @override
  void initState() {
    super.initState();
    _accountNameController = TextEditingController();
    _accountPasswordController = TextEditingController();
    _libraryRootController = TextEditingController(
      text: widget.state.libraryRoot,
    );
    _finalizeDirectoryController = TextEditingController(
      text: widget.state.finalizeDirectory,
    );
    _maxConcurrentWorksController = TextEditingController(
      text: widget.state.maxConcurrentWorks.toString(),
    );
    _filesPerWorkController = TextEditingController(
      text: widget.state.filesPerWork.toString(),
    );
    _timeoutSecondsController = TextEditingController(
      text: widget.state.timeoutSeconds.toString(),
    );
    _speedLimitController = TextEditingController(
      text: widget.state.speedLimitBytesPerSecond.toString(),
    );
    _maxRetriesController = TextEditingController(
      text: widget.state.maxRetries.toString(),
    );
    final schedule = widget.state.automaticScheduleStatus.config;
    _automaticScheduleTimeController = TextEditingController(
      text: schedule.timeOfDay,
    );
    _automaticScheduleTimezoneController = TextEditingController(
      text: schedule.timezone,
    );
    _automaticScheduleMaxWorksController = TextEditingController(
      text: schedule.maxNewWorksPerDay.toString(),
    );
    _automaticScheduleMaxGigabytesController = TextEditingController(
      text: _gigabytesText(schedule.maxDownloadBytesPerDay),
    );
    _logRetentionController = TextEditingController(
      text: widget.state.logRetentionDays.toString(),
    );
    _logKeywordController = TextEditingController(
      text: widget.state.logKeyword,
    );
  }

  @override
  void didUpdateWidget(covariant _SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.accountStatus == AccountStatus.authenticated &&
        oldWidget.state.accountStatus != AccountStatus.authenticated) {
      _accountPasswordController.clear();
    }
    _syncText(_libraryRootController, widget.state.libraryRoot);
    _syncText(_finalizeDirectoryController, widget.state.finalizeDirectory);
    _syncText(
      _maxConcurrentWorksController,
      widget.state.maxConcurrentWorks.toString(),
    );
    _syncText(_filesPerWorkController, widget.state.filesPerWork.toString());
    _syncText(
      _timeoutSecondsController,
      widget.state.timeoutSeconds.toString(),
    );
    _syncText(
      _speedLimitController,
      widget.state.speedLimitBytesPerSecond.toString(),
    );
    _syncText(_maxRetriesController, widget.state.maxRetries.toString());
    final schedule = widget.state.automaticScheduleStatus.config;
    _syncText(_automaticScheduleTimeController, schedule.timeOfDay);
    _syncText(_automaticScheduleTimezoneController, schedule.timezone);
    _syncText(
      _automaticScheduleMaxWorksController,
      schedule.maxNewWorksPerDay.toString(),
    );
    _syncText(
      _automaticScheduleMaxGigabytesController,
      _gigabytesText(schedule.maxDownloadBytesPerDay),
    );
    _syncText(
      _logRetentionController,
      widget.state.logRetentionDays.toString(),
    );
    _syncText(_logKeywordController, widget.state.logKeyword);
  }

  void _syncText(TextEditingController controller, String value) {
    if (controller.text != value) {
      controller.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
  }

  @override
  void dispose() {
    _accountNameController.dispose();
    _accountPasswordController.dispose();
    _libraryRootController.dispose();
    _finalizeDirectoryController.dispose();
    _maxConcurrentWorksController.dispose();
    _filesPerWorkController.dispose();
    _timeoutSecondsController.dispose();
    _speedLimitController.dispose();
    _maxRetriesController.dispose();
    _automaticScheduleTimeController.dispose();
    _automaticScheduleTimezoneController.dispose();
    _automaticScheduleMaxWorksController.dispose();
    _automaticScheduleMaxGigabytesController.dispose();
    _logRetentionController.dispose();
    _logKeywordController.dispose();
    super.dispose();
  }

  Widget _buildAutomaticScheduleSection(
    BuildContext context,
    AppState state,
    ThemeData theme,
  ) {
    final schedule = state.automaticScheduleStatus;
    final config = schedule.config;
    final busy = state.automaticScheduleBusy || state.automaticSyncRunning;
    final nextRun = _formatScheduleTime(
      schedule.nextRunAtEpochSeconds,
      config.timezone,
    );
    final lastRun = schedule.lastRun;
    final lastRunLabel = lastRun == null
        ? '上次自动同步：尚未运行'
        : '${lastRun.trigger == AutomaticSyncTrigger.scheduled ? '定时同步' : '立即同步'} · '
              '${_syncRunStatusLabel(lastRun.status)} · '
              '恢复 ${lastRun.resumedTasks} 个任务，启动 ${lastRun.startedNewWorks} 个新作品'
              '${lastRun.skippedCandidates > 0 ? '，跳过 ${lastRun.skippedCandidates} 个候选' : ''}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('自动同步调度与预算', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              '默认每天 03:00 Asia/Shanghai 运行；预算按上海当地日切分，手动任务不计入。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              key: const Key('automaticScheduleEnabledSwitch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('启用每日自动同步'),
              subtitle: const Text('仅当应用进程运行时触发。'),
              value: config.enabled,
              onChanged: busy
                  ? null
                  : widget.controller.setAutomaticScheduleEnabledDraft,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: 190,
                  child: TextField(
                    key: const Key('automaticScheduleTimeField'),
                    controller: _automaticScheduleTimeController,
                    enabled: !busy,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '每日执行时间',
                      hintText: 'HH:mm',
                    ),
                    onChanged: widget.controller.setAutomaticScheduleTimeDraft,
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    key: const Key('automaticScheduleTimezoneField'),
                    controller: _automaticScheduleTimezoneController,
                    enabled: !busy,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '时区',
                      helperText: '当前支持 Asia/Shanghai、UTC',
                    ),
                    onChanged:
                        widget.controller.setAutomaticScheduleTimezoneDraft,
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: TextField(
                    key: const Key('automaticScheduleMaxWorksField'),
                    controller: _automaticScheduleMaxWorksController,
                    enabled: !busy,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '每日新作品上限',
                      helperText: '默认 5',
                    ),
                    onChanged:
                        widget.controller.setAutomaticScheduleMaxWorksDraft,
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: TextField(
                    key: const Key('automaticScheduleMaxGigabytesField'),
                    controller: _automaticScheduleMaxGigabytesController,
                    enabled: !busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '每日下载上限（GB）',
                      helperText: '默认 20 GB',
                    ),
                    onChanged:
                        widget.controller.setAutomaticScheduleMaxGigabytesDraft,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('saveAutomaticScheduleButton'),
                  onPressed: busy
                      ? null
                      : widget.controller.saveAutomaticSchedule,
                  icon: state.automaticScheduleBusy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('保存调度设置'),
                ),
                OutlinedButton.icon(
                  key: const Key('syncNowButton'),
                  onPressed: busy ? null : widget.controller.syncNow,
                  icon: state.automaticSyncRunning
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync),
                  label: Text(state.automaticSyncRunning ? '正在同步' : '立即同步'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '下次运行：${config.enabled ? nextRun : '已停用'}',
                    key: const Key('automaticScheduleNextRun'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '今日预算：启动 ${schedule.usage.newWorksStarted} / '
                    '${config.maxNewWorksPerDay} 个作品 · 实际下载 '
                    '${formatByteCount(schedule.usage.downloadedBytes)} / '
                    '${formatByteCount(config.maxDownloadBytesPerDay)}',
                    key: const Key('automaticBudgetUsage'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    lastRunLabel,
                    key: lastRun == null
                        ? const Key('automaticLastRunEmpty')
                        : const Key('automaticLastRunSummary'),
                  ),
                  if (lastRun != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      lastRun.message,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (state.automaticScheduleError != null) ...[
              const SizedBox(height: 12),
              Text(
                state.automaticScheduleError!,
                key: const Key('automaticScheduleError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopIntegrationSection(
    BuildContext context,
    AppState state,
    ThemeData theme,
  ) {
    final statusColor = switch (state.autoStartEffectiveState) {
      AutoStartEffectiveState.enabled => theme.colorScheme.primary,
      AutoStartEffectiveState.blocked ||
      AutoStartEffectiveState.unavailable => theme.colorScheme.error,
      _ => theme.colorScheme.onSurfaceVariant,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Windows 后台集成', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              '关闭窗口会隐藏到系统托盘；调度和下载继续运行。请使用托盘菜单中的“退出”真正停止应用。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('autoStartEnabledSwitch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('登录 Windows 后自动启动'),
              subtitle: Text(
                state.autoStartStatusMessage,
                key: const Key('autoStartStatus'),
                style: TextStyle(color: statusColor),
              ),
              value: state.autoStartEnabled,
              onChanged: widget.controller.setAutoStartEnabledDraft,
            ),
            SwitchListTile(
              key: const Key('notificationsEnabledSwitch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('启用 Windows 通知'),
              subtitle: const Text('每日摘要、下载失败、空间不足和登录失效通知；Work 完成不会单独通知。'),
              value: state.notificationsEnabled,
              onChanged: widget.controller.setNotificationsEnabledDraft,
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 220,
              child: TextField(
                key: const Key('logRetentionDaysField'),
                controller: _logRetentionController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '日志保留天数',
                  helperText: '1 到 365 天，默认 30 天',
                ),
                onChanged: (value) {
                  final days = int.tryParse(value);
                  if (days != null) {
                    widget.controller.setLogRetentionDaysDraft(days);
                  }
                },
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('saveDesktopIntegrationButton'),
              onPressed: state.busy ? null : widget.controller.saveSettings,
              icon: const Icon(Icons.save_outlined),
              label: const Text('保存后台与诊断设置'),
            ),
            const SizedBox(height: 12),
            Text(
              '便携版未使用 MSIX 包身份：通知历史查询和撤销受 Windows 限制；应用退出后点击遗留 toast 的拉起行为需人工 smoke。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogsSection(
    BuildContext context,
    AppState state,
    ThemeData theme,
  ) {
    final selectedLevel = state.logLevelFilter?.name ?? 'all';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text('日志与诊断', style: theme.textTheme.titleLarge),
                OutlinedButton.icon(
                  key: const Key('refreshLogsButton'),
                  onPressed: state.logsBusy
                      ? null
                      : widget.controller.refreshLogs,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('刷新'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '日志保存在程序目录 data/logs 的独立 SQLite 中，不会写入 Library Root。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 180,
                  child: DropdownButtonFormField<String>(
                    key: const Key('logLevelFilter'),
                    initialValue: selectedLevel,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '最低级别',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('全部级别')),
                      DropdownMenuItem(value: 'debug', child: Text('调试')),
                      DropdownMenuItem(value: 'info', child: Text('信息')),
                      DropdownMenuItem(value: 'warning', child: Text('警告')),
                      DropdownMenuItem(value: 'error', child: Text('错误')),
                    ],
                    onChanged: (value) {
                      widget.controller.setLogLevelFilterDraft(switch (value) {
                        'debug' => LogLevel.debug,
                        'info' => LogLevel.info,
                        'warning' => LogLevel.warning,
                        'error' => LogLevel.error,
                        _ => null,
                      });
                    },
                  ),
                ),
                SizedBox(
                  width: 280,
                  child: TextField(
                    key: const Key('logKeywordField'),
                    controller: _logKeywordController,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: '关键词、事件或 Work ID',
                    ),
                    onChanged: widget.controller.setLogKeywordDraft,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _PathRow(label: '日志目录', value: state.logsDirectory),
            if (state.logsError != null) ...[
              const SizedBox(height: 12),
              Text(
                state.logsError!,
                key: const Key('logsError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            if (state.logsBusy && state.logs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (state.logs.isEmpty)
              Container(
                key: const Key('logsEmptyState'),
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text('当前保留期内没有符合条件的日志。'),
              )
            else
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    for (var index = 0; index < state.logs.length; index++) ...[
                      if (index > 0) const Divider(height: 1),
                      _LogEntryTile(entry: state.logs[index]),
                    ],
                  ],
                ),
              ),
            if (state.logsNextCursor != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('loadMoreLogsButton'),
                onPressed: state.logsBusy
                    ? null
                    : widget.controller.loadMoreLogs,
                child: const Text('加载更多'),
              ),
            ],
          ],
        ),
      ),
    );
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
              Text('ASMR Sync', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text('便携式 Kikoeru 媒体库自动同步工具', style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('设置', style: theme.textTheme.headlineSmall),
                        const SizedBox(height: 8),
                        Text(
                          '目录设置保存在程序目录的 data 文件夹中，不会在媒体库根目录内写入配置或临时文件。',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 24),
                        Text('媒体库根目录', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('libraryRootField'),
                          controller: _libraryRootController,
                          enabled: !state.busy,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            hintText: r'例如：Z:\Kikoeru\ASMR',
                            helperText: 'Kikoeru 扫描的媒体库目录。',
                          ),
                          onChanged: widget.controller.setLibraryRootDraft,
                        ),
                        const SizedBox(height: 24),
                        Text('网络盘最终目录（可选）', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('finalizeDirectoryField'),
                          controller: _finalizeDirectoryController,
                          enabled: !state.busy,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            hintText: r'例如：Z:\Kikoeru-finalize',
                            helperText: '留空时只能使用已有 Work Root 的 Overlay Download；新 Work/自动同步需要配置 finalize。',
                          ),
                          onChanged:
                              widget.controller.setFinalizeDirectoryDraft,
                        ),
                        const SizedBox(height: 24),
                        Text('下载资源限制', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        Text(
                          '每个文件固定使用单连接。默认同时下载 1 个 Work、每个 Work 并行 2 个文件、重试 3 次且不限速。',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 16,
                          runSpacing: 16,
                          children: [
                            SizedBox(
                              width: 220,
                              child: TextField(
                                key: const Key('maxConcurrentWorksField'),
                                controller: _maxConcurrentWorksController,
                                enabled: !state.busy,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: '同时下载的 Work 数',
                                  helperText: '1 到 8',
                                ),
                                onChanged: widget
                                    .controller
                                    .setMaxConcurrentWorksDraft,
                              ),
                            ),
                            SizedBox(
                              width: 220,
                              child: TextField(
                                key: const Key('filesPerWorkField'),
                                controller: _filesPerWorkController,
                                enabled: !state.busy,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: '每个 Work 并行文件数',
                                  helperText: '1 到 16',
                                ),
                                onChanged:
                                    widget.controller.setFilesPerWorkDraft,
                              ),
                            ),
                            SizedBox(
                              width: 220,
                              child: TextField(
                                key: const Key('downloadTimeoutField'),
                                controller: _timeoutSecondsController,
                                enabled: !state.busy,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: '网络超时（秒）',
                                  helperText: '1 到 3600',
                                ),
                                onChanged:
                                    widget.controller.setTimeoutSecondsDraft,
                              ),
                            ),
                            SizedBox(
                              width: 220,
                              child: TextField(
                                key: const Key('speedLimitField'),
                                controller: _speedLimitController,
                                enabled: !state.busy,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: '限速（字节/秒）',
                                  helperText: '0 表示不限速',
                                ),
                                onChanged: widget
                                    .controller
                                    .setSpeedLimitBytesPerSecondDraft,
                              ),
                            ),
                            SizedBox(
                              width: 220,
                              child: TextField(
                                key: const Key('maxRetriesField'),
                                controller: _maxRetriesController,
                                enabled: !state.busy,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: '最大重试次数',
                                  helperText: '0 到 10',
                                ),
                                onChanged: widget.controller.setMaxRetriesDraft,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 16,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              key: const Key('saveSettingsButton'),
                              onPressed: state.busy
                                  ? null
                                  : widget.controller.saveSettings,
                              icon: state.busy
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.save_outlined),
                              label: const Text('保存设置'),
                            ),
                            if (state.notice != null)
                              Text(
                                state.notice!,
                                style: TextStyle(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                          ],
                        ),
                        if (state.settingsError != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            state.settingsError!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ],
                        const SizedBox(height: 32),
                        const Divider(),
                        const SizedBox(height: 16),
                        _buildAutomaticScheduleSection(context, state, theme),
                        const SizedBox(height: 32),
                        const Divider(),
                        const SizedBox(height: 16),
                        _buildDesktopIntegrationSection(context, state, theme),
                        const SizedBox(height: 32),
                        const Divider(),
                        const SizedBox(height: 16),
                        _buildLogsSection(context, state, theme),
                        const SizedBox(height: 32),
                        const Divider(),
                        const SizedBox(height: 16),
                        Text('应用数据', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        _PathRow(label: '数据目录', value: state.dataDirectory),
                        _PathRow(label: '临时目录', value: state.tempDirectory),
                        _PathRow(
                          label: 'SQLite 数据库',
                          value: state.databasePath,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  SizedBox(
                    width: 320,
                    child: _AccountSection(
                      controller: widget.controller,
                      state: state,
                      nameController: _accountNameController,
                      passwordController: _accountPasswordController,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LogEntryTile extends StatelessWidget {
  const _LogEntryTile({required this.entry});

  final LogEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (entry.level) {
      LogLevel.debug => theme.colorScheme.onSurfaceVariant,
      LogLevel.info => theme.colorScheme.primary,
      LogLevel.warning => Colors.orange.shade800,
      LogLevel.error => theme.colorScheme.error,
    };
    final localTime = entry.occurredAtUtc.toLocal();
    final timestamp =
        '${localTime.year.toString().padLeft(4, '0')}-'
        '${localTime.month.toString().padLeft(2, '0')}-'
        '${localTime.day.toString().padLeft(2, '0')} '
        '${localTime.hour.toString().padLeft(2, '0')}:'
        '${localTime.minute.toString().padLeft(2, '0')}:'
        '${localTime.second.toString().padLeft(2, '0')}';
    final contextParts = [
      if (entry.workId != null) 'Work ${entry.workId}',
      if (entry.taskId != null) 'Task ${entry.taskId}',
    ];
    return Padding(
      key: Key('logEntry-${entry.id}'),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(timestamp, style: theme.textTheme.bodySmall),
              Text(
                _logLevelLabel(entry.level),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(entry.eventCode, style: theme.textTheme.labelMedium),
            ],
          ),
          const SizedBox(height: 4),
          SelectableText(entry.message),
          if (contextParts.isNotEmpty) ...[
            const SizedBox(height: 4),
            SelectableText(
              contextParts.join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _logLevelLabel(LogLevel level) {
  return switch (level) {
    LogLevel.debug => '调试',
    LogLevel.info => '信息',
    LogLevel.warning => '警告',
    LogLevel.error => '错误',
  };
}

String _gigabytesText(int bytes) {
  final gigabytes = bytes / (1024 * 1024 * 1024);
  return gigabytes == gigabytes.roundToDouble()
      ? gigabytes.toStringAsFixed(0)
      : gigabytes.toStringAsFixed(2);
}

String _formatScheduleTime(int? epochSeconds, String timezone) {
  if (epochSeconds == null) {
    return '尚未安排';
  }
  final offsetHours = timezone == 'UTC' ? 0 : 8;
  final local = DateTime.fromMillisecondsSinceEpoch(
    epochSeconds * 1000,
    isUtc: true,
  ).add(Duration(hours: offsetHours));
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)} ($timezone)';
}

String _syncRunStatusLabel(AutomaticSyncRunStatus status) {
  return switch (status) {
    AutomaticSyncRunStatus.completed => '完成',
    AutomaticSyncRunStatus.budgetExhausted => '预算已用尽',
    AutomaticSyncRunStatus.paused => '已暂停',
    AutomaticSyncRunStatus.failed => '失败',
  };
}

class _AccountSection extends StatelessWidget {
  const _AccountSection({
    required this.controller,
    required this.state,
    required this.nameController,
    required this.passwordController,
  });

  final AppController controller;
  final AppState state;
  final TextEditingController nameController;
  final TextEditingController passwordController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authenticated = state.accountStatus == AccountStatus.authenticated;
    final statusLabel = switch (state.accountStatus) {
      AccountStatus.loggedOut => '未登录',
      AccountStatus.authenticated => '已登录',
      AccountStatus.loginExpired => '登录已失效',
    };
    final statusColor = switch (state.accountStatus) {
      AccountStatus.loggedOut => theme.colorScheme.onSurfaceVariant,
      AccountStatus.authenticated => theme.colorScheme.primary,
      AccountStatus.loginExpired => theme.colorScheme.error,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Icon(Icons.account_circle_outlined, color: statusColor),
                Text('ASMR.one 账号', style: theme.textTheme.titleLarge),
                Chip(
                  label: Text(statusLabel),
                  labelStyle: TextStyle(color: statusColor),
                  side: BorderSide(color: statusColor.withValues(alpha: 0.4)),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '登录后可访问推荐和账户来源。密码只用于本次登录，JWT 保存在 Windows 凭据管理器中。',
              style: theme.textTheme.bodyMedium,
            ),
            if (authenticated) ...[
              const SizedBox(height: 20),
              Text(
                '已登录：${state.accountUserName ?? ''}',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const Key('logoutButton'),
                onPressed: state.busy ? null : controller.logout,
                icon: const Icon(Icons.logout),
                label: const Text('退出登录'),
              ),
            ] else ...[
              const SizedBox(height: 20),
              TextField(
                key: const Key('accountNameField'),
                controller: nameController,
                enabled: !state.busy,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '用户名',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('accountPasswordField'),
                controller: passwordController,
                enabled: !state.busy,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '密码',
                ),
                onSubmitted: state.busy ? null : (_) => _submitLogin(context),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('loginButton'),
                onPressed: state.busy ? null : () => _submitLogin(context),
                icon: state.busy
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login),
                label: const Text('登录'),
              ),
            ],
            if (state.accountError != null) ...[
              const SizedBox(height: 16),
              Text(
                state.accountError!,
                key: const Key('accountError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ] else if (state.accountStatus == AccountStatus.loginExpired) ...[
              const SizedBox(height: 16),
              Text(
                '登录已失效，请重新登录。',
                key: const Key('accountError'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _submitLogin(BuildContext context) {
    final name = nameController.text.trim();
    final password = passwordController.text;
    if (name.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请输入 ASMR.one 用户名和密码。')));
      return;
    }
    controller.login(name: name, password: password);
  }
}

class _PathRow extends StatelessWidget {
  const _PathRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SelectableText('$label：$value'),
    );
  }
}
