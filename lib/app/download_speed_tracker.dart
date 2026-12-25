import 'app_controller.dart';

class DownloadSpeedTracker {
  DownloadSpeedTracker({
    DateTime Function()? now,
    this.minimumSampleInterval = const Duration(milliseconds: 500),
    this.stalledAfter = const Duration(seconds: 2),
    this.smoothingFactor = 0.4,
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Duration minimumSampleInterval;
  final Duration stalledAfter;
  final double smoothingFactor;
  final Map<String, _SpeedSample> _samples = {};

  int speedFor(DownloadTaskView task) {
    if (task.state != DownloadTaskState.downloading) {
      _samples.remove(task.taskId);
      return 0;
    }

    final now = _now();
    final previous = _samples[task.taskId];
    if (previous == null || task.transferredBytes < previous.bytes) {
      _samples[task.taskId] = _SpeedSample(
        bytes: task.transferredBytes,
        at: now,
        lastProgressAt: now,
        speed: 0,
      );
      return 0;
    }

    final delta = task.transferredBytes - previous.bytes;
    if (delta == 0) {
      if (now.difference(previous.lastProgressAt) >= stalledAfter) {
        _samples[task.taskId] = _SpeedSample(
          bytes: task.transferredBytes,
          at: now,
          lastProgressAt: now,
          speed: 0,
        );
        return 0;
      }
      return previous.speed;
    }

    final elapsed = now.difference(previous.at);
    if (elapsed < minimumSampleInterval) {
      _samples[task.taskId] = previous.withProgressAt(now);
      return previous.speed;
    }

    final elapsedMs = elapsed.inMilliseconds;
    if (elapsedMs <= 0) {
      return previous.speed;
    }
    final instantaneousSpeed = (delta * 1000 / elapsedMs).round();
    final speed = previous.speed == 0
        ? instantaneousSpeed
        : (previous.speed * (1 - smoothingFactor) +
                  instantaneousSpeed * smoothingFactor)
              .round();
    _samples[task.taskId] = _SpeedSample(
      bytes: task.transferredBytes,
      at: now,
      lastProgressAt: now,
      speed: speed,
    );
    return speed;
  }
}

class _SpeedSample {
  const _SpeedSample({
    required this.bytes,
    required this.at,
    required this.lastProgressAt,
    required this.speed,
  });

  final int bytes;
  final DateTime at;
  final DateTime lastProgressAt;
  final int speed;

  _SpeedSample withProgressAt(DateTime value) {
    return _SpeedSample(
      bytes: bytes,
      at: at,
      lastProgressAt: value,
      speed: speed,
    );
  }
}
