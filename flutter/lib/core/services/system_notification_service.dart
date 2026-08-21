import '../models/guard_notification.dart';

abstract interface class SystemNotificationService {
  Future<void> initialize();

  Future<bool> requestPermission();

  Future<bool> openNotificationSettings();

  void setAppInForeground(bool isInForeground);

  Future<void> showGuardNotification(GuardNotification notification);

  Future<void> showCookingInProgress(DateTime startedAt);

  Future<void> showCookingTimer(DateTime endsAt);

  Future<void> cancelCookingTimer();

  Future<void> finishCookingTimer(GuardNotification notification);
}

class NoopSystemNotificationService implements SystemNotificationService {
  const NoopSystemNotificationService();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool> openNotificationSettings() async => false;

  @override
  void setAppInForeground(bool isInForeground) {}

  @override
  Future<void> showGuardNotification(GuardNotification notification) async {}

  @override
  Future<void> showCookingInProgress(DateTime startedAt) async {}

  @override
  Future<void> showCookingTimer(DateTime endsAt) async {}

  @override
  Future<void> cancelCookingTimer() async {}

  @override
  Future<void> finishCookingTimer(GuardNotification notification) async {}
}
