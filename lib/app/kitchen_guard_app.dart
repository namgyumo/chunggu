import 'dart:async';

import 'package:flutter/material.dart';

import '../core/repositories/device_repository.dart';
import '../core/services/system_notification_service.dart';
import '../data/mock/mock_device_repository.dart';
import '../features/onboarding/device_registration_flow.dart';
import '../features/shell/app_shell.dart';
import 'theme/app_theme.dart';

class KitchenGuardApp extends StatefulWidget {
  const KitchenGuardApp({
    super.key,
    this.repository,
    this.notificationService = const NoopSystemNotificationService(),
    this.qrScannerBuilder,
    this.initialSetupCompleted = false,
  });

  final DeviceRepository? repository;
  final SystemNotificationService notificationService;
  final QrScannerBuilder? qrScannerBuilder;
  final bool initialSetupCompleted;

  @override
  State<KitchenGuardApp> createState() => _KitchenGuardAppState();
}

class _KitchenGuardAppState extends State<KitchenGuardApp>
    with WidgetsBindingObserver {
  late final DeviceRepository _repository;
  late final bool _ownsRepository;
  late bool _setupCompleted;
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.notificationService.setAppInForeground(true);
    _ownsRepository = widget.repository == null;
    _repository =
        widget.repository ??
        MockDeviceRepository(notificationService: widget.notificationService);
    _setupCompleted = widget.initialSetupCompleted;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_requestStartupPermissions());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.notificationService.setAppInForeground(
      state == AppLifecycleState.resumed,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsRepository) {
      _repository.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: '키친가드',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 420),
        child: _setupCompleted
            ? AppShell(
                key: const ValueKey('app-shell'),
                repository: _repository,
              )
            : DeviceRegistrationFlow(
                key: const ValueKey('device-setup'),
                qrScannerBuilder: widget.qrScannerBuilder,
                onCompleted: _completeSetup,
              ),
      ),
    );
  }

  void _completeSetup() {
    setState(() => _setupCompleted = true);
  }

  Future<void> _requestStartupPermissions() async {
    final notificationsGranted = await widget.notificationService
        .requestPermission();
    final navigatorContext = _navigatorKey.currentContext;
    if (!mounted || navigatorContext == null || !navigatorContext.mounted) {
      return;
    }

    if (!notificationsGranted) {
      final openSettings = await showDialog<bool>(
        context: navigatorContext,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.notifications_active_outlined),
          title: const Text('알림 권한이 필요해요'),
          content: const Text('조리 종료와 위험 상황을 앱 밖과 잠금화면에서도 받으려면 알림을 허용해 주세요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('나중에'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('설정 열기'),
            ),
          ],
        ),
      );
      if (openSettings == true) {
        await widget.notificationService.openNotificationSettings();
      }
      return;
    }
  }
}
