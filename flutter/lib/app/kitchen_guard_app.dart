import 'dart:async';

import 'package:flutter/material.dart';

import '../core/repositories/device_repository.dart';
import '../core/services/home_widget_service.dart';
import '../core/services/system_notification_service.dart';
import '../data/mock/mock_device_repository.dart';
import '../features/onboarding/device_registration_flow.dart';
import '../features/shell/app_shell.dart';
import 'theme/app_theme.dart';

/// 등록 화면에서 정규화된 기기 키(예: "INDUCTION-01")를 받아 실제
/// [DeviceRepository]를 만든다. 실제 앱(main.dart)은 이 값으로
/// [FirestoreDeviceRepository]를 넘기고, 테스트/데모는 기본값(Mock)을 쓴다.
typedef DeviceRepositoryBuilder =
    DeviceRepository Function(
      String deviceId,
      SystemNotificationService notificationService,
    );

DeviceRepository _defaultRepositoryBuilder(
  String deviceId,
  SystemNotificationService notificationService,
) {
  return MockDeviceRepository(notificationService: notificationService);
}

class KitchenGuardApp extends StatefulWidget {
  const KitchenGuardApp({
    super.key,
    this.repository,
    this.repositoryBuilder = _defaultRepositoryBuilder,
    this.notificationService = const NoopSystemNotificationService(),
    this.homeWidgetService = const NoopHomeWidgetService(),
    this.qrScannerBuilder,
    this.initialSetupCompleted = false,
    this.initialDeviceId,
    this.onSetupCompleted,
  });

  /// 테스트나 특수한 경우에 저장소를 직접 주입할 때 사용. 지정하면 QR 등록
  /// 화면 없이 곧바로 이 저장소로 시작한다 (initialSetupCompleted 와 함께 사용).
  final DeviceRepository? repository;

  /// QR/직접입력으로 등록이 끝난 뒤, 그 deviceId로 실제 저장소를 만드는 팩토리.
  final DeviceRepositoryBuilder repositoryBuilder;
  final SystemNotificationService notificationService;
  final HomeWidgetService homeWidgetService;
  final QrScannerBuilder? qrScannerBuilder;
  final bool initialSetupCompleted;
  final String? initialDeviceId;
  final Future<void> Function(String deviceId)? onSetupCompleted;

  @override
  State<KitchenGuardApp> createState() => _KitchenGuardAppState();
}

