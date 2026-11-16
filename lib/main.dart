import 'package:material_ui/material_ui.dart';

import 'app/app_controller.dart';
import 'app/rust_app_controller.dart';
import 'discovery/discovery_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(AsmrSyncApp(controller: RustAppController()));
}

class AsmrSyncApp extends StatefulWidget {
  const AsmrSyncApp({super.key, required this.controller});

  final AppController controller;

  @override
  State<AsmrSyncApp> createState() => _AsmrSyncAppState();
}

class _AsmrSyncAppState extends State<AsmrSyncApp> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    widget.controller.initialize();
  }

  @override
  void didUpdateWidget(covariant AsmrSyncApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      widget.controller.initialize();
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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF356859),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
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
  int _selectedIndex = 1;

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
              1 => DiscoveryPage(
                controller: widget.controller,
                state: state,
              ),
              4 => _SettingsPage(controller: widget.controller, state: state),
              _ => const _PlannedPage(),
            },
          ),
        ],
      ),
    );
  }
}

class _PlannedPage extends StatelessWidget {
  const _PlannedPage();

  @override
  Widget build(BuildContext context) {
    return const Center(child: Text('此功能将在后续任务中提供。'));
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

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({required this.controller, required this.state});

  final AppController controller;
  final AppState state;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  late final TextEditingController _libraryRootController;
  late final TextEditingController _finalizeDirectoryController;

  @override
  void initState() {
    super.initState();
    _libraryRootController = TextEditingController(
      text: widget.state.libraryRoot,
    );
    _finalizeDirectoryController = TextEditingController(
      text: widget.state.finalizeDirectory,
    );
  }

  @override
  void didUpdateWidget(covariant _SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncText(_libraryRootController, widget.state.libraryRoot);
    _syncText(_finalizeDirectoryController, widget.state.finalizeDirectory);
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
    _libraryRootController.dispose();
    _finalizeDirectoryController.dispose();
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
                  Text('网络盘最终目录', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('finalizeDirectoryField'),
                    controller: _finalizeDirectoryController,
                    enabled: !state.busy,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: r'例如：Z:\Kikoeru-finalize',
                      helperText: '必须与媒体库根目录位于同一磁盘卷，并且不能位于媒体库根目录内部。',
                    ),
                    onChanged: widget.controller.setFinalizeDirectoryDraft,
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      FilledButton.icon(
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
                      const SizedBox(width: 16),
                      if (state.notice != null)
                        Text(
                          state.notice!,
                          style: TextStyle(color: theme.colorScheme.primary),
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
                  Text('应用数据', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  _PathRow(label: '数据目录', value: state.dataDirectory),
                  _PathRow(label: '临时目录', value: state.tempDirectory),
                  _PathRow(label: 'SQLite 数据库', value: state.databasePath),
                ],
              ),
            ),
          ),
        ),
      ],
    );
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
