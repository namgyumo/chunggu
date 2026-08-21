import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../../core/models/cooking_session.dart';
import '../../core/models/device_snapshot.dart';
import '../../core/models/guard_notification.dart';
import '../../core/models/safety_policy.dart';
import '../../core/repositories/device_repository.dart';
import '../../core/services/system_notification_service.dart';

/// Firestore 기반 [DeviceRepository] 구현체.
///
/// 컬렉션 스키마는 `firebase/seed_data.py`, `firebase/pi_subscriber.py` 에서
/// 라즈베리파이가 쓰는 것과 동일하다 (inductions / cooking_sessions /
/// sensor_readings / notifications). deviceId는 그 스크립트들의
/// DEVICE_ID("induction-01")와 맞춰야 같은 기기를 가리킨다.
///
/// 온도 제한(threshold), 화력(heatLevel), 타이머(timerEndsAt) 등 원격 제어
/// 명령은 라즈베리파이가 아직 구독하지 않으므로, 지금은 Flutter가 쓴 값이
/// inductions 문서에 반영되는 것까지만 확인 가능하다 (Cloud Integration의
/// Listen 단계는 다음 작업).
class FirestoreDeviceRepository extends DeviceRepository {
  FirestoreDeviceRepository({
    this.deviceId = 'induction-01',
    this.notificationService = const NoopSystemNotificationService(),
    FirebaseFirestore? firestore,
  }) : _db = firestore ?? FirebaseFirestore.instance {
    _snapshot = DeviceSnapshot(
      name: '우리 집 인덕션',
      isPoweredOn: false,
      isCooking: false,
      currentTemperature: 0,
      heatLevel: 0,
      flameDetected: false,
      coPpm: 0,
      connection: DeviceConnection.offline,
      lastUpdated: DateTime.now(),
      temperatureHistory: const [],
    );

    _inductionSub = _inductionRef.snapshots().listen(_onInductionUpdate);
    // 앱이 강제종료/크래시로 죽으면 이 주기적인 write 자체가 멈춘다 —
    // 라즈베리파이는 이 침묵을 감지해서 인덕션을 자동으로 끈다
    // (앱이 종료 순간에 스스로 신호를 보내는 건 강제종료 시 불가능하기 때문).
    _sendHeartbeat();
    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _sendHeartbeat(),
    );
    _readingsSub = _db
        .collection('sensor_readings')
        .where('deviceId', isEqualTo: deviceId)
        .orderBy('t', descending: true)
        .limit(24)
        .snapshots()
        .listen(_onReadingsUpdate);
    _sessionsSub = _db
        .collection('cooking_sessions')
        .where('deviceId', isEqualTo: deviceId)
        .orderBy('startedAt', descending: true)
        .limit(20)
        .snapshots()
        .listen(_onSessionsUpdate);
    _notificationsSub = _db
        .collection('notifications')
        .where('deviceId', isEqualTo: deviceId)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .listen(_onNotificationsUpdate);

