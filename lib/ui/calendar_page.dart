import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/calendar.dart';
import '../core/local_event.dart';
import 'theme.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.state});
  final AppState state;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _weekStart;
  final _scroll = ScrollController();

  static const double _hourH = 56.0;
  static const double _timeW = 48.0;

  @override
  void initState() {
    super.initState();
    _weekStart = _monday(DateTime.now());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final now = DateTime.now();
      _scroll.jumpTo(((now.hour - 1).clamp(0, 23)) * _hourH);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static DateTime _monday(DateTime d) =>
      DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  List<DateTime> get _days =>
      List.generate(7, (i) => _weekStart.add(Duration(days: i)));

  Map<String, Color> get _colorMap {
    final feeds = widget.state.settings.calendars;
    return {
      'local': calendarLocalColor,
      for (var i = 0; i < feeds.length; i++)
        feeds[i].id: calendarPalette[i % calendarPalette.length],
    };
  }

  List<CalendarEvent> _timedEventsForDay(DateTime day) {
    final lo = DateTime(day.year, day.month, day.day);
    final hi = lo.add(const Duration(days: 1));
    return widget.state.allEvents.where((e) {
      if (e.allDay) return false;
      final s = e.start.toLocal();
      final en = (e.end ?? e.start.add(const Duration(hours: 1))).toLocal();
      return s.isBefore(hi) && en.isAfter(lo);
    }).toList();
  }

  List<CalendarEvent> _allDayEventsForDay(DateTime day) {
    final lo = DateTime(day.year, day.month, day.day);
    final hi = lo.add(const Duration(days: 1));
    return widget.state.allEvents.where((e) {
      if (!e.allDay) return false;
      final s = e.start.toLocal();
      final en = (e.end ?? e.start.add(const Duration(days: 1))).toLocal();
      return s.isBefore(hi) && en.isAfter(lo);
    }).toList();
  }

  String get _weekLabel {
    final days = _days;
    final s = days.first;
    final e = days.last;
    const mo = ['Jan','Feb','Mar','Apr','May','Jun',
                 'Jul','Aug','Sep','Oct','Nov','Dec'];
    if (s.month == e.month) {
      return '${s.day}–${e.day} ${mo[s.month - 1]} ${s.year}';
    }
    return '${s.day} ${mo[s.month - 1]} – ${e.day} ${mo[e.month - 1]} ${e.year}';
  }

  Future<void> _showCreateDialog(DateTime startDt) async {
    final titleCtrl = TextEditingController();
    var startTime = TimeOfDay.fromDateTime(startDt);
    var endTime = TimeOfDay(
      hour: (startDt.hour + 1) % 24,
      minute: startDt.minute,
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('New event'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _saveNew(ctx, titleCtrl, startDt, startTime, endTime),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final t = await showTimePicker(context: ctx, initialTime: startTime);
                        if (t != null) setS(() => startTime = t);
                      },
                      child: Text('${startTime.format(ctx)}'),
                    ),
                  ),
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('–', style: TextStyle(color: Palette.muted))),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final t = await showTimePicker(context: ctx, initialTime: endTime);
                        if (t != null) setS(() => endTime = t);
                      },
                      child: Text('${endTime.format(ctx)}'),
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
                Text(
                  _fmtDate(startDt),
                  style: const TextStyle(fontSize: 11, color: Palette.muted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Palette.muted)),
            ),
            OutlinedButton(
              onPressed: () => _saveNew(ctx, titleCtrl, startDt, startTime, endTime),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
  }

  void _saveNew(BuildContext ctx, TextEditingController titleCtrl,
      DateTime date, TimeOfDay start, TimeOfDay end) {
    final title = titleCtrl.text.trim();
    if (title.isEmpty) return;
    final d = DateTime(date.year, date.month, date.day);
    final s = d.add(Duration(hours: start.hour, minutes: start.minute));
    var e = d.add(Duration(hours: end.hour, minutes: end.minute));
    if (!e.isAfter(s)) e = s.add(const Duration(hours: 1));
    widget.state.createLocalEvent(LocalEvent(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: title,
      start: s,
      end: e,
    ));
    Navigator.pop(ctx);
  }

  Future<void> _showEditDialog(CalendarEvent event) async {
    final local = widget.state.localEvents.firstWhere((e) => e.id == event.uid);
    final titleCtrl = TextEditingController(text: local.title);
    final s0 = local.start.toLocal();
    final e0 = (local.end ?? local.start.add(const Duration(hours: 1))).toLocal();
    var startTime = TimeOfDay.fromDateTime(s0);
    var endTime = TimeOfDay.fromDateTime(e0);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Edit event'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final t = await showTimePicker(context: ctx, initialTime: startTime);
                        if (t != null) setS(() => startTime = t);
                      },
                      child: Text('${startTime.format(ctx)}'),
                    ),
                  ),
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('–', style: TextStyle(color: Palette.muted))),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final t = await showTimePicker(context: ctx, initialTime: endTime);
                        if (t != null) setS(() => endTime = t);
                      },
                      child: Text('${endTime.format(ctx)}'),
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
                Text(
                  _fmtDate(s0),
                  style: const TextStyle(fontSize: 11, color: Palette.muted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                widget.state.deleteLocalEvent(local.id);
                Navigator.pop(ctx);
              },
              child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Palette.muted)),
            ),
            OutlinedButton(
              onPressed: () {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) return;
                final d = DateTime(s0.year, s0.month, s0.day);
                final ns = d.add(Duration(hours: startTime.hour, minutes: startTime.minute));
                var ne = d.add(Duration(hours: endTime.hour, minutes: endTime.minute));
                if (!ne.isAfter(ns)) ne = ns.add(const Duration(hours: 1));
                local.title = title;
                local.start = ns;
                local.end = ne;
                widget.state.updateLocalEvent(local);
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
  }

  static String _fmtDate(DateTime d) {
    const mo = ['Jan','Feb','Mar','Apr','May','Jun',
                 'Jul','Aug','Sep','Oct','Nov','Dec'];
    const wd = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
    return '${wd[d.weekday - 1]} ${d.day} ${mo[d.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final days = _days;
    final colorMap = _colorMap;
    final hasAnyAllDay = days.any((d) => _allDayEventsForDay(d).isNotEmpty);

    return Column(
      children: [
        // ── top bar ──────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Row(
            children: [
              Text(_weekLabel,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              if (widget.state.calendarError != null)
                Flexible(
                  child: Text(widget.state.calendarError!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11, color: Colors.redAccent)),
                )
              else if (widget.state.settings.calendars.isEmpty)
                const Text('Add calendars in Settings.',
                    style: TextStyle(fontSize: 11, color: Palette.muted)),
              const Spacer(),
              OutlinedButton(
                onPressed: () {
                  setState(() => _weekStart = _monday(now));
                  _scroll.animateTo(
                    ((now.hour - 1).clamp(0, 23)) * _hourH,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                  );
                },
                child: const Text('Today'),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() =>
                    _weekStart = _weekStart.subtract(const Duration(days: 7))),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() =>
                    _weekStart = _weekStart.add(const Duration(days: 7))),
              ),
              IconButton(
                icon: const Icon(Icons.refresh, size: 18),
                tooltip: 'Refresh',
                onPressed: widget.state.refreshCalendar,
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Palette.line),
        // ── day header row ───────────────────────────────────────
        _DayHeaderRow(days: days, timeW: _timeW, now: now),
        const Divider(height: 1, color: Palette.line),
        // ── all-day strip ────────────────────────────────────────
        if (hasAnyAllDay)
          _AllDayRow(
            days: days,
            timeW: _timeW,
            eventsFor: _allDayEventsForDay,
            colorMap: colorMap,
          ),
        if (hasAnyAllDay) const Divider(height: 1, color: Palette.line),
        // ── scrollable time grid ─────────────────────────────────
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            child: SizedBox(
              height: 24 * _hourH,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // time labels
                  SizedBox(
                    width: _timeW,
                    child: Stack(
                      children: [
                        for (int h = 1; h < 24; h++)
                          Positioned(
                            top: h * _hourH - 7,
                            left: 0,
                            right: 4,
                            child: Text(
                              '${h.toString().padLeft(2, '0')}:00',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                  fontSize: 10, color: Palette.muted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // day columns
                  Expanded(
                    child: Row(
                      children: [
                        for (final day in days)
                          Expanded(
                            child: _DayColumn(
                              day: day,
                              events: _timedEventsForDay(day),
                              hourH: _hourH,
                              isToday: _sameDay(day, now),
                              now: now,
                              colorMap: colorMap,
                              onCreateAt: (dt) => _showCreateDialog(dt),
                              onEditLocal: (e) => _showEditDialog(e),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── day header ────────────────────────────────────────────────────────────────

class _DayHeaderRow extends StatelessWidget {
  const _DayHeaderRow(
      {required this.days, required this.timeW, required this.now});
  final List<DateTime> days;
  final double timeW;
  final DateTime now;

  static bool _same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return Row(
      children: [
        SizedBox(width: timeW),
        for (final day in days)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(labels[day.weekday - 1],
                      style: TextStyle(
                          fontSize: 10,
                          color: _same(day, now)
                              ? Palette.accent
                              : Palette.muted)),
                  const SizedBox(height: 2),
                  Container(
                    width: 26,
                    height: 26,
                    decoration: _same(day, now)
                        ? const BoxDecoration(
                            shape: BoxShape.circle, color: Palette.accent)
                        : null,
                    alignment: Alignment.center,
                    child: Text('${day.day}',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _same(day, now)
                                ? Colors.white
                                : Palette.text)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ── all-day strip ─────────────────────────────────────────────────────────────

class _AllDayRow extends StatelessWidget {
  const _AllDayRow({
    required this.days,
    required this.timeW,
    required this.eventsFor,
    required this.colorMap,
  });
  final List<DateTime> days;
  final double timeW;
  final List<CalendarEvent> Function(DateTime) eventsFor;
  final Map<String, Color> colorMap;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: timeW,
            child: const Padding(
              padding: EdgeInsets.only(right: 4, top: 4),
              child: Text('all day',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 9, color: Palette.muted)),
            ),
          ),
          for (final day in days)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in eventsFor(day))
                      Container(
                        margin: const EdgeInsets.only(bottom: 2),
                        padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
                        decoration: BoxDecoration(
                          color: (colorMap[e.calendarId] ?? Palette.accent)
                              .withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Text(e.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                                color: colorMap[e.calendarId] ?? Palette.accent)),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── day column ────────────────────────────────────────────────────────────────

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    required this.events,
    required this.hourH,
    required this.isToday,
    required this.now,
    required this.colorMap,
    this.onCreateAt,
    this.onEditLocal,
  });
  final DateTime day;
  final List<CalendarEvent> events;
  final double hourH;
  final bool isToday;
  final DateTime now;
  final Map<String, Color> colorMap;
  final void Function(DateTime)? onCreateAt;
  final void Function(CalendarEvent)? onEditLocal;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final laid = _layout(events, day, hourH);

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final pos = details.localPosition;
          // Check if tap lands inside any laid event block
          for (final le in laid) {
            final l = le.lane / le.total * w;
            final r = l + w / le.total;
            final t = le.top + 1;
            final b = t + le.height.clamp(16.0, double.infinity);
            if (pos.dx >= l && pos.dx <= r && pos.dy >= t && pos.dy <= b) {
              if (le.event.calendarId == 'local') {
                onEditLocal?.call(le.event);
              }
              return;
            }
          }
          // Empty slot
          if (onCreateAt == null) return;
          final totalMins = (pos.dy / hourH * 60).round();
          final snapped = ((totalMins / 30).round() * 30).clamp(0, 23 * 60 + 30);
          final dt = DateTime(day.year, day.month, day.day,
              snapped ~/ 60, snapped % 60);
          onCreateAt!(dt);
        },
        child: Stack(
          children: [
            // today tint
            if (isToday)
              Positioned.fill(
                child: ColoredBox(
                    color: Palette.accent.withValues(alpha: 0.025)),
              ),
            // hour lines
            for (int h = 0; h < 24; h++) ...[
              Positioned(
                top: h * hourH,
                left: 0, right: 0,
                child: const Divider(height: 1, color: Palette.line),
              ),
              Positioned(
                top: (h + 0.5) * hourH,
                left: 0, right: 0,
                child: Container(height: 1,
                    color: Palette.line.withValues(alpha: 0.4)),
              ),
            ],
            // left border
            Positioned(
              top: 0, bottom: 0, left: 0,
              child: Container(width: 1, color: Palette.line),
            ),
            // current time indicator
            if (isToday)
              Positioned(
                top: (now.hour + now.minute / 60.0) * hourH - 1,
                left: 0, right: 0,
                child: Container(height: 2, color: Colors.redAccent),
              ),
            // events
            for (final le in laid)
              Positioned(
                top: le.top + 1,
                height: le.height.clamp(16.0, double.infinity),
                left: le.lane / le.total * w + 1,
                width: w / le.total - 2,
                child: _EventBlock(
                  event: le.event,
                  color: colorMap[le.event.calendarId] ?? Palette.accent,
                ),
              ),
          ],
        ),
      );
    });
  }

  static List<_LaidEvent> _layout(
      List<CalendarEvent> events, DateTime day, double hourH) {
    if (events.isEmpty) return [];

    final lo = DateTime(day.year, day.month, day.day);
    final hi = lo.add(const Duration(days: 1));

    DateTime clampS(CalendarEvent e) {
      final s = e.start.toLocal();
      return s.isBefore(lo) ? lo : s;
    }
    DateTime clampE(CalendarEvent e) {
      final en = (e.end ?? e.start.add(const Duration(hours: 1))).toLocal();
      return en.isAfter(hi) ? hi : en;
    }

    final sorted = [...events]..sort((a, b) => clampS(a).compareTo(clampS(b)));

    final lanes = <List<CalendarEvent>>[];
    final eventLane = <CalendarEvent, int>{};
    for (final ev in sorted) {
      int placed = -1;
      for (var i = 0; i < lanes.length; i++) {
        final last = lanes[i].last;
        if (!clampS(ev).isBefore(clampE(last))) {
          lanes[i].add(ev);
          placed = i;
          break;
        }
      }
      if (placed < 0) {
        placed = lanes.length;
        lanes.add([ev]);
      }
      eventLane[ev] = placed;
    }

    final nLanes = lanes.length;
    return sorted.map((ev) {
      final s = clampS(ev);
      final e = clampE(ev);
      final top = (s.hour + s.minute / 60.0) * hourH;
      final bot = (e.hour + e.minute / 60.0) * hourH;
      return _LaidEvent(
        event: ev,
        top: top,
        height: (bot - top).clamp(0.0, double.infinity),
        lane: eventLane[ev]!,
        total: nLanes,
      );
    }).toList();
  }
}

class _LaidEvent {
  const _LaidEvent({
    required this.event,
    required this.top,
    required this.height,
    required this.lane,
    required this.total,
  });
  final CalendarEvent event;
  final double top;
  final double height;
  final int lane;
  final int total;
}

// ── event block ───────────────────────────────────────────────────────────────

class _EventBlock extends StatelessWidget {
  const _EventBlock({required this.event, required this.color});
  final CalendarEvent event;
  final Color color;

  static String _time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final start = event.start.toLocal();
    final tip = StringBuffer(event.title);
    if (event.calendarName.isNotEmpty) tip.write('\n${event.calendarName}');
    if (event.location != null && event.location!.isNotEmpty)
      tip.write('\n${event.location}');
    if (event.end != null)
      tip.write('\n${_time(start)} – ${_time(event.end!.toLocal())}');

    final timeStr = event.end != null
        ? '${_time(start)}–${_time(event.end!.toLocal())}'
        : null;

    return Tooltip(
      message: tip.toString(),
      waitDuration: const Duration(milliseconds: 400),
      child: MouseRegion(
        cursor: event.calendarId == 'local'
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final short = constraints.maxHeight < 36;
            return Container(
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(3),
                border: Border(left: BorderSide(color: color, width: 3)),
              ),
              padding: const EdgeInsets.fromLTRB(5, 2, 4, 2),
              child: RichText(
                maxLines: short ? 1 : 3,
                overflow: TextOverflow.ellipsis,
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: event.title,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                    if (!short && timeStr != null)
                      TextSpan(
                        text: '\n$timeStr',
                        style: TextStyle(
                          fontSize: 9,
                          color: color.withValues(alpha: 0.7),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
