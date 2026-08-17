import 'package:flutter/foundation.dart';

import '../models/cooking_session.dart';
import '../models/device_snapshot.dart';
import '../models/guard_notification.dart';

abstract class DeviceRepository extends ChangeNotifier {
  DeviceSnapshot get snapshot;

  List<CookingSession> get sessions;

  List<GuardNotification> get notifications;

  bool get dangerAlertsEnabled;

  bool get statusAlertsEnabled;

  Future<void> setPower(bool enabled);

  Future<void> startCooking();

  Future<void> finishCooking();

  Future<void> setHeatLevel(int level);

  Future<void> setTemperatureProtectionEnabled(bool enabled);

  Future<void> setTemperatureLimit(double celsius);

  Future<void> startCookingTimer(Duration duration);

  Future<void> extendCookingTimer(Duration duration);

  Future<void> cancelCookingTimer();

  Future<void> emergencyStop();

  void markAllNotificationsRead();

  void markNotificationRead(String id);

  void setDangerAlertsEnabled(bool enabled);

  void setStatusAlertsEnabled(bool enabled);
}
