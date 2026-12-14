import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/calendar.dart';
import '../core/habit_stats.dart';
import '../core/local_event.dart';
import '../core/models.dart';
import '../core/study.dart';
import '../core/rota.dart';
import '../core/suggest.dart';
import '../core/tasks.dart';
import 'habits_page.dart' show showEditHabitDialog, HabitPeriodSwitch;
import 'event_links.dart';
import 'week_review.dart';
import 'exams_ui.dart';
import 'goals_ui.dart';
import 'revision_ui.dart';
import 'theme.dart';

const _gold = Palette.bright;
const _days = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday'
];
const _fullMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

class TodayPage extends StatefulWidget {
  const TodayPage({super.key, required this.state});

  final AppState state;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  bool editing = false;
  late DateTime _viewDate;
  final _taskCtl = TextEditingController();
  final _taskFocus = FocusNode();
  String? _activeTag; // tag filter for tasks
  bool _week = false; // showing the week review instead of the day
  int _list = 0; // 0 Tasks, 1 Deadlines, 2 Planned
  bool get _deadlines => _list == 1;

  @override
  void initState() {
    super.initState();
    _viewDate = widget.state.today;
  }

  @override
  void dispose() {
    _taskCtl.dispose();
    _taskFocus.dispose();
    super.dispose();
  }

  /// Planned tasks under a heading per day: "MON 7 DEC  ·  TOMORROW".
  List<Widget> _plannedByDay(AppState s) {
    final out = <Widget>[];
    String? day;
    for (final t in s.plannedTasks) {
      final d = s.plannedDay(t)!;
      if (d != day) {
        day = d;
        final dt = parseYmd(d);
        out.add(Padding(
          padding: EdgeInsets.only(top: out.isEmpty ? 0 : 10, bottom: 8),
          child: Text(
              '${const [
                'Mon',
                'Tue',
                'Wed',
                'Thu',
                'Fri',
                'Sat',
                'Sun'
              ][dt.weekday - 1]} ${dt.day} ${months[dt.month - 1]}  ·  ${relDays(dt)}'
                  .toUpperCase(),
              style: Txt.label),
        ));
      }
      out.add(Padding(
        key: ValueKey('pl_${t.id}'),
        padding: const EdgeInsets.only(bottom: 8),
        child: _TaskTile(
            task: t, state: s, allTags: s.settings.taskTags.toList()..sort()),
      ));
    }
    return out;
  }

  String get _viewKey => ymd(_viewDate);
  bool get _isToday => _viewDate == widget.state.today;
  DateTime get _tomorrow => widget.state.today.add(const Duration(days: 1));

  String _relativeLabel() {
    final diff = _viewDate.difference(widget.state.today).inDays;
    return switch (diff) {
      0 => '',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ when diff < 0 => '${-diff} days ago',
      _ => 'In $diff days',
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_week)
      return WeekReview(
          state: widget.state, onBack: () => setState(() => _week = false));
    final s = widget.state;
    final habits = s.todayHabits;
    // The ring is what the day needs: weekly / monthly habits count once they
    // can't be skipped or were done that day, so the day can always be finished.
    final daily = habits.where((h) => countsOn(h, parseYmd(_viewKey))).toList();
    final done = daily
        .where((h) => goalHit(h.asOf(_viewKey), s.entryOn(h, _viewKey)))
        .length;
    final total = daily.length;
    final complete = total > 0 && done == total;

    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final wide = !w.isInfinite && w >= 820;
      final narrow = w.isInfinite || w < 480;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView(
              padding: narrow
                  ? const EdgeInsets.fromLTRB(16, 20, 16, 40)
                  : const EdgeInsets.fromLTRB(32, 28, 20, 40),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              _NavArrow(
                                icon: Icons.chevron_left,
                                onTap: () => setState(() => _viewDate =
                                    _viewDate
                                        .subtract(const Duration(days: 1))),
                              ),
                              const SizedBox(width: 2),
                              Text(
                                _days[_viewDate.weekday - 1],
                                style: const TextStyle(
                                    fontSize: 34,
                                    fontWeight: FontWeight.w700,
                                    color: Palette.text),
                              ),
                              const SizedBox(width: 2),
                              _NavArrow(
                                icon: Icons.chevron_right,
                                onTap: _viewDate.isBefore(_tomorrow)
                                    ? () => setState(() => _viewDate =
                                        _viewDate.add(const Duration(days: 1)))
                                    : null,
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Text(
                                  '${_viewDate.day} ${_fullMonths[_viewDate.month - 1]}',
                                  style: const TextStyle(
                                      fontSize: 15,
                                      color: Palette.muted,
                                      letterSpacing: 0.5)),
                              if (!_isToday) ...[
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    color:
                                        Palette.accent.withValues(alpha: 0.12),
                                  ),
                                  child: Text(_relativeLabel(),
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: Palette.accent,
                                          fontWeight: FontWeight.w600)),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            complete
                                ? 'Everything done. Enjoy it.'
                                : '${total - done} left to tick${_isToday ? ' today' : ''}',
                            style: TextStyle(
                                fontSize: 13,
                                color: complete ? _gold : Palette.accent,
                                letterSpacing: 0.4),
                          ),
                        ],
                      ),
                    ),
                    _ProgressRing(done: done, total: total),
                  ],
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  transitionBuilder: (c, a) => SizeTransition(
                      sizeFactor: a,
                      child: FadeTransition(opacity: a, child: c)),
                  child: complete
                      ? const Padding(
                          key: ValueKey('complete'),
                          padding: EdgeInsets.only(top: 20),
                          child: GlowPanel(
                            glow: _gold,
                            child: Row(
                              children: [
                                Icon(Icons.auto_awesome, color: _gold),
                                SizedBox(width: 12),
                                Text('Day complete',
                                    style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: _gold)),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('open')),
                ),
                if (!wide) ...[
                  const SizedBox(height: 28),
                  _StudyTimerCard(state: s),
                ],
                if (_isToday) ...[
                  const SizedBox(height: 28),
                  _FocusPanel(state: s),
                ],
                const SizedBox(height: 28),
                SectionTitle(
                  'Habits',
                  trailing: _isToday
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          TextButton.icon(
                            onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => NewHabitDialog(state: s)),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('New habit'),
                          ),
                          TextButton.icon(
                            onPressed: () => setState(() => editing = !editing),
                            icon: Icon(editing ? Icons.check : Icons.tune,
                                size: 16),
                            label: Text(editing ? 'Done' : 'Manage'),
                          ),
                        ])
                      : null,
                ),
                if (editing)
                  ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    onReorderItem: (o, n) =>
                        s.reorderHabits(o, n > o ? n + 1 : n),
                    children: [
                      for (var i = 0; i < habits.length; i++)
                        Padding(
                          key: ValueKey(habits[i].name),
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              ReorderableDragStartListener(
                                index: i,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.grab,
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(0, 0, 8, 0),
                                    child: Icon(Icons.drag_handle,
                                        size: 20, color: Palette.muted),
                                  ),
                                ),
                              ),
                              Expanded(
                                  child: _HabitTile(
                                      habit: habits[i],
                                      state: s,
                                      editing: true,
                                      dateKey: _viewKey)),
                            ],
                          ),
                        ),
                    ],
                  )
                else
                  LayoutBuilder(builder: (ctx, bc) {
                    final cols =
                        (!bc.maxWidth.isInfinite && bc.maxWidth >= 440) ? 2 : 1;
                    Widget grid(List<Habit> hs) => Column(children: [
                      for (var i = 0; i < hs.length; i += cols)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          // Tops lined up; an open parts checklist grows on its own,
                          // without stretching the habit beside it. No IntrinsicHeight:
                          // it measured every tile on each frame and made the opening jerk.
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                  child: _HabitTile(
                                      key: ValueKey(hs[i].name),
                                      habit: hs[i],
                                      state: s,
                                      editing: false,
                                      dateKey: _viewKey)),
                              if (cols > 1) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: i + 1 < hs.length
                                      ? _HabitTile(
                                          key: ValueKey(hs[i + 1].name),
                                          habit: hs[i + 1],
                                          state: s,
                                          editing: false,
                                          dateKey: _viewKey)
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ]);
                    return grid(habits);
                  }),
                if (habits.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: Text('No active habits.',
                        style: TextStyle(color: Palette.muted)),
                  ),
                const SizedBox(height: 32),
                // Relists live on Finances › Relists; todayTasks leaves them out.
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(children: [
                    _ListTab(
                        'Tasks  ·  ${s.todayTasks.where((t) => !t.done).length}',
                        _list == 0,
                        () => setState(() => _list = 0)),
                    const SizedBox(width: 18),
                    _ListTab('Deadlines  ·  ${s.deadlineTasks.length}',
                        _list == 1, () => setState(() => _list = 1)),
                    const SizedBox(width: 18),
                    _ListTab('Planned  ·  ${s.plannedTasks.length}', _list == 2,
                        () => setState(() => _list = 2)),
                  ]),
                ),
                TextField(
                  cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                  controller: _taskCtl,
                  focusNode: _taskFocus,
                  decoration: InputDecoration(
                    hintText: switch (_list) {
                      1 => 'Add a deadline and press Enter',
                      2 => 'Add a task, then pick the event to do it at',
                      _ => 'Add a task and press Enter',
                    },
                    prefixIcon: const Icon(Icons.add, color: Palette.accent),
                    filled: true,
                    fillColor: Palette.panel,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Palette.line)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Palette.line)),
                  ),
                  onSubmitted: (v) async {
                    if (v.trim().isEmpty) return;
                    if (_deadlines) {
                      final dl = await _askDeadline(context);
                      if (dl == null) return; // keeps the text to try again
                      await s.addTask(v, deadline: dl);
                    } else if (_list == 2) {
                      final e = await pickEvent(context, s);
                      if (e == null) return;
                      await s.addTaskForEvent(e, v);
                    } else {
                      await s.addTask(v);
                    }
                    _taskCtl.clear();
                    _taskFocus.requestFocus();
                  },
                ),
                if (_list == 2) ...[
                  const SizedBox(height: 12),
                  if (s.plannedTasks.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                          'Nothing planned. Open an event on the calendar to add tasks to it.',
                          style: TextStyle(fontSize: 13, color: Palette.muted)),
                    )
                  else
                    ..._plannedByDay(s),
                ] else if (_deadlines) ...[
                  const SizedBox(height: 12),
                  if (s.deadlineTasks.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text('No deadlines.',
                          style: TextStyle(fontSize: 13, color: Palette.muted)),
                    )
                  else
                    for (final t in s.deadlineTasks)
                      Padding(
                        key: ValueKey('dl_${t.id}'),
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _TaskTile(
                            task: t,
                            state: s,
                            allTags: s.settings.taskTags.toList()..sort()),
                      ),
                ] else ...[
                  // Tag filter chips
                  if (s.settings.taskTags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        if (_activeTag != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: const Text('All',
                                  style: TextStyle(fontSize: 11)),
                              onPressed: () =>
                                  setState(() => _activeTag = null),
                              backgroundColor: Palette.panel,
                              side: BorderSide(color: Palette.line),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        for (final tag in s.settings.taskTags.toList()..sort())
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              label: Text(tag,
                                  style: const TextStyle(fontSize: 11)),
                              selected: _activeTag == tag,
                              onSelected: (_) => setState(() =>
                                  _activeTag = _activeTag == tag ? null : tag),
                              selectedColor:
                                  Palette.accent.withValues(alpha: 0.15),
                              checkmarkColor: Palette.accent,
                              side: BorderSide(
                                  color: _activeTag == tag
                                      ? Palette.accent
                                      : Palette.line),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              visualDensity: VisualDensity.compact,
                              showCheckmark: false,
                            ),
                          ),
                      ]),
                    ),
                  ],
                  const SizedBox(height: 12),
                  () {
                    final allTasks = s.todayTasks;
                    final undone = allTasks.where((t) => !t.done).toList();
                    final done = allTasks.where((t) => t.done).toList();
                    final filtered = _activeTag == null
                        ? undone
                        : undone
                            .where((t) => t.tags.contains(_activeTag))
                            .toList();
                    final canDrag = _activeTag == null && filtered.length > 1;
                    if (filtered.isEmpty && done.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text('No tasks.',
                            style: const TextStyle(
                                fontSize: 13, color: Palette.muted)),
                      );
                    }
                    return Column(children: [
                      if (filtered.isNotEmpty)
                        ReorderableListView(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          onReorderItem: canDrag
                              ? (o, n) => s.reorderTasksIn(
                                  filtered, o, n > o ? n + 1 : n)
                              : (_, __) {},
                          children: [
                            for (var i = 0; i < filtered.length; i++)
                              Padding(
                                key: ValueKey(filtered[i].id),
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _TaskTile(
                                  task: filtered[i],
                                  state: s,
                                  allTags: s.settings.taskTags.toList()..sort(),
                                  dragIndex: canDrag ? i : null,
                                ),
                              ),
                          ],
                        ),
                      for (final t in done)
                        Padding(
                          key: ValueKey('done_${t.id}'),
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _TaskTile(
                              task: t,
                              state: s,
                              allTags: s.settings.taskTags.toList()..sort()),
                        ),
                    ]);
                  }(),
                  _TaskArchive(state: s),
                ],
                if (!wide) ...[
                  const SizedBox(height: 28),
                  _WeekStrip(
                      state: s,
                      viewDate: _viewDate,
                      onStats: () => setState(() => _week = true)),
                  const SizedBox(height: 20),
                  RevisionCard(state: s),
                  TodayGoalsCard(state: s),
                  _EventsCard(state: s),
                  const SizedBox(height: 20),
                  _GymCard(state: s),
                  const SizedBox(height: 20),
                  _FlashcardDueCard(state: s),
                  const SizedBox(height: 20),
                  _CalorieBudgetCard(state: s),
                  const SizedBox(height: 20),
                  _WeeklyHabitsCard(state: s),
                ],
              ],
            ),
          ),
          if (wide)
            SizedBox(
              width: 380,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 28, 28, 40),
                children: [
                  _StudyTimerCard(state: s),
                  const SizedBox(height: 20),
                  _WeekStrip(
                      state: s,
                      viewDate: _viewDate,
                      onStats: () => setState(() => _week = true)),
                  const SizedBox(height: 20),
                  RevisionCard(state: s),
                  TodayGoalsCard(state: s),
                  _EventsCard(state: s),
                  const SizedBox(height: 20),
                  _GymCard(state: s),
                  const SizedBox(height: 20),
                  _FlashcardDueCard(state: s),
                  const SizedBox(height: 20),
                  _CalorieBudgetCard(state: s),
                  const SizedBox(height: 20),
                  _WeeklyHabitsCard(state: s),
                ],
              ),
            ),
        ],
      );
    });
  }
}

