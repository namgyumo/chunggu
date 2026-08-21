import '../models/device_snapshot.dart';
import '../repositories/device_repository.dart';

enum HomeWidgetAction { togglePower, toggleCooking, emergencyStop }

typedef HomeWidgetActionHandler =
    Future<void> Function(HomeWidgetAction action);

abstract interface class HomeWidgetService {
  Future<void> startListening(HomeWidgetActionHandler onAction);

  void stopListening();

  Future<void> update(DeviceSnapshot snapshot);
}

class NoopHomeWidgetService implements HomeWidgetService {
  const NoopHomeWidgetService();

  @override
  Future<void> startListening(HomeWidgetActionHandler onAction) async {}

  @override
  void stopListening() {}

  @override
  Future<void> update(DeviceSnapshot snapshot) async {}
}

Future<void> executeHomeWidgetAction(
  DeviceRepository repository,
  HomeWidgetAction action,
) async {
  final snapshot = repository.snapshot;
  if (snapshot.connection != DeviceConnection.online ||
      snapshot.commandState == CommandState.pending) {
    return;
  }

  switch (action) {
    case HomeWidgetAction.togglePower:
      await repository.setPower(!snapshot.isPoweredOn);
    case HomeWidgetAction.toggleCooking:
      if (snapshot.isCooking) {
        await repository.finishCooking();
      } else {
        if (!snapshot.isPoweredOn) {
          await repository.setPower(true);
        }
        if (repository.snapshot.isPoweredOn) {
          await repository.startCooking();
        }
      }
    case HomeWidgetAction.emergencyStop:
      await repository.emergencyStop();
  }
}
