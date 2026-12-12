import 'calendar.dart';
import 'models.dart' show ymd;


/// How often a local event repeats. Stored as its name; '' = one-off.
enum Repeat { none, daily, weekdays, weekly, monthly, custom }

extension RepeatLabel on Repeat {
  String get label => switch (this) {
        Repeat.none => 'Does not repeat',
        Repeat.daily => 'Every day',
        Repeat.weekdays => 'Every weekday (Mon–Fri)',
        Repeat.weekly => 'Every week',
        Repeat.monthly => 'Every month',
        Repeat.custom => 'Custom…',
      };
}

/// Unit for a custom repeat: every N days, weeks or months.
enum RepeatUnit { day, week, month }

/// A full repeat setting, as edited in the calendar dialogs.
class RepeatRule {
  const RepeatRule(this.kind, {this.every = 1, this.unit = RepeatUnit.week, this.weekdays = const {}});
  final Repeat kind;

  /// Custom only: the gap (every [every] [unit]s).
  final int every;
  final RepeatUnit unit;

  /// Custom weekly only: DateTime.monday..sunday. Empty = the start's weekday.
  final Set<int> weekdays;

  RepeatRule copyWith({Repeat? kind, int? every, RepeatUnit? unit, Set<int>? weekdays}) =>
      RepeatRule(kind ?? this.kind,
          every: every ?? this.every, unit: unit ?? this.unit, weekdays: weekdays ?? this.weekdays);

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  /// "Every 2 weeks on Mon, Thu", "Every 3 days", or the preset's label.
  String describe(DateTime start) {
    if (kind != Repeat.custom) return kind.label;
    final n = every <= 1 ? '' : '$every ';
    final u = '${unit.name}${every > 1 ? 's' : ''}';
    if (unit != RepeatUnit.week) return 'Every $n$u';
    final ds = (weekdays.isEmpty ? {start.weekday} : weekdays).toList()..sort();
    return 'Every $n$u on ${ds.map((d) => _days[d - 1]).join(', ')}';
  }
}

/// Occurrences of a repeating event are shown with uid "<id>@<yyyy-mm-dd>".
/// This returns the stored LocalEvent's id for either form.
String localIdOf(String uid) {
  final i = uid.indexOf('@');
  return i < 0 ? uid : uid.substring(0, i);
}

class LocalEvent {
  LocalEvent({
    required this.id,
    required this.title,
    required this.start,
    this.end,
    this.note = '',
    this.color,
    this.isDeadline = false,
    this.repeat = Repeat.none,
    this.every = 1,
    this.unit = RepeatUnit.week,
    Set<int>? weekdays,
    Set<String>? doneDates,
    Set<String>? skipDates,
    List<String>? repeatTasks,
  })  : weekdays = weekdays ?? {},
        doneDates = doneDates ?? {},
        skipDates = skipDates ?? {},
        repeatTasks = repeatTasks ?? [];

  final String id;
  String title;
  DateTime start;
  DateTime? end;
  String note;
  int? color; // ARGB int, null = use calendar default
  bool isDeadline;

  /// Repeat rule; the first occurrence is [start].
  Repeat repeat;

  /// Custom repeat settings (see [RepeatRule]).
  int every;
  RepeatUnit unit;
  Set<int> weekdays;

  RepeatRule get rule => RepeatRule(repeat, every: every, unit: unit, weekdays: {...weekdays});
  set rule(RepeatRule r) {
    repeat = r.kind;
    every = r.every < 1 ? 1 : r.every;
    unit = r.unit;
    weekdays = {...r.weekdays};
  }

  /// yyyy-mm-dd days on which this (repeating) event was ticked off in Focus.
  Set<String> doneDates;

  /// yyyy-mm-dd days removed from a repeating series ("Skip this one").
  Set<String> skipDates;

  /// Task titles made for every occurrence of a repeating event ("Weigh" for
  /// Weigh In). A skipped day gets none.
  List<String> repeatTasks;

  bool get repeats => repeat != Repeat.none;