/// Date, then an optional time (Cancel = all day). Null if no date was picked.
Future<DateTime?> _askDeadline(BuildContext context) async {
  final date = await showDatePicker(
    context: context,
    initialDate: DateTime.now(),
    firstDate: DateTime.now().subtract(const Duration(days: 1)),
    lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
      context: context, initialTime: TimeOfDay.now(), helpText: 'Time');
  return time == null
      ? DateTime(date.year, date.month, date.day)
      : DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

/// TASKS / DEADLINES heading tab.
class _ListTab extends StatelessWidget {
  const _ListTab(this.text, this.on, this.onTap);
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.only(bottom: 4),
            decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(
                      color: on ? Palette.accent : Colors.transparent,
                      width: 2)),
            ),
            child: Text(text.toUpperCase(),
                style: Txt.section.copyWith(color: on ? null : Palette.muted)),
          ),
        ),
      );
}

// ------------------------------------------------------------------ nav arrow

class _NavArrow extends StatelessWidget {
  const _NavArrow({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Icon(icon,
              size: 22,
              color: enabled
                  ? Palette.muted
                  : Palette.muted.withValues(alpha: 0.25)),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ progress ring

class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final frac = total == 0 ? 0.0 : done / total;
    final complete = total > 0 && done == total;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: frac),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: 128,
        height: 128,
        child: CustomPaint(
          painter: _RingPainter(v, complete ? _gold : Palette.accent),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$done/$total',
                    style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: complete ? _gold : Palette.text)),
                Text('${(v * 100).round()}%',
                    style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.color);

  final double v;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 8;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = Palette.line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9,
    );
    if (v <= 0) return;
    final rect = Rect.fromCircle(center: c, radius: r);
    final sweep = 2 * math.pi * v;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.v != v || old.color != color;
}

// ------------------------------------------------------------------ check orb

/// Round check button that pops and throws out a ring when it becomes done.
class CheckOrb extends StatefulWidget {
  const CheckOrb(
      {super.key,
      required this.done,
      required this.color,
      this.size = 36,
      this.onTap});

  final bool done;
  final Color color;
  final double size;
  final VoidCallback? onTap;

  @override
  State<CheckOrb> createState() => _CheckOrbState();
}

class _CheckOrbState extends State<CheckOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 520));

  @override
  void didUpdateWidget(CheckOrb old) {
    super.didUpdateWidget(old);
    if (!old.done && widget.done) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sz = widget.size;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            final pop =
                1 + 0.28 * math.sin(math.pi * Curves.easeOut.transform(t));
            return SizedBox(
              width: sz + 24,
              height: sz + 24,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (_c.isAnimating)
                    Container(
                      width: sz + 22 * t,
                      height: sz + 22 * t,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color:
                                widget.color.withValues(alpha: (1 - t) * 0.9),
                            width: 2),
                      ),
                    ),
                  Transform.scale(
                    scale: pop,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: sz,
                      height: sz,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.done ? widget.color : Colors.transparent,
                        border: Border.all(
                            color: widget.done ? widget.color : Palette.muted,
                            width: 2),
                        boxShadow: widget.done
                            ? [
                                BoxShadow(
                                    color: widget.color.withValues(alpha: 0.6),
                                    blurRadius: 14)
                              ]
                            : const [],
                      ),
                      child: widget.done
                          ? Icon(Icons.check_rounded,
                              size: sz * 0.62, color: Palette.bg)
                          : null,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ habit tile

/// Habits with parts whose checklist is open (by name), kept while the app runs.
final _openParts = ValueNotifier<Set<String>>({});

void _toggleParts(String name) {
  final s = {..._openParts.value};
  if (!s.remove(name)) s.add(name);
  _openParts.value = s;
}

/// Tasks whose parts checklist is open (by id), kept while the app runs.
final _openTaskParts = ValueNotifier<Set<String>>({});

void _toggleTaskParts(String id) {
  final s = {..._openTaskParts.value};
  if (!s.remove(id)) s.add(id);
  _openTaskParts.value = s;
}

class _HabitTile extends StatelessWidget {
  const _HabitTile(
      {super.key,
      required this.habit,
      required this.state,
      required this.editing,
      required this.dateKey});

  final Habit habit;
  final AppState state;
  final bool editing;
  final String dateKey;

  double get _step {
    final v = habit.asOf(dateKey);
    if (v.kind == HabitKind.time) return 15;
    final g = v.goal ?? 1;
    return g >= 20 ? 10 : 1;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([state, _openParts]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final h = habit;
    // The unit and goal that applied on this day (they can change over time).
    final v = h.asOf(dateKey);
    final color = habitTone(h);
    final e = state.entryOn(h, dateKey);
    // Weekly / monthly: the day works like a daily habit; the subtitle adds the
    // week so far, "needed today" once it can't be skipped, and the week's
    // target met earlier shows as done.
    final periodic = h.period != HabitPeriod.day;
    final day = parseYmd(dateKey);
    final st = dayStatus(h, day);
    final weekDone = periodic && st.periodMet;
    // Ticked only when the goal is met; part-way just moves the bar.
    final done = goalHit(v, e) || weekDone;
    final value = e?.value ?? 0;
    // Colour strength: full when the goal is met, lighter for partial progress.
    final full = completion(v, e) >= 1 || weekDone;
    final tone = weekDone ? 1.0 : completionStrength(completion(v, e));
    final streak = currentStreak(h, state.today);
    final withParts = state.usesParts(h, dateKey);
    final doneParts = {...?e?.parts};
    final hasGoal =
        !withParts && (v.kind == HabitKind.count || v.kind == HabitKind.time);
    final g = v.goal;
    final progress =
        (g != null && g > 0) ? (value / g).clamp(0.0, 1.0) : (done ? 1.0 : 0.0);
    final unit = v.kind == HabitKind.time
        ? ' min'
        : (v.unit.isEmpty ? '' : ' ${v.unit}');
    // Tick and parts habits: the bar is the week; amount habits keep the day's bar.
    final week = periodic && !hasGoal ? periodProgress(h, day) : null;
    final needed = periodic && st.due && !st.hitToday;
    final weekText = !periodic
        ? ''
        : needed
            // Short enough for a tile with - / + buttons.
            ? (() { final p = periodProgress(h, day); return '${p.done} / ${p.target} · needed today'; })()
            : periodLabel(h, day);

    final dayText = switch (v.kind) {
      _ when withParts => '${doneParts.length} of ${h.parts.length}',
      HabitKind.measure =>
        value > 0 ? '${fmtNum(value)}$unit logged' : 'Tap to log',
      _ when hasGoal => '${fmtNum(value)} / ${fmtNum(v.goal ?? 1)}$unit',
      _ when periodic => '',
      _ => streak > 0 ? '$streak day streak' : 'Start a streak today',
    };
    // The day first; the week goes on a line of its own when there is a day's count too.
    final subtitle = dayText.isEmpty ? weekText : dayText;
    final weekLine = dayText.isEmpty ? '' : weekText;

    final open = withParts && !editing && _openParts.value.contains(h.name);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        // A habit with parts opens its checklist; the circle still ticks it all.
        onTap: editing ? null : () => withParts ? _toggleParts(h.name) : _primary(context),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
          decoration: BoxDecoration(
            color: tone > 0
                ? Color.alphaBlend(
                    color.withValues(alpha: 0.08 * tone), Palette.panel)
                : Palette.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: tone > 0
                  ? Color.lerp(
                      Palette.line, color.withValues(alpha: 0.55), tone)!
                  : Palette.line,
            ),
            boxShadow: full
                ? [
                    BoxShadow(
                        color: color.withValues(alpha: 0.14), blurRadius: 10)
                  ]
                : const [],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.14),
                  border: Border.all(color: color.withValues(alpha: 0.5)),
                ),
                child: Text(h.emoji.isEmpty ? '•' : h.emoji,
                    style: const TextStyle(fontSize: 15)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WordText(h.name.trim(),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: done
                                ? Palette.text
                                : Palette.text.withValues(alpha: 0.9))),
                    WordText(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11, color: done || (needed && weekLine.isEmpty) ? color : Palette.muted)),
                    if (weekLine.isNotEmpty)
                      WordText(weekLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: done || needed ? color : Palette.muted)),
                    if (week != null || (g != null && g > 0 && !withParts)) ...[
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          height: 3,
                          decoration: BoxDecoration(
                              color: Palette.line,
                              borderRadius: BorderRadius.circular(3)),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: AnimatedFractionallySizedBox(
                              duration: const Duration(milliseconds: 300),
                              widthFactor: week != null
                                  ? (week.done / week.target).clamp(0.0, 1.0)
                                  : progress,
                              child: Container(
                                  color: done
                                      ? color
                                      : color.withValues(alpha: 0.7)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!editing && streak > 0 && hasGoal && !periodic)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text('${streak}d',
                      style: TextStyle(
                          fontSize: 11,
                          color: color,
                          fontWeight: FontWeight.w700)),
                ),
              if (!editing && hasGoal) ...[
                _StepButton(
                    icon: Icons.remove,
                    onTap: () => state.stepOn(h, -_step, dateKey)),
                _StepButton(
                    icon: Icons.add,
                    onTap: () => state.stepOn(h, _step, dateKey)),
              ],
              if (withParts && !editing)
                IconButton(
                  tooltip: open ? 'Hide parts' : 'Show parts',
                  onPressed: () => _toggleParts(h.name),
                  icon: AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more, size: 18, color: Palette.muted),
                  ),
                ),
              if (editing) ...[
                TextButton.icon(
                  onPressed: () => showEditHabitDialog(context, state, h),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Edit', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(foregroundColor: Palette.muted),
                ),
                TextButton.icon(
                  onPressed: () => state.archive(h),
                  icon: const Icon(Icons.archive_outlined, size: 15),
                  label: const Text('Archive', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(foregroundColor: Palette.muted),
                ),
              ] else
                CheckOrb(
                    done: done,
                    color: color,
                    size: 28,
                    onTap: () => _primary(context)),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    builder: (_, a, child) => Opacity(opacity: a, child: child),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(0, 6, 4, 4),
                      child: Divider(height: 1, color: Palette.line),
                    ),
                    for (final p in h.parts)
                      _PartRow(
                        label: p,
                        done: doneParts.contains(p),
                        color: color,
                        onTap: () => state.togglePart(h, p, dateKey),
                      ),
                    const SizedBox(height: 2),
                  ])),
          ),
          ]),
        ),
      ),
    );
  }

  Future<void> _primary(BuildContext context) async {
    if (habit.kind == HabitKind.measure) {
      final v =
          await _askValue(context, habit, state.entryOn(habit, dateKey)?.value);
      if (v != null) await state.setOn(habit, v, dateKey);
      return;
    }
    await state.toggleOn(habit, dateKey);
  }
}

