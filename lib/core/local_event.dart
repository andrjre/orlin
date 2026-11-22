import 'calendar.dart';

class LocalEvent {
  LocalEvent({
    required this.id,
    required this.title,
    required this.start,
    this.end,
    this.note = '',
    this.color,
    this.isDeadline = false,
  });

  final String id;
  String title;
  DateTime start;
  DateTime? end;
  String note;
  int? color; // ARGB int, null = use calendar default
  bool isDeadline;

  bool get hasTime => start.hour != 0 || start.minute != 0;

  CalendarEvent toCalendarEvent() => CalendarEvent(
        uid: id,
        title: isDeadline ? '⚑ $title' : title,
        start: start,
        end: end ?? (isDeadline && hasTime ? start.add(const Duration(minutes: 30)) : null),
        description: note.isEmpty ? null : note,
        allDay: isDeadline && !hasTime,
        calendarName: '',
        calendarId: 'local',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'start': start.toIso8601String(),
        if (end != null) 'end': end!.toIso8601String(),
        if (note.isNotEmpty) 'note': note,
        if (color != null) 'color': color,
        if (isDeadline) 'isDeadline': true,
      };

  factory LocalEvent.fromJson(Map<String, dynamic> j) => LocalEvent(
        id: j['id'] as String,
        title: j['title'] as String,
        start: DateTime.parse(j['start'] as String),
        end: j['end'] != null ? DateTime.parse(j['end'] as String) : null,
        note: (j['note'] as String?) ?? '',
        color: j['color'] as int?,
        isDeadline: (j['isDeadline'] as bool?) ?? false,
      );
}
