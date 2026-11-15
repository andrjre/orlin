/// iCal (RFC 5545) event model and parser.
/// Fetch logic lives in AppState; this file is pure Dart.
class CalendarEvent {
  CalendarEvent({
    required this.uid,
    required this.title,
    required this.start,
    this.end,
    this.description,
    this.location,
    this.allDay = false,
    this.calendarName = '',
    this.calendarId = '',
  });

  final String uid;
  String title;
  DateTime start;
  DateTime? end;
  String? description;
  String? location;
  bool allDay;
  String calendarName;
  String calendarId; // feed ID for iCal events, 'local' for locally-created events

  Duration? get duration => end != null ? end!.difference(start) : null;
}

/// Parses an iCal string into a list of events.
/// Handles UTC and floating times; skips CANCELLED events; no RRULE expansion.
List<CalendarEvent> parseIcal(String source,
    {String calendarName = '', String calendarId = ''}) {
  // Unfold continuation lines (RFC 5545 §3.1)
  final text = source.replaceAll(RegExp(r'\r?\n[ \t]'), '');
  final lines = text.split(RegExp(r'\r?\n'));

  final events = <CalendarEvent>[];
  Map<String, String>? ev;

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line == 'BEGIN:VEVENT') {
      ev = {};
      continue;
    }
    if (line == 'END:VEVENT') {
      if (ev != null) {
        final e = _buildEvent(ev);
        if (e != null) {
          e.calendarName = calendarName;
          e.calendarId = calendarId;
          events.add(e);
        }
      }
      ev = null;
      continue;
    }
    if (ev == null) continue;
    final colon = line.indexOf(':');
    if (colon < 0) continue;
    // Store by full "NAME;PARAMS" key so TZID/VALUE parameters are preserved.
    // Use uppercase so lookups are case-insensitive.
    ev[line.substring(0, colon).toUpperCase()] = line.substring(colon + 1);
  }

  return events;
}

CalendarEvent? _buildEvent(Map<String, String> p) {
  final uid = p['UID'];
  if (uid == null) return null;
  if ((p['STATUS'] ?? '') == 'CANCELLED') return null;

  final summary = _unescape(p['SUMMARY'] ?? '');

  final startKey = p.keys.firstWhere(
      (k) => k == 'DTSTART' || k.startsWith('DTSTART;'),
      orElse: () => '');
  if (startKey.isEmpty) return null;

  final allDay = startKey.contains('VALUE=DATE') && !startKey.contains('DATE-TIME');
  final start = _parseIcalDt(p[startKey]!, allDay);
  if (start == null) return null;

  final endKey = p.keys.firstWhere(
      (k) => k == 'DTEND' || k.startsWith('DTEND;'),
      orElse: () => '');
  final end = endKey.isNotEmpty ? _parseIcalDt(p[endKey]!, allDay) : null;

  return CalendarEvent(
    uid: uid,
    title: summary.isEmpty ? '(No title)' : summary,
    start: start,
    end: end,
    description: _unescape(p['DESCRIPTION'] ?? ''),
    location: _unescape(p['LOCATION'] ?? ''),
    allDay: allDay,
  );
}

DateTime? _parseIcalDt(String v, bool dateOnly) {
  try {
    final d = v.trim();
    if (dateOnly) {
      return DateTime.utc(
          int.parse(d.substring(0, 4)),
          int.parse(d.substring(4, 6)),
          int.parse(d.substring(6, 8)));
    }
    final y = int.parse(d.substring(0, 4));
    final mo = int.parse(d.substring(4, 6));
    final dy = int.parse(d.substring(6, 8));
    final h = int.parse(d.substring(9, 11));
    final mi = int.parse(d.substring(11, 13));
    final s = int.parse(d.substring(13, 15));
    return d.endsWith('Z')
        ? DateTime.utc(y, mo, dy, h, mi, s)
        : DateTime(y, mo, dy, h, mi, s);
  } catch (_) {
    return null;
  }
}

String _unescape(String s) => s
    .replaceAll(r'\n', '\n')
    .replaceAll(r'\,', ',')
    .replaceAll(r'\;', ';')
    .replaceAll(r'\\', r'\');
