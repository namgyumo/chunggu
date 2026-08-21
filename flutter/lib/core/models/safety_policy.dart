class SafetyPolicy {
  const SafetyPolicy({
    this.temperatureProtectionEnabled = true,
    this.temperatureLimitCelsius = defaultTemperatureLimitCelsius,
    this.warningMarginCelsius = 10,
    this.maxCookingDuration = const Duration(hours: 2),
  });

  static const double minTemperatureLimitCelsius = 50;
  static const double maxTemperatureLimitCelsius = 250;
  static const double defaultTemperatureLimitCelsius = 200;

  /// 앱 설정으로 끌 수 없는 복합 화재 강제 차단 기준.
  /// 온도와 CO가 모두 이 값 이상이고 화염까지 감지될 때만 동작한다.
  static const double forcedShutdownTemperatureCelsius = 250;
  static const int forcedShutdownCoPpm = 500;

  final bool temperatureProtectionEnabled;
  final double temperatureLimitCelsius;
  final double warningMarginCelsius;
  final Duration maxCookingDuration;

  SafetyPolicy copyWith({
    bool? temperatureProtectionEnabled,
    double? temperatureLimitCelsius,
    double? warningMarginCelsius,
    Duration? maxCookingDuration,
  }) {
    return SafetyPolicy(
      temperatureProtectionEnabled:
          temperatureProtectionEnabled ?? this.temperatureProtectionEnabled,
      temperatureLimitCelsius:
          temperatureLimitCelsius ?? this.temperatureLimitCelsius,
      warningMarginCelsius: warningMarginCelsius ?? this.warningMarginCelsius,
      maxCookingDuration: maxCookingDuration ?? this.maxCookingDuration,
    );
  }
}
