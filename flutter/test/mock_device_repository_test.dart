import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_guard/core/models/device_snapshot.dart';
import 'package:kitchen_guard/core/models/guard_notification.dart';
import 'package:kitchen_guard/core/services/system_notification_service.dart';
import 'package:kitchen_guard/data/mock/mock_device_repository.dart';

void main() {
  test('ends cooking but keeps power on when the limit is exceeded', () async {
    final repository = MockDeviceRepository();
    addTearDown(repository.dispose);

    await repository.setTemperatureLimit(50);

    expect(repository.snapshot.isPoweredOn, isTrue);
    expect(repository.snapshot.isCooking, isFalse);
    expect(
      repository.snapshot.lastTripReason,
      SafetyTripReason.overTemperature,
    );
    expect(
      repository.notifications.first.type,
      GuardNotificationType.automaticShutdown,
    );
    expect(repository.notifications.first.isRead, isFalse);
    expect(repository.notifications.first.actionTaken, '자동 조리 종료 완료');
  });

  test('timer expiry ends cooking without turning device power off', () async {
    final repository = MockDeviceRepository();
    addTearDown(repository.dispose);

    await repository.startCookingTimer(const Duration(milliseconds: 100));
    expect(repository.snapshot.timerEndsAt, isNotNull);

    await Future<void>.delayed(const Duration(milliseconds: 1100));

    expect(repository.snapshot.isPoweredOn, isTrue);
    expect(repository.snapshot.isCooking, isFalse);
    expect(repository.snapshot.lastTripReason, SafetyTripReason.timerExpired);
    expect(
      repository.notifications.first.type,
      GuardNotificationType.timerFinished,
    );
  });

  test('manual cooking finish leaves the induction powered on', () async {
    final repository = MockDeviceRepository();
    addTearDown(repository.dispose);
    final startedAt = repository.snapshot.cookingStartedAt;
    final previousSessionCount = repository.sessions.length;

    await repository.finishCooking();

    expect(repository.snapshot.isPoweredOn, isTrue);
    expect(repository.snapshot.isCooking, isFalse);
    expect(repository.snapshot.heatLevel, 0);
    expect(repository.snapshot.commandMessage, '조리가 종료됐어요');
    expect(repository.sessions, hasLength(previousSessionCount + 1));
    expect(repository.sessions.first.startedAt, startedAt);
    expect(repository.sessions.first.endedAt.isAfter(startedAt!), isTrue);
  });

  test('single notification read state is updated', () {
    final repository = MockDeviceRepository();
    addTearDown(repository.dispose);
    final unread = repository.notifications.first;

    repository.markNotificationRead(unread.id);

    expect(repository.notifications.first.isRead, isTrue);
  });

  test('timer state is synchronized with system notifications', () async {
    final notificationService = _RecordingNotificationService();
    final repository = MockDeviceRepository(
      notificationService: notificationService,
    );
    addTearDown(repository.dispose);

    await repository.startCookingTimer(const Duration(minutes: 3));

    expect(notificationService.timerEndsAt, repository.snapshot.timerEndsAt);

    await repository.cancelCookingTimer();

    expect(notificationService.cancelCount, 1);
  });
}

class _RecordingNotificationService implements SystemNotificationService {
  DateTime? timerEndsAt;
  int cancelCount = 0;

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
  Future<void> showCookingTimer(DateTime endsAt) async {
    timerEndsAt = endsAt;
  }

  @override
  Future<void> cancelCookingTimer() async {
    cancelCount++;
  }

  @override
  Future<void> finishCookingTimer(GuardNotification notification) async {}
}