    // 위험(danger) 알림은 앱이 꺼져있어도 라즈베리파이가 FCM 푸시로 보내준다
    // (firestore_sync.py 참고) - 그러려면 이 기기의 FCM 토큰을 라즈베리파이가
    // 찾을 수 있게 미리 등록해둬야 한다.
    unawaited(_registerFcmToken());
    _fcmTokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(
      _saveFcmToken,
    );
  }

  final String deviceId;
  final SystemNotificationService notificationService;
  final FirebaseFirestore _db;
  bool _notificationsFirstSnapshot = true;
  final Set<String> _seenNotificationIds = {};

  late final StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>
  _inductionSub;
  late final StreamSubscription<QuerySnapshot<Map<String, dynamic>>>
  _readingsSub;
  late final StreamSubscription<QuerySnapshot<Map<String, dynamic>>>
  _sessionsSub;
  late final StreamSubscription<QuerySnapshot<Map<String, dynamic>>>
  _notificationsSub;
  late final StreamSubscription<String> _fcmTokenRefreshSub;
  late final Timer _heartbeatTimer;

  late DeviceSnapshot _snapshot;
  List<CookingSession> _sessions = const [];
  List<GuardNotification> _notifications = const [];
  bool _dangerAlertsEnabled = true;
  bool _statusAlertsEnabled = true;

  DocumentReference<Map<String, dynamic>> get _inductionRef =>
      _db.collection('inductions').doc(deviceId);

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

  void _onInductionUpdate(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    if (data == null) {
      _snapshot = _snapshot.copyWith(connection: DeviceConnection.offline);
      notifyListeners();
      return;
    }
    final temperature =
        (data['currentPotTemp'] as num?)?.toDouble() ??
        (data['currentFoodTemp'] as num?)?.toDouble() ??
        _snapshot.currentTemperature;
    _snapshot = _snapshot.copyWith(
      isPoweredOn: data['powerOn'] as bool? ?? _snapshot.isPoweredOn,
      isCooking: data['isCooking'] as bool? ?? _snapshot.isCooking,
      currentTemperature: temperature,
      heatLevel: (data['heatLevel'] as num?)?.toInt() ?? _snapshot.heatLevel,
      connection: data['connectionStatus'] == 'connected'
          ? DeviceConnection.online
          : DeviceConnection.offline,
      lastUpdated: (data['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      safetyPolicy: _snapshot.safetyPolicy.copyWith(
        temperatureLimitCelsius: (data['threshold'] as num?)?.toDouble(),
        temperatureProtectionEnabled:
            data['temperatureProtectionEnabled'] as bool?,
      ),
      timerEndsAt: (data['timerEndsAt'] as Timestamp?)?.toDate(),
      clearTimer: data['timerEndsAt'] == null,
      cookingStartedAt: (data['cookingStartedAt'] as Timestamp?)?.toDate(),
      clearCookingStartedAt: data['cookingStartedAt'] == null,
    );
    notifyListeners();
  }

  void _onReadingsUpdate(QuerySnapshot<Map<String, dynamic>> query) {
    if (query.docs.isEmpty) return;
    // 최신 -> 과거 순으로 내려받았으므로 그래프용으로는 뒤집어 오래된 값부터.
    final ascending = query.docs.reversed;
    final history = ascending
        .map(
          (d) =>
              (d.data()['potTemp'] as num?)?.toDouble() ??
              (d.data()['foodTemp'] as num?)?.toDouble(),
        )
        .whereType<double>()
        .toList(growable: false);
    final latest = query.docs.first.data();
    _snapshot = _snapshot.copyWith(
      temperatureHistory: history.isEmpty
          ? _snapshot.temperatureHistory
          : history,
      flameDetected: latest['flame'] as bool? ?? _snapshot.flameDetected,
      coPpm: _parseCo(latest),
    );
    notifyListeners();
  }

  int _parseCo(Map<String, dynamic> latest) {
    // coPpm 은 실제 ppm 수치(라즈베리파이가 MQ-7 캘리브레이션 후 계산한 값).
    // 캘리브레이션 전이라 coPpm 이 없을 때만 감지 여부(co)로 대략 추정한다.
    final ppm = latest['coPpm'] as num?;
    if (ppm != null) return ppm.toInt();
    final detected = latest['co'] as bool?;
    if (detected != null) return detected ? 60 : 0;
    return _snapshot.coPpm;
  }

  void _onSessionsUpdate(QuerySnapshot<Map<String, dynamic>> query) {
    _sessions = query.docs.map((doc) {
      final data = doc.data();
      final startedAt = (data['startedAt'] as Timestamp?)?.toDate() ??
          DateTime.now();
      final endedAt = (data['endedAt'] as Timestamp?)?.toDate();
      final duration = (endedAt ?? DateTime.now()).difference(startedAt);
      return CookingSession(
        id: doc.id,
        startedAt: startedAt,
        durationMinutes: duration.inMinutes,
        maxTemperature: (data['maxPotTemp'] as num?)?.toDouble() ?? 0,
        averageHeatLevel: (data['averageHeatLevel'] as num?)?.toDouble() ?? 0,
        wasStoppedSafely: data['status'] != 'overheat',
      );
    }).toList(growable: false);
    notifyListeners();
  }

  void _onNotificationsUpdate(QuerySnapshot<Map<String, dynamic>> query) {
    _notifications = query.docs.map((doc) {
      final data = doc.data();
      return GuardNotification(
        id: doc.id,
        title: data['title'] as String? ?? '',
        message: data['body'] as String? ?? '',
        level: _parseAlertLevel(data['severity'] as String?),
        createdAt: (data['createdAt'] as Timestamp?)?.toDate() ??
            DateTime.now(),
        isRead: data['isRead'] as bool? ?? false,
        type: _parseNotificationType(data['type'] as String?),
      );
    }).toList(growable: false);

    // 첫 스냅샷(과거 이력)은 알림을 울리지 않고, 그 이후 새로 추가된
    // 문서만 시스템 알림으로 띄운다 - 라즈베리파이의 FCM 푸시는 앱이
    // 완전히 종료됐을 때를 위한 것이고, 이건 앱이 실행 중일 때(포그라운드/
    // 백그라운드) 시뮬레이터에서도 동작하는 로컬 알림 경로다.
    if (_notificationsFirstSnapshot) {
      _seenNotificationIds.addAll(_notifications.map((n) => n.id));
      _notificationsFirstSnapshot = false;
    } else {
      for (final notification in _notifications) {
        if (_seenNotificationIds.contains(notification.id)) continue;
        _seenNotificationIds.add(notification.id);
        final alertsEnabled = notification.level == AlertLevel.info
            ? _statusAlertsEnabled
            : _dangerAlertsEnabled;
        if (!alertsEnabled) continue;
        if (notification.type == GuardNotificationType.timerFinished) {
          unawaited(notificationService.finishCookingTimer(notification));
        } else {
          unawaited(notificationService.showGuardNotification(notification));
        }
      }
    }
    notifyListeners();
  }

  AlertLevel _parseAlertLevel(String? severity) {
    switch (severity) {
      case 'danger':
      case 'emergency':
        return AlertLevel.danger;
      case 'warning':
        return AlertLevel.warning;
      default:
        return AlertLevel.info;
    }
  }

  GuardNotificationType _parseNotificationType(String? type) {
    switch (type) {
      case 'overheat':
      case 'temperatureWarning':
        return GuardNotificationType.temperatureWarning;
      case 'automaticShutdown':
        return GuardNotificationType.automaticShutdown;
      case 'timerFinished':
        return GuardNotificationType.timerFinished;
      case 'emergencyStop':
        return GuardNotificationType.emergencyStop;
      case 'connection':
        return GuardNotificationType.connection;
      case 'flame':
        return GuardNotificationType.flameDetected;
      case 'co':
        return GuardNotificationType.coDetected;
      default:
        return GuardNotificationType.status;
    }
  }

  void _sendHeartbeat() {
    _inductionRef.set({
      'deviceId': deviceId,
      'appHeartbeat': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _registerFcmToken() async {
    // iOS는 권한을 받아야 토큰이 유효하게 발급된다. Android는 별다른
    // 권한 없이도 되지만 호출해도 무해하다.
    try {
      await FirebaseMessaging.instance.requestPermission();
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _saveFcmToken(token);
    } catch (_) {
      // 시뮬레이터(APNs 없음)나 권한 거부 등으로 토큰 발급이 실패할 수 있다 -
      // 이 경우 FCM 푸시만 못 받을 뿐, 앱 내 로컬 알림 경로는 영향 없다.
    }
  }

  Future<void> _saveFcmToken(String token) {
    return _inductionRef.collection('deviceTokens').doc(token).set({
      'token': token,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// 조리 세션 종료를 `cooking_sessions` 컬렉션에 기록한다. 세션 도중의
  /// 최고온도/평균화력 이력은 클라이언트가 따로 안 갖고 있어서, 종료 시점의
  /// 스냅샷 값으로 최선의 근사치를 기록한다 (정확한 값이 필요하면 추후
  /// 라즈베리파이 쪽에서 세션 동안의 실측 이력을 직접 써주는 방식으로 개선).
  /// 새로 만든 세션 문서의 ID를 반환한다 - 같이 남기는 알림의 sessionId로
  /// 이어붙여서, 알림이 어떤 조리 세션 중에 발생했는지 연결할 수 있게 한다.
  Future<String> _recordCookingSession({
    required DateTime endedAt,
    required String status,
  }) async {
    final startedAt = _snapshot.cookingStartedAt ?? endedAt;
    final doc = await _db.collection('cooking_sessions').add({
      'deviceId': deviceId,
      'startedAt': Timestamp.fromDate(startedAt),
      'endedAt': Timestamp.fromDate(endedAt),
      'maxPotTemp': _snapshot.currentTemperature,
      'averageHeatLevel': _snapshot.heatLevel.toDouble(),
      'status': status,
    });
    return doc.id;
  }

  Future<void> _merge(Map<String, dynamic> data) {
    return _inductionRef.set({
      'deviceId': deviceId,
      ...data,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> setPower(bool enabled) async {
    if (_snapshot.connection == DeviceConnection.offline ||
        _snapshot.isPoweredOn == enabled) {
      return;
    }
    if (!enabled && _snapshot.isCooking) {
      await _recordCookingSession(endedAt: DateTime.now(), status: 'completed');
    }
    await _merge({
      'powerOn': enabled,
      'isCooking': false,
      'heatLevel': 0,
      'cookingStartedAt': FieldValue.delete(),
      if (!enabled) 'timerEndsAt': FieldValue.delete(),
    });
  }

  @override
  Future<void> startCooking() async {
    if (!_snapshot.isPoweredOn ||
        _snapshot.isCooking ||
        _snapshot.connection == DeviceConnection.offline) {
      return;
    }
    await _merge({
      'isCooking': true,
      'heatLevel': 1,
      'cookingStartedAt': Timestamp.now(),
    });
  }

  @override
  Future<void> finishCooking() async {
    if (!_snapshot.isCooking ||
        _snapshot.connection == DeviceConnection.offline) {
      return;
    }
    await _recordCookingSession(endedAt: DateTime.now(), status: 'completed');
    await _merge({
      'isCooking': false,
      'heatLevel': 0,
      'timerEndsAt': FieldValue.delete(),
      'cookingStartedAt': FieldValue.delete(),
    });
  }

  @override
  Future<void> setHeatLevel(int level) async {
    if (!_snapshot.isCooking ||
        _snapshot.connection == DeviceConnection.offline) {
      return;
    }
    await _merge({'heatLevel': level.clamp(1, 9).toInt()});
  }

  @override
  Future<void> setTemperatureProtectionEnabled(bool enabled) async {
    if (_snapshot.connection == DeviceConnection.offline) return;
    await _merge({'temperatureProtectionEnabled': enabled});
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
    await _merge({'threshold': nextLimit});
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
    await _merge({
      'timerEndsAt': Timestamp.fromDate(DateTime.now().add(safeDuration)),
    });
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
    await _merge({
      'timerEndsAt': Timestamp.fromDate(
        requestedEnd.isAfter(latestEnd) ? latestEnd : requestedEnd,
      ),
    });
  }

  @override
  Future<void> cancelCookingTimer() async {
    if (_snapshot.timerEndsAt == null) return;
    await _merge({'timerEndsAt': FieldValue.delete()});
  }

  @override
  Future<void> emergencyStop() async {
    String? sessionId;
    if (_snapshot.isCooking) {
      sessionId = await _recordCookingSession(
        endedAt: DateTime.now(),
        status: 'overheat',
      );
    }
    await _merge({
      'powerOn': false,
      'isCooking': false,
      'heatLevel': 0,
      'timerEndsAt': FieldValue.delete(),
      'cookingStartedAt': FieldValue.delete(),
    });
    await _db.collection('notifications').add({
      'deviceId': deviceId,
      'type': 'emergencyStop',
      'severity': 'danger',
      'title': '긴급 정지가 실행됐어요',
      'body': '사용자 요청으로 인덕션 전원을 즉시 차단했습니다.',
      'isRead': false,
      'isDeleted': false,
      'sessionId': sessionId,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  void markAllNotificationsRead() {
    final unread = _notifications.where((n) => !n.isRead).toList();
    if (unread.isEmpty) return;
    final batch = _db.batch();
    for (final notification in unread) {
      batch.update(_db.collection('notifications').doc(notification.id), {
        'isRead': true,
      });
    }
    batch.commit();
  }

  @override
  void markNotificationRead(String id) {
    _db.collection('notifications').doc(id).update({'isRead': true});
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

  @override
  void dispose() {
    _heartbeatTimer.cancel();
    _inductionSub.cancel();
    _readingsSub.cancel();
    _sessionsSub.cancel();
    _notificationsSub.cancel();
    _fcmTokenRefreshSub.cancel();
    super.dispose();
  }
}
