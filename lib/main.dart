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
  int _selectedIndex = 4;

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
              1 => DiscoveryPage(controller: widget.controller, state: state),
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
  late final TextEditingController _accountNameController;
  late final TextEditingController _accountPasswordController;
  late final TextEditingController _libraryRootController;
  late final TextEditingController _finalizeDirectoryController;
  late final TextEditingController _maxConcurrentWorksController;
  late final TextEditingController _filesPerWorkController;
  late final TextEditingController _timeoutSecondsController;
  late final TextEditingController _speedLimitController;
  late final TextEditingController _maxRetriesController;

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
