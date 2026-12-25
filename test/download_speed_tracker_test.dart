import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/app/download_speed_tracker.dart';

void main() {
  test('duplicate progress samples keep the previous transfer speed', () {
    var now = DateTime(2026, 11, 26, 12);
    final tracker = DownloadSpeedTracker(now: () => now);

    expect(tracker.speedFor(downloadTask(0)), 0);

    now = now.add(const Duration(milliseconds: 500));
    expect(tracker.speedFor(downloadTask(1000)), 2000);

    now = now.add(const Duration(milliseconds: 50));
    expect(tracker.speedFor(downloadTask(1000)), 2000);

    now = now.add(const Duration(milliseconds: 450));
    expect(tracker.speedFor(downloadTask(2000)), 2000);
  });

  test('short progress events accumulate into one stable sample window', () {
    var now = DateTime(2026, 11, 26, 12);
    final tracker = DownloadSpeedTracker(now: () => now);

    expect(tracker.speedFor(downloadTask(0)), 0);

    now = now.add(const Duration(milliseconds: 100));
    expect(tracker.speedFor(downloadTask(100)), 0);

    now = now.add(const Duration(milliseconds: 150));
    expect(tracker.speedFor(downloadTask(250)), 0);

    now = now.add(const Duration(milliseconds: 250));
    expect(tracker.speedFor(downloadTask(500)), 1000);

    now = now.add(const Duration(milliseconds: 100));
    expect(tracker.speedFor(downloadTask(600)), 1000);
  });

  test('a sustained zero-byte interval is reported as zero', () {
    var now = DateTime(2026, 11, 26, 12);
    final tracker = DownloadSpeedTracker(now: () => now);

    expect(tracker.speedFor(downloadTask(0)), 0);
    now = now.add(const Duration(milliseconds: 500));
    expect(tracker.speedFor(downloadTask(1000)), 2000);

    now = now.add(const Duration(milliseconds: 1200));
    expect(tracker.speedFor(downloadTask(1000)), 2000);

    now = now.add(const Duration(milliseconds: 800));
    expect(tracker.speedFor(downloadTask(1000)), 0);
  });

  test('non-downloading states clear speed and sampling history', () {
    var now = DateTime(2026, 11, 26, 12);
    final tracker = DownloadSpeedTracker(now: () => now);

    expect(tracker.speedFor(downloadTask(0)), 0);
    now = now.add(const Duration(milliseconds: 500));
    expect(tracker.speedFor(downloadTask(1000)), 2000);

    expect(
      tracker.speedFor(downloadTask(1000, state: DownloadTaskState.paused)),
      0,
    );

    expect(tracker.speedFor(downloadTask(1000)), 0);
    now = now.add(const Duration(milliseconds: 500));
    expect(tracker.speedFor(downloadTask(1500)), 1000);
  });
}

DownloadTaskView downloadTask(
  int transferredBytes, {
  DownloadTaskState state = DownloadTaskState.downloading,
}) {
  return DownloadTaskView(
    taskId: 'task-1',
    workId: 'RJ00000001',
    state: state,
    currentFilePath: 'disc/one.mp3',
    completedFiles: 0,
    totalFiles: 1,
    transferredBytes: transferredBytes,
    totalBytes: 10000,
    currentFileBytes: transferredBytes,
    currentFileSizeBytes: 10000,
    activeFiles: state == DownloadTaskState.downloading ? 1 : 0,
    retryAttempt: 0,
    maxRetries: 3,
  );
}