/// One part in an open checklist: tap to tick it on its own; done parts are crossed out.
class _PartRow extends StatelessWidget {
  const _PartRow({required this.label, required this.done, required this.color, required this.onTap,
      this.indent = 44});
  final String label;
  final double indent;
  final bool done;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          // Lined up with the name: a habit's (34 icon + 10 gap) or a task's.
          padding: EdgeInsets.fromLTRB(indent, 5, 8, 5),
          child: Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: done ? color.withValues(alpha: 0.85) : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: done ? color : Palette.muted, width: 1.4),
              ),
              child: done ? const Icon(Icons.check, size: 12, color: Palette.bg) : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: done ? Palette.muted : Palette.text,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: Palette.muted,
                  )),
            ),
          ]),
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
      icon: Icon(icon, size: 18, color: Palette.muted),
    );
  }
}

Future<double?> _askValue(BuildContext context, Habit h, double? current) {
  final ctl = TextEditingController(
      text: current == null || current == 0 ? '' : fmtNum(current));
  return showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: Palette.panelHi,
      title: Text('${h.emoji}  ${h.name.trim()}'),
      content: TextField(
        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
        controller: ctl,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(
            labelText: 'Today${h.unit.isEmpty ? '' : ' (${h.unit})'}'),
        onSubmitted: (v) => Navigator.pop(c, double.tryParse(v) ?? 0),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(c, double.tryParse(ctl.text) ?? 0),
            child: const Text('Save')),
      ],
    ),
  );
}

// ------------------------------------------------------------------ tasks

/// Ticking a task: the circle fills, a line sweeps through the title, the row
/// holds a moment, folds away, and only then is the task marked done (so it
/// moves to the done list, where it unfolds). Tapping again before it folds
/// cancels. Unticking is immediate.
class _TaskTicker extends StatefulWidget {
  const _TaskTicker({required this.task, required this.state, required this.builder});
  final Task task;
  final AppState state;
  final Widget Function(BuildContext, bool showDone, double sweep, VoidCallback onTick) builder;

  /// Tasks just ticked here: their row in the done list unfolds when it appears.
  static final _arrived = <String, DateTime>{};

  @override
  State<_TaskTicker> createState() => _TaskTickerState();
}

class _TaskTickerState extends State<_TaskTicker> with TickerProviderStateMixin {
  static const _sweepTime = Duration(milliseconds: 320);
  static const _hold = Duration(milliseconds: 420);
  static const _foldTime = Duration(milliseconds: 260);

  late final _sweep = AnimationController(vsync: this, duration: _sweepTime);
  late final _fold = AnimationController(vsync: this, duration: _foldTime, value: 1);
  bool _ticking = false;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    final at = _TaskTicker._arrived.remove(widget.task.id);
    if (at != null && widget.task.done && DateTime.now().difference(at) < const Duration(seconds: 2)) {
      _fold.value = 0;
      _fold.animateTo(1, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    _fold.dispose();
    super.dispose();
  }

  Future<void> _onTick() async {
    final t = widget.task;
    if (t.done) {
      await widget.state.toggleTask(t);
      return;
    }
    if (_ticking) {
      // Second tap while it plays: cancel.
      _run++;
      setState(() => _ticking = false);
      _sweep.value = 0;
      _fold.value = 1;
      return;
    }
    final run = ++_run;
    setState(() => _ticking = true);
    await _sweep.forward(from: 0).orCancel.catchError((_) {});
    await Future.delayed(_hold);
    if (!mounted || run != _run) return;
    await _fold.animateTo(0, curve: Curves.easeInCubic).orCancel.catchError((_) {});
    if (!mounted || run != _run) return;
    _TaskTicker._arrived[t.id] = DateTime.now();
    await widget.state.toggleTask(t);
    // Lists that keep done tasks in place (Deadlines): still here a frame
    // later, so unfold here again.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || run != _run) return;
    _TaskTicker._arrived.remove(t.id);
    setState(() => _ticking = false);
    _fold.animateTo(1, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_sweep, _fold]),
      builder: (context, _) {
        final f = _fold.value;
        final row = widget.builder(context, widget.task.done || _ticking, _ticking ? _sweep.value : 0, _onTick);
        if (f >= 1) return row;
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: f,
            child: Opacity(
              opacity: f,
              child: Transform.translate(offset: Offset(18 * (1 - f) * (_ticking ? 1 : -1), 0), child: row),
            ),
          ),
        );
      },
    );
  }
}

/// The title with a line drawn through it from the left, [progress] 0..1
/// across all its lines in reading order.
class _StrikeSweep extends StatelessWidget {
  const _StrikeSweep({required this.text, required this.progress});
  final String text;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    return CustomPaint(
      foregroundPainter: _StrikePainter(text, style, progress, Directionality.of(context)),
      child: Text(text),
    );
  }
}

class _StrikePainter extends CustomPainter {
  _StrikePainter(this.text, this.style, this.progress, this.dir);
  final String text;
  final TextStyle style;
  final double progress;
  final TextDirection dir;

  @override
  void paint(Canvas canvas, Size size) {
    final tp = TextPainter(text: TextSpan(text: text, style: style), textDirection: dir)
      ..layout(maxWidth: size.width);
    final lines = tp.computeLineMetrics();
    final total = lines.fold<double>(0, (a, l) => a + l.width);
    var left = total * Curves.easeOutCubic.transform(progress.clamp(0, 1));
    final paint = Paint()
      ..color = Palette.muted
      ..strokeWidth = 1.4;
    for (final l in lines) {
      if (left <= 0) break;
      final w = math.min(left, l.width);
      final y = l.baseline - l.ascent * 0.32;
      canvas.drawLine(Offset(l.left, y), Offset(l.left + w, y), paint);
      left -= w;
    }
  }

