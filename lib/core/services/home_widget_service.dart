import '../models/device_snapshot.dart';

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
