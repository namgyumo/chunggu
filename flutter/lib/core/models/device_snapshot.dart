import 'safety_policy.dart';

enum DeviceConnection { online, offline }

enum CommandState { idle, pending, applied, failed }

enum SafetyTripReason {
  overTemperature,
  timerExpired,
  maxCookingTime,
  emergencyStop,
}

class DeviceSnapshot {
  const DeviceSnapshot({
    required this.name,
    required this.isPoweredOn,
    required this.isCooking,
    required this.currentTemperature,
    required this.heatLevel,
    required this.flameDetected,
    required this.coPpm,
    required this.connection,
    required this.lastUpdated,
    required this.temperatureHistory,
    this.safetyPolicy = const SafetyPolicy(),
    this.timerEndsAt,
    this.cookingStartedAt,
    this.lastTripReason,
    this.lastTripAt,
    this.commandState = CommandState.idle,
    this.commandMessage = '',
  });

  final String name;
  final bool isPoweredOn;
  final bool isCooking;
  final double currentTemperature;
  final int heatLevel;
  final bool flameDetected;
  final int coPpm;
  final DeviceConnection connection;
  final DateTime lastUpdated;
  final List<double> temperatureHistory;
  final SafetyPolicy safetyPolicy;
  final DateTime? timerEndsAt;
  final DateTime? cookingStartedAt;
  final SafetyTripReason? lastTripReason;
  final DateTime? lastTripAt;
  final CommandState commandState;
  final String commandMessage;

  bool get isSafe {
    return !flameDetected && coPpm < 100 && currentTemperature <= 100;
  }

  /// Flutter에서 판단하는 보수적인 복합 화재 강제 차단 조건.
  /// 사용자 온도 자동 차단 설정을 꺼도 이 조건은 계속 적용된다.
  bool get requiresForcedSafetyShutdown {
    return isPoweredOn &&
        currentTemperature >= SafetyPolicy.forcedShutdownTemperatureCelsius &&
        coPpm >= SafetyPolicy.forcedShutdownCoPpm &&
        flameDetected;
  }

  bool get isTimerActive =>
      timerEndsAt != null && timerEndsAt!.isAfter(DateTime.now());

  Duration get remainingTimer {
    final end = timerEndsAt;
    if (end == null) return Duration.zero;
    final remaining = end.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  DeviceSnapshot copyWith({
    String? name,
    bool? isPoweredOn,
    bool? isCooking,
    double? currentTemperature,
    int? heatLevel,
    bool? flameDetected,
    int? coPpm,
    DeviceConnection? connection,
    DateTime? lastUpdated,
    List<double>? temperatureHistory,
    SafetyPolicy? safetyPolicy,
    DateTime? timerEndsAt,
    bool clearTimer = false,
    DateTime? cookingStartedAt,
    bool clearCookingStartedAt = false,
    SafetyTripReason? lastTripReason,
    DateTime? lastTripAt,
    CommandState? commandState,
    String? commandMessage,
  }) {
    return DeviceSnapshot(
      name: name ?? this.name,
      isPoweredOn: isPoweredOn ?? this.isPoweredOn,
      isCooking: isCooking ?? this.isCooking,
      currentTemperature: currentTemperature ?? this.currentTemperature,
      heatLevel: heatLevel ?? this.heatLevel,
      flameDetected: flameDetected ?? this.flameDetected,
      coPpm: coPpm ?? this.coPpm,
      connection: connection ?? this.connection,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      temperatureHistory: temperatureHistory ?? this.temperatureHistory,
      safetyPolicy: safetyPolicy ?? this.safetyPolicy,
      timerEndsAt: clearTimer ? null : timerEndsAt ?? this.timerEndsAt,
      cookingStartedAt: clearCookingStartedAt
          ? null
          : cookingStartedAt ?? this.cookingStartedAt,
      lastTripReason: lastTripReason ?? this.lastTripReason,
      lastTripAt: lastTripAt ?? this.lastTripAt,
      commandState: commandState ?? this.commandState,
      commandMessage: commandMessage ?? this.commandMessage,
    );
  }
}