  @override
  bool shouldRepaint(_StrikePainter old) => old.progress != progress || old.text != text || old.style != style;
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.task,
    required this.state,
    this.allTags = const [],
    this.dragIndex,
  });

  final Task task;
  final AppState state;
  final List<String> allTags;
  final int? dragIndex;

  String _fmtDeadline(DateTime dl) {
    final now = DateTime.now();
    final d = DateTime(dl.year, dl.month, dl.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = d.difference(today).inDays;
    final hasTime = dl.hour != 0 || dl.minute != 0;
    String timeStr = '';
    if (hasTime) {
      final h = dl.hour > 12 ? dl.hour - 12 : (dl.hour == 0 ? 12 : dl.hour);
      final m = dl.minute.toString().padLeft(2, '0');
      final ampm = dl.hour >= 12 ? 'pm' : 'am';
      timeStr = ' $h:$m$ampm';
    }
    if (diff == 0) return 'Today$timeStr';
    if (diff == 1) return 'Tomorrow$timeStr';
    if (diff == -1) return 'Yesterday$timeStr';
    return '${shortDate(d)}$timeStr';
  }

  Future<void> _showEditDialog(BuildContext context) async {
    final ctrl = TextEditingController(text: task.title);
    final parts = [for (final p in task.parts) TextEditingController(text: p.title)];
    Future<void> save(BuildContext ctx) async {
      await state.editTask(task, ctrl.text);
      await state.setTaskParts(task, [for (final c in parts) c.text]);
      if (ctx.mounted) Navigator.pop(ctx);
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => AlertDialog(
        title: const Text('Edit task'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                style: const TextStyle(fontSize: 13),
                onSubmitted: (_) => save(ctx),
              ),
              const SizedBox(height: 18),
              const Text('PARTS', style: Txt.label),
              const SizedBox(height: 8),
              for (final c in parts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                        controller: c,
                        autofocus: c.text.isEmpty,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(hintText: 'Part', isDense: true),
                        onSubmitted: (_) => setS(() => parts.add(TextEditingController())),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove part',
                      icon: const Icon(Icons.close, size: 16),
                      color: Palette.muted,
                      onPressed: () => setS(() => parts.remove(c)),
                    ),
                  ]),
                ),
              TextButton.icon(
                onPressed: () => setS(() => parts.add(TextEditingController())),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add part'),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => save(ctx), child: const Text('Save')),
        ],
      )),
    );
    disposeAfterClose([ctrl, ...parts]);
  }

  Future<void> _showTagsDialog(BuildContext context) async {
    final t = task;
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        return AlertDialog(
          title: const Text('Tags'),
          content: SizedBox(
            width: 280,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (allTags.isEmpty && t.tags.isEmpty)
                const Text('No tags yet — create one below.',
                    style: TextStyle(color: Palette.muted, fontSize: 13)),
              for (final tag in allTags)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: t.tags.contains(tag),
                  title: Text(tag, style: const TextStyle(fontSize: 13)),
                  onChanged: (v) async {
                    if (v == true) {
                      await state.addTagToTask(t, tag);
                    } else {
                      await state.removeTagFromTask(t, tag);
                    }
                    setS(() {});
                  },
                ),
              const Divider(height: 16),
              Row(children: [
                Expanded(
                  child: TextField(
                    cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                    controller: ctrl,
                    autofocus: allTags.isEmpty,
                    decoration: const InputDecoration(
                      hintText: 'New tag…',
                      isDense: true,
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    ),
                    style: const TextStyle(fontSize: 13),
                    onSubmitted: (v) async {
                      if (v.trim().isEmpty) return;
                      await state.addTagToTask(t, v.trim());
                      ctrl.clear();
                      setS(() {});
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.add, size: 20),
                  onPressed: () async {
                    if (ctrl.text.trim().isEmpty) return;
                    await state.addTagToTask(t, ctrl.text.trim());
                    ctrl.clear();
                    setS(() {});
                  },
                ),
              ]),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          ],
        );
      }),
    );
    disposeAfterClose([ctrl]);
  }

  Future<void> _pickDeadline(BuildContext context) async {
    final t = task;
    final initial = t.deadline ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: t.deadline != null
          ? TimeOfDay(hour: t.deadline!.hour, minute: t.deadline!.minute)
          : TimeOfDay.now(),
      helpText: 'Time',
    );
    if (!context.mounted) return;
    final deadline = time != null
        ? DateTime(date.year, date.month, date.day, time.hour, time.minute)
        : DateTime(date.year, date.month, date.day);
    await state.setTaskDeadline(t, deadline);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([state, _openTaskParts]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) => _TaskTicker(
        task: task,
        state: state,
        builder: (context, showDone, sweep, onTick) => _row(context, showDone, sweep, onTick),
      );

  Widget _row(BuildContext context, bool showDone, double sweep, VoidCallback onTick) {
    final t = task;
    final carried = !t.done;
    final overdue = t.isOverdue;
    final dlColor = overdue ? Palette.warn : Palette.muted;
    final hasParts = t.parts.isNotEmpty;
    final open = hasParts && _openTaskParts.value.contains(t.id);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.fromLTRB(6, 2, 4, 2),
      decoration: BoxDecoration(
        color: showDone
            ? Color.lerp(Palette.panel, Palette.accent, 0.08)
            : Palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: showDone
                ? Palette.accent.withValues(alpha: 0.5)
                : overdue
                    ? Palette.warn.withValues(alpha: 0.4)
                    : Palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (dragIndex != null)
                ReorderableDragStartListener(
                  index: dragIndex!,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(2, 0, 4, 0),
                      child: Icon(Icons.drag_handle,
                          size: 18,
                          color: Palette.muted.withValues(alpha: 0.5)),
                    ),
                  ),
                ),
              CheckOrb(
                  done: showDone,
                  color: Palette.accent,
                  size: 24,
                  onTap: onTick),
              const SizedBox(width: 6),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 240),
                  style: TextStyle(
                    fontSize: 15,
                    fontFamily: Typing.fontFamily,
                    color: showDone ? Palette.muted : Palette.text,
                    // Done rows keep the plain line-through; while ticking,
                    // _StrikeSweep draws it across from the left.
                    decoration: t.done
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                    decorationColor: Palette.muted,
                  ),
                  child: t.done || sweep <= 0
                      ? Text(t.title)
                      : _StrikeSweep(text: t.title, progress: sweep),
                ),
              ),
              if (hasParts) ...[
                Text(showDone ? '${t.parts.length} of ${t.parts.length}' : '${t.partsDone} of ${t.parts.length}',
                    style: const TextStyle(fontSize: 12, color: Palette.muted)),
                IconButton(
                  tooltip: open ? 'Hide parts' : 'Show parts',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _toggleTaskParts(t.id),
                  icon: AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more, size: 18, color: Palette.muted),
                  ),
                ),
              ],
              if (carried)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: Palette.muted.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                      t.created == state.todayKey
                          ? 'today'
                          : 'from ${shortDate(parseYmd(t.created))}',
                      style:
                          const TextStyle(fontSize: 10, color: Palette.muted)),
                ),
              if (!t.done)
                IconButton(
                  tooltip: 'Edit task',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined,
                      size: 15, color: Palette.muted),
                  onPressed: () => _showEditDialog(context),
                ),
              IconButton(
                tooltip: 'Tags',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.label_outline,
                    size: 15,
                    color: t.tags.isNotEmpty
                        ? Palette.accent.withValues(alpha: 0.7)
                        : Palette.muted.withValues(alpha: 0.4)),
                onPressed: () => _showTagsDialog(context),
              ),
              IconButton(
                tooltip: t.eventUid != null
                    ? 'Change linked event'
                    : 'Link to a calendar event',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.event_outlined,
                    size: 15,
                    color: t.eventUid != null
                        ? Palette.accent.withValues(alpha: 0.8)
                        : Palette.muted.withValues(alpha: 0.4)),
                onPressed: () async {
                  final e =
                      await pickEvent(context, state, current: t.eventUid);
                  if (e != null) await state.linkTaskToEvent(t, e);
                },
              ),
              if (t.deadline == null)
                IconButton(
                  tooltip: 'Set deadline',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.schedule,
                      size: 16, color: Palette.muted.withValues(alpha: 0.4)),
                  onPressed: () => _pickDeadline(context),
                )
              else
                // With a deadline: change it or remove it.
                PopupMenuButton<bool>(
                  tooltip: 'Deadline',
                  icon: Icon(Icons.schedule, size: 16, color: dlColor),
                  style:
                      const ButtonStyle(visualDensity: VisualDensity.compact),
                  onSelected: (remove) => remove
                      ? state.setTaskDeadline(t, null)
                      : _pickDeadline(context),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: false,
                      height: 36,
                      child: Row(children: [
                        Icon(Icons.edit_calendar_outlined,
                            size: 16, color: Palette.muted),
                        SizedBox(width: 10),
                        Text('Change deadline', style: TextStyle(fontSize: 13)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: true,
                      height: 36,
                      child: Row(children: [
                        Icon(Icons.event_busy_outlined,
                            size: 16, color: Palette.muted),
                        SizedBox(width: 10),
                        Text('Remove deadline', style: TextStyle(fontSize: 13)),
                      ]),
                    ),
                  ],
                ),
              IconButton(
                tooltip: 'Delete task',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 16, color: Palette.muted),
                onPressed: () => state.deleteTask(t),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    builder: (_, a, child) => Opacity(opacity: a, child: child),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (var i = 0; i < t.parts.length; i++)
                        _PartRow(
                          label: t.parts[i].title,
                          done: showDone || t.parts[i].done,
                          color: Palette.accent,
                          indent: dragIndex != null ? 77 : 53,
                          onTap: () async {
                            if (await state.toggleTaskPart(t, i)) onTick();
                          },
                        ),
                      const SizedBox(height: 4),
                    ])),
          ),
          // Tags row
          if (t.tags.isNotEmpty && !t.done)
            Padding(
              padding: const EdgeInsets.only(left: 36, bottom: 4),
              child: Wrap(
                spacing: 4,
                runSpacing: 2,
                children: [
                  for (final tag in t.tags)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: Palette.accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Palette.accent.withValues(alpha: 0.3)),
                      ),
                      child: Text(tag,
                          style: const TextStyle(
                              fontSize: 10, color: Palette.accent)),
                    ),
                ],
              ),
            ),
          if (t.eventUid != null)
            Padding(
              padding: const EdgeInsets.only(left: 36, bottom: 4, right: 8),
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: TaskEventChip(state: state, task: t)),
            ),
          if (t.deadline != null && !t.done)
            Padding(
              padding: const EdgeInsets.only(left: 36, bottom: 4),
              child: GestureDetector(
                onTap: () => _pickDeadline(context),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.flag_outlined, size: 11, color: dlColor),
                  const SizedBox(width: 3),
                  Text(_fmtDeadline(t.deadline!),
                      style: TextStyle(fontSize: 11, color: dlColor)),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Remove deadline',
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => state.setTaskDeadline(t, null),
                        child: const Padding(
                          padding: EdgeInsets.all(3),
                          child:
                              Icon(Icons.close, size: 13, color: Palette.muted),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ task archive

class _TaskArchive extends StatelessWidget {
  const _TaskArchive({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final archived = state.archivedTasks;
    if (archived.isEmpty) return const SizedBox.shrink();
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        iconColor: Palette.muted,
        collapsedIconColor: Palette.muted,
        title: Text(
          'DONE  ·  ${archived.length}',
          style: Txt.label,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => state.clearOldArchivedTasks(),
              child: const Text('Clear 7d+',
                  style: TextStyle(fontSize: 11, color: Palette.muted)),
            ),
            const Icon(Icons.expand_more, size: 16, color: Palette.muted),
          ],
        ),
        children: [
          const SizedBox(height: 4),
          for (final t in archived)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  Icon(Icons.check_circle_outline,
                      size: 16, color: Palette.muted.withValues(alpha: 0.5)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      t.title,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Palette.muted,
                        decoration: TextDecoration.lineThrough,
                        decorationColor: Palette.muted,
                      ),
                    ),
                  ),
                  Text(
                    shortDate(parseYmd(t.doneOn!)),
                    style: const TextStyle(fontSize: 11, color: Palette.muted),
                  ),
                  const SizedBox(width: 8),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => state.deleteTask(t),
                      child: const Icon(Icons.close,
                          size: 14, color: Palette.muted),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ right column

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.state, required this.viewDate, this.onStats});

  final AppState state;
  final DateTime viewDate;

  /// Opens the week review.
  final VoidCallback? onStats;

  @override
  Widget build(BuildContext context) {
    final today = state.today;
    return GlowPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('This week',
              trailing: onStats == null
                  ? null
                  : MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: onStats,
                        child: const Tooltip(
                          message: 'Week stats',
                          child: Icon(Icons.bar_chart,
                              size: 18, color: Palette.muted),
                        ),
                      ),
                    )),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 7; i++)
                Builder(builder: (_) {
                  final monday =
                      today.subtract(Duration(days: today.weekday - 1));
                  final day = monday.add(Duration(days: i));
                  return _DayBar(
                    day: day,
                    score: day.isAfter(today) ? 0.0 : state.dayScore(day),
                    isToday: day == today,
                    isSelected: day == viewDate,
                  );
                }),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayBar extends StatelessWidget {
  const _DayBar(
      {required this.day,
      required this.score,
      required this.isToday,
      required this.isSelected});

  final DateTime day;
  final double score;
  final bool isToday;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final color = score >= 1 ? _gold : Palette.accent;
    return Tooltip(
      message: '${prettyDate(day)}: ${(score * 100).round()}% of habits',
      child: Column(
        children: [
          Container(
            width: 26,
            height: 64,
            alignment: Alignment.bottomCenter,
            decoration: BoxDecoration(
                color: Palette.empty, borderRadius: BorderRadius.circular(6)),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              width: 26,
              height: 64 * score,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(6),
                boxShadow: score > 0
                    ? [
                        BoxShadow(
                            color: color.withValues(alpha: 0.35), blurRadius: 8)
                      ]
                    : const [],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(_days[day.weekday - 1].substring(0, 1),
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: (isToday || isSelected)
                      ? FontWeight.w800
                      : FontWeight.w400,
                  color: isSelected && !isToday
                      ? Palette.accent.withValues(alpha: 0.6)
                      : isToday
                          ? Palette.accent
                          : Palette.muted)),
        ],
      ),
    );
  }
}

