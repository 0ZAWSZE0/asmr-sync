// ignore_for_file: prefer_initializing_formals

import 'desktop_ports.dart';
import '../app/bridge_error_messages.dart';

class AutoStartManager {
  AutoStartManager({required AutoStartPort port}) : _port = port;

  final AutoStartPort _port;

  Future<AutoStartStatus> reconcile({
    required bool desiredEnabled,
    required String executablePath,
  }) async {
    if (!_isAbsoluteWindowsPath(executablePath)) {
      return _invalidPathStatus(desiredEnabled);
    }
    try {
      return await _port.reconcile(
        desiredEnabled: desiredEnabled,
        executablePath: executablePath,
      );
    } catch (error) {
      return AutoStartStatus(
        desiredEnabled: desiredEnabled,
        effectiveEnabled: false,
        state: AutoStartEffectiveState.unavailable,
        message: unexpectedOperationMessage(
          error,
          fallback: '无法读取 Windows 登录启动设置，请稍后重试。',
        ),
      );
    }
  }

  Future<AutoStartStatus> setEnabled({
    required bool enabled,
    required String executablePath,
  }) async {
    if (!_isAbsoluteWindowsPath(executablePath)) {
      return _invalidPathStatus(enabled);
    }
    try {
      return await _port.setEnabled(
        enabled: enabled,
        executablePath: executablePath,
      );
    } catch (error) {
      return AutoStartStatus(
        desiredEnabled: enabled,
        effectiveEnabled: false,
        state: AutoStartEffectiveState.unavailable,
        message: unexpectedOperationMessage(
          error,
          fallback: '无法修改 Windows 登录启动设置，请稍后重试。',
        ),
      );
    }
  }

  AutoStartStatus _invalidPathStatus(bool desiredEnabled) {
    return AutoStartStatus(
      desiredEnabled: desiredEnabled,
      effectiveEnabled: false,
      state: AutoStartEffectiveState.unavailable,
      message: '无法注册登录启动：应用必须使用绝对可执行文件路径。',
    );
  }

  bool _isAbsoluteWindowsPath(String path) {
    if (path.isEmpty) {
      return false;
    }
    return RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) ||
        RegExp(r'^\\\\[^\\]+\\[^\\]+').hasMatch(path);
  }
}
