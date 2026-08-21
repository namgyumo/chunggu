import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../core/models/guard_notification.dart';
import '../core/services/system_notification_service.dart';

class LocalSystemNotificationService implements SystemNotificationService {
  LocalSystemNotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const _timerNotificationId = 2100;
  static const _timerFinishedNotificationId = 2101;
  static const _notificationSettingsChannel = MethodChannel(
    'com.kitchenguard.kitchen_guard/notification_settings',
  );
  static const _liveActivityChannel = MethodChannel(
    'com.kitchenguard.kitchen_guard/live_activity',
  );
  static const _cookingTimerChannel = MethodChannel(
    'com.kitchenguard.kitchen_guard/cooking_timer',
  );

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  int _nextGuardNotificationId = 3000;

  @override
  Future<void> initialize() async {
    tz_data.initializeTimeZones();
    const initializationSettings = InitializationSettings(
      android: AndroidInitializationSettings('ic_notification'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestSoundPermission: false,
        requestBadgePermission: false,
      ),
      macOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestSoundPermission: false,
        requestBadgePermission: false,
      ),
    );
    _initialized =
        await _plugin.initialize(settings: initializationSettings) ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_initialized || kIsWeb) return false;

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final androidPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final notificationsGranted =
            await androidPlugin?.requestNotificationsPermission() ?? false;
        return notificationsGranted;
      case TargetPlatform.iOS:
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin
                >()
                ?.requestPermissions(alert: true, sound: true, badge: true) ??
            false;
      case TargetPlatform.macOS:
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  MacOSFlutterLocalNotificationsPlugin
                >()
                ?.requestPermissions(alert: true, sound: true, badge: true) ??
            false;
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return true;
    }
  }

  @override
  Future<bool> openNotificationSettings() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return false;
    }
    try {
      return await _notificationSettingsChannel.invokeMethod<bool>(
            'openNotificationSettings',
          ) ??
          false;
    } on Exception {
      return false;
    }
  }

  @override
  void setAppInForeground(bool isInForeground) {}

  @override
  Future<void> showGuardNotification(GuardNotification notification) async {
    if (!_initialized) return;

    final isSafetyAlert = notification.level != AlertLevel.info;
    await _plugin.show(
      id: _nextGuardNotificationId++,
      title: notification.title,
      body: notification.message,
      payload: 'guard:${notification.id}',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          isSafetyAlert
              ? 'kitchen_guard_safety_popup_v4'
              : 'kitchen_guard_status_popup_v4',
          isSafetyAlert ? '안전 경고 팝업' : '기기 상태 팝업',
          channelDescription: isSafetyAlert
              ? '과열, 자동 종료, 긴급 정지 알림'
              : '인덕션과 조리 상태 알림',
          importance: Importance.max,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          enableLights: true,
          playSound: true,
          enableVibration: true,
          ticker: notification.title,
          styleInformation: BigTextStyleInformation(notification.message),
          audioAttributesUsage: AudioAttributesUsage.notification,
          category: isSafetyAlert
              ? AndroidNotificationCategory.alarm
              : AndroidNotificationCategory.status,
        ),
        iOS: const DarwinNotificationDetails(),
        macOS: const DarwinNotificationDetails(),
      ),
    );
  }

  @override
  Future<void> showCookingInProgress(DateTime startedAt) async {
    if (!_initialized) return;

    await _cancelLiveActivity();
    await _cancelAndroidCookingTimer();
    await _plugin.cancel(id: _timerFinishedNotificationId);
    await _plugin.show(
      id: _timerNotificationId,
      title: '인덕션 조리 중',
      body: '조리를 종료할 때까지 헤스티아가 안전 상태를 모니터링합니다.',
      payload: 'cooking-in-progress',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'kitchen_guard_timer_status_v3',
          '조리 및 타이머 상태',
          channelDescription: '진행 중인 조리와 조리 타이머 상태',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          playSound: false,
          enableVibration: false,
          ongoing: true,
          autoCancel: false,
          onlyAlertOnce: true,
          showWhen: true,
          when: startedAt.millisecondsSinceEpoch,
          usesChronometer: true,
          chronometerCountDown: false,
          visibility: NotificationVisibility.public,
          ticker: '인덕션 조리 중',
          category: AndroidNotificationCategory.service,
        ),
        iOS: const DarwinNotificationDetails(presentSound: false),
        macOS: const DarwinNotificationDetails(presentSound: false),
      ),
    );
  }

  @override
  Future<void> showCookingTimer(DateTime endsAt) async {
    if (!_initialized || !endsAt.isAfter(DateTime.now())) return;

    await cancelCookingTimer();
    final remainingMilliseconds = endsAt
        .difference(DateTime.now())
        .inMilliseconds
        .clamp(1000, 2147483647);

    final shownNatively = await _showAndroidCookingTimer(endsAt);
    if (!shownNatively) {
      await _plugin.show(
        id: _timerNotificationId,
        title: '조리 타이머 진행 중',
        body: '남은 시간이 끝나면 조리를 자동으로 종료합니다.',
        payload: 'cooking-timer',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'kitchen_guard_timer_status_v3',
            '조리 및 타이머 상태',
            channelDescription: '진행 중인 조리와 조리 타이머 상태',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            playSound: false,
            enableVibration: false,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            showWhen: true,
            when: endsAt.millisecondsSinceEpoch,
            usesChronometer: true,
            chronometerCountDown: true,
            timeoutAfter: remainingMilliseconds,
            visibility: NotificationVisibility.public,
            ticker: '조리 타이머 진행 중',
            category: AndroidNotificationCategory.stopwatch,
          ),
          iOS: const DarwinNotificationDetails(presentSound: false),
          macOS: const DarwinNotificationDetails(presentSound: false),
        ),
      );
    }
    await _showLiveActivity(endsAt);

    await _plugin.zonedSchedule(
      id: _timerFinishedNotificationId,
      title: '조리 타이머가 끝났어요',
      body: '설정한 시간이 끝나 조리를 자동으로 종료했습니다.',
      payload: 'cooking-timer-finished',
      scheduledDate: tz.TZDateTime.from(endsAt.toUtc(), tz.UTC),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'kitchen_guard_timer_finished_popup_v4',
          '타이머 종료 알림',
          channelDescription: '조리 타이머가 끝났을 때 표시되는 알림',
          importance: Importance.max,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          enableLights: true,
          playSound: true,
          enableVibration: true,
          ticker: '조리 타이머 종료',
          audioAttributesUsage: AudioAttributesUsage.notification,
          category: AndroidNotificationCategory.alarm,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  @override
  Future<void> cancelCookingTimer() async {
    if (!_initialized) return;
    await _cancelLiveActivity();
    await _cancelAndroidCookingTimer();
    await _plugin.cancel(id: _timerNotificationId);
    await _plugin.cancel(id: _timerFinishedNotificationId);
  }

  @override
  Future<void> finishCookingTimer(GuardNotification notification) async {
    if (!_initialized) return;
    await cancelCookingTimer();
    await _plugin.show(
      id: _timerFinishedNotificationId,
      title: notification.title,
      body: notification.message,
      payload: 'guard:${notification.id}',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'kitchen_guard_timer_finished_popup_v4',
          '타이머 종료 알림',
          channelDescription: '조리 타이머가 끝났을 때 표시되는 알림',
          importance: Importance.max,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          enableLights: true,
          playSound: true,
          enableVibration: true,
          ticker: '조리 타이머 종료',
          audioAttributesUsage: AudioAttributesUsage.notification,
          category: AndroidNotificationCategory.alarm,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<void> _showLiveActivity(DateTime endsAt) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;

    try {
      await _liveActivityChannel.invokeMethod<void>('show', {
        'endsAt': endsAt.millisecondsSinceEpoch,
      });
    } on Exception {
      // The regular system notification remains as a compatible fallback.
    }
  }

  Future<void> _cancelLiveActivity() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;

    try {
      await _liveActivityChannel.invokeMethod<void>('cancel');
    } on Exception {
      // The plugin cancellation below still removes the fallback notification.
    }
  }

  Future<bool> _showAndroidCookingTimer(DateTime endsAt) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;

    try {
      await _cookingTimerChannel.invokeMethod<void>('show', {
        'endsAt': endsAt.millisecondsSinceEpoch,
      });
      return true;
    } on Exception {
      return false;
    }
  }

  Future<void> _cancelAndroidCookingTimer() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    try {
      await _cookingTimerChannel.invokeMethod<void>('cancel');
    } on Exception {
      // The plugin cancellation below still removes the fallback notification.
    }
  }
}
