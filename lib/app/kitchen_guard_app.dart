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
    this.initialSetupCompleted = false,
  });

  final DeviceRepository? repository;
  final SystemNotificationService notificationService;
  final bool initialSetupCompleted;

  @override
  State<KitchenGuardApp> createState() => _KitchenGuardAppState();
}

class _KitchenGuardAppState extends State<KitchenGuardApp>
    with WidgetsBindingObserver {
  late final DeviceRepository _repository;
  late final bool _ownsRepository;
  late bool _setupCompleted;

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
    if (_setupCompleted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(widget.notificationService.requestPermission());
      });
    }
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
                onCompleted: _completeSetup,
              ),
      ),
    );
  }

  void _completeSetup() {
    unawaited(widget.notificationService.requestPermission());
    setState(() => _setupCompleted = true);
  }
}
