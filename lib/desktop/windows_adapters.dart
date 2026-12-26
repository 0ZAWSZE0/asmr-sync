// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as fln;
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:window_manager/window_manager.dart' as window_manager;

import 'desktop_ports.dart';

class WindowsWindowAdapter implements WindowPort {
  window_manager.Window? _window;
  window_manager.ListenerId? _listenerId;
  Future<void> Function()? _onCloseRequested;
  bool _allowClose = false;

  @override
  Future<void> initialize({
    required Future<void> Function() onCloseRequested,
  }) async {
    final window = window_manager.WindowManager.instance.getCurrent();
    if (window == null) {
      throw StateError('无法获取当前 Flutter 窗口，无法启用托盘关闭行为。');
    }
    _window = window;
    _onCloseRequested = onCloseRequested;
    _listenerId = window.addListener((event) async {
      if (event is! window_manager.WindowCloseRequestedEvent) {
        return;
      }
      if (_allowClose) {
        return;
      }
      event.request.cancel();
      await _onCloseRequested?.call();
    });
  }

  @override
  Future<void> hide() async {
    _window?.hide();
  }

  @override
  Future<void> showAndFocus() async {
    final window = _window;
    if (window == null) {
      return;
    }
    window.show();
    if (window.isMinimized) {
      window.restore();
    }
    window.focus();
  }

  @override
  Future<void> close() async {
    final window = _window;
    if (window == null) {
      return;
    }
    _allowClose = true;
    if (!window.close()) {
      throw StateError('无法请求关闭应用窗口。');
    }
  }

  @override
  Future<void> dispose() async {
    final window = _window;
    final listenerId = _listenerId;
    if (window != null && listenerId != null) {
      window.removeListener(listenerId);
    }
    _listenerId = null;
    _window = null;
  }
}

class WindowsTrayAdapter implements TrayPort {
  WindowsTrayAdapter({required this.iconPath});

  final String iconPath;
  final StreamController<TrayCommand> _commands =
      StreamController<TrayCommand>.broadcast();
  tray.TrayIcon? _trayIcon;
  nativeapi.Image? _icon;
  tray.Menu? _menu;
  final List<tray.MenuItem> _menuItems = <tray.MenuItem>[];
  final List<tray.ListenerId> _menuListeners = <tray.ListenerId>[];
  tray.ListenerId? _trayListenerId;

  @override
  Stream<TrayCommand> get commands => _commands.stream;

  @override
  Future<void> initialize() async {
    if (!tray.TrayManager.instance.isSupported()) {
      throw StateError('当前 Windows 环境不支持系统托盘。');
    }
    final trayIcon = tray.TrayIcon.createWithIdentifier('asmr-sync-tray');
    if (trayIcon == null) {
      throw StateError('无法创建系统托盘图标。');
    }
    final icon = nativeapi.Image.fromFile(iconPath);
    if (icon == null) {
      trayIcon.dispose();
      throw StateError('无法加载托盘图标：$iconPath');
    }
    _trayIcon = trayIcon;
    _icon = icon;
    trayIcon.icon = icon;
    trayIcon.setTooltip('ASMR Sync');
    _trayListenerId = trayIcon.addListener((event) {
      if (event is tray.TrayIconClickedEvent ||
          event is tray.TrayIconDoubleClickedEvent) {
        _emit(TrayCommand.open);
      }
    });

    final menu = tray.Menu.create();
    if (menu == null) {
      await dispose();
      throw StateError('无法创建系统托盘菜单。');
    }
    _menu = menu;
    _addCommandItem(menu, '打开 ASMR Sync', TrayCommand.open);
    _addCommandItem(menu, '立即同步', TrayCommand.syncNow);
    menu.addSeparator();
    _addCommandItem(menu, '暂停全部下载', TrayCommand.pauseAll);
    _addCommandItem(menu, '继续全部下载', TrayCommand.resumeAll);
    menu.addSeparator();
    _addCommandItem(menu, '检查更新', TrayCommand.checkUpdates);
    _addCommandItem(menu, '退出 ASMR Sync', TrayCommand.quit);
    trayIcon.setContextMenu(menu);
    trayIcon.setContextMenuTrigger(tray.ContextMenuTrigger.rightClicked);
    if (!trayIcon.setVisible(true)) {
      await dispose();
      throw StateError('无法显示系统托盘图标。');
    }
  }

  void _addCommandItem(tray.Menu menu, String label, TrayCommand command) {
    final item = tray.MenuItem.createWithLabelAndType(
      label,
      tray.MenuItemType.normal,
    );
    if (item == null) {
      throw StateError('无法创建托盘菜单项：$label');
    }
    _menuItems.add(item);
    _menuListeners.add(
      item.addListener((event) {
        if (event is tray.MenuItemClickedEvent) {
          _emit(command);
        }
      }),
    );
    menu.addItem(item);
  }

  void _emit(TrayCommand command) {
    if (!_commands.isClosed) {
      _commands.add(command);
    }
  }

  @override
  Future<void> updateTooltip(String tooltip) async {
    _trayIcon?.setTooltip(tooltip);
  }

  @override
  Future<void> dispose() async {
    final trayIcon = _trayIcon;
    final trayListenerId = _trayListenerId;
    if (trayIcon != null) {
      if (trayListenerId != null) {
        trayIcon.removeListener(trayListenerId);
      }
      trayIcon.setVisible(false);
      trayIcon.setContextMenu(null);
    }
    for (var index = 0; index < _menuItems.length; index++) {
      _menuItems[index].removeListener(_menuListeners[index]);
      _menuItems[index].dispose();
    }
    _menuItems.clear();
    _menuListeners.clear();
    _menu?.dispose();
    trayIcon?.dispose();
    _icon?.dispose();
    _menu = null;
    _trayIcon = null;
    _icon = null;
    _trayListenerId = null;
    if (!_commands.isClosed) {
      await _commands.close();
    }
  }
}

