import '../src/rust/api.dart' as bridge;
import 'notification_policy.dart';

class RustNotificationDeliveryStore implements NotificationDeliveryStore {
  RustNotificationDeliveryStore(this._application);

  final bridge.ApplicationApi _application;

  @override
  Future<bool> contains(String dedupeKey) {
    return _application.notificationDeliveryContains(dedupeKey: dedupeKey);
  }

  @override
  Future<void> markDelivered(String dedupeKey, DateTime atUtc) {
    return _application.markNotificationDelivered(
      dedupeKey: dedupeKey,
      atEpochSeconds: atUtc.millisecondsSinceEpoch ~/ 1000,
    );
  }

  @override
  Future<void> markSuppressed(String dedupeKey, DateTime atUtc) {
    return _application.markNotificationSuppressed(
      dedupeKey: dedupeKey,
      atEpochSeconds: atUtc.millisecondsSinceEpoch ~/ 1000,
    );
  }
}
