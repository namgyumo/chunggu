import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app/kitchen_guard_app.dart';
import 'core/models/device_snapshot.dart';
import 'core/repositories/device_repository.dart';
import 'core/services/home_widget_service.dart';
import 'data/firestore/firestore_device_repository.dart';
import 'data/local_device_registration_store.dart';
import 'data/local_home_widget_service.dart';
import 'data/local_system_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  final notificationService = LocalSystemNotificationService();
  final registrationStore = LocalDeviceRegistrationStore();
  final homeWidgetService = LocalHomeWidgetService();
  await notificationService.initialize();
  final registeredDeviceId = await registrationStore.loadDeviceId();

  runApp(
    KitchenGuardApp(
      notificationService: notificationService,
      homeWidgetService: homeWidgetService,
      initialSetupCompleted: registeredDeviceId != null,
      initialDeviceId: registeredDeviceId,
      onSetupCompleted: registrationStore.saveDeviceId,
      repositoryBuilder: (deviceId, notificationService) =>
          FirestoreDeviceRepository(
            deviceId: deviceId,
            notificationService: notificationService,
          ),
    ),
  );
}

@pragma('vm:entry-point')
Future<void> homeWidgetBackgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  final homeWidgetService = LocalHomeWidgetService();
  DeviceRepository? repository;

  try {
    await Firebase.initializeApp();
    final deviceId = await LocalDeviceRegistrationStore().loadDeviceId();
    if (deviceId == null) return;

    repository = FirestoreDeviceRepository(deviceId: deviceId);
    await _waitForDeviceConnection(repository);
    await homeWidgetService.startListening(
      (action) => executeHomeWidgetAction(repository!, action),
    );
    await homeWidgetService.update(repository.snapshot);
  } on Exception {
    // The receiver timeout closes the engine if Firebase is temporarily unavailable.
  } finally {
    homeWidgetService.stopListening();
    repository?.dispose();
    await homeWidgetService.completeBackgroundAction();
  }
}

Future<void> _waitForDeviceConnection(DeviceRepository repository) async {
  if (repository.snapshot.connection == DeviceConnection.online) return;

  final completer = Completer<void>();
  void handleSnapshot() {
    if (!completer.isCompleted &&
        repository.snapshot.connection == DeviceConnection.online) {
      completer.complete();
    }
  }

  repository.addListener(handleSnapshot);
  try {
    await completer.future.timeout(const Duration(seconds: 4));
  } on TimeoutException {
    // The command guard safely ignores actions while the device is offline.
  } finally {
    repository.removeListener(handleSnapshot);
  }
}
