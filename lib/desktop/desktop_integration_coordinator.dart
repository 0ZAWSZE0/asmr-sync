// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'desktop_ports.dart';

class DesktopIntegrationCoordinator {
  DesktopIntegrationCoordinator({
    required WindowPort window,
    required TrayPort tray,
    required NotificationPort notifications,
    required DesktopLifecycle lifecycle,
    required LogRepository logs,
    required String executablePath,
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
  final bool _startHidden;
  StreamSubscription<TrayCommand>? _traySubscription;
  StreamSubscription<NotificationAction>? _notificationSubscription;
  Future<void>? _quitFuture;
  bool _quitting = false;

  Future<void> initialize() async {
    try {
      await _window.initialize(onCloseRequested: _handleCloseRequest);
      await _tray.initialize();
      await _notifications.initialize();
      _traySubscription = _tray.commands.listen(_handleTrayCommand);
      _notificationSubscription = _notifications.actions.listen((action) async {
        if (!_quitting) {
          await _window.showAndFocus();
        }
      });
      if (_startHidden) {
        await _window.hide();
      }
    } catch (error, stackTrace) {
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

  Future<void> _handleTrayCommand(TrayCommand command) async {
    if (_quitting) {
      return;
    }
    switch (command) {
      case TrayCommand.open:
        await _window.showAndFocus();
      case TrayCommand.syncNow:
        await _lifecycle.syncNow();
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
