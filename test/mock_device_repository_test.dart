import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_guard/core/models/device_snapshot.dart';
import 'package:kitchen_guard/core/models/guard_notification.dart';
import 'package:kitchen_guard/data/mock/mock_device_repository.dart';

void main() {
  test(
    'turns power off and records an alert when the limit is exceeded',
    () async {
      final repository = MockDeviceRepository();
      addTearDown(repository.dispose);

      await repository.setTemperatureLimit(50);

      expect(repository.snapshot.isPoweredOn, isFalse);
      expect(
        repository.snapshot.lastTripReason,
        SafetyTripReason.overTemperature,
      );
      expect(
        repository.notifications.first.type,
        GuardNotificationType.automaticShutdown,
      );
      expect(repository.notifications.first.isRead, isFalse);
      expect(repository.notifications.first.actionTaken, '자동 전원 차단 완료');
    },
  );

  test(
    'timer expiry turns power off and records a timer notification',
    () async {
      final repository = MockDeviceRepository();
      addTearDown(repository.dispose);

      await repository.startCookingTimer(const Duration(milliseconds: 100));
      expect(repository.snapshot.timerEndsAt, isNotNull);

      await Future<void>.delayed(const Duration(milliseconds: 1100));

      expect(repository.snapshot.isPoweredOn, isFalse);
      expect(repository.snapshot.lastTripReason, SafetyTripReason.timerExpired);
      expect(
        repository.notifications.first.type,
        GuardNotificationType.timerFinished,
      );
    },
  );

  test('single notification read state is updated', () {
    final repository = MockDeviceRepository();
    addTearDown(repository.dispose);
    final unread = repository.notifications.first;

    repository.markNotificationRead(unread.id);

    expect(repository.notifications.first.isRead, isTrue);
  });
}
