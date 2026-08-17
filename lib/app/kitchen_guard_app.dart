import 'dart:async';

import 'package:flutter/material.dart';

import '../core/models/device_snapshot.dart';
import '../core/repositories/device_repository.dart';
import '../core/services/home_widget_service.dart';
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
    this.homeWidgetService = const NoopHomeWidgetService(),
    this.qrScannerBuilder,
    this.initialSetupCompleted = false,
    this.onSetupCompleted,
  });

  final DeviceRepository? repository;
  final SystemNotificationService notificationService;
  final HomeWidgetService homeWidgetService;
  final QrScannerBuilder? qrScannerBuilder;
  final bool initialSetupCompleted;
  final Future<void> Function()? onSetupCompleted;

  @override
  State<KitchenGuardApp> createState() => _KitchenGuardAppState();
}

class _KitchenGuardAppState extends State<KitchenGuardApp>
    with WidgetsBindingObserver {
  late final DeviceRepository _repository;
  late final bool _ownsRepository;
  late bool _setupCompleted;
  final _navigatorKey = GlobalKey<NavigatorState>();
  Timer? _homeWidgetSyncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.notificationService.setAppInForeground(true);
    _ownsRepository = widget.repository == null;
    _repository =
        widget.repository ??
        MockDeviceRepository(notificationService: widget.notificationService);
    _repository.addListener(_scheduleHomeWidgetSync);
    _setupCompleted = widget.initialSetupCompleted;
    unawaited(widget.homeWidgetService.startListening(_handleHomeWidgetAction));
    _syncHomeWidget();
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
    _homeWidgetSyncTimer?.cancel();
    widget.homeWidgetService.stopListening();
    _repository.removeListener(_scheduleHomeWidgetSync);
    if (_ownsRepository) {
      _repository.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: '헤스티아',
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
    final onSetupCompleted = widget.onSetupCompleted;
    if (onSetupCompleted != null) {
      unawaited(_persistSetupCompleted(onSetupCompleted));
    }
  }

  Future<void> _persistSetupCompleted(
    Future<void> Function() onSetupCompleted,
  ) async {
    try {
      await onSetupCompleted();
    } on Exception {
      // A temporary storage failure should not send the user back to setup now.
    }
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

  void _scheduleHomeWidgetSync() {
    if (_homeWidgetSyncTimer?.isActive ?? false) return;
    _homeWidgetSyncTimer = Timer(const Duration(seconds: 5), _syncHomeWidget);
  }

  void _syncHomeWidget() {
    unawaited(widget.homeWidgetService.update(_repository.snapshot));
  }

  Future<void> _handleHomeWidgetAction(HomeWidgetAction action) async {
    final snapshot = _repository.snapshot;
    if (snapshot.connection != DeviceConnection.online ||
        snapshot.commandState == CommandState.pending) {
      return;
    }

    switch (action) {
      case HomeWidgetAction.togglePower:
        await _repository.setPower(!snapshot.isPoweredOn);
      case HomeWidgetAction.toggleCooking:
        if (snapshot.isCooking) {
          await _repository.finishCooking();
        } else {
          if (!snapshot.isPoweredOn) {
            await _repository.setPower(true);
          }
          if (_repository.snapshot.isPoweredOn) {
            await _repository.startCooking();
          }
        }
      case HomeWidgetAction.emergencyStop:
        await _repository.emergencyStop();
    }
    await widget.homeWidgetService.update(_repository.snapshot);
  }
}
