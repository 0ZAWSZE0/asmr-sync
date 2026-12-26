import 'package:material_ui/material_ui.dart';

import '../ui/formatters.dart';
import 'app_update_controller.dart';
import 'app_updater.dart';
import 'app_version.dart';

class UpdateSection extends StatefulWidget {
  const UpdateSection({super.key, this.updateController});

  final AppUpdateController? updateController;

  @override
  State<UpdateSection> createState() => _UpdateSectionState();
}

class _UpdateSectionState extends State<UpdateSection> {
  late final TextEditingController _tokenController;
  String? _tokenNotice;

  @override
  void initState() {
    super.initState();
    _tokenController = TextEditingController();
    widget.updateController?.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant UpdateSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.updateController != widget.updateController) {
      oldWidget.updateController?.removeListener(_onChanged);
      widget.updateController?.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.updateController?.removeListener(_onChanged);
    _tokenController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _saveToken(AppUpdateController controller) async {
    final value = _tokenController.text.trim();
    if (value.isEmpty) {
      return;
    }
    await controller.saveGitHubToken(value);
    if (!mounted) {
      return;
    }
    _tokenController.clear();
    setState(() {
      _tokenNotice = 'Token 已保存到 data/update_preferences.json。';
    });
  }

  Future<void> _clearToken(AppUpdateController controller) async {
    await controller.clearGitHubToken();
    if (!mounted) {
      return;
    }
    _tokenController.clear();
    setState(() {
      _tokenNotice = '已清除本地保存的 GitHub Token。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = widget.updateController;
    final state = controller?.state ?? const AppUpdateState();
    final release = state.latestRelease;
    final statusLabel = _statusLabel(state.status);
    final statusColor = _statusColor(theme, state.status);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    Icon(
                      Icons.system_update_alt_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    Text('版本与更新', style: theme.textTheme.titleLarge),
                    Chip(
                      key: const Key('updateStatusChip'),
                      label: Text(statusLabel),
                      labelStyle: TextStyle(color: statusColor),
                      side: BorderSide(
                        color: statusColor.withValues(alpha: 0.4),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    Text(
                      '当前版本：v${state.currentVersion}',
                      key: const Key('currentAppVersionText'),
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      '更新源：${state.repository}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                if (state.lastCheckedAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    '上次检查：${_formatLocalDateTime(state.lastCheckedAt!)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('checkUpdatesButton'),
                      onPressed: controller == null || state.isBusy
                          ? null
                          : () => controller.checkForUpdates(),
                      icon: state.status == AppUpdateStatus.checking
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                      label: Text(
                        state.status == AppUpdateStatus.checking
                            ? '正在检查…'
                            : '检查更新',
                      ),
                    ),
                    if (release != null && release.htmlUrl.isNotEmpty)
                      OutlinedButton.icon(
                        key: const Key('openReleasePageButton'),
                        onPressed: controller?.openReleasePage,
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('在浏览器查看发布页'),
                      ),
                  ],
                ),
                if (state.status == AppUpdateStatus.error &&
                    state.errorMessage != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    state.errorMessage!,
                    key: const Key('updateErrorText'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                if (state.status == AppUpdateStatus.upToDate &&
                    release != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    '当前已是最新版本（v${state.currentVersion}）。',
                    key: const Key('updateUpToDateText'),
                    style: TextStyle(color: theme.colorScheme.primary),
                  ),
                ],
                if (controller == null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '当前运行模式未启用在线更新服务。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (release != null && state.hasAvailableUpdate) ...[
                  const SizedBox(height: 18),
                  const Divider(),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '发现新版本：v${release.version}',
                        key: const Key('availableUpdateVersionText'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      if (release.publishedAt != null)
                        Text(
                          '发布时间：${_formatLocalDateTime(release.publishedAt!)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (release.assetSizeBytes > 0)
                        Text(
                          '安装包大小：${formatByteCount(release.assetSizeBytes)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  if (release.releaseNotes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 200),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant,
                        ),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          release.releaseNotes,
                          key: const Key('updateReleaseNotesText'),
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ),
                  ],
                  if (state.status == AppUpdateStatus.downloading ||
                      state.status == AppUpdateStatus.verifying ||
                      state.status == AppUpdateStatus.extracting) ...[
                    const SizedBox(height: 14),
                    LinearProgressIndicator(
                      key: const Key('updateProgressBar'),
                      value: state.status == AppUpdateStatus.downloading
                          ? state.downloadProgress
                          : null,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      switch (state.status) {
                        AppUpdateStatus.downloading =>
                          state.totalBytes > 0
                              ? '正在下载更新包：${formatByteCount(state.downloadedBytes)} / ${formatByteCount(state.totalBytes)}'
                              : '正在下载更新包：${formatByteCount(state.downloadedBytes)}',
                        AppUpdateStatus.verifying => '正在校验 SHA-256…',
                        AppUpdateStatus.extracting => '正在解压并验证更新包…',
                        _ => '',
                      },
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (state.status == AppUpdateStatus.available) ...[
                        FilledButton.icon(
                          key: const Key('downloadUpdateButton'),
                          onPressed: controller == null || state.isBusy
                              ? null
                              : controller.downloadAndStageUpdate,
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('下载并准备更新'),
                        ),
                        if (state.isCurrentUpdateSkipped) ...[
                          const Chip(
                            key: Key('updateSkippedChip'),
                            label: Text('已跳过此版本'),
                            visualDensity: VisualDensity.compact,
                          ),
                          OutlinedButton(
                            key: const Key('unskipUpdateButton'),
                            onPressed: controller == null || state.isBusy
                                ? null
                                : controller.clearSkippedVersion,
                            child: const Text('取消跳过'),
                          ),
                        ] else
                          OutlinedButton(
                            key: const Key('skipUpdateInSettingsButton'),
                            onPressed: controller == null || state.isBusy
                                ? null
                                : controller.skipAvailableVersion,
                            child: const Text('跳过此版本'),
                          ),
                      ],
                      if (state.status == AppUpdateStatus.downloading)
                        OutlinedButton.icon(
                          key: const Key('cancelUpdateDownloadButton'),
                          onPressed: controller?.cancelUpdateDownload,
                          icon: const Icon(Icons.close),
                          label: const Text('取消下载'),
                        ),
                      if (state.status == AppUpdateStatus.readyToInstall)
                        FilledButton.icon(
                          key: const Key('installUpdateButton'),
                          onPressed: controller == null || state.isBusy
                              ? null
                              : controller.installStagedUpdate,
                          icon: const Icon(Icons.restart_alt),
                          label: const Text('立即重启并安装'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '安装更新时会自动保留 data/ 中的数据库、日志、偏好设置以及 temp/ 中的下载暂存。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('更新偏好', style: theme.textTheme.titleLarge),
                const SizedBox(height: 6),
                SwitchListTile(
                  key: const Key('autoCheckUpdatesSwitch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启动时自动检查更新'),
                  subtitle: const Text('在后台静默检查 GitHub Releases；网络异常不会打断使用。'),
                  value: state.autoCheckOnStartup,
                  onChanged: controller == null
                      ? null
                      : (value) {
                          controller.setAutoCheckOnStartup(value);
                        },
                ),
                const SizedBox(height: 12),
                const Divider(),
                ExpansionTile(
                  key: const Key('advancedUpdateTokenExpansion'),
                  initiallyExpanded: state.hasGitHubToken,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 6, bottom: 4),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  title: Text(
                    '高级配置：私有仓库 GitHub Token（可选）',
                    style: theme.textTheme.titleMedium,
                  ),
                  subtitle: Text(
                    state.hasGitHubToken ? '已配置 Token' : '公开仓库无需配置；展开后可填入只读 Token。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: state.hasGitHubToken
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  children: [
                    Text(
                      '仅当更新源仓库 $kDefaultUpdateRepository 为私有仓库时需要填写具有只读 Contents/Release 权限的 GitHub Token。Token 仅保存在本地 data/update_preferences.json，不会写入日志。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 340,
                          child: TextField(
                            key: const Key('updateGithubTokenField'),
                            controller: _tokenController,
                            enabled: controller != null && !state.isBusy,
                            obscureText: true,
                            enableSuggestions: false,
                            autocorrect: false,
                            decoration: InputDecoration(
                              border: const OutlineInputBorder(),
                              labelText: 'GitHub Token',
                              hintText: state.hasGitHubToken
                                  ? '输入新 Token 以覆盖现有配置'
                                  : 'github_pat_... 或 ghp_...',
                            ),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          key: const Key('saveUpdateTokenButton'),
                          onPressed: controller == null || state.isBusy
                              ? null
                              : () => _saveToken(controller),
                          icon: const Icon(Icons.key_outlined),
                          label: const Text('保存 Token'),
                        ),
                        if (state.hasGitHubToken)
                          OutlinedButton.icon(
                            key: const Key('clearUpdateTokenButton'),
                            onPressed: controller == null || state.isBusy
                                ? null
                                : () => _clearToken(controller),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('清除 Token'),
                          ),
                      ],
                    ),
                    if (_tokenNotice != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _tokenNotice!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String _statusLabel(AppUpdateStatus status) {
  return switch (status) {
    AppUpdateStatus.idle => '未检查',
    AppUpdateStatus.checking => '检查中',
    AppUpdateStatus.upToDate => '已是最新',
    AppUpdateStatus.available => '有新版本',
    AppUpdateStatus.downloading => '下载中',
    AppUpdateStatus.verifying => '校验中',
    AppUpdateStatus.extracting => '解压中',
    AppUpdateStatus.readyToInstall => '待安装',
    AppUpdateStatus.installing => '正在启动安装',
    AppUpdateStatus.error => '检查/更新失败',
  };
}

Color _statusColor(ThemeData theme, AppUpdateStatus status) {
  return switch (status) {
    AppUpdateStatus.upToDate ||
    AppUpdateStatus.readyToInstall => theme.colorScheme.primary,
    AppUpdateStatus.available ||
    AppUpdateStatus.downloading ||
    AppUpdateStatus.verifying ||
    AppUpdateStatus.extracting ||
    AppUpdateStatus.installing => theme.colorScheme.tertiary,
    AppUpdateStatus.error => theme.colorScheme.error,
    AppUpdateStatus.idle ||
    AppUpdateStatus.checking => theme.colorScheme.onSurfaceVariant,
  };
}

String _formatLocalDateTime(DateTime utcTime) {
  final local = utcTime.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}
