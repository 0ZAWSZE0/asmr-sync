import 'dart:async';

/// Starts cancelling download events without letting a stalled bridge stream
/// prevent the Rust core and desktop shell from shutting down.
Future<void> shutdownWithoutWaitingForDownloadEvents<T>({
  required StreamSubscription<T>? subscription,
  required Future<void> Function() shutdownApplication,
}) async {
  unawaited(_cancelQuietly(subscription));
  await shutdownApplication();
}

Future<void> _cancelQuietly<T>(StreamSubscription<T>? subscription) async {
  try {
    await subscription?.cancel();
  } catch (_) {
    // Shutdown must continue even when bridge stream cleanup fails.
  }
}