class _GymCard extends StatelessWidget {
  const _GymCard({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final plan = nextGym(state.gym, state.today);
    final session = state.sessionToday;
    // No nagging on a rest day: the reminder waits for the next training day.
    final inactive =
        session != null && plan.lastDate != null && (plan.daysSince ?? 0) >= 5;
    const warningOrange = Color(0xFFFF8C00);
    final items =
        session == null ? const <RotaItem>[] : rotaItems(session, state.gym);
    return GlowPanel(
      glow: inactive ? warningOrange : Palette.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(session == null ? 'Rest day' : "Today's workout"),
          if (inactive)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: WordText(
                '${plan.daysSince} days since last session — time to go!',
                style: const TextStyle(
                    fontSize: 12,
                    color: warningOrange,
                    fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (session == null)
            const Text('Sunday off. Back to the rota tomorrow.',
                style: TextStyle(color: Palette.muted))
          else ...[
            Text(
                '${session.label}${state.doingHomeToday ? '' : '  ·  Day ${state.rotaDayNumber(state.today)} of ${state.rota.length}'}',
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                        child: Text(it.name,
                            style: const TextStyle(fontSize: 13))),
                    const SizedBox(width: 10),
                    Text(
                      it.target != null
                          ? '${fmtNum(it.target!)} ${it.unit}'
                          : it.ex.scheme,
                      style: TextStyle(
                        fontSize: 13,
                        color:
                            it.target != null ? Palette.accent : Palette.muted,
                        fontWeight: it.target != null
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _StudyTimerCard extends StatelessWidget {
  const _StudyTimerCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final active = state.studyTimerRunning || state.studyTimerSeconds > 0;
    return GlowPanel(
      glowStrength: active ? 0.22 : 0.07,
      child: _StudyTimerBody(state: state),
    );
  }
}

class _StudyTimerBody extends StatefulWidget {
  const _StudyTimerBody({required this.state});
  final AppState state;
  @override
  State<_StudyTimerBody> createState() => _StudyTimerBodyState();
}

class _StudyTimerBodyState extends State<_StudyTimerBody> {
  AppState get s => widget.state;

  bool get _running => s.studyTimerRunning;
  int get _seconds => s.studyTimerSeconds;
  bool get _countdown => s.studyTimerCountdown;
  int get _target => s.studyCountdownMinutes;

  int get _displaySeconds {
    if (!_countdown) return _seconds;
    final remaining = _target * 60 - _seconds;
    return remaining.clamp(0, _target * 60);
  }

  Future<void> _editTime() async {
    final ctrl = TextEditingController(text: '${_seconds ~/ 60}');
    final m = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Minutes so far (${s.timerHabit})',
            style: const TextStyle(fontSize: 15)),
        content: TextField(
          cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(suffixText: 'min'),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v.trim())),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, int.tryParse(ctrl.text.trim())),
              child: const Text('Set')),
        ],
      ),
    );
    disposeAfterClose([ctrl]);
    if (m != null) {
      s.studyTimerNotice = null;
      s.setStudyTimerMinutes(m);
    }
  }

  String get _fmt {
    final total = _displaySeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final sec = total % 60;
    if (h > 0)
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
    return '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  double get _progress {
    if (!_countdown || _target == 0) return 0;
    return (_seconds / (_target * 60)).clamp(0.0, 1.0);
  }

  Future<void> _stopAndSave() async {
    final mins = _seconds ~/ 60; // read before saving resets it
    await s.saveStudySession();
    if (mounted && mins > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved $mins min to ${s.timerHabit}')),
      );
    }
  }

  // ---- quick stats from sessions list ----
  /// Saved minutes since [fromUtc], plus the session on the clock now.
  int _minsSince(DateTime fromUtc) =>
      s.studySessions
          .where(
              (e) => e.habitName == s.timerHabit && !e.start.isBefore(fromUtc))
          .fold(0, (sum, e) => sum + e.minutes) +
      _seconds ~/ 60;

  /// "· Read 15m" for the other timed habits with minutes today.
  String _othersToday() {
    final day = ymd(DateTime.now());
    final parts = [
      for (final h in s.timerHabits)
        if (h != s.timerHabit && s.timedMinutes(h, day) > 0)
          '$h ${_hm(s.timedMinutes(h, day))}',
    ];
    return parts.isEmpty ? '' : ' · ${parts.join(' · ')}';
  }

  static String _hm(int mins) => '${mins ~/ 60}h ${mins % 60}m';

  String _todayTotal() {
    final n = DateTime.now();
    return _hm(_minsSince(DateTime(n.year, n.month, n.day).toUtc()));
  }

  String _weekTotal() => _hm(_minsSince(weekStartUtc()));

  @override
  Widget build(BuildContext context) {
    final accentOrMuted = _running ? Palette.accent : Palette.text;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(s.timerHabit,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ModeToggle(
                countdown: _countdown,
                onChanged: (v) => s.setStudyCountdownMode(v),
              ),
              const SizedBox(width: 8),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => showDialog(
                      context: context,
                      builder: (_) => _StudyStatsDialog(state: s)),
                  child: const Tooltip(
                    message: 'All sessions',
                    child:
                        Icon(Icons.bar_chart, size: 18, color: Palette.muted),
                  ),
                ),
              ),
            ],
          )),
      // What the timer is timing. Switchable only at zero, so a session is one habit.
      if (s.timerHabits.length > 1) ...[
        Tooltip(
          message: _seconds > 0 || _running
              ? 'Stop and save this session to switch'
              : '',
          child: Opacity(
            opacity: _seconds > 0 || _running ? 0.45 : 1,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                decoration: BoxDecoration(
                  color: Palette.panel,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Palette.line),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final h in s.timerHabits)
                    _Pill(h, h == s.timerHabit, () => s.setTimerHabit(h)),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ] else
        const SizedBox(height: 10),
      // countdown target picker (only when countdown mode and not running)
      if (_countdown && !_running) ...[
        Row(children: [
          const Text('Target',
              style: TextStyle(fontSize: 12, color: Palette.muted)),
          const SizedBox(width: 8),
          _CountBtn(
              icon: Icons.remove,
              onTap: () {
                s.setStudyCountdownMinutes(_target - 5);
              }),
          const SizedBox(width: 6),
          SizedBox(
            width: 42,
            child: Text('${_target}m',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          _CountBtn(
              icon: Icons.add,
              onTap: () {
                s.setStudyCountdownMinutes(_target + 5);
              }),
        ]),
        const SizedBox(height: 8),
      ],
      // time display
      Stack(children: [
        if (_countdown && _seconds > 0)
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: _progress,
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    color: Palette.accent.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ),
        Row(children: [
          Tooltip(
            message: 'Click to correct the time',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: _editTime,
                child: Text(_fmt,
                    style: TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                      color: accentOrMuted,
                      letterSpacing: 1,
                    )),
              ),
            ),
          ),
          const Spacer(),
          if (!_running)
            _TimerBtn(Icons.play_arrow, _seconds > 0 ? 'Resume' : 'Start',
                Palette.accent, s.startStudyTimer)
          else
            _TimerBtn(Icons.pause, 'Pause', Palette.muted, s.pauseStudyTimer),
          if (_seconds > 0) ...[
            const SizedBox(width: 8),
            _TimerBtn(Icons.stop, 'Stop & save', Palette.muted, _stopAndSave),
          ],
        ]),
      ]),
      const SizedBox(height: 6),
      if (s.studyTimerNotice != null) ...[
        Text(s.studyTimerNotice!,
            style: const TextStyle(fontSize: 12, color: Palette.warn)),
        const SizedBox(height: 4),
      ],
      // quick stat row
      if (!_running && _seconds > 0) ...[
        const Text('Paused. Press play to continue, or stop to save.',
            style: TextStyle(
                fontSize: 12,
                color: Palette.accent,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
      ],
      Row(children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => showDialog(
                context: context, builder: (_) => _StudyStatsDialog(state: s)),
            child: Text(
              '${_todayTotal()} today · ${_weekTotal()} this week${_othersToday()}',
              style: const TextStyle(fontSize: 11, color: Palette.muted),
            ),
          ),
        ),
      ]),
    ]);
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.countdown, required this.onChanged});
  final bool countdown;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Palette.line),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _Pill('Timer', !countdown, () => onChanged(false)),
        _Pill('Countdown', countdown, () => onChanged(true)),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.active, this.onTap);
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: active
                  ? Palette.accent.withValues(alpha: 0.15)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? Palette.accent : Palette.muted,
                )),
          ),
        ),
      );
}

class _CountBtn extends StatelessWidget {
  const _CountBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: Palette.panel,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Palette.line),
            ),
            child: Icon(icon, size: 14, color: Palette.muted),
          ),
        ),
      );
}

class _TimerBtn extends StatelessWidget {
  const _TimerBtn(this.icon, this.tooltip, this.color, this.onTap);
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(color: color.withValues(alpha: 0.3)),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------- study stats dialog

class _StudyStatsDialog extends StatelessWidget {
  const _StudyStatsDialog({required this.state});
  final AppState state;

