// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import '../app/app_controller.dart';
import '../ui/formatters.dart';
import 'desktop_ports.dart';

String formatTrayTooltip({
  required AppState state,
  String? availableUpdateVersion,
}) {
  final downloadingTasks = state.downloadTasks
      .where((task) => task.state == DownloadTaskState.downloading)
      .toList(growable: false);
  final queuedCount = state.downloadTasks
      .where((task) => task.state == DownloadTaskState.queued)
      .length;
  final failedCount = state.downloadTasks
      .where((task) => task.state == DownloadTaskState.failed)
      .length;
  final updateSuffix =
      availableUpdateVersion != null && availableUpdateVersion.trim().isNotEmpty
      ? ' · 新版本 v${availableUpdateVersion.trim()}'
      : '';

  final String text;
  if (downloadingTasks.isNotEmpty) {
    final totalSpeed = downloadingTasks.fold<int>(
      0,
      (sum, task) => sum + task.speedBytesPerSecond,
    );
    text =
        'ASMR Sync · 下载中 ${downloadingTasks.length} 个 · ${formatTransferRate(totalSpeed)}$updateSuffix';
  } else if (queuedCount > 0) {
    text = 'ASMR Sync · 排队中 $queuedCount 个$updateSuffix';
  } else if (failedCount > 0) {
    text = 'ASMR Sync · $failedCount 个任务失败$updateSuffix';
  } else if (updateSuffix.isNotEmpty) {
    text = 'ASMR Sync · 发现新版本 v${availableUpdateVersion!.trim()}';
  } else {
    text = 'ASMR Sync';
  }
  return text.length > 120 ? text.substring(0, 120) : text;
}

class DesktopIntegrationCoordinator {
  DesktopIntegrationCoordinator({
    required WindowPort window,
    required TrayPort tray,
    required NotificationPort notifications,
    required DesktopLifecycle lifecycle,
    required LogRepository logs,
    required String executablePath,
    this.onCheckForUpdates,
    this.onNotificationAction,
    bool startHidden = false,
  }) : _window = window,
       _tray = tray,
       _notifications = notifications,
       _lifecycle = lifecycle,
       _logs = logs,
       _startHidden = startHidden;

  final WindowPort _window;
  final TrayPort _tray;
  final NotificationPort _notifications;
  final DesktopLifecycle _lifecycle;
  final LogRepository _logs;
  final Future<void> Function()? onCheckForUpdates;
  final void Function(NotificationAction action)? onNotificationAction;
  final bool _startHidden;
  StreamSubscription<TrayCommand>? _traySubscription;
  StreamSubscription<NotificationAction>? _notificationSubscription;
  Future<void>? _quitFuture;
  bool _initialized = false;
  bool _quitting = false;
  String? _lastTooltip;

  Future<void> initialize() async {
    try {
      await _window.initialize(onCloseRequested: _handleCloseRequest);
      await _tray.initialize();
      await _notifications.initialize();
      _initialized = true;
      _traySubscription = _tray.commands.listen(_handleTrayCommand);
      _notificationSubscription = _notifications.actions.listen((action) async {
        if (!_quitting) {
          await _window.showAndFocus();
          onNotificationAction?.call(action);
        }
      });
      if (_startHidden) {
        await _window.hide();
      }
    } catch (error, stackTrace) {
      _initialized = false;
      await _traySubscription?.cancel();
      await _notificationSubscription?.cancel();
      try {
        await _window.dispose();
      } catch (_) {}
      try {
        await _tray.dispose();
      } catch (_) {}
      try {
        await _notifications.dispose();
      } catch (_) {}
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> updateTrayStatus(String tooltip) async {
    if (!_initialized || _quitting || tooltip == _lastTooltip) {
      return;
    }
    _lastTooltip = tooltip;
    try {
      await _tray.updateTooltip(tooltip);
    } catch (_) {
      // Tooltip updates are informational and must not disrupt the app.
    }
  }

  Future<void> _handleTrayCommand(TrayCommand command) async {
    if (_quitting) {
      return;
    }
    switch (command) {
      case TrayCommand.open:
        await _window.showAndFocus();
      case TrayCommand.syncNow:
        await _lifecycle.syncNow();
      case TrayCommand.pauseAll:
        await _lifecycle.pauseAllDownloads();
      case TrayCommand.resumeAll:
        await _lifecycle.resumeAllDownloads();
      case TrayCommand.checkUpdates:
        await _window.showAndFocus();
        await onCheckForUpdates?.call();
      case TrayCommand.quit:
        await quit();
    }
  }

  Future<void> quit() => _quitFuture ??= _quit();

  Future<void> _quit() async {
    _quitting = true;
    Object? failure;
    StackTrace? failureStack;
    try {
      await _lifecycle.shutdown();
    } catch (error, stackTrace) {
      failure = error;
      failureStack = stackTrace;
    }
    try {
      await _logs.flush();
    } catch (error, stackTrace) {
      failure ??= error;
      failureStack ??= stackTrace;
    }
    try {
      await _traySubscription?.cancel();
      await _notificationSubscription?.cancel();
      await _tray.dispose();
    } catch (error, stackTrace) {
      failure ??= error;
      failureStack ??= stackTrace;
    }
    try {
      await _notifications.dispose();
    } catch (error, stackTrace) {
      failure ??= error;
      failureStack ??= stackTrace;
    }
    try {
      await _window.close();
    } catch (error, stackTrace) {
      failure ??= error;
      failureStack ??= stackTrace;
    }
    if (failure != null) {
      Error.throwWithStackTrace(failure, failureStack!);
    }
  }

  Future<void> _handleCloseRequest() async {
    if (_quitting) {
      return;
    }
    await _window.hide();
  }
}
