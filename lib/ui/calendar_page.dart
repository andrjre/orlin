import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/calendar.dart';
import '../core/local_event.dart';
import 'event_links.dart';
import 'theme.dart';

// Named presets — Wisteria/Cobalt/Sage/Pumpkin match the user's Google Calendar
const _namedColors = [
  ('Wisteria', Color(0xFF9681CE)), // work
  ('Cobalt',   Color(0xFF2563EB)), // university
  ('Sage',     Color(0xFF72B584)), // health
  ('Pumpkin',  Color(0xFFE8862A)), // Nicole
  ('Teal',     Color(0xFF00D4FF)), // default accent
  ('Red',      Color(0xFFE25C5C)),
  ('Yellow',   Color(0xFFE2C85C)),
  ('Grey',     Color(0xFFBDBDBD)),
];
const _eventColors = [
  Color(0xFF9681CE),
  Color(0xFF2563EB),
  Color(0xFF72B584),
  Color(0xFFE8862A),
  Color(0xFF00D4FF),
  Color(0xFFE25C5C),
  Color(0xFFE2C85C),
  Color(0xFFBDBDBD),
];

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

  Future<void> _showCreateDialog(DateTime startDt, {DateTime? dragEnd}) async {
    final titleCtrl = TextEditingController();
    var startTime = TimeOfDay.fromDateTime(startDt);
    var endTime = dragEnd != null
        ? TimeOfDay.fromDateTime(dragEnd)
        : TimeOfDay(hour: (startDt.hour + 1) % 24, minute: startDt.minute);
    Color pickedColor = _eventColors.first;
    var repeat = const RepeatRule(Repeat.none);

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
                  cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Title', isDense: true),
                  onSubmitted: (_) => _saveNew(ctx, titleCtrl, startDt, startTime, endTime, pickedColor, repeat),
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
                const SizedBox(height: 10),
                _RepeatPicker(value: repeat, start: startDt, onChanged: (r) => setS(() => repeat = r)),
                const SizedBox(height: 10),
                _ColorRow(selected: pickedColor, onSelect: (c) => setS(() => pickedColor = c)),
                const SizedBox(height: 4),
                Text(repeat.kind == Repeat.none ? _fmtDate(startDt) : 'Starts ${_fmtDate(startDt)}',
                    style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: Palette.muted))),
            OutlinedButton(
              onPressed: () => _saveNew(ctx, titleCtrl, startDt, startTime, endTime, pickedColor, repeat),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    disposeAfterClose([titleCtrl]);
  }

  void _saveNew(BuildContext ctx, TextEditingController titleCtrl,
      DateTime date, TimeOfDay start, TimeOfDay end, Color color, RepeatRule repeat) {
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
      color: color.toARGB32(),
    )..rule = repeat);
    Navigator.pop(ctx);
  }

  /// A deadline (always a task's, or an exam's): name, date, time and colour.
  Future<void> _showDeadlineEdit(LocalEvent local) async {
    final exam = local.id.startsWith('ex_');
    final titleCtrl = TextEditingController(text: local.title);
    final s0 = local.start.toLocal();
    var date = DateTime(s0.year, s0.month, s0.day);
    TimeOfDay? time = (s0.hour != 0 || s0.minute != 0) ? TimeOfDay.fromDateTime(s0) : null;
    var pickedColor = Color(local.color ?? deadlineRed.toARGB32());
    void save(BuildContext ctx) {
      final title = titleCtrl.text.trim();
      if (title.isEmpty) return;
      final start = time == null ? date : DateTime(date.year, date.month, date.day, time!.hour, time!.minute);
      widget.state.editDeadline(local, title: title, start: start, color: pickedColor.toARGB32());
      Navigator.pop(ctx);
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(exam ? 'Exam' : 'Deadline'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!exam) ...[
                  TextField(
                    cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                    controller: titleCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Task', isDense: true),
                    onSubmitted: (_) => save(ctx),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today, size: 15),
                      label: Text(_fmtDate(date)),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: date,
                          firstDate: DateTime.now().subtract(const Duration(days: 365)),
                          lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
                        );
                        if (picked != null) setS(() => date = picked);
                      },
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: Icon(time != null ? Icons.access_time : Icons.add, size: 15),
                      label: Text(time != null ? time!.format(ctx) : 'Time'),
                      onPressed: () async {
                        final picked = await showTimePicker(context: ctx, initialTime: time ?? TimeOfDay.now());
                        if (picked != null) setS(() => time = picked);
                      },
                    ),
                    if (time != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 14, color: Palette.muted),
                        onPressed: () => setS(() => time = null),
                      ),
                  ]),
                  const SizedBox(height: 10),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(local.title, style: const TextStyle(fontSize: 13)),
                  ),
                _ColorRow(selected: pickedColor, onSelect: (c) => setS(() => pickedColor = c)),
              ],
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            if (!exam)
              TextButton(
                onPressed: () { widget.state.deleteLocalEvent(local.id); Navigator.pop(ctx); },
                child: const Text('Remove deadline', style: TextStyle(color: Colors.redAccent)),
              )
            else
              const SizedBox.shrink(),
            Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel', style: TextStyle(color: Palette.muted))),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: () => save(ctx), child: const Text('Save')),
            ]),
          ],
        ),
      ),
    );
    disposeAfterClose([titleCtrl]);
  }

  Future<void> _showEditDialog(CalendarEvent event) async {
    final local = widget.state.localEvents.firstWhere((e) => e.id == localIdOf(event.uid));
    if (local.isDeadline) return _showDeadlineEdit(local);
    final titleCtrl = TextEditingController(text: local.title);
    final s0 = local.start.toLocal();
    final e0 = (local.end ?? local.start.add(const Duration(hours: 1))).toLocal();
    var startTime = TimeOfDay.fromDateTime(s0);
    var endTime = TimeOfDay.fromDateTime(e0);
    var pickedColor = local.color != null
        ? Color(local.color!)
        : _eventColors.first;
    var repeat = local.rule;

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
                  cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Title', isDense: true),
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
                const SizedBox(height: 10),
                _RepeatPicker(value: repeat, start: s0, onChanged: (r) => setS(() => repeat = r)),
                const SizedBox(height: 10),
                _ColorRow(selected: pickedColor, onSelect: (c) => setS(() => pickedColor = c)),
                const SizedBox(height: 4),
                Text(repeat.kind == Repeat.none ? _fmtDate(s0) : 'Started ${_fmtDate(s0)}',
                    style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ],
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(
              onPressed: () { widget.state.deleteLocalEvent(local.id); Navigator.pop(ctx); },
              child: Text(local.repeats ? 'Delete all' : 'Delete',
                  style: const TextStyle(color: Colors.redAccent)),
            ),
            Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel', style: TextStyle(color: Palette.muted))),
              const SizedBox(width: 8),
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
                  local.color = pickedColor.toARGB32();
                  local.rule = repeat;
                  widget.state.updateLocalEvent(local);
                  Navigator.pop(ctx);
                },
                child: const Text('Save'),
              ),
            ]),
          ],
        ),
      ),
    );
    disposeAfterClose([titleCtrl]);
  }

  Future<void> _showEventPopup(CalendarEvent event) async {
    final colorMap = _colorMap;
    final color = event.calendarId == 'local'
        ? () {
            final l = widget.state.localEvents.firstWhere(
              (x) => x.id == localIdOf(event.uid),
              orElse: () => LocalEvent(id: '', title: '', start: DateTime.now()));
            return l.color != null ? Color(l.color!) : calendarLocalColor;
          }()
        : colorMap[event.calendarId] ?? Palette.accent;
    final isLocal = event.calendarId == 'local';
    final localEv = isLocal
        ? widget.state.localEvents.where((x) => x.id == localIdOf(event.uid)).firstOrNull
        : null;
    final repeatOf = localEv?.repeat ?? Repeat.none;

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) => Dialog(
        alignment: Alignment.center,
        insetPadding: const EdgeInsets.symmetric(horizontal: 240, vertical: 80),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // colour accent bar
            Container(height: 4, decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            )),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(event.title,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      color: Palette.muted,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  if (event.end != null)
                    _InfoRow(Icons.access_time,
                        '${_fmtDateTime(event.start.toLocal())} – ${_fmtTime(event.end!.toLocal())}'),
                  if (event.calendarName.isNotEmpty)
                    _InfoRow(Icons.calendar_today_outlined, event.calendarName),
                  if (repeatOf != Repeat.none)
                    _InfoRow(Icons.repeat, localEv!.rule.describe(localEv.start.toLocal())),
                  if (event.location != null && event.location!.isNotEmpty)
                    _InfoRow(Icons.place_outlined, event.location!),
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: Palette.line),
                  const SizedBox(height: 12),
                  EventTasks(state: widget.state, event: event),
                  if (isLocal) ...[
                    const SizedBox(height: 14),
                    Row(children: [
                      TextButton.icon(
                        icon: const Icon(Icons.delete_outline, size: 15, color: Colors.redAccent),
                        label: Text(localEv?.isDeadline == true ? 'Remove deadline'
                            : repeatOf != Repeat.none ? 'Delete all' : 'Delete',
                            style: const TextStyle(color: Colors.redAccent)),
                        onPressed: () {
                          final l = widget.state.localEvents.firstWhere(
                            (x) => x.id == localIdOf(event.uid),
                            orElse: () => LocalEvent(id: '', title: '', start: DateTime.now()));
                          if (l.id.isNotEmpty) widget.state.deleteLocalEvent(l.id);
                          Navigator.pop(ctx);
                        },
                      ),
                      if (repeatOf != Repeat.none)
                        TextButton(
                          onPressed: () {
                            widget.state.skipOccurrence(event.uid);
                            Navigator.pop(ctx);
                          },
                          child: const Text('Skip this one', style: TextStyle(color: Palette.muted)),
                        ),
                      const Spacer(),
                      FilledButton.icon(
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: const Text('Edit'),
                        style: FilledButton.styleFrom(backgroundColor: Palette.accent),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showEditDialog(event);
                        },
                      ),
                    ]),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _fmtDateTime(DateTime d) {
    const mo = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    final h = d.hour.toString().padLeft(2,'0');
    final m = d.minute.toString().padLeft(2,'0');
    return '${d.day} ${mo[d.month-1]}, $h:$m';
  }

  static String _fmtTime(DateTime d) =>
      '${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';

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

    return Row(
      children: [
      Expanded(child: Column(
      children: [
        // ── top bar ──────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Row(
            children: [
              Text(_weekLabel,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              if (widget.state.calendarError != null)
                Flexible(
                  child: WordText(widget.state.calendarError!,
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
                              onCreateAt: (dt, [end]) => _showCreateDialog(dt, dragEnd: end),
                              onEventTap: _showEventPopup,
                              onMoveLocal: (event, newStart, newEnd) {
                                final l = widget.state.localEvents.firstWhere(
                                  (x) => x.id == localIdOf(event.uid),
                                  orElse: () => LocalEvent(id: '', title: '', start: DateTime.now()));
                                if (l.id.isEmpty) return;
                                // For a repeating event this moves the whole
                                // series by the same amount.
                                final shift = newStart.difference(event.start.toLocal());
                                final len = newEnd.difference(newStart);
                                l.start = l.start.toLocal().add(shift);
                                l.end = l.start.add(len);
                                widget.state.updateLocalEvent(l);
                              },
                              openTasks: (uid) => widget.state.tasksForEvent(uid).where((t) => !t.done).length,
                              localEventColor: (uid) {
                                final l = widget.state.localEvents.firstWhere(
                                  (x) => x.id == localIdOf(uid), orElse: () => LocalEvent(id: '', title: '', start: DateTime.now()));
                                return l.color != null ? Color(l.color!) : null;
                              },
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
      )), // end Expanded + inner Column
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
                        child: WordText(e.title,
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

class _DayColumn extends StatefulWidget {
  const _DayColumn({
    required this.day,
    required this.events,
    required this.hourH,
    required this.isToday,
    required this.now,
    required this.colorMap,
    this.onCreateAt,
    this.onEventTap,
    this.onMoveLocal,
    this.localEventColor,
    this.openTasks,
  });
  /// Open linked tasks for an event uid (shown as a small count on the block).
  final int Function(String uid)? openTasks;
  final DateTime day;
  final List<CalendarEvent> events;
  final double hourH;
  final bool isToday;
  final DateTime now;
  final Map<String, Color> colorMap;
  final void Function(DateTime start, [DateTime? end])? onCreateAt;
  final void Function(CalendarEvent)? onEventTap;
  final void Function(CalendarEvent event, DateTime newStart, DateTime newEnd)? onMoveLocal;
  final Color? Function(String uid)? localEventColor;

  @override
  State<_DayColumn> createState() => _DayColumnState();
}

class _DayColumnState extends State<_DayColumn> {
  double? _dragStartY;
  double? _dragCurrentY;
  bool _dragging = false;      // dragging to create a new event
  bool _movedEnough = false;
  double _colWidth = 0;
  bool _startedOnEvent = false;

  // DragTarget ghost — updated only when snapped slot changes (not every pixel)
  DateTime? _dragOverTime;
  int? _dragOverDurMins;

  final _stackKey = GlobalKey();

  int _snapMins(double y) {
    final totalMins = (y / widget.hourH * 60).round();
    return ((totalMins / 15).round() * 15).clamp(0, 23 * 60 + 45);
  }

  DateTime _dtFromMins(int mins) => DateTime(
    widget.day.year, widget.day.month, widget.day.day,
    mins ~/ 60, mins % 60,
  );

  void _pointerDown(PointerDownEvent e, List<_LaidEvent> laid) {
    _dragStartY = e.localPosition.dy;
    _dragCurrentY = e.localPosition.dy;
    _movedEnough = false;
    _startedOnEvent = false;

    for (final le in laid) {
      final l = le.lane / le.total * _colWidth;
      final r = l + _colWidth / le.total;
      final t = le.top + 1;
      final b = t + le.height.clamp(16.0, double.infinity);
      if (e.localPosition.dx >= l && e.localPosition.dx <= r &&
          e.localPosition.dy >= t && e.localPosition.dy <= b) {
        _startedOnEvent = true;
        break;
      }
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    if (_dragStartY == null) return;
    final dy = (e.localPosition.dy - _dragStartY!).abs();
    if (!_movedEnough && dy > 8) {
      _movedEnough = true;
      if (!_startedOnEvent) setState(() => _dragging = true);
    }
    // Only update position for creation drags — Draggable handles event moves.
    if (_dragging) setState(() => _dragCurrentY = e.localPosition.dy);
  }

  void _pointerUp(PointerUpEvent e, List<_LaidEvent> laid) {
    if (_dragging) {
      // Complete new-event creation drag
      final startMins = _snapMins(_dragStartY!);
      final curMins = _snapMins(_dragCurrentY!);
      final lo = startMins < curMins ? startMins : curMins;
      final hi = startMins < curMins ? curMins : startMins;
      final clampedHi = hi < lo + 15 ? lo + 15 : hi;
      final start = _dtFromMins(lo);
      final end = _dtFromMins(clampedHi);
      setState(() { _dragging = false; _dragStartY = null; _dragCurrentY = null; _movedEnough = false; _startedOnEvent = false; });
      widget.onCreateAt?.call(start, end);
    } else if (_startedOnEvent && _movedEnough) {
      // Draggable handled the event move — just reset state
      setState(() { _dragStartY = null; _movedEnough = false; _startedOnEvent = false; });
    } else if (_dragStartY != null) {
      // Short press = tap
      final pos = e.localPosition;
      final startedOnEvent = _startedOnEvent;
      setState(() { _dragStartY = null; _movedEnough = false; _startedOnEvent = false; });
      for (final le in laid) {
        final l = le.lane / le.total * _colWidth;
        final r = l + _colWidth / le.total;
        final t = le.top + 1;
        final b = t + le.height.clamp(16.0, double.infinity);
        if (pos.dx >= l && pos.dx <= r && pos.dy >= t && pos.dy <= b) {
          widget.onEventTap?.call(le.event);
          return;
        }
      }
      // Tapped empty space → create
      if (!startedOnEvent) {
        final snapped = _snapMins(pos.dy);
        widget.onCreateAt?.call(_dtFromMins(snapped));
      }
    }
  }

  void _pointerCancel(PointerCancelEvent _) {
    setState(() { _dragging = false; _dragStartY = null; _dragCurrentY = null; _movedEnough = false; _startedOnEvent = false; });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      if (!box.maxWidth.isInfinite) _colWidth = box.maxWidth;
      final w = _colWidth;
      if (w == 0) return const SizedBox.shrink();
      final laid = _layout(widget.events, widget.day, widget.hourH);

      // new-event creation ghost
      double? ghostTop, ghostH;
      DateTime? previewStart, previewEnd;
      if (_dragging && _dragStartY != null && _dragCurrentY != null) {
        final startMins = _snapMins(_dragStartY!);
        final curMins = _snapMins(_dragCurrentY!);
        final lo = startMins < curMins ? startMins : curMins;
        final hi = startMins < curMins ? curMins : startMins;
        final clampedHi = hi < lo + 15 ? lo + 15 : hi;
        ghostTop = lo / 60.0 * widget.hourH;
        ghostH = (clampedHi - lo) / 60.0 * widget.hourH;
        previewStart = _dtFromMins(lo);
        previewEnd = _dtFromMins(clampedHi);
      }

      // drag-over ghost — only shown when a Draggable is hovering this column
      double? moveGhostTop, moveGhostH;
      DateTime? movePreviewStart, movePreviewEnd;
      if (_dragOverTime != null && _dragOverDurMins != null) {
        final startMins = _dragOverTime!.hour * 60 + _dragOverTime!.minute;
        final durMins = _dragOverDurMins!;
        final maxH = 24 * widget.hourH;
        movePreviewStart = _dragOverTime!;
        movePreviewEnd = movePreviewStart.add(Duration(minutes: durMins));
        moveGhostTop = (startMins / 60.0 * widget.hourH).clamp(0.0, maxH - 16.0);
        moveGhostH = (durMins / 60.0 * widget.hourH).clamp(16.0, maxH - moveGhostTop);
      }

      final stack = Stack(
        key: _stackKey,
        children: [
          if (widget.isToday)
            Positioned.fill(child: ColoredBox(color: Palette.accent.withValues(alpha: 0.025))),
          for (int h = 0; h < 24; h++) ...[
            Positioned(top: h * widget.hourH, left: 0, right: 0,
                child: const Divider(height: 1, color: Palette.line)),
            Positioned(top: (h + 0.5) * widget.hourH, left: 0, right: 0,
                child: Container(height: 1, color: Palette.line.withValues(alpha: 0.4))),
          ],
          Positioned(top: 0, bottom: 0, left: 0,
              child: Container(width: 1, color: Palette.line)),
          if (widget.isToday)
            Positioned(
              top: (widget.now.hour + widget.now.minute / 60.0) * widget.hourH - 1,
              left: 0, right: 0,
              child: Container(height: 2, color: Colors.redAccent),
            ),
          for (final le in laid)
            Positioned(
              top: le.top + 1,
              height: le.height.clamp(16.0, double.infinity),
              left: le.lane / le.total * w + 1,
              width: w / le.total - 2,
              child: le.event.calendarId == 'local'
                  ? Draggable<CalendarEvent>(
                      data: le.event,
                      feedback: Material(
                        color: Colors.transparent,
                        child: Opacity(
                          opacity: 0.85,
                          child: SizedBox(
                            width: w / le.total - 2,
                            height: le.height.clamp(16.0, double.infinity),
                            child: _EventBlock(
                              event: le.event,
                              openTasks: widget.openTasks?.call(le.event.uid) ?? 0,
                              color: widget.localEventColor?.call(le.event.uid) ??
                                  widget.colorMap[le.event.calendarId] ?? Palette.accent,
                            ),
                          ),
                        ),
                      ),
                      childWhenDragging: Opacity(
                        opacity: 0.3,
                        child: _EventBlock(
                          event: le.event,
                          openTasks: widget.openTasks?.call(le.event.uid) ?? 0,
                          color: widget.localEventColor?.call(le.event.uid) ??
                              widget.colorMap[le.event.calendarId] ?? Palette.accent,
                        ),
                      ),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: _EventBlock(
                          event: le.event,
                          openTasks: widget.openTasks?.call(le.event.uid) ?? 0,
                          color: widget.localEventColor?.call(le.event.uid) ??
                              widget.colorMap[le.event.calendarId] ?? Palette.accent,
                        ),
                      ),
                    )
                  : _EventBlock(
                      event: le.event,
                      openTasks: widget.openTasks?.call(le.event.uid) ?? 0,
                      color: widget.colorMap[le.event.calendarId] ?? Palette.accent,
                    ),
            ),
          // new-event creation ghost
          if (ghostTop != null && ghostH != null)
            Positioned(
              top: ghostTop,
              height: ghostH.clamp(8.0, double.infinity),
              left: 2, right: 2,
              child: Container(
                decoration: BoxDecoration(
                  color: Palette.accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Palette.accent.withValues(alpha: 0.6)),
                ),
                padding: const EdgeInsets.fromLTRB(5, 2, 4, 2),
                child: WordText(
                  previewStart != null && previewEnd != null
                      ? '${_tf(previewStart)}–${_tf(previewEnd)}'
                      : '',
                  style: TextStyle(fontSize: 9, color: Palette.accent, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          // drag-over ghost (shown when a Draggable hovers this column)
          if (moveGhostTop != null && moveGhostH != null)
            Positioned(
              top: moveGhostTop,
              height: moveGhostH,
              left: 2, right: 2,
              child: ClipRect(
                child: Container(
                  decoration: BoxDecoration(
                    color: Palette.accent.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Palette.accent.withValues(alpha: 0.8)),
                  ),
                  padding: const EdgeInsets.fromLTRB(5, 2, 4, 2),
                  child: WordText(
                    movePreviewStart != null && movePreviewEnd != null
                        ? '${_tf(movePreviewStart)}–${_tf(movePreviewEnd)}'
                        : '',
                    style: TextStyle(fontSize: 9, color: Palette.accent, fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              ),
            ),
        ],
      );

      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _pointerDown(e, laid),
        onPointerMove: _pointerMove,
        onPointerUp: (e) => _pointerUp(e, laid),
        onPointerCancel: _pointerCancel,
        child: DragTarget<CalendarEvent>(
          onWillAcceptWithDetails: (_) => true,
          onMove: (details) {
            final rb = _stackKey.currentContext?.findRenderObject() as RenderBox?;
            if (rb == null) return;
            final local = rb.globalToLocal(details.offset);
            final clampedY = local.dy.clamp(0.0, 24 * widget.hourH - 1.0);
            final snappedMins = _snapMins(clampedY);
            final orig = details.data;
            final origStart = orig.start.toLocal();
            final origEnd = (orig.end ?? orig.start.add(const Duration(hours: 1))).toLocal();
            final durMins = origEnd.difference(origStart).inMinutes;
            final newTime = _dtFromMins(snappedMins);
            if (newTime != _dragOverTime) {
              setState(() { _dragOverTime = newTime; _dragOverDurMins = durMins; });
            }
          },
          onLeave: (_) => setState(() { _dragOverTime = null; _dragOverDurMins = null; }),
          onAcceptWithDetails: (details) {
            final rb = _stackKey.currentContext?.findRenderObject() as RenderBox?;
            if (rb == null) return;
            final local = rb.globalToLocal(details.offset);
            final clampedY = local.dy.clamp(0.0, 24 * widget.hourH - 1.0);
            final snappedMins = _snapMins(clampedY);
            final orig = details.data;
            final origStart = orig.start.toLocal();
            final origEnd = (orig.end ?? orig.start.add(const Duration(hours: 1))).toLocal();
            final durMins = origEnd.difference(origStart).inMinutes;
            final newStart = _dtFromMins(snappedMins);
            final newEnd = newStart.add(Duration(minutes: durMins));
            setState(() { _dragOverTime = null; _dragOverDurMins = null; });
            widget.onMoveLocal?.call(orig, newStart, newEnd);
          },
          builder: (_, __, ___) => stack,
        ),
      );
    });
  }

  static String _tf(DateTime d) =>
      '${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';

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

    // Lanes are counted per cluster (a run of events that overlap each other,
    // directly or through a chain), so an event with nothing beside it gets
    // the full column width even if another part of the day is busy.
    var lanes = <List<CalendarEvent>>[];
    final eventLane = <CalendarEvent, int>{};
    final eventTotal = <CalendarEvent, int>{};
    var cluster = <CalendarEvent>[];
    DateTime? clusterEnd;
    void closeCluster() {
      for (final c in cluster) { eventTotal[c] = lanes.length; }
      cluster = [];
      lanes = [];
      clusterEnd = null;
    }
    for (final ev in sorted) {
      if (clusterEnd != null && !clampS(ev).isBefore(clusterEnd!)) closeCluster();
      cluster.add(ev);
      final en = clampE(ev);
      if (clusterEnd == null || en.isAfter(clusterEnd!)) clusterEnd = en;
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
    closeCluster();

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
        total: eventTotal[ev]!,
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

// ── repeat picker ─────────────────────────────────────────────────────────────

class _RepeatPicker extends StatelessWidget {
  const _RepeatPicker({required this.value, required this.start, required this.onChanged});
  final RepeatRule value;
  final DateTime start;
  final ValueChanged<RepeatRule> onChanged;

  static const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final custom = value.kind == Repeat.custom;
    final days = value.weekdays.isEmpty ? {start.weekday} : value.weekdays;
    const small = TextStyle(fontSize: 13, color: Palette.text);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.repeat, size: 15, color: Palette.muted),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButton<Repeat>(
            value: value.kind,
            isExpanded: true,
            isDense: true,
            underline: const SizedBox.shrink(),
            style: small,
            items: [
              for (final r in Repeat.values)
                DropdownMenuItem(value: r, child: Text(r.label)),
            ],
            onChanged: (r) { if (r != null) onChanged(value.copyWith(kind: r)); },
          ),
        ),
      ]),
      if (custom) ...[
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 23),
          child: Row(children: [
            const Text('Every', style: small),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              child: TextFormField(
                cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                initialValue: '${value.every}',
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: small,
                decoration: const InputDecoration(isDense: true),
                onChanged: (t) {
                  final n = int.tryParse(t.trim());
                  if (n != null && n >= 1 && n <= 365) onChanged(value.copyWith(every: n));
                },
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<RepeatUnit>(
              value: value.unit,
              isDense: true,
              underline: const SizedBox.shrink(),
              style: small,
              items: [
                for (final u in RepeatUnit.values)
                  DropdownMenuItem(value: u, child: Text('${u.name}${value.every > 1 ? 's' : ''}')),
              ],
              onChanged: (u) { if (u != null) onChanged(value.copyWith(unit: u)); },
            ),
          ]),
        ),
        if (value.unit == RepeatUnit.week) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 23),
            child: Row(children: [
              for (var d = 1; d <= 7; d++)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Tooltip(
                    message: RepeatRule.dayNames[d - 1],
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        final next = {...days};
                        if (!next.remove(d)) next.add(d);
                        if (next.isNotEmpty) onChanged(value.copyWith(weekdays: next));
                      },
                      child: Container(
                        width: 28, height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: days.contains(d) ? Palette.accent : Colors.transparent,
                          border: Border.all(color: days.contains(d) ? Palette.accent : Palette.line),
                        ),
                        child: Text(_dayLetters[d - 1], style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600,
                            color: days.contains(d) ? Palette.bg : Palette.muted)),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.only(left: 23),
          child: Text(value.describe(start),
              style: const TextStyle(fontSize: 11, color: Palette.muted)),
        ),
      ],
    ]);
  }
}

// ── color row ─────────────────────────────────────────────────────────────────

class _ColorRow extends StatelessWidget {
  const _ColorRow({required this.selected, required this.onSelect});
  final Color selected;
  final void Function(Color) onSelect;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (label, c) in _namedColors)
        Tooltip(
          message: label,
          child: GestureDetector(
            onTap: () => onSelect(c),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 22, height: 22,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected == c ? Colors.white : Colors.transparent,
                      width: 2,
                    ),
                    boxShadow: selected == c
                        ? [BoxShadow(color: c.withValues(alpha: 0.6), blurRadius: 5)]
                        : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(label, style: TextStyle(
                  fontSize: 8,
                  color: selected == c ? Palette.text : Palette.muted,
                  fontWeight: selected == c ? FontWeight.w600 : FontWeight.w400,
                )),
              ],
            ),
          ),
        ),
    ],
  );
}

// ── event block ───────────────────────────────────────────────────────────────

class _EventBlock extends StatelessWidget {
  const _EventBlock({required this.event, required this.color, this.openTasks = 0});
  final CalendarEvent event;
  final Color color;
  final int openTasks;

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
    if (openTasks > 0) tip.write('\n$openTasks open task${openTasks == 1 ? '' : 's'}');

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
                  style: TextStyle(fontFamily: Typing.fontFamily),
                  children: [
                    if (openTasks > 0)
                      TextSpan(
                        text: '☐$openTasks ',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
                      ),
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


class _InfoRow extends StatelessWidget {
  const _InfoRow(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 13, color: Palette.muted),
      const SizedBox(width: 6),
      Expanded(
        child: Text(text, style: const TextStyle(fontSize: 12, color: Palette.muted)),
      ),
    ],
  );
}