  static String _fmtDuration(int mins) {
    if (mins == 0) return '0 min';
    if (mins < 60) return '$mins min';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  int _sumMins(Iterable<StudySession> sessions) =>
      sessions.fold(0, (s, e) => s + e.minutes);

  Future<void> _edit(BuildContext context, StudySession? x) async {
    final r = await showDialog<_SessionEdit>(
        context: context, builder: (_) => _SessionDialog(session: x));
    if (r == null) return;
    if (x == null) {
      await state.logStudySession(state.timerHabit, start: r.start, minutes: r.minutes);
    } else if (r.delete) {
      await state.deleteStudySession(x);
    } else {
      await state.editStudySession(x, start: r.start, minutes: r.minutes);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: state, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final monthAgo = now.subtract(const Duration(days: 30));
    DateTime dayOf(StudySession e) {
      final l = e.start.toLocal();
      return DateTime(l.year, l.month, l.day);
    }

    final habit = state.timerHabit;
    final sessions =
        state.studySessions.where((e) => e.habitName == habit).toList();
    final todayMins = _sumMins(sessions.where((e) => dayOf(e) == today));
    final weekMins = _sumMins(sessions.where((e) => !dayOf(e).isBefore(monday)));
    final monthMins =
        _sumMins(sessions.where((e) => e.start.isAfter(monthAgo)));
    final totalMins = _sumMins(sessions);

    return Dialog(
      backgroundColor: Palette.panelHi,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: SizedBox(
        width: 480,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // header
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
                child: Row(children: [
                  Text('$habit sessions',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _edit(context, null),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add', style: TextStyle(fontSize: 13)),
                  ),
                  IconButton(
                    icon:
                        const Icon(Icons.close, size: 18, color: Palette.muted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ]),
              ),
              // summary row
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                child: Row(children: [
                  _StatTile('Today', _fmtDuration(todayMins)),
                  _StatTile('This week', _fmtDuration(weekMins)),
                  _StatTile('30 days', _fmtDuration(monthMins)),
                  _StatTile('All time', _fmtDuration(totalMins)),
                ]),
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: Palette.line),
              // session list
              if (sessions.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No sessions yet.',
                      style: TextStyle(color: Palette.muted, fontSize: 13)),
                )
              else
                SizedBox(
                  height: 320,
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    itemCount: sessions.length,
                    itemBuilder: (context, i) {
                      final session = sessions[i];
                      final local = session.start.toLocal();
                      final diff = today.difference(dayOf(session)).inDays;
                      final dayLabel = diff == 0
                          ? 'Today'
                          : diff == 1
                              ? 'Yesterday'
                              : '${const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][local.weekday - 1]} ${shortDate(local)}';
                      final end = local.add(Duration(minutes: session.minutes));
                      String hm(DateTime d) =>
                          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
                      return HoverBuilder(
                        builder: (context, hovering) => InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _edit(context, session),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 2),
                            child: SizedBox(
                              height: 30,
                              child: Row(children: [
                                SizedBox(
                                  width: 100,
                                  child: Text(dayLabel,
                                      style: const TextStyle(
                                          fontSize: 13, color: Palette.muted)),
                                ),
                                SizedBox(
                                  width: 110,
                                  child: Text('${hm(local)}–${hm(end)}',
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontFeatures: [FontFeature.tabularFigures()])),
                                ),
                                Text(_fmtDuration(session.minutes),
                                    style: const TextStyle(
                                        fontSize: 13, fontWeight: FontWeight.w600)),
                                const Spacer(),
                                if (hovering) ...[
                                  const Icon(Icons.edit_outlined,
                                      size: 15, color: Palette.muted),
                                  const SizedBox(width: 4),
                                  IconButton(
                                    tooltip: 'Delete',
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.delete_outline,
                                        size: 16, color: Palette.muted),
                                    onPressed: () =>
                                        state.deleteStudySession(session),
                                  ),
                                ],
                              ]),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ]),
      ),
    );
  }
}

typedef _SessionEdit = ({DateTime start, int minutes, bool delete});

/// Add or correct a session: date, start time and minutes.
class _SessionDialog extends StatefulWidget {
  const _SessionDialog({this.session});
  final StudySession? session;

  @override
  State<_SessionDialog> createState() => _SessionDialogState();
}

class _SessionDialogState extends State<_SessionDialog> {
  late DateTime _start;
  late final TextEditingController _mins;

  @override
  void initState() {
    super.initState();
    final x = widget.session;
    _mins = TextEditingController(text: x == null ? '' : '${x.minutes}');
    if (x != null) {
      _start = x.start.toLocal();
    } else {
      final n = DateTime.now();
      _start = DateTime(n.year, n.month, n.day, n.hour, n.minute);
    }
  }

  @override
  void dispose() {
    _mins.dispose();
    super.dispose();
  }

  int? get _minutes {
    final v = int.tryParse(_mins.text.trim());
    return v == null || v <= 0 || v > 24 * 60 ? null : v;
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d != null) {
      setState(() => _start = DateTime(d.year, d.month, d.day, _start.hour, _start.minute));
    }
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(_start));
    if (t != null) {
      setState(() => _start = DateTime(_start.year, _start.month, _start.day, t.hour, t.minute));
    }
  }

  void _save() {
    final m = _minutes;
    if (m == null) return;
    Navigator.pop(context, (start: _start, minutes: m, delete: false));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.session != null;
    final hm =
        '${_start.hour.toString().padLeft(2, '0')}:${_start.minute.toString().padLeft(2, '0')}';
    Widget field(String label, String value, VoidCallback onTap) => Expanded(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: InputDecorator(
              decoration: InputDecoration(labelText: label, isDense: true),
              child: Text(value, style: const TextStyle(fontSize: 14)),
            ),
          ),
        );
    return AlertDialog(
      title: Text(editing ? 'Edit session' : 'Add session'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            field('Date', prettyDate(_start), _pickDate),
            const SizedBox(width: 12),
            SizedBox(width: 110, child: Row(children: [field('Start', hm, _pickTime)])),
          ]),
          const SizedBox(height: 14),
          TextField(
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
            controller: _mins,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Minutes', isDense: true),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
        ]),
      ),
      actions: [
        if (editing)
          TextButton(
            onPressed: () => Navigator.pop(
                context, (start: _start, minutes: 0, delete: true)),
            style: TextButton.styleFrom(foregroundColor: Palette.warn),
            child: const Text('Delete'),
          ),
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
            onPressed: _minutes == null ? null : _save,
            child: Text(editing ? 'Save' : 'Add')),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(fontSize: 11, color: Palette.muted)),
          const SizedBox(height: 2),
          Text(value,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ]),
      );
}

// ------------------------------------------------------------------ new habit

class NewHabitDialog extends StatefulWidget {
  const NewHabitDialog({super.key, required this.state});

  final AppState state;

  @override
  State<NewHabitDialog> createState() => _NewHabitDialogState();
}

class _NewHabitDialogState extends State<NewHabitDialog> {
  final name = TextEditingController();
  final emoji = TextEditingController();
  final goal = TextEditingController();
  final target = TextEditingController(text: '3');
  HabitKind kind = HabitKind.check;
  HabitPeriod period = HabitPeriod.day;

  String get _goalLabel => kind == HabitKind.time ? 'Minutes a day' : 'Goal a day';

  @override
  void dispose() {
    name.dispose();
    emoji.dispose();
    goal.dispose();
    target.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final taken = widget.state.habits.containsKey(name.text.trim());
    return AlertDialog(
      backgroundColor: Palette.panelHi,
      title: const Text('New habit'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 70,
                  child: TextField(
                    cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                    controller: emoji,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 22),
                    decoration: const InputDecoration(hintText: 'Icon'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                    controller: name,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Name',
                      errorText: taken
                          ? 'You already have a habit with this name'
                          : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            HabitPeriodSwitch(period: period, onPeriod: (p) => setState(() => period = p)),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: SegmentedButton<HabitKind>(
              segments: const [
                ButtonSegment(
                    value: HabitKind.check,
                    label: Text('Tick'),
                    icon: Icon(Icons.check)),
                ButtonSegment(
                    value: HabitKind.count,
                    label: Text('Count'),
                    icon: Icon(Icons.tag)),
                ButtonSegment(
                    value: HabitKind.time,
                    label: Text('Minutes'),
                    icon: Icon(Icons.timer_outlined)),
              ],
              selected: {kind},
              onSelectionChanged: (v) => setState(() => kind = v.first),
            )),
            // Weekly / monthly: how many days. Count and minutes habits: the day's goal.
            if (period != HabitPeriod.day || kind != HabitKind.check) ...[
              const SizedBox(height: 12),
              Row(children: [
                if (period != HabitPeriod.day)
                  Expanded(
                    child: TextField(
                      key: const ValueKey('target'),
                      cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                      controller: target,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                          labelText: period == HabitPeriod.week ? 'Days a week' : 'Days a month'),
                    ),
                  ),
                if (period != HabitPeriod.day && kind != HabitKind.check) const SizedBox(width: 12),
                if (kind != HabitKind.check)
                  Expanded(
                    child: TextField(
                      key: const ValueKey('goal'),
                      cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                      controller: goal,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: InputDecoration(labelText: _goalLabel),
                    ),
                  ),
              ]),
            ],
            const SizedBox(height: 18),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: name.text.trim().isEmpty || taken
              ? null
              : () async {
                  await widget.state.createHabit(
                    name: name.text,
                    emoji: emoji.text,
                    kind: kind,
                    goal: double.tryParse(goal.text) ?? 1,
                    color: Palette.accent.toARGB32(),
                    period: period,
                    target: (int.tryParse(target.text) ?? 1).clamp(1, period == HabitPeriod.week ? 7 : 31),
                  );
                  if (context.mounted) Navigator.pop(context);
                },
          child: const Text('Add'),
        ),
      ],
    );
  }
}

// ── flashcard due nudge ───────────────────────────────────────────────────────

class _FlashcardDueCard extends StatelessWidget {
  const _FlashcardDueCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final (:due, :newToday) = state.flashcardsToday;
    final total = due + newToday;
    if (total == 0 && state.ankiCards.isEmpty) return const SizedBox.shrink();

    // Review streak
    final today = DateTime.utc(
        DateTime.now().year, DateTime.now().month, DateTime.now().day);
    final log = state.reviewLog;
    final todayKey = ymd(today);
    final reviewedToday = log[todayKey]?[1] ?? 0;
    final todayReviewed = reviewedToday > 0;
    int streak = todayReviewed ? 1 : 0;
    if (streak > 0) {
      for (var i = 1; i <= 365; i++) {
        final k = ymd(today.subtract(Duration(days: i)));
        if ((log[k]?[1] ?? 0) > 0)
          streak++;
        else
          break;
      }
    }

    // 7-day forecast
    final forecastDays = List.generate(7, (i) => today.add(Duration(days: i)));
    final forecastCounts = {for (final d in forecastDays) d: 0};
    forecastCounts[today] = total;
    // New cards still waiting after today come in at the daily limit.
    var newLeft =
        state.ankiCards.where((c) => c.isNew && !c.suspended).length - newToday;
    for (final d in forecastDays.skip(1)) {
      final n = math.min(AppState.newCardDailyLimit, math.max(0, newLeft));
      forecastCounts[d] = n;
      newLeft -= n;
    }
    for (final c in state.ankiCards) {
      if (c.due != null && !c.isDue && !c.suspended) {
        final d = DateTime.utc(c.due!.year, c.due!.month, c.due!.day);
        if (forecastCounts.containsKey(d))
          forecastCounts[d] = forecastCounts[d]! + 1;
      }
    }
    final maxF = forecastCounts.values.fold(1, math.max);

