import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app/kitchen_guard_app.dart';
import 'data/firestore/firestore_device_repository.dart';
import 'data/local_system_notification_service.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final notificationService = LocalSystemNotificationService();
  await notificationService.initialize();
  // 저장소는 QR/직접입력 등록 화면이 끝나고 deviceId 를 알게 된 뒤에
  // 만들어진다 (kitchen_guard_app.dart 의 _completeSetup 참고). 실제 앱은
  // Firestore를 쓰도록 여기서 명시한다 (기본값은 테스트용 Mock).
  runApp(KitchenGuardApp(
    notificationService: notificationService,
    repositoryBuilder: (deviceId, notificationService) =>
        FirestoreDeviceRepository(
          deviceId: deviceId,
          notificationService: notificationService,
        ),
  ));
}
