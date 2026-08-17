enum AlertLevel { info, warning, danger }

enum GuardNotificationType {
  status,
  temperatureWarning,
  automaticShutdown,
  timerFinished,
  emergencyStop,
  connection,
  flameDetected,
  coDetected,
}

class GuardNotification {
  const GuardNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.level,
    required this.createdAt,
    required this.isRead,
    this.type = GuardNotificationType.status,
    this.measuredTemperature,
    this.temperatureLimit,
    this.actionTaken,
  });

  final String id;
  final String title;
  final String message;
  final AlertLevel level;
  final DateTime createdAt;
  final bool isRead;
  final GuardNotificationType type;
  final double? measuredTemperature;
  final double? temperatureLimit;
  final String? actionTaken;

  GuardNotification copyWith({bool? isRead}) {
    return GuardNotification(
      id: id,
      title: title,
      message: message,
      level: level,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
      type: type,
      measuredTemperature: measuredTemperature,
      temperatureLimit: temperatureLimit,
      actionTaken: actionTaken,
    );
  }
}