class NativeApiAutoStartAdapter implements AutoStartPort {
  nativeapi.LaunchAtLogin? _launcher;

  nativeapi.LaunchAtLogin? _getLauncher() {
    _launcher ??= nativeapi.LaunchAtLogin.createWithIdAndDisplayName(
      'ASMR Sync',
      'ASMR Sync',
    );
    return _launcher;
  }

  @override
  Future<AutoStartStatus> reconcile({
    required bool desiredEnabled,
    required String executablePath,
  }) {
    return setEnabled(enabled: desiredEnabled, executablePath: executablePath);
  }

  @override
  Future<AutoStartStatus> setEnabled({
    required bool enabled,
    required String executablePath,
  }) async {
    if (!nativeapi.LaunchAtLogin.isSupported()) {
      return AutoStartStatus(
        desiredEnabled: enabled,
        effectiveEnabled: false,
        state: AutoStartEffectiveState.unavailable,
        message: '当前 Windows 环境不支持 nativeapi 登录启动。',
      );
    }
    final launcher = _getLauncher();
    if (launcher == null) {
      return AutoStartStatus(
        desiredEnabled: enabled,
        effectiveEnabled: false,
        state: AutoStartEffectiveState.unavailable,
        message: '无法初始化 Windows 登录启动设置。',
      );
    }
    if (!launcher.setProgram(executablePath, const ['--autostart'])) {
      return AutoStartStatus(
        desiredEnabled: enabled,
        effectiveEnabled: launcher.isEnabled,
        state: AutoStartEffectiveState.unavailable,
        message: '无法注册登录启动路径，请检查应用路径长度与权限。',
      );
    }
    final changed = enabled ? launcher.enable() : launcher.disable();
    final effective = launcher.isEnabled;
    if (!changed || effective != enabled) {
      return AutoStartStatus(
        desiredEnabled: enabled,
        effectiveEnabled: effective,
        state: AutoStartEffectiveState.blocked,
        message: enabled
            ? '偏好已开启，但当前登录启动受 Windows 设置阻止。'
            : '偏好已关闭，但 Windows 仍报告登录启动处于启用状态。',
      );
    }
    return AutoStartStatus(
      desiredEnabled: enabled,
      effectiveEnabled: effective,
      state: enabled
          ? AutoStartEffectiveState.enabled
          : AutoStartEffectiveState.disabled,
      message: enabled ? '登录 Windows 后自动启动已开启' : '登录 Windows 后自动启动已关闭',
    );
  }
}

class FlutterLocalNotificationsAdapter implements NotificationPort {
  FlutterLocalNotificationsAdapter({required String iconPath})
    : _iconPath = iconPath;

  static const String _windowsGuid = 'a5d265d0-93f7-4f38-9d25-f4c2e21503be';
  static const String _appUserModelId = 'dev.asmsync.ASMRSync';

  final String _iconPath;
  final fln.FlutterLocalNotificationsPlugin _plugin =
      fln.FlutterLocalNotificationsPlugin();
  final StreamController<NotificationAction> _actions =
      StreamController<NotificationAction>.broadcast();
  bool _initialized = false;

  @override
  Stream<NotificationAction> get actions => _actions.stream;

  @override
  Future<void> initialize() async {
    final iconPath = File(_iconPath).existsSync() ? _iconPath : null;
    final initialized = await _plugin.initialize(
      settings: fln.InitializationSettings(
        windows: fln.WindowsInitializationSettings(
          appName: 'ASMR Sync',
          appUserModelId: _appUserModelId,
          guid: _windowsGuid,
          iconPath: iconPath,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) {
          _emitAction(
            const NotificationAction(target: NotificationTarget.home),
          );
          return;
        }
        final separator = payload.indexOf('|');
        final targetName = separator < 0
            ? payload
            : payload.substring(0, separator);
        final body = separator < 0 ? null : payload.substring(separator + 1);
        final target = NotificationTarget.values.firstWhere(
          (candidate) => candidate.name == targetName,
          orElse: () => NotificationTarget.home,
        );
        _emitAction(
          NotificationAction(
            target: target,
            payload: body == null || body.isEmpty ? null : body,
          ),
        );
      },
    );
    if (initialized == false) {
      throw StateError('无法初始化 Windows 通知。');
    }
    _initialized = true;
  }

  void _emitAction(NotificationAction action) {
    if (!_actions.isClosed) {
      _actions.add(action);
    }
  }

  @override
  Future<void> show(AppNotification notification) async {
    if (!_initialized) {
      throw StateError('Windows 通知尚未初始化。');
    }
    final payload = notification.payload == null
        ? notification.target.name
        : '${notification.target.name}|${notification.payload}';
    await _plugin.show(
      id: _stableNotificationId(notification.dedupeKey),
      title: notification.title,
      body: notification.body,
      notificationDetails: const fln.NotificationDetails(
        windows: fln.WindowsNotificationDetails(),
      ),
      payload: payload,
    );
  }

  @override
  Future<void> dispose() async {
    _initialized = false;
    if (!_actions.isClosed) {
      await _actions.close();
    }
  }

  int _stableNotificationId(String key) {
    var hash = 0x811c9dc5;
    for (final byte in key.codeUnits) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
