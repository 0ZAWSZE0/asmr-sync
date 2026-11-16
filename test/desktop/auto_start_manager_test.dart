import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/desktop/auto_start_manager.dart';
import 'package:asmr_sync/desktop/desktop_ports.dart';

class RecordingAutoStartPort implements AutoStartPort {
  AutoStartStatus? nextStatus;
  String? reconciledPath;
  bool? reconciledDesired;
  String? setPath;
  bool? setEnabledValue;

  @override
  Future<AutoStartStatus> reconcile({
    required bool desiredEnabled,
    required String executablePath,
  }) async {
    reconciledDesired = desiredEnabled;
    reconciledPath = executablePath;
    return nextStatus ??
        AutoStartStatus(
          desiredEnabled: desiredEnabled,
          effectiveEnabled: desiredEnabled,
          state: desiredEnabled
              ? AutoStartEffectiveState.enabled
              : AutoStartEffectiveState.disabled,
          message: desiredEnabled ? '已启用' : '已关闭',
        );
  }

  @override
  Future<AutoStartStatus> setEnabled({
    required bool enabled,
    required String executablePath,
  }) async {
    setEnabledValue = enabled;
    setPath = executablePath;
    return nextStatus ??
        AutoStartStatus(
          desiredEnabled: enabled,
          effectiveEnabled: enabled,
          state: enabled
              ? AutoStartEffectiveState.enabled
              : AutoStartEffectiveState.disabled,
          message: enabled ? '已启用' : '已关闭',
        );
  }
}

void main() {
  test('startup reconcile reuses the exact absolute executable with spaces and Chinese', () async {
    final port = RecordingAutoStartPort();
    final manager = AutoStartManager(port: port);
    const path = r'C:\Users\测试 用户\Desktop\ASMR Sync\asmr_sync.exe';

    final status = await manager.reconcile(
      desiredEnabled: true,
      executablePath: path,
    );

    expect(port.reconciledDesired, isTrue);
    expect(port.reconciledPath, path);
    expect(status.desiredEnabled, isTrue);
    expect(status.effectiveEnabled, isTrue);
    expect(status.state, AutoStartEffectiveState.enabled);
  });

  test(
    'desired enabled remains distinct from a Windows-blocked effective state',
    () async {
      final port = RecordingAutoStartPort()
        ..nextStatus = const AutoStartStatus(
          desiredEnabled: true,
          effectiveEnabled: false,
          state: AutoStartEffectiveState.blocked,
          message: '受 Windows 设置阻止',
        );
      final manager = AutoStartManager(port: port);

      final status = await manager.reconcile(
        desiredEnabled: true,
        executablePath: r'C:\Program Files\ASMR Sync\asmr_sync.exe',
      );

      expect(status.desiredEnabled, isTrue);
      expect(status.effectiveEnabled, isFalse);
      expect(status.state, AutoStartEffectiveState.blocked);
    },
  );

  test('turning auto-start off delegates disable without losing the executable path', () async {
    final port = RecordingAutoStartPort();
    final manager = AutoStartManager(port: port);
    const path = r'D:\便携 应用\asmr_sync.exe';

    final status = await manager.setEnabled(
      enabled: false,
      executablePath: path,
    );

    expect(port.setEnabledValue, isFalse);
    expect(port.setPath, path);
    expect(status.desiredEnabled, isFalse);
    expect(status.effectiveEnabled, isFalse);
  });

  test(
    'relative or empty executable paths fail before touching Windows startup',
    () async {
      final port = RecordingAutoStartPort();
      final manager = AutoStartManager(port: port);

      final relative = await manager.reconcile(
        desiredEnabled: true,
        executablePath: r'bin\asmr_sync.exe',
      );
      final empty = await manager.setEnabled(enabled: true, executablePath: '');

      expect(relative.state, AutoStartEffectiveState.unavailable);
      expect(empty.state, AutoStartEffectiveState.unavailable);
      expect(port.reconciledPath, isNull);
      expect(port.setPath, isNull);
    },
  );
}