    final Color accent = total > 0 ? Palette.accent : Palette.muted;
    return GlowPanel(
      glow: total > 0 ? Palette.accent : Palette.muted,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionTitle('Flashcards'),
        if (state.ankiCards.isEmpty)
          const Text('No cards yet. Import an Anki deck or add cards.',
              style: TextStyle(fontSize: 13, color: Palette.muted))
        else ...[
          if (total == 0)
            Row(children: [
              Expanded(
                child: Text(
                    reviewedToday > 0
                        ? 'Done for today: $reviewedToday card${reviewedToday == 1 ? '' : 's'} reviewed.'
                        : 'Nothing due today.',
                    style: const TextStyle(fontSize: 13, color: Palette.muted)),
              ),
              if (streak > 0)
                Text('$streak day streak',
                    style: const TextStyle(
                        fontSize: 11,
                        color: Palette.muted,
                        fontWeight: FontWeight.w600)),
            ])
          else
            Row(children: [
              if (due > 0) ...[
                Text('$due',
                    style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: accent)),
                const SizedBox(width: 6),
                const Text('due',
                    style: TextStyle(fontSize: 13, color: Palette.muted)),
                const SizedBox(width: 16),
              ],
              if (newToday > 0) ...[
                Text('+$newToday',
                    style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: Palette.muted)),
                const SizedBox(width: 6),
                const Text('new',
                    style: TextStyle(fontSize: 13, color: Palette.muted)),
              ],
              if (reviewedToday > 0) ...[
                const SizedBox(width: 16),
                Text('$reviewedToday done',
                    style: const TextStyle(fontSize: 13, color: Palette.muted)),
              ],
              const Spacer(),
              if (streak > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Palette.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text('$streak day streak',
                      style: const TextStyle(
                          fontSize: 11,
                          color: Palette.accent,
                          fontWeight: FontWeight.w600)),
                ),
            ]),
          const SizedBox(height: 12),
          // 7-day forecast bars
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 7; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: Column(children: [
                    Container(
                      height: 32 * (forecastCounts[forecastDays[i]]! / maxF),
                      decoration: BoxDecoration(
                        color: i == 0
                            ? (total > 0 ? Palette.accent : Palette.muted)
                            : Palette.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      i == 0 ? 'Left' : _weekdayLetter(forecastDays[i]),
                      style: const TextStyle(fontSize: 9, color: Palette.muted),
                    ),
                    Text(
                      '${forecastCounts[forecastDays[i]]!}',
                      style: TextStyle(
                        fontSize: 9,
                        color: i == 0 && total > 0
                            ? Palette.accent
                            : Palette.muted,
                      ),
                    ),
                  ]),
                ),
              ],
            ],
          ),
        ],
      ]),
    );
  }
}

String _weekdayLetter(DateTime d) =>
    const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][d.weekday - 1];

// ── weekly habit summary ──────────────────────────────────────────────────────

class _WeeklyHabitsCard extends StatelessWidget {
  const _WeeklyHabitsCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final habits = state.activeHabits;
    if (habits.isEmpty) return const SizedBox.shrink();

    final now = DateTime.now();
    // Last 7 days ending today
    final days =
        List.generate(7, (i) => DateTime(now.year, now.month, now.day - 6 + i));

    // Build per-habit completion dots for the last 7 days
    final rows = <({Habit h, int done, List<double> dots})>[];
    final periodic = <Habit>[];
    for (final h in habits) {
      if (h.quit) continue;
      if (h.period != HabitPeriod.day) {
        periodic.add(h);
        continue;
      }
      final dots = days
          .map((d) =>
              completionStrength(completion(h.asOf(ymd(d)), h.entries[ymd(d)])))
          .toList();
      final done = dots.where((v) => v >= 1).length;
      rows.add((h: h, done: done, dots: dots));
    }
    if (rows.isEmpty && periodic.isEmpty) return const SizedBox.shrink();

    return GlowPanel(
      glow: Palette.muted,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionTitle('Last 7 days'),
        for (final h in periodic)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(
                child: WordText(h.emoji.isNotEmpty ? '${h.emoji} ${h.name}' : h.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 10),
              Text(periodLabel(h, now), style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ]),
          ),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(
                child: WordText(
                    row.h.emoji.isNotEmpty
                        ? '${row.h.emoji} ${row.h.name}'
                        : row.h.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 10),
              Row(children: [
                for (final d in row.dots) ...[
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(left: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: d > 0
                          ? Color.lerp(Palette.line,
                              Color(row.h.color).withValues(alpha: 0.85), d)
                          : Palette.line,
                    ),
                  ),
                ],
              ]),
              const SizedBox(width: 8),
              SizedBox(
                width: 40,
                child: Text('${row.done} / 7',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11,
                      color: row.done == 7 ? Palette.accent : Palette.muted,
                      fontWeight:
                          row.done == 7 ? FontWeight.w600 : FontWeight.w400,
                    )),
              ),
            ]),
          ),
      ]),
    );
  }
}

// ── calorie budget nudge ──────────────────────────────────────────────────────

class _CalorieBudgetCard extends StatelessWidget {
  const _CalorieBudgetCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final hs = state.healthSettings;
    final goal = hs.kcalGoal;
    if (goal == null || goal <= 0) return const SizedBox.shrink();

    final todayKey = ymd(DateTime.now());
    final total = state.foodLog
        .where((e) => e.date == todayKey)
        .fold(0, (s, e) => s + e.total.round());

    final remaining = goal - total;
    final over = remaining < 0;
    final pct = (total / goal).clamp(0.0, 1.0);
    const red = Colors.redAccent;

    return GlowPanel(
      glow: over ? red : Palette.muted,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionTitle('Calories today'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('$total',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: over ? red : Palette.text,
                )),
            const SizedBox(width: 6),
            Text('/ $goal kcal',
                style: const TextStyle(fontSize: 13, color: Palette.muted)),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 5,
            backgroundColor: Palette.line,
            valueColor: AlwaysStoppedAnimation(over ? red : Palette.accent),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          over
              ? '${(-remaining)} kcal over target'
              : '$remaining kcal remaining',
          style: TextStyle(fontSize: 11, color: over ? red : Palette.muted),
        ),
      ]),
    );
  }
}

// ── Events card ──────────────────────────────────────────────────────────────

class _EventsCard extends StatelessWidget {
  const _EventsCard({required this.state});
  final AppState state;

  static String _fmt(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String _dayLabel(DateTime d) {
    const mo = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return '${d.day} ${mo[d.month - 1]}';
  }

  List<CalendarEvent> _eventsForDay(DateTime day) {
    final lo = DateTime(day.year, day.month, day.day);
    final hi = lo.add(const Duration(days: 1));
    return state.allEvents.where((e) {
      final s = e.start.toLocal();
      final en = (e.end ?? e.start.add(const Duration(hours: 1))).toLocal();
      return s.isBefore(hi) && en.isAfter(lo);
    }).toList()
      ..sort((a, b) {
        if (a.allDay && !b.allDay) return -1;
        if (!a.allDay && b.allDay) return 1;
        return a.start.compareTo(b.start);
      });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final todayEvents = _eventsForDay(today);
    final showTomorrow = now.hour >= 18;
    final tomorrowEvents =
        showTomorrow ? _eventsForDay(tomorrow) : <CalendarEvent>[];

    if (todayEvents.isEmpty && tomorrowEvents.isEmpty)
      return const SizedBox.shrink();

    // deadline color lookup
    Color _dlColor(CalendarEvent e) {
      if (e.calendarId != 'local') return const Color(0xFFE25C5C);
      final l =
          state.localEvents.where((x) => x.id == localIdOf(e.uid)).firstOrNull;
      return l?.color != null ? Color(l!.color!) : const Color(0xFFE25C5C);
    }

    Widget _eventRow(CalendarEvent e, {bool dim = false}) {
      final isDeadline = e.calendarId == 'local' &&
          (state.localEvents
                  .where((x) => x.id == localIdOf(e.uid))
                  .firstOrNull
                  ?.isDeadline ??
              false);
      final color = isDeadline ? _dlColor(e) : Palette.accent;
      final timeStr =
          e.allDay ? (isDeadline ? 'due' : 'all day') : _fmt(e.start.toLocal());
      return Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(children: [
          SizedBox(
            width: 13,
            child: isDeadline
                ? Icon(Icons.flag, size: 13, color: color)
                : Center(
                    child: Container(
                        width: 3,
                        height: 24,
                        decoration: BoxDecoration(
                            color: dim ? color.withValues(alpha: 0.5) : color,
                            borderRadius: BorderRadius.circular(2)))),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 42,
            child: Text(timeStr,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
                style: TextStyle(
                    fontSize: 10,
                    color: dim
                        ? Palette.muted.withValues(alpha: 0.6)
                        : Palette.muted)),
          ),
          Expanded(
              child: WordText(
            e.title.startsWith('⚑ ') ? e.title.substring(2) : e.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 12,
                color:
                    dim ? Palette.text.withValues(alpha: 0.5) : Palette.text),
          )),
        ]),
      );
    }

    return GlowPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('TODAY  ·  ${_dayLabel(today).toUpperCase()}',
              style: Txt.section),
        ]),
        const SizedBox(height: 10),
        if (todayEvents.isEmpty)
          const Text('Nothing scheduled',
              style: TextStyle(fontSize: 12, color: Palette.muted))
        else
          for (final e in todayEvents) _eventRow(e),
        if (tomorrowEvents.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: Palette.line),
          ),
          Row(children: [
            Text('TOMORROW  ·  ${_dayLabel(tomorrow).toUpperCase()}',
                style: Txt.label),
          ]),
          const SizedBox(height: 8),
          for (final e in tomorrowEvents) _eventRow(e, dim: true),
        ],
      ]),
    );
  }
}

// ── Focus panel ──────────────────────────────────────────────────────────────