class _KitchenGuardAppState extends State<KitchenGuardApp>
    with WidgetsBindingObserver {
  DeviceRepository? _repository;
  late final bool _ownsRepository;
  late bool _setupCompleted;
  final _navigatorKey = GlobalKey<NavigatorState>();
  Timer? _homeWidgetSyncTimer;
  Timer? _cookingNotificationRefreshTimer;
  Timer? _safetyRetryTimer;
  String? _cookingNotificationSignature;
  DateTime? _fallbackCookingStartedAt;
  bool _forcedShutdownInProgress = false;
  bool _forcedShutdownHandled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.notificationService.setAppInForeground(true);
    _ownsRepository = widget.repository == null;
    if (widget.repository != null) {
      _repository = widget.repository;
      _setupCompleted = widget.initialSetupCompleted;
    } else if (widget.initialSetupCompleted) {
      _repository = widget.repositoryBuilder(
        widget.initialDeviceId ?? 'induction-01',
        widget.notificationService,
      );
      _setupCompleted = true;
    } else {
      // 실제 앱 흐름: QR 등록이 끝나야 deviceId를 알 수 있으므로 그때까지
      // 저장소를 만들지 않는다.
      _repository = null;
      _setupCompleted = false;
    }
    _repository?.addListener(_handleRepositoryChanged);
    _syncCookingNotification();
    _evaluateForcedSafetyShutdown();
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
    _cookingNotificationRefreshTimer?.cancel();
    _safetyRetryTimer?.cancel();
    widget.homeWidgetService.stopListening();
    _repository?.removeListener(_handleRepositoryChanged);
    if (_ownsRepository) {
      _repository?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: '헤스티아',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 420),
        child: _setupCompleted && repository != null
            ? AppShell(key: const ValueKey('app-shell'), repository: repository)
            : DeviceRegistrationFlow(
                key: const ValueKey('device-setup'),
                qrScannerBuilder: widget.qrScannerBuilder,
                onCompleted: _completeSetup,
              ),
      ),
    );
  }

  void _completeSetup(String? deviceKey) {
    // 등록을 건너뛰었으면(deviceKey == null) 지금 유일하게 존재하는 실제
    // 기기의 deviceId를 기본값으로 쓴다. QR/직접입력으로 등록했으면 그 키를
    // 소문자로 바꿔 deviceId로 쓴다 (예: "INDUCTION-01" -> "induction-01").
    final deviceId = deviceKey?.toLowerCase() ?? 'induction-01';
    final repository = widget.repositoryBuilder(
      deviceId,
      widget.notificationService,
    );
    setState(() {
      _repository = repository;
      _setupCompleted = true;
    });
    repository.addListener(_handleRepositoryChanged);
    _syncCookingNotification();
    _evaluateForcedSafetyShutdown();
    _syncHomeWidget();

    final onSetupCompleted = widget.onSetupCompleted;
    if (onSetupCompleted != null) {
      unawaited(_persistSetupCompleted(onSetupCompleted, deviceId));
    }
  }

  Future<void> _persistSetupCompleted(
    Future<void> Function(String deviceId) onSetupCompleted,
    String deviceId,
  ) async {
    try {
      await onSetupCompleted(deviceId);
    } on Exception {
      // A temporary storage failure should not send the user back to setup now.
    }
  }

  void _scheduleHomeWidgetSync() {
    if (_homeWidgetSyncTimer?.isActive ?? false) return;
    _homeWidgetSyncTimer = Timer(const Duration(seconds: 5), _syncHomeWidget);
  }

  void _handleRepositoryChanged() {
    _scheduleHomeWidgetSync();
    _syncCookingNotification();
    _evaluateForcedSafetyShutdown();
  }

  void _syncCookingNotification() {
    final repository = _repository;
    if (repository == null) return;

    final snapshot = repository.snapshot;
    final now = DateTime.now();
    final timerEndsAt = snapshot.timerEndsAt?.isAfter(now) == true
        ? snapshot.timerEndsAt
        : null;

    if (!snapshot.isCooking) {
      _fallbackCookingStartedAt = null;
      _cookingNotificationRefreshTimer?.cancel();
      const signature = 'idle';
      if (_cookingNotificationSignature == signature) return;
      _cookingNotificationSignature = signature;
      unawaited(widget.notificationService.cancelCookingTimer());
      return;
    }

    final startedAt =
        snapshot.cookingStartedAt ?? (_fallbackCookingStartedAt ??= now);
    final signature =
        'cooking:${startedAt.millisecondsSinceEpoch}:'
        '${timerEndsAt?.millisecondsSinceEpoch ?? 0}';
    if (_cookingNotificationSignature == signature) return;
    _cookingNotificationSignature = signature;

    _cookingNotificationRefreshTimer?.cancel();
    if (timerEndsAt != null) {
      final refreshAfter =
          timerEndsAt.difference(now) + const Duration(seconds: 1);
      _cookingNotificationRefreshTimer = Timer(refreshAfter, () {
        _cookingNotificationSignature = null;
        _syncCookingNotification();
      });
      unawaited(widget.notificationService.showCookingTimer(timerEndsAt));
    } else {
      unawaited(widget.notificationService.showCookingInProgress(startedAt));
    }
  }

  void _evaluateForcedSafetyShutdown() {
    final repository = _repository;
    if (repository == null) return;

    if (!repository.snapshot.requiresForcedSafetyShutdown) {
      _forcedShutdownHandled = false;
      return;
    }
    if (_forcedShutdownHandled || _forcedShutdownInProgress) return;

    _forcedShutdownHandled = true;
    _forcedShutdownInProgress = true;
    unawaited(_performForcedSafetyShutdown(repository));
  }

  Future<void> _performForcedSafetyShutdown(DeviceRepository repository) async {
    try {
      await repository.emergencyStop();
    } on Exception {
      if (!mounted || !identical(_repository, repository)) return;
      _forcedShutdownHandled = false;
      _safetyRetryTimer?.cancel();
      _safetyRetryTimer = Timer(
        const Duration(seconds: 2),
        _evaluateForcedSafetyShutdown,
      );
    } finally {
      _forcedShutdownInProgress = false;
    }
  }

  void _syncHomeWidget() {
    final repository = _repository;
    if (repository == null) return;
    unawaited(widget.homeWidgetService.update(repository.snapshot));
  }

  Future<void> _handleHomeWidgetAction(HomeWidgetAction action) async {
    final repository = _repository;
    if (repository == null) return;

    await executeHomeWidgetAction(repository, action);
    await widget.homeWidgetService.update(repository.snapshot);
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
