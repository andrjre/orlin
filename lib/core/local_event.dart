import 'calendar.dart';

class LocalEvent {
  LocalEvent({
    required this.id,
    required this.title,
    required this.start,
    this.end,
    this.note = '',
    this.color,
  });

  final String id;
  String title;
  DateTime start;
  DateTime? end;
  String note;
  int? color; // ARGB int, null = use calendar default

  CalendarEvent toCalendarEvent() => CalendarEvent(
        uid: id,
        title: title,
        start: start,
        end: end,
        description: note.isEmpty ? null : note,
        allDay: false,
        calendarName: 'Orlin',
        calendarId: 'local',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'start': start.toIso8601String(),
        if (end != null) 'end': end!.toIso8601String(),
        if (note.isNotEmpty) 'note': note,
        if (color != null) 'color': color,
      };

  factory LocalEvent.fromJson(Map<String, dynamic> j) => LocalEvent(
        id: j['id'] as String,
        title: j['title'] as String,
        start: DateTime.parse(j['start'] as String),
        end: j['end'] != null ? DateTime.parse(j['end'] as String) : null,
        note: (j['note'] as String?) ?? '',
        color: j['color'] as int?,
      );
}
