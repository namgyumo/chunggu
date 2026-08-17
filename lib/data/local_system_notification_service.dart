import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../core/models/guard_notification.dart';
import '../core/services/system_notification_service.dart';

class LocalSystemNotificationService implements SystemNotificationService {
  LocalSystemNotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const _timerNotificationId = 2100;
  static const _timerFinishedNotificationId = 2101;

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  bool _isAppInForeground = true;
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
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin
                >()
                ?.requestNotificationsPermission() ??
            false;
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
  void setAppInForeground(bool isInForeground) {
    _isAppInForeground = isInForeground;
  }

  @override
  Future<void> showGuardNotification(GuardNotification notification) async {
    if (!_initialized || _isAppInForeground) return;

    final isDanger = notification.level != AlertLevel.info;
    await _plugin.show(
      id: _nextGuardNotificationId++,
      title: notification.title,
      body: notification.message,
      payload: 'guard:${notification.id}',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          isDanger ? 'kitchen_guard_danger' : 'kitchen_guard_status',
          isDanger ? '안전 경고' : '기기 상태',
          channelDescription: isDanger
              ? '과열, 자동 종료, 긴급 정지 알림'
              : '인덕션과 조리 상태 알림',
          importance: isDanger ? Importance.max : Importance.defaultImportance,
          priority: isDanger ? Priority.high : Priority.defaultPriority,
          category: isDanger
              ? AndroidNotificationCategory.alarm
              : AndroidNotificationCategory.status,
        ),
        iOS: const DarwinNotificationDetails(),
        macOS: const DarwinNotificationDetails(),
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

    await _plugin.show(
      id: _timerNotificationId,
      title: '조리 타이머 진행 중',
      body: '남은 시간이 끝나면 조리를 자동으로 종료합니다.',
      payload: 'cooking-timer',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'kitchen_guard_timer',
          '조리 타이머',
          channelDescription: '진행 중인 조리 타이머와 종료 알림',
          importance: Importance.low,
          priority: Priority.low,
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
          category: AndroidNotificationCategory.stopwatch,
        ),
        iOS: const DarwinNotificationDetails(presentSound: false),
        macOS: const DarwinNotificationDetails(presentSound: false),
      ),
    );

    await _plugin.zonedSchedule(
      id: _timerFinishedNotificationId,
      title: '조리 타이머가 끝났어요',
      body: '설정한 시간이 끝나 조리를 자동으로 종료했습니다.',
      payload: 'cooking-timer-finished',
      scheduledDate: tz.TZDateTime.from(endsAt.toUtc(), tz.UTC),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'kitchen_guard_timer_finished',
          '타이머 종료',
          channelDescription: '조리 타이머가 끝났을 때 표시되는 알림',
          importance: Importance.high,
          priority: Priority.high,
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
          'kitchen_guard_timer_finished',
          '타이머 종료',
          channelDescription: '조리 타이머가 끝났을 때 표시되는 알림',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.alarm,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
    );
  }
}
