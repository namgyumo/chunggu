import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/models/device_snapshot.dart';
import '../core/services/home_widget_service.dart';

class LocalHomeWidgetService implements HomeWidgetService {
  static const _channel = MethodChannel(
    'com.kitchenguard.kitchen_guard/home_widget',
  );

  HomeWidgetActionHandler? _actionHandler;

  @override
  Future<void> startListening(HomeWidgetActionHandler onAction) async {
    _actionHandler = onAction;
    _channel.setMethodCallHandler(_handleMethodCall);

    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    try {
      final pendingAction = await _channel.invokeMethod<String>(
        'takePendingAction',
      );
      await _dispatchAction(pendingAction);
    } on Exception {
      // A missing widget bridge must not prevent the app from starting.
    }
  }

  @override
  void stopListening() {
    _actionHandler = null;
    _channel.setMethodCallHandler(null);
  }

  @override
  Future<void> update(DeviceSnapshot snapshot) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    try {
      await _channel.invokeMethod<void>('update', {
        'name': snapshot.name,
        'connection': snapshot.connection.name,
        'isPoweredOn': snapshot.isPoweredOn,
        'isCooking': snapshot.isCooking,
        'temperature': snapshot.currentTemperature.round(),
        'heatLevel': snapshot.heatLevel,
        'timerEndsAt': snapshot.timerEndsAt?.millisecondsSinceEpoch,
      });
    } on Exception {
      // The app remains usable when home-screen widgets are unavailable.
    }
  }

  Future<void> completeBackgroundAction() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    try {
      await _channel.invokeMethod<void>('backgroundActionComplete');
    } on Exception {
      // The Android receiver also has a timeout-based cleanup fallback.
    }
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (call.method == 'action') {
      await _dispatchAction(call.arguments as String?);
    }
  }

  Future<void> _dispatchAction(String? actionName) async {
    final handler = _actionHandler;
    if (handler == null || actionName == null) return;

    final action = switch (actionName) {
      'togglePower' => HomeWidgetAction.togglePower,
      'toggleCooking' => HomeWidgetAction.toggleCooking,
      'emergencyStop' => HomeWidgetAction.emergencyStop,
      _ => null,
    };
    if (action != null) {
      await handler(action);
    }
  }
}
