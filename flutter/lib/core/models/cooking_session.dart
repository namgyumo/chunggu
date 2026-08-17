class CookingSession {
  CookingSession({
    required this.id,
    required this.startedAt,
    required this.durationMinutes,
    required this.maxTemperature,
    required this.averageHeatLevel,
    required this.wasStoppedSafely,
    DateTime? endedAt,
  }) : endedAt = endedAt ?? startedAt.add(Duration(minutes: durationMinutes));

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationMinutes;
  final double maxTemperature;
  final double averageHeatLevel;
  final bool wasStoppedSafely;
}
