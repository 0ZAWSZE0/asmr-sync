import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/download_event_shutdown.dart';

void main() {
  test(
    'shutdown does not wait for a stalled download event cancellation',
    () async {
      final cancellationStarted = Completer<void>();
      final cancellationFinished = Completer<void>();
      final events = StreamController<void>(
        onCancel: () {
          cancellationStarted.complete();
          return cancellationFinished.future;
        },
      );
      final subscription = events.stream.listen((_) {});
      var shutdownCalls = 0;

      await shutdownWithoutWaitingForDownloadEvents(
        subscription: subscription,
        shutdownApplication: () async {
          shutdownCalls++;
        },
      );

      expect(shutdownCalls, 1);
      expect(cancellationStarted.isCompleted, isTrue);
      expect(cancellationFinished.isCompleted, isFalse);

      cancellationFinished.complete();
      await subscription.cancel();
      await events.close();
    },
  );
}
