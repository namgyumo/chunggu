import 'dart:async';
import 'dart:math' as math;

import '../../core/models/cooking_session.dart';
import '../../core/models/device_snapshot.dart';
import '../../core/models/guard_notification.dart';
import '../../core/models/safety_policy.dart';
import '../../core/repositories/device_repository.dart';
import '../../core/services/system_notification_service.dart';

class MockDeviceRepository extends DeviceRepository {
  MockDeviceRepository({
    this.notificationService = const NoopSystemNotificationService(),
  }) {
    final now = DateTime.now();
    _snapshot = DeviceSnapshot(
      name: '우리 집 인덕션',
      isPoweredOn: true,
      isCooking: true,
      currentTemperature: 82,
      heatLevel: 7,
      flameDetected: false,
      coPpm: 3,
      connection: DeviceConnection.online,
      lastUpdated: now.subtract(const Duration(seconds: 8)),
      temperatureHistory: const [31, 36, 43, 49, 58, 66, 72, 78, 82],
      cookingStartedAt: now.subtract(const Duration(minutes: 10)),
    );
    _sessions = [
      CookingSession(
        id: 'session-1',
        startedAt: now.subtract(const Duration(hours: 3)),
        durationMinutes: 34,
        maxTemperature: 146,
        averageHeatLevel: 6.2,
        wasStoppedSafely: true,
      ),
      CookingSession(
        id: 'session-2',
        startedAt: now.subtract(const Duration(days: 1, hours: 2)),
        durationMinutes: 21,
        maxTemperature: 118,
        averageHeatLevel: 4.8,
        wasStoppedSafely: true,
      ),
      CookingSession(
        id: 'session-3',
        startedAt: now.subtract(const Duration(days: 3, hours: 5)),
        durationMinutes: 48,
        maxTemperature: 203,
        averageHeatLevel: 7.1,
        wasStoppedSafely: false,
      ),
    ];
    _notifications = [
      GuardNotification(
        id: 'alert-1',
        title: '조리가 안전하게 종료됐어요',
        message: '34분 동안 사용 후 조리가 종료되었습니다.',
        level: AlertLevel.info,
        createdAt: now.subtract(const Duration(hours: 2)),
        isRead: false,
        actionTaken: '조리 종료 확인',
      ),
      GuardNotification(
        id: 'alert-2',
        title: '높은 온도가 감지됐어요',
        message: '냄비 표면 온도가 200°C를 넘었습니다.',
        level: AlertLevel.warning,
        createdAt: now.subtract(const Duration(days: 3, hours: 5)),
        isRead: false,
        type: GuardNotificationType.temperatureWarning,
        measuredTemperature: 201,
        temperatureLimit: 200,
      ),
      GuardNotification(
        id: 'alert-3',
        title: '자동으로 조리를 종료했어요',
        message: '과열 위험을 감지해 인덕션을 정지했습니다.',
        level: AlertLevel.danger,
        createdAt: now.subtract(const Duration(days: 3, hours: 5, minutes: 2)),
        isRead: true,
        type: GuardNotificationType.automaticShutdown,
        measuredTemperature: 203,
        temperatureLimit: 200,
        actionTaken: '자동 조리 종료 완료',
      ),
      GuardNotification(
        id: 'alert-4',
        title: '기기가 다시 연결됐어요',
        message: '센서 데이터 수신이 정상적으로 재개됐습니다.',
        level: AlertLevel.info,
        createdAt: now.subtract(const Duration(days: 5)),
        isRead: true,
        type: GuardNotificationType.connection,
      ),
    ];
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  late DeviceSnapshot _snapshot;
  final SystemNotificationService notificationService;
  late final List<CookingSession> _sessions;
  late List<GuardNotification> _notifications;
  Timer? _ticker;
  int _commandToken = 0;
  int _sessionSequence = 100;
  int _notificationSequence = 100;
  int _tickCount = 0;
  bool _temperatureWarningSent = false;
  bool _dangerAlertsEnabled = true;
  bool _statusAlertsEnabled = true;

  @override
  DeviceSnapshot get snapshot => _snapshot;

  @override
  List<CookingSession> get sessions => List.unmodifiable(_sessions);

  @override
  List<GuardNotification> get notifications =>
      List.unmodifiable(_notifications);

  @override
  bool get dangerAlertsEnabled => _dangerAlertsEnabled;

  @override
  bool get statusAlertsEnabled => _statusAlertsEnabled;

  @override
  Future<void> setPower(bool enabled) async {
    if (_snapshot.connection == DeviceConnection.offline ||
        _snapshot.isPoweredOn == enabled) {
      return;
    }
    final token = ++_commandToken;
    _setPending(enabled ? '전원 켜는 중' : '전원 끄는 중');
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (token != _commandToken) return;
    final changedAt = DateTime.now();
    if (!enabled && _snapshot.isCooking) {
      _recordCookingSession(endedAt: changedAt, wasStoppedSafely: true);
    }
    _snapshot = _snapshot.copyWith(
      isPoweredOn: enabled,
      isCooking: false,
      heatLevel: 0,
      lastUpdated: changedAt,
      clearCookingStartedAt: true,
      clearTimer: true,
      commandState: CommandState.applied,
      commandMessage: enabled ? '전원이 켜졌어요' : '전원이 꺼졌어요',
    );
    _temperatureWarningSent = false;
    if (!enabled) {
      unawaited(notificationService.cancelCookingTimer());
      _addNotification(
        title: '인덕션 전원이 꺼졌어요',
        message: '사용자 조작으로 기기 전원이 꺼졌습니다.',
        level: AlertLevel.info,
        actionTaken: '전원 끄기 확인',
      );
    }
    notifyListeners();
  }

  @override
  Future<void> startCooking() async {
    if (!_snapshot.isPoweredOn ||
        _snapshot.isCooking ||
        _snapshot.connection == DeviceConnection.offline) {
      return;
    }
    final token = ++_commandToken;
    _setPending('조리 시작 중');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (token != _commandToken) return;
    final startedAt = DateTime.now();
    _snapshot = _snapshot.copyWith(
      isCooking: true,
      heatLevel: 1,
      cookingStartedAt: startedAt,
      lastUpdated: startedAt,
      commandState: CommandState.applied,
      commandMessage: '조리를 시작했어요',
    );
    _temperatureWarningSent = false;
    _addNotification(
      title: '조리를 시작했어요',
      message: '${_clockLabel(startedAt)}에 가열을 시작했습니다.',
      level: AlertLevel.info,
      actionTaken: '조리 시작 확인',
    );
    notifyListeners();
  }

  @override
  Future<void> finishCooking() async {
    if (!_snapshot.isCooking ||
        _snapshot.connection == DeviceConnection.offline) {
      return;
    }
    final token = ++_commandToken;
    _setPending('조리 종료 중');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (token != _commandToken) return;
    final endedAt = DateTime.now();
    final startedAt = _snapshot.cookingStartedAt;
    _recordCookingSession(endedAt: endedAt, wasStoppedSafely: true);
    _snapshot = _snapshot.copyWith(
      isCooking: false,
      heatLevel: 0,
      clearTimer: true,
      clearCookingStartedAt: true,
      lastUpdated: endedAt,
      commandState: CommandState.applied,
      commandMessage: '조리가 종료됐어요',
    );
    unawaited(notificationService.cancelCookingTimer());
    _addNotification(
      title: '조리가 종료됐어요',
      message: startedAt == null
          ? '${_clockLabel(endedAt)}에 조리를 종료했습니다.'
          : '${_clockLabel(startedAt)} 시작 · ${_clockLabel(endedAt)} 종료',
      level: AlertLevel.info,
      actionTaken: '가열 종료 확인',
    );
    notifyListeners();
  }

  @override
  Future<void> setHeatLevel(int level) async {
    if (!_snapshot.isCooking ||
        _snapshot.connection == DeviceConnection.offline) {
      return;
    }
    final nextLevel = level.clamp(1, 9).toInt();
    final token = ++_commandToken;
    _snapshot = _snapshot.copyWith(
      heatLevel: nextLevel,
      commandState: CommandState.pending,
      commandMessage: '화력 변경 중',
    );
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (token != _commandToken) return;
    _snapshot = _snapshot.copyWith(
      lastUpdated: DateTime.now(),
      commandState: CommandState.applied,
      commandMessage: '화력이 $nextLevel단으로 설정됐어요',
    );
    notifyListeners();
  }

  @override
  Future<void> setTemperatureProtectionEnabled(bool enabled) async {
    if (_snapshot.connection == DeviceConnection.offline ||
        _snapshot.safetyPolicy.temperatureProtectionEnabled == enabled) {
      return;
    }
    final token = ++_commandToken;
    _setPending(enabled ? '온도 보호 켜는 중' : '온도 보호 끄는 중');
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (token != _commandToken) return;

    _snapshot = _snapshot.copyWith(
      safetyPolicy: _snapshot.safetyPolicy.copyWith(
        temperatureProtectionEnabled: enabled,
      ),
      lastUpdated: DateTime.now(),
      commandState: CommandState.applied,
      commandMessage: enabled ? '온도 자동 차단이 켜졌어요' : '온도 자동 차단이 꺼졌어요',
    );
    _temperatureWarningSent = false;
    if (!_evaluateTemperatureProtection()) {
      notifyListeners();
    }
  }

  @override
  Future<void> setTemperatureLimit(double celsius) async {
    if (_snapshot.connection == DeviceConnection.offline) return;
    final nextLimit = celsius
        .clamp(
          SafetyPolicy.minTemperatureLimitCelsius,
          SafetyPolicy.maxTemperatureLimitCelsius,
        )
        .roundToDouble();
    final token = ++_commandToken;
    _setPending('제한 온도 적용 중');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (token != _commandToken) return;

    _snapshot = _snapshot.copyWith(
      safetyPolicy: _snapshot.safetyPolicy.copyWith(
        temperatureLimitCelsius: nextLimit,
      ),
      lastUpdated: DateTime.now(),
      commandState: CommandState.applied,
      commandMessage: '제한 온도가 ${nextLimit.toStringAsFixed(0)}°C로 적용됐어요',
    );
    _temperatureWarningSent = false;
    if (!_evaluateTemperatureProtection()) {
      notifyListeners();
    }
  }

  @override
  Future<void> startCookingTimer(Duration duration) async {
    if (!_snapshot.isCooking ||
        _snapshot.connection == DeviceConnection.offline ||
        duration <= Duration.zero) {
      return;
    }
    final maxDuration = _snapshot.safetyPolicy.maxCookingDuration;
    final safeDuration = duration > maxDuration ? maxDuration : duration;
    final token = ++_commandToken;
    _setPending('타이머 설정 중');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (token != _commandToken) return;

    final endsAt = DateTime.now().add(safeDuration);
    _snapshot = _snapshot.copyWith(
      timerEndsAt: endsAt,
      lastUpdated: DateTime.now(),
      commandState: CommandState.applied,
      commandMessage: '타이머 ${_durationLabel(safeDuration)}가 시작됐어요',
    );
    unawaited(notificationService.showCookingTimer(endsAt));
    notifyListeners();
  }

  @override
  Future<void> extendCookingTimer(Duration duration) async {
    final currentEnd = _snapshot.timerEndsAt;
    if (!_snapshot.isCooking ||
        currentEnd == null ||
        !currentEnd.isAfter(DateTime.now()) ||
        duration <= Duration.zero) {
      return;
    }
    final latestEnd = DateTime.now().add(
      _snapshot.safetyPolicy.maxCookingDuration,
    );
    final requestedEnd = currentEnd.add(duration);
    final endsAt = requestedEnd.isAfter(latestEnd) ? latestEnd : requestedEnd;
    _snapshot = _snapshot.copyWith(
      timerEndsAt: endsAt,
      lastUpdated: DateTime.now(),
      commandState: CommandState.applied,
      commandMessage: '타이머가 ${_durationLabel(duration)} 연장됐어요',
    );
    unawaited(notificationService.showCookingTimer(endsAt));
    notifyListeners();
  }

  @override
  Future<void> cancelCookingTimer() async {
    if (_snapshot.timerEndsAt == null) return;
    _snapshot = _snapshot.copyWith(
      clearTimer: true,
      lastUpdated: DateTime.now(),
      commandState: CommandState.applied,
      commandMessage: '타이머가 취소됐어요',
    );
    unawaited(notificationService.cancelCookingTimer());
    notifyListeners();
  }

  @override
  Future<void> emergencyStop() async {
    final token = ++_commandToken;
    final stoppedAt = DateTime.now();
    if (_snapshot.isCooking) {
      _recordCookingSession(endedAt: stoppedAt, wasStoppedSafely: false);
    }
    _snapshot = _snapshot.copyWith(
      isPoweredOn: false,
      isCooking: false,
      heatLevel: 0,
      commandState: CommandState.pending,
      commandMessage: '긴급 정지 확인 중',
      clearTimer: true,
      clearCookingStartedAt: true,
    );
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (token != _commandToken) return;
    _snapshot = _snapshot.copyWith(
      lastUpdated: DateTime.now(),
      commandState: CommandState.applied,
      commandMessage: '긴급 정지가 적용됐어요',
      lastTripReason: SafetyTripReason.emergencyStop,
      lastTripAt: DateTime.now(),
    );
    _addNotification(
      title: '긴급 정지가 실행됐어요',
      message: '사용자 요청으로 인덕션 전원을 즉시 차단했습니다.',
      level: AlertLevel.danger,
      type: GuardNotificationType.emergencyStop,
      measuredTemperature: _snapshot.currentTemperature,
      actionTaken: '긴급 전원 차단 완료',
    );
    notifyListeners();
  }

  @override
  void markAllNotificationsRead() {
    _notifications = _notifications
        .map((notification) => notification.copyWith(isRead: true))
        .toList(growable: false);
    notifyListeners();
  }

  @override
  void markNotificationRead(String id) {
    var changed = false;
    _notifications = _notifications
        .map((notification) {
          if (notification.id != id || notification.isRead) return notification;
          changed = true;
          return notification.copyWith(isRead: true);
        })
        .toList(growable: false);
    if (changed) notifyListeners();
  }

  @override
  void setDangerAlertsEnabled(bool enabled) {
    if (_dangerAlertsEnabled == enabled) return;
    _dangerAlertsEnabled = enabled;
    notifyListeners();
  }

  @override
  void setStatusAlertsEnabled(bool enabled) {
    if (_statusAlertsEnabled == enabled) return;
    _statusAlertsEnabled = enabled;
    notifyListeners();
  }

  /// 데모와 위젯 테스트에서 센서 조합을 재현한다.
  void simulateSensorReading({
    required double temperature,
    required int coPpm,
    required bool flameDetected,
  }) {
    _snapshot = _snapshot.copyWith(
      currentTemperature: temperature,
      coPpm: coPpm,
      flameDetected: flameDetected,
      lastUpdated: DateTime.now(),
    );
    notifyListeners();
  }

  void _tick() {
    if (!_snapshot.isCooking ||
        _snapshot.connection == DeviceConnection.offline) {
      return;
    }
    final now = DateTime.now();
    final timerEnd = _snapshot.timerEndsAt;
    if (timerEnd != null && !timerEnd.isAfter(now)) {
      _performSafetyShutdown(SafetyTripReason.timerExpired);
      return;
    }

    final cookingStartedAt = _snapshot.cookingStartedAt;
    if (cookingStartedAt != null &&
        now.difference(cookingStartedAt) >=
            _snapshot.safetyPolicy.maxCookingDuration) {
      _performSafetyShutdown(SafetyTripReason.maxCookingTime);
      return;
    }

    _tickCount++;
    final nextTemperature = math.min(
      300.0,
      _snapshot.currentTemperature + 0.35 + (_snapshot.heatLevel * 0.18),
    );
    var history = _snapshot.temperatureHistory;
    if (_tickCount % 4 == 0) {
      history = [...history, nextTemperature];
      if (history.length > 24) {
        history = history.sublist(history.length - 24);
      }
    }
    _snapshot = _snapshot.copyWith(
      currentTemperature: nextTemperature,
      temperatureHistory: history,
      lastUpdated: now,
    );
    if (!_evaluateTemperatureProtection()) {
      notifyListeners();
    }
  }

  bool _evaluateTemperatureProtection() {
    final policy = _snapshot.safetyPolicy;
    if (!policy.temperatureProtectionEnabled || !_snapshot.isCooking) {
      return false;
    }
    final temperature = _snapshot.currentTemperature;
    if (temperature >= policy.temperatureLimitCelsius) {
      _performSafetyShutdown(SafetyTripReason.overTemperature);
      return true;
    }
    final warningTemperature =
        policy.temperatureLimitCelsius - policy.warningMarginCelsius;
    if (temperature >= warningTemperature && !_temperatureWarningSent) {
      _temperatureWarningSent = true;
      _addNotification(
        title: '제한 온도에 가까워졌어요',
        message:
            '현재 ${temperature.toStringAsFixed(0)}°C · 제한 ${policy.temperatureLimitCelsius.toStringAsFixed(0)}°C',
        level: AlertLevel.warning,
        type: GuardNotificationType.temperatureWarning,
        measuredTemperature: temperature,
        temperatureLimit: policy.temperatureLimitCelsius,
        actionTaken: '온도 모니터링 중',
      );
    }
    return false;
  }

  void _performSafetyShutdown(SafetyTripReason reason) {
    final now = DateTime.now();
    final temperature = _snapshot.currentTemperature;
    final limit = _snapshot.safetyPolicy.temperatureLimitCelsius;
    late final String title;
    late final String message;
    late final String commandMessage;
    late final GuardNotificationType type;

    switch (reason) {
      case SafetyTripReason.overTemperature:
        title = '제한 온도를 넘어 조리를 종료했어요';
        message =
            '현재 ${temperature.toStringAsFixed(0)}°C · 설정 ${limit.toStringAsFixed(0)}°C';
        commandMessage = '과열 보호로 조리가 종료됐어요';
        type = GuardNotificationType.automaticShutdown;
      case SafetyTripReason.timerExpired:
        title = '타이머가 끝나 조리를 종료했어요';
        message = '설정한 시간이 끝나 가열을 멈추고 대기 상태로 전환했습니다.';
        commandMessage = '타이머 종료로 조리를 마쳤어요';
        type = GuardNotificationType.timerFinished;
      case SafetyTripReason.maxCookingTime:
        title = '최대 사용시간에 도달했어요';
        message = '장시간 사용을 감지해 조리를 자동으로 종료했습니다.';
        commandMessage = '최대 사용시간으로 조리를 마쳤어요';
        type = GuardNotificationType.automaticShutdown;
      case SafetyTripReason.emergencyStop:
        title = '긴급 정지가 실행됐어요';
        message = '사용자 요청으로 인덕션 전원을 즉시 차단했습니다.';
        commandMessage = '긴급 정지가 적용됐어요';
        type = GuardNotificationType.emergencyStop;
    }

    _commandToken++;
    _recordCookingSession(
      endedAt: now,
      wasStoppedSafely:
          reason == SafetyTripReason.timerExpired ||
          reason == SafetyTripReason.maxCookingTime,
    );
    _snapshot = _snapshot.copyWith(
      isPoweredOn: reason == SafetyTripReason.emergencyStop
          ? false
          : _snapshot.isPoweredOn,
      isCooking: false,
      heatLevel: 0,
      clearTimer: true,
      clearCookingStartedAt: true,
      lastUpdated: now,
      lastTripReason: reason,
      lastTripAt: now,
      commandState: CommandState.applied,
      commandMessage: commandMessage,
    );
    _addNotification(
      title: title,
      message: message,
      level: AlertLevel.danger,
      type: type,
      measuredTemperature: temperature,
      temperatureLimit: reason == SafetyTripReason.overTemperature
          ? limit
          : null,
      actionTaken: reason == SafetyTripReason.emergencyStop
          ? '긴급 전원 차단 완료'
          : '자동 조리 종료 완료',
    );
    notifyListeners();
  }

  void _addNotification({
    required String title,
    required String message,
    required AlertLevel level,
    GuardNotificationType type = GuardNotificationType.status,
    double? measuredTemperature,
    double? temperatureLimit,
    String? actionTaken,
  }) {
    final notification = GuardNotification(
      id: 'runtime-alert-${_notificationSequence++}',
      title: title,
      message: message,
      level: level,
      createdAt: DateTime.now(),
      isRead: false,
      type: type,
      measuredTemperature: measuredTemperature,
      temperatureLimit: temperatureLimit,
      actionTaken: actionTaken,
    );
    _notifications = [notification, ..._notifications];

    if (type == GuardNotificationType.timerFinished) {
      unawaited(notificationService.finishCookingTimer(notification));
      return;
    }
    if (type == GuardNotificationType.automaticShutdown ||
        type == GuardNotificationType.emergencyStop) {
      unawaited(notificationService.cancelCookingTimer());
    }
    final alertsEnabled = level == AlertLevel.info
        ? _statusAlertsEnabled
        : _dangerAlertsEnabled;
    if (alertsEnabled) {
      unawaited(notificationService.showGuardNotification(notification));
    }
  }

  void _setPending(String message) {
    _snapshot = _snapshot.copyWith(
      commandState: CommandState.pending,
      commandMessage: message,
    );
    notifyListeners();
  }

  void _recordCookingSession({
    required DateTime endedAt,
    required bool wasStoppedSafely,
  }) {
    final startedAt = _snapshot.cookingStartedAt;
    if (startedAt == null || !endedAt.isAfter(startedAt)) return;

    final durationMinutes = math.max(
      1,
      endedAt.difference(startedAt).inMinutes,
    );
    final maxTemperature = _snapshot.temperatureHistory.fold<double>(
      _snapshot.currentTemperature,
      (current, value) => math.max(current, value).toDouble(),
    );
    _sessions.insert(
      0,
      CookingSession(
        id: 'runtime-session-${_sessionSequence++}',
        startedAt: startedAt,
        endedAt: endedAt,
        durationMinutes: durationMinutes,
        maxTemperature: maxTemperature,
        averageHeatLevel: _snapshot.heatLevel.toDouble(),
        wasStoppedSafely: wasStoppedSafely,
      ),
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

String _durationLabel(Duration duration) {
  if (duration.inMinutes < 1) return '${duration.inSeconds}초';
  if (duration.inHours < 1) return '${duration.inMinutes}분';
  final minutes = duration.inMinutes.remainder(60);
  return minutes == 0
      ? '${duration.inHours}시간'
      : '${duration.inHours}시간 $minutes분';
}

String _clockLabel(DateTime dateTime) {
  final hour = dateTime.hour.toString().padLeft(2, '0');
  final minute = dateTime.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}
