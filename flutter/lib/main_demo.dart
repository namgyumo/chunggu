import 'package:flutter/material.dart';

import 'app/kitchen_guard_app.dart';
import 'data/local_home_widget_service.dart';
import 'data/local_system_notification_service.dart';

/// Firebase 설정 없이 UI와 로컬 제어 흐름을 확인하는 설치 테스트용 진입점.
/// 실서비스 APK는 반드시 `lib/main.dart`로 빌드한다.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final notificationService = LocalSystemNotificationService();
  await notificationService.initialize();

  runApp(
    KitchenGuardApp(
      notificationService: notificationService,
      homeWidgetService: LocalHomeWidgetService(),
      initialSetupCompleted: true,
    ),
  );
}
