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
