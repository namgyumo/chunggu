import 'package:flutter/material.dart';

import 'app/kitchen_guard_app.dart';
import 'data/local_device_registration_store.dart';
import 'data/local_home_widget_service.dart';
import 'data/local_system_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final notificationService = LocalSystemNotificationService();
  final registrationStore = LocalDeviceRegistrationStore();
  final homeWidgetService = LocalHomeWidgetService();
  await notificationService.initialize();
  final initialSetupCompleted = await registrationStore
      .isRegistrationCompleted();
  runApp(
    KitchenGuardApp(
      notificationService: notificationService,
      homeWidgetService: homeWidgetService,
      initialSetupCompleted: initialSetupCompleted,
      onSetupCompleted: registrationStore.markRegistrationCompleted,
    ),
  );
}