  /// Whether an occurrence falls on [day] (local date).
  bool occursOn(DateTime day) {
    final s = start.toLocal();
    final first = DateTime(s.year, s.month, s.day);
    final d = DateTime(day.year, day.month, day.day);
    if (d.isBefore(first)) return false;
    if (skipDates.contains(ymd(d))) return false;
    // Whole days between, counted on UTC dates so clock changes don't matter.
    final gap = DateTime.utc(d.year, d.month, d.day)
        .difference(DateTime.utc(first.year, first.month, first.day))
        .inDays;
    bool sameMonthDay() => d.day == first.day ||
        (first.day > d.day && DateTime(d.year, d.month + 1, 0).day == d.day);
    final n = every < 1 ? 1 : every;
    return switch (repeat) {
      Repeat.custom => switch (unit) {
          RepeatUnit.day => gap % n == 0,
          // Weeks counted Monday to Monday from the start's week.
          RepeatUnit.week => (weekdays.isEmpty ? {first.weekday} : weekdays).contains(d.weekday) &&
              ((gap + first.weekday - 1) ~/ 7) % n == 0,
          RepeatUnit.month =>
            ((d.year - first.year) * 12 + d.month - first.month) % n == 0 && sameMonthDay(),
        },
      Repeat.none => d == first,
      Repeat.daily => true,
      Repeat.weekdays => d.weekday <= DateTime.friday,
      Repeat.weekly => d.weekday == first.weekday,
      // Months without that day (e.g. the 31st) use their last day.
      Repeat.monthly => sameMonthDay(),
    };
  }

  /// This event as calendar entries between [from] and [to] (local dates,
  /// inclusive). A one-off event gives itself.
  List<CalendarEvent> occurrences(DateTime from, DateTime to) {
    if (!repeats) return [toCalendarEvent()];
    final base = toCalendarEvent();
    final s = start.toLocal();
    final dur = base.end?.difference(base.start);
    final out = <CalendarEvent>[];
    for (var d = DateTime(from.year, from.month, from.day);
        !d.isAfter(to);
        d = DateTime(d.year, d.month, d.day + 1)) {
      if (!occursOn(d)) continue;
      final os = DateTime(d.year, d.month, d.day, s.hour, s.minute);
      out.add(CalendarEvent(
        uid: '$id@${ymd(d)}',
        title: base.title,
        start: os,
        end: dur == null ? null : os.add(dur),
        description: base.description,
        allDay: base.allDay,
        calendarName: '',
        calendarId: 'local',
      ));
    }
    return out;
  }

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
        if (repeats) 'repeat': repeat.name,
        if (repeat == Repeat.custom) ...{
          'every': every,
          'unit': unit.name,
          if (weekdays.isNotEmpty) 'weekdays': (weekdays.toList()..sort()),
        },
        if (doneDates.isNotEmpty) 'doneDates': (doneDates.toList()..sort()),
        if (skipDates.isNotEmpty) 'skipDates': (skipDates.toList()..sort()),
        if (repeatTasks.isNotEmpty) 'repeatTasks': repeatTasks,
      };

  factory LocalEvent.fromJson(Map<String, dynamic> j) => LocalEvent(
        id: j['id'] as String,
        title: j['title'] as String,
        start: DateTime.parse(j['start'] as String),
        end: j['end'] != null ? DateTime.parse(j['end'] as String) : null,
        note: (j['note'] as String?) ?? '',
        color: j['color'] as int?,
        isDeadline: (j['isDeadline'] as bool?) ?? false,
        repeat: Repeat.values.firstWhere((r) => r.name == j['repeat'],
            orElse: () => Repeat.none),
        every: (j['every'] as int?) ?? 1,
        unit: RepeatUnit.values.firstWhere((u) => u.name == j['unit'],
            orElse: () => RepeatUnit.week),
        weekdays: {...((j['weekdays'] as List?) ?? const []).cast<int>()},
        doneDates: {...((j['doneDates'] as List?) ?? const []).cast<String>()},
        skipDates: {...((j['skipDates'] as List?) ?? const []).cast<String>()},
        repeatTasks: [...((j['repeatTasks'] as List?) ?? const []).cast<String>()],
      );
}
