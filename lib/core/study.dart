class StudySession {
  StudySession({required this.start, required this.minutes});

  final DateTime start; // UTC
  final int minutes;

  Map<String, dynamic> toJson() => {
        'start': start.toIso8601String(),
        'minutes': minutes,
      };

  factory StudySession.fromJson(Map<String, dynamic> j) => StudySession(
        start: DateTime.parse(j['start'] as String),
        minutes: (j['minutes'] as num).toInt(),
      );
}

/// Start of the current week: Monday 00:00 local time, as UTC.
DateTime weekStartUtc([DateTime? now]) {
  final n = (now ?? DateTime.now()).toLocal();
  return DateTime(n.year, n.month, n.day - (n.weekday - 1)).toUtc();
}
