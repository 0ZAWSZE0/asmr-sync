import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/app/bridge_error_messages.dart';
import 'package:asmr_sync/src/rust/api.dart' as bridge;
import 'package:asmr_sync/ui/formatters.dart';

void main() {
  test('known download errors use centralized Simplified Chinese copy', () {
    final message = downloadFailureMessage(
      'download_task_not_found',
      'The download task no longer exists.',
    );

    expect(message, '下载任务已不存在，请刷新下载队列后重试。');
    expect(message, isNot(contains('download task')));
  });

  test('paused downloads use neutral resume copy instead of a failure', () {
    final message = downloadFailureMessage(
      'download_paused',
      '下载已暂停，可从暂存文件继续。',
    );

    expect(message, '下载已暂停，可从暂存文件继续。');
    expect(message, isNot(contains('操作失败')));
  });

  test('overlay staging failures use actionable Chinese copy', () {
    final unavailable = downloadFailureMessage(
      'overlay_staging_unavailable',
      'Cannot create the Overlay Download staging root.',
    );
    final cleanupFailed = downloadFailureMessage(
      'overlay_staging_cleanup_failed',
      'Cannot remove Overlay Download staging.',
    );

    expect(unavailable, contains('Overlay 暂存'));
    expect(unavailable, contains('父目录'));
    expect(unavailable, isNot(contains('Cannot create')));
    expect(cleanupFailed, contains('下次启动'));
    expect(cleanupFailed, isNot(contains('Cannot remove')));
  });

  test('unknown bridge errors use generic copy without exposing codes', () {
    final message = downloadFailureMessage(
      'unexpected_upstream_failure',
      'HTTP 403 for disc/track.mp3',
    );

    expect(message, '操作失败，请稍后重试。');
    expect(message, isNot(contains('unexpected_upstream_failure')));
    expect(message, isNot(contains('HTTP 403')));
    expect(message, isNot(contains('disc/track.mp3')));
  });

  test('unknown mixed-language task errors never expose technical text', () {
    final message = downloadFailureMessage(
      'unexpected_upstream_failure',
      '下载失败：HTTP 500 from upstream gateway',
    );

    expect(message, '操作失败，请稍后重试。');
    expect(message, isNot(contains('unexpected_upstream_failure')));
    expect(message, isNot(contains('HTTP 500')));
    expect(message, isNot(contains('upstream gateway')));
  });

  test('technical error details are removed without mutating the raw message', () {
    const raw =
        '今日新自动作品数量已达上限，剩余候选已保留'
        '（错误码：automatic_new_work_budget_exhausted）。';

    expect(raw, contains('automatic_new_work_budget_exhausted'));
    expect(
      stripTechnicalErrorDetails(raw),
      '今日新自动作品数量已达上限，剩余候选已保留。',
    );
  });

  test('automatic run summaries display readable copy only', () {
    const raw = '今日新自动作品数量已达上限，剩余候选已保留'
        '（错误码：automatic_new_work_budget_exhausted）。';
    const run = AutomaticSyncRunSummary(
      trigger: AutomaticSyncTrigger.syncNow,
      status: AutomaticSyncRunStatus.budgetExhausted,
      startedAtEpochSeconds: 1,
      finishedAtEpochSeconds: 2,
      resumedTasks: 0,
      startedNewWorks: 5,
      skippedCandidates: 1,
      message: raw,
    );

    expect(run.message, contains('automatic_new_work_budget_exhausted'));
    expect(
      localizedAutomaticRunMessage(run),
      '今日新自动作品数量已达上限，剩余候选已保留。',
    );
    expect(
      localizedAutomaticRunMessage(run),
      isNot(contains('automatic_new_work_budget_exhausted')),
    );
  });

  test('unexpected non-bridge exceptions use a Chinese fallback only', () {
    final message = unexpectedOperationMessage(
      StateError('socket closed with HTTP 500'),
      fallback: '保存来源失败，请稍后重试。',
    );

    expect(message, '保存来源失败，请稍后重试。');
    expect(message, isNot(contains('socket')));
  });

  test('bridge AppError keeps its mapped code when unexpected', () {
    final message = unexpectedOperationMessage(
      bridge.AppError(
        code: 'download_task_not_found',
        message: 'The download task no longer exists.',
      ),
      fallback: '操作失败，请稍后重试。',
    );

    expect(message, '下载任务已不存在，请刷新下载队列后重试。');
  });
}
