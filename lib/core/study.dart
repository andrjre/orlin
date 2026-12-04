class StudySession {
  StudySession({required this.start, required this.minutes, this.habit, this.note});

  /// The note the timer was started from, if any (its id).
  final String? note;

  final DateTime start; // UTC
  final int minutes;

  /// The minutes habit this was timed for. Null means Study (every session
  /// saved before the timer could time other habits).
  final String? habit;

  /// The habit name this session counts towards.
  String get habitName => habit ?? 'Study';

  Map<String, dynamic> toJson() => {
        'start': start.toIso8601String(),
        'minutes': minutes,
        if (habit != null) 'habit': habit,
        if (note != null) 'note': note,
      };

  factory StudySession.fromJson(Map<String, dynamic> j) => StudySession(
        start: DateTime.parse(j['start'] as String),
        minutes: (j['minutes'] as num).toInt(),
        habit: j['habit'] as String?,
        note: j['note'] as String?,
      );
}

/// Start of the current week: Monday 00:00 local time, as UTC.
DateTime weekStartUtc([DateTime? now]) {
  final n = (now ?? DateTime.now()).toLocal();
  return DateTime(n.year, n.month, n.day - (n.weekday - 1)).toUtc();
}
