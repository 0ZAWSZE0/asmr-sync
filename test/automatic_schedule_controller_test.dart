import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/app/rust_app_controller.dart';
import 'package:asmr_sync/src/rust/api.dart' as bridge;

class FakeAutomaticScheduleGateway implements AutomaticScheduleGateway {
  AutomaticScheduleStatus currentStatus = const AutomaticScheduleStatus();
  AutomaticScheduleStatus? saveResult;
  Completer<AutomaticScheduleStatus>? syncCompleter;
  Object? syncError;
  AutomaticScheduleConfig? savedConfig;
  int statusCalls = 0;
  int saveCalls = 0;
  int syncCalls = 0;

  @override
  Future<AutomaticScheduleStatus> status() async {
    statusCalls++;
    return currentStatus;
  }

  @override
  Future<AutomaticScheduleStatus> save(AutomaticScheduleConfig config) async {
    saveCalls++;
    savedConfig = config;
    currentStatus =
        saveResult ??
        AutomaticScheduleStatus(
          config: config,
          nextRunAtEpochSeconds: 1_794_855_600,
          usage: currentStatus.usage,
        );
    return currentStatus;
  }

  @override
  Future<AutomaticScheduleStatus> syncNow() async {
    syncCalls++;
    final error = syncError;
    if (error != null) {
      throw error;
    }
    final completer = syncCompleter;
    if (completer == null) {
      currentStatus = const AutomaticScheduleStatus();
      return currentStatus;
    }
    currentStatus = await completer.future;
    return currentStatus;
  }
}

void main() {
  test('controller saves schedule drafts through the gateway', () async {
    final gateway = FakeAutomaticScheduleGateway();
    final controller = RustAppController(
      automaticScheduleGateway: gateway,
      initialState: const AppState(initialized: true),
    );
    addTearDown(controller.dispose);

    controller.setAutomaticScheduleEnabledDraft(false);
    controller.setAutomaticScheduleTimeDraft('04:15');
    controller.setAutomaticScheduleTimezoneDraft('Asia/Shanghai');
    controller.setAutomaticScheduleMaxWorksDraft('2');
    controller.setAutomaticScheduleMaxGigabytesDraft('8');
    await controller.saveAutomaticSchedule();

    expect(gateway.saveCalls, 1);
    expect(gateway.savedConfig?.enabled, isFalse);
    expect(gateway.savedConfig?.timeOfDay, '04:15');
    expect(gateway.savedConfig?.maxNewWorksPerDay, 2);
    expect(gateway.savedConfig?.maxDownloadBytesPerDay, 8 * 1024 * 1024 * 1024);
    expect(
      controller.state.automaticScheduleStatus.nextRunAtEpochSeconds,
      1_794_855_600,
    );
    expect(controller.state.notice, '自动同步设置已保存');
  });

  test('controller prevents concurrent sync-now calls', () async {
    final gateway = FakeAutomaticScheduleGateway();
    final completer = Completer<AutomaticScheduleStatus>();
    gateway.syncCompleter = completer;
    final controller = RustAppController(
      automaticScheduleGateway: gateway,
      initialState: const AppState(initialized: true),
    );
    addTearDown(controller.dispose);

    final first = controller.syncNow();
    expect(controller.state.automaticSyncRunning, isTrue);
    await controller.syncNow();

    expect(gateway.syncCalls, 1);
    completer.complete(
      const AutomaticScheduleStatus(
        usage: AutomaticBudgetUsage(
          day: '2026-11-16',
          newWorksStarted: 1,
          downloadedBytes: 9,
        ),
      ),
    );
    await first;

    expect(controller.state.automaticSyncRunning, isFalse);
    expect(controller.state.automaticScheduleStatus.usage.downloadedBytes, 9);
  });

  test('controller exposes actionable sync errors', () async {
    final gateway = FakeAutomaticScheduleGateway()
      ..syncError = const bridge.AppError(
        code: 'asmr_one_unavailable',
        message: 'fixture offline',
      );
    final controller = RustAppController(
      automaticScheduleGateway: gateway,
      initialState: const AppState(initialized: true),
    );
    addTearDown(controller.dispose);

    await controller.syncNow();

    expect(controller.state.automaticSyncRunning, isFalse);
    expect(controller.state.automaticScheduleError, '无法连接 ASMR.one，请稍后重试。');
  });
}
