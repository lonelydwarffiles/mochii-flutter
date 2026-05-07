class HandlerEvent {
  const HandlerEvent({
    required this.title,
    required this.message,
    required this.timestamp,
    required this.severity,
  });

  final String title;
  final String message;
  final DateTime timestamp;
  final EventSeverity severity;
}

enum EventSeverity { info, success, warning }
