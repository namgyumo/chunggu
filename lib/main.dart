import 'package:flutter/material.dart';

import 'app/kitchen_guard_app.dart';
import 'data/local_system_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final notificationService = LocalSystemNotificationService();
  await notificationService.initialize();
  runApp(KitchenGuardApp(notificationService: notificationService));
}
