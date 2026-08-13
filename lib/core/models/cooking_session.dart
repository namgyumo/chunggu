class CookingSession {
  const CookingSession({
    required this.id,
    required this.startedAt,
    required this.durationMinutes,
    required this.maxTemperature,
    required this.averageHeatLevel,
    required this.wasStoppedSafely,
  });

  final String id;
  final DateTime startedAt;
  final int durationMinutes;
  final double maxTemperature;
  final double averageHeatLevel;
  final bool wasStoppedSafely;
}