class _FocusPanel extends StatelessWidget {
  const _FocusPanel({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final items = _buildItems();
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Focus'),
        // One quiet panel; only the icon carries the colour.
        Container(
          decoration: BoxDecoration(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Palette.line),
          ),
          child: Column(children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: Palette.line),
              _FocusRow(
                  item: items[i],
                  today: DateTime(DateTime.now().year, DateTime.now().month,
                      DateTime.now().day)),
            ],
          ]),
        ),
      ],
    );
  }

  List<_FocusData> _buildItems() {
    final s = state;
    final todayKey = ymd(DateTime.now());
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final items = <_FocusData>[];

    // Overdue task deadlines → RED
    final overdueTasks = s.deadlineTasks.where((t) => t.isOverdue).toList();
    for (final t in overdueTasks.take(2)) {
      items.add(_FocusData(
        icon: Icons.assignment_late_outlined,
        text: t.title,
        detail: 'was due ${shortDate(t.deadline!)}',
        priority: 20,
        tier: 4,
        at: t.deadline,
        overdue: true,
      ));
    }
    if (overdueTasks.length > 2) {
      items.add(_FocusData(
        icon: Icons.assignment_late_outlined,
        text: '${overdueTasks.length - 2} more overdue',
        priority: 20,
        tier: 4,
        overdue: true,
        at: overdueTasks.last.deadline,
      ));
    }

    // Exams in the next 3 weeks: days left and the cards to learn a day.
    for (final e in s.upcomingExams) {
      final p = s.planFor(e);
      if (p.daysLeft > 21) break;
      items.add(_FocusData(
        icon: Icons.school_outlined,
        text: '${e.name} exam',
        detail: e.deck.isEmpty ? '' : examAdvice(p),
        priority: p.behind ? 19 : (p.daysLeft <= 7 ? 16 : 11),
        tier: p.behind ? 4 : (p.daysLeft <= 7 ? 3 : 2),
        at: parseYmd(e.date),
      ));
    }

    // Flashcards due → YELLOW (many) or GREEN (few)
    final fc = s.flashcardsToday;
    final dueCards = fc.due + fc.newToday;
    if (dueCards > 0) {
      items.add(_FocusData(
        icon: Icons.style_outlined,
        text: '$dueCards flashcard${dueCards == 1 ? '' : 's'} due',
        priority: dueCards > 10 ? 10 : dueCards,
        tier: dueCards > 10 ? 2 : 1,
      ));
    }

    // Gym: days since last session → ORANGE (7+) or YELLOW (5-6) or GREEN (3-4)
    final sortedGym = [...s.gym]..sort((a, b) => b.date.compareTo(a.date));
    final lastSession = sortedGym.isNotEmpty ? sortedGym.first : null;
    final daysSince = lastSession != null
        ? DateTime.now().difference(DateTime.parse(lastSession.date)).inDays
        : null;
    if (daysSince != null && daysSince >= 3 && s.sessionToday != null) {
      items.add(_FocusData(
        icon: Icons.fitness_center,
        text: daysSince >= 7
            ? 'No gym in $daysSince days — time to go'
            : 'Last trained $daysSince days ago',
        priority: daysSince >= 7
            ? 9
            : daysSince >= 5
                ? 6
                : 2,
        tier: daysSince >= 7
            ? 3
            : daysSince >= 5
                ? 2
                : 1,
      ));
    }

    // Food: nothing logged today → ORANGE (past 2pm) or YELLOW (10am-2pm)
    final foodToday = s.foodLog.where((e) => e.date == todayKey).toList();
    if (foodToday.isEmpty && now.hour >= 10) {
      items.add(_FocusData(
        icon: Icons.restaurant_outlined,
        text: 'No food logged today',
        priority: now.hour >= 14 ? 7 : 3,
        tier: now.hour >= 14 ? 3 : 2,
      ));
    }

    // Protein: under goal past midday → YELLOW
    if (foodToday.isNotEmpty && now.hour >= 13) {
      final tp =
          foodToday.fold<double>(0, (sum, e) => sum + (e.totalProtein ?? 0));
      final hs = s.healthSettings;
      final latestKg = s.weightEntries.isNotEmpty
          ? (s.weightEntries..sort((a, b) => a.date.compareTo(b.date))).last.kg
          : null;
      final proteinTarget =
          (hs.proteinTarget ?? (latestKg != null ? latestKg * 2.0 : null))
              ?.toDouble();
      if (proteinTarget != null && tp < proteinTarget * 0.4) {
        items.add(_FocusData(
          icon: Icons.set_meal_outlined,
          text: '${(proteinTarget - tp).round()}g protein still to hit',
          priority: 8,
          tier: 2,
        ));
      }
    }

    // Water: under 1L past midday → GREEN
    final waterMl = s.waterLog[todayKey] ?? 0;
    if (waterMl < 1000 && now.hour >= 13) {
      items.add(_FocusData(
        icon: Icons.water_drop_outlined,
        text: waterMl == 0
            ? 'No water logged today'
            : 'Only ${waterMl}ml water — keep drinking',
        priority: waterMl == 0 ? 5 : 3,
        tier: 1,
      ));
    }

    // Habits: unticked streak-critical habits → ORANGE (10pm+) or YELLOW (8pm+)
    final unticked =
        s.todayHabits.where((h) => countsOn(h, parseYmd(todayKey)) && !goalHit(h, s.entryOn(h, todayKey))).length;
    if (unticked > 0 && now.hour >= 20) {
      items.add(_FocusData(
        icon: Icons.grid_view_rounded,
        text: '$unticked habit${unticked == 1 ? '' : 's'} left to tick',
        priority: 11,
        tier: now.hour >= 22 ? 3 : 2,
      ));
    }

    // Goals: overdue → RED, expiring → ORANGE
    for (final g in s.goals.where((g) => !g.done)) {
      final du = g.daysUntil;
      if (du == null) continue;
      if (du < 0 && (g.target == null || g.progress < 1)) {
        items.add(_FocusData(
            icon: Icons.flag_circle_outlined,
            text: 'Goal overdue: ${g.title}',
            priority: 13,
            tier: 4));
      } else if (du <= 7 && g.target != null && g.progress < 0.8) {
        items.add(_FocusData(
            icon: Icons.trending_up,
            text: '${g.title} — $du days left',
            priority: 8,
            tier: 3));
      }
    }

    // Deadlines: today → RED, tomorrow → ORANGE, 2-3 days → YELLOW
    final seenDeadlineIds = <String>{};
    for (final d in s.localEvents.where((e) => e.isDeadline)) {
      if (!seenDeadlineIds.add(d.id)) continue;
      // Done with it: every task tied to this deadline is ticked.
      final linked = s.tasks
          .where((t) =>
              t.deadlineEventId == d.id ||
              (t.eventUid != null && localIdOf(t.eventUid!) == d.id))
          .toList();
      if (linked.isNotEmpty && linked.every((t) => t.done)) continue;
      final dl = DateTime(d.start.year, d.start.month, d.start.day);
      // Ticked off from the Focus line (kept in the event's done days).
      final dayKey = ymd(dl);
      if (d.doneDates.contains(dayKey)) continue;
      final daysUntil = dl.difference(today).inDays;
      if (daysUntil < 0) continue;
      String label;
      int prio;
      int tier;
      if (daysUntil == 0) {
        prio = 15;
        tier = 4;
      } else if (daysUntil == 1) {
        prio = 12;
        tier = 3;
      } else if (daysUntil <= 3) {
        prio = 7;
        tier = 2;
      } else
        continue;
      label = d.title;
      final st = d.start.toLocal();
      // No tick here: a deadline goes when its task is ticked off.
      items.add(_FocusData(
          icon: Icons.flag,
          text: label,
          detail: 'deadline',
          priority: prio,
          tier: tier,
          at: d.start,
          timed: st.hour != 0 || st.minute != 0));
    }

    // Events with tasks still to do (exams, meetings) in the next week.
    final seenEvents = <String>{};
    for (final t in s.tasks.where((t) => t.eventUid != null)) {
      if (!seenEvents.add(t.eventUid!)) continue;
      final e = s.eventForTask(t);
      if (e == null) continue;
      final st = e.start.toLocal();
      final daysUntil =
          DateTime(st.year, st.month, st.day).difference(today).inDays;
      // Today and tomorrow here; the rest of the week is on the Planned tab.
      if (daysUntil < 0 || daysUntil > 1) continue;
      // A repeating event's line (below) already shows its tasks.
      if (e.uid.contains('@') &&
          s.localEvents.any((x) => x.id == localIdOf(e.uid) && x.repeats))
        continue;
      final linked = s.tasksForEvent(e.uid);
      final open = linked.where((x) => !x.done).length;
      if (open == 0) continue;
      items.add(_FocusData(
        icon: Icons.event_note_outlined,
        text: e.title,
        detail: _tasksLeft(linked),
        priority: daysUntil <= 1
            ? 14
            : daysUntil <= 3
                ? 9
                : 4,
        tier: daysUntil <= 1
            ? 3
            : daysUntil <= 3
                ? 2
                : 1,
        at: e.start,
        timed: !e.allDay,
      ));
    }

    // Repeating calendar events due today (e.g. "Check weight"). These sit
    // outside the 5-item cap so they always show until ticked off.
    final routine = <_FocusData>[];
    final due = s.localEvents
        .where((e) =>
            e.repeats && e.occursOn(today) && !e.doneDates.contains(todayKey))
        .toList()
      ..sort((a, b) {
        final at = a.start.toLocal(), bt = b.start.toLocal();
        return (at.hour * 60 + at.minute).compareTo(bt.hour * 60 + bt.minute);
      });
    for (final e in due) {
      final st = e.start.toLocal();
      final timed = e.hasTime;
      final passed =
          timed && (now.hour * 60 + now.minute) >= st.hour * 60 + st.minute;
      final mine = s.tasksForEvent('${e.id}@$todayKey');
      // Its tasks all ticked: done with it for today.
      if (mine.isNotEmpty && mine.every((t) => t.done)) continue;
      routine.add(_FocusData(
        icon: Icons.repeat,
        text: e.title,
        detail: _tasksLeft(mine),
        priority: 0,
        tier: passed ? 3 : 2,
        at: DateTime(today.year, today.month, today.day, st.hour, st.minute),
        timed: timed,
      ));
    }
    // Things with a time first, soonest first; then the rest, most pressing first.
    // Overdue first; then day by day (today, tomorrow, …): timed things in
    // time order, then the rest of that day, most pressing first.
    final all = [...routine, ...items]..sort((a, b) {
        if (a.overdue != b.overdue) return a.overdue ? -1 : 1;
        final dd = a.day(today).compareTo(b.day(today));
        if (dd != 0) return dd;
        if (a.timed && b.timed) return a.at!.compareTo(b.at!);
        if (a.timed != b.timed) return a.timed ? -1 : 1;
        final ts = b.tier - a.tier;
        return ts != 0 ? ts : b.priority - a.priority;
      });
    return all.take(5).toList();
  }
}

/// What is left of an event's tasks: the task's name, or "3 tasks".
String _tasksLeft(List<Task> ts) {
  final open = ts.where((t) => !t.done).toList();
  if (open.isEmpty) return '';
  return open.length == 1 ? open.single.title : '${open.length} tasks';
}

class _FocusData {
  const _FocusData(
      {required this.icon,
      required this.text,
      required this.priority,
      this.tier = 1,
      this.at,
      this.timed = false,
      this.detail = '',
      this.overdue = false});
  final IconData icon;

  /// What it is ("Study", "Lab Exam", "21 flashcards due").
  final String text;

  /// A short note after it, muted ("Finish DMS Task 2", "deadline").
  final String detail;

  /// When it happens; null = today, no particular time.
  final DateTime? at;

  /// [at] has a time of day worth showing.
  final bool timed;
  final bool overdue;
  final int priority;

  /// 4 = red, 3 = orange, 2 = yellow, 1 = green
  final int tier;

  static const _red = Color(0xFFE25C5C);
  static const _orange = Color(0xFFFF8C00);
  static const _yellow = Color(0xFFFFD54F);
  static const _green = Color(0xFF66BB6A);

  Color get resolvedColor => switch (tier) {
        4 => _red,
        3 => _orange,
        2 => _yellow,
        _ => _green,
      };

  /// The day it belongs to (today when it has none).
  DateTime day(DateTime today) {
    if (at == null) return today;
    final l = at!.toLocal();
    final d = DateTime(l.year, l.month, l.day);
    return d.isBefore(today) ? today : d;
  }

  /// "Today 19:00", "Today", "Tomorrow 09:00", "Tue 8 Dec", "Overdue".
  String when(DateTime today) {
    if (overdue) return 'Overdue';
    final d = day(today);
    final n = d.difference(today).inDays;
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final name = n == 0
        ? 'Today'
        : n == 1
            ? 'Tomorrow'
            : '${wd[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';
    if (!timed || at == null) return name;
    final l = at!.toLocal();
    return '$name ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

class _FocusRow extends StatelessWidget {
  const _FocusRow({required this.item, required this.today});
  final _FocusData item;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final c = item.resolvedColor;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(children: [
        Icon(item.icon, size: 15, color: c),
        const SizedBox(width: 10),
        SizedBox(
          width: 112,
          child: Text(item.when(today),
              style: TextStyle(fontSize: 12, color: item.overdue ? c : Palette.muted,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        Flexible(child: Text(item.text, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Palette.text))),
        if (item.detail.isNotEmpty) ...[
          const SizedBox(width: 8),
          Expanded(child: Text(item.detail, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Palette.muted))),
        ] else
          const Spacer(),
      ]),
    );
  }
}
