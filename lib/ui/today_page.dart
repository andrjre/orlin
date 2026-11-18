import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/calendar.dart';
import '../core/habit_stats.dart';
import '../core/models.dart';
import '../core/study.dart';
import '../core/suggest.dart';
import '../core/tasks.dart';
import 'theme.dart';

const _gold = Palette.bright;
const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _fullMonths = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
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
    final s = widget.state;
    final habits = s.todayHabits;
    final done = habits.where((h) => isDone(h, s.entryOn(h, _viewKey))).length;
    final total = habits.length;
    final complete = total > 0 && done == total;

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 820;
      return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(32, 28, 20, 40),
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
                              onTap: () => setState(() => _viewDate = _viewDate.subtract(const Duration(days: 1))),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              _days[_viewDate.weekday - 1],
                              style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: Palette.text),
                            ),
                            const SizedBox(width: 2),
                            _NavArrow(
                              icon: Icons.chevron_right,
                              onTap: _viewDate.isBefore(_tomorrow)
                                  ? () => setState(() => _viewDate = _viewDate.add(const Duration(days: 1)))
                                  : null,
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Text('${_viewDate.day} ${_fullMonths[_viewDate.month - 1]}',
                                style: const TextStyle(fontSize: 16, color: Palette.muted, letterSpacing: 0.5)),
                            if (!_isToday) ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  color: Palette.accent.withValues(alpha: 0.12),
                                ),
                                child: Text(_relativeLabel(),
                                    style: const TextStyle(fontSize: 11, color: Palette.accent, fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          complete
                              ? 'Everything done. Enjoy it.'
                              : '${total - done} left to tick${_isToday ? ' today' : ''}',
                          style: TextStyle(fontSize: 13, color: complete ? _gold : Palette.accent, letterSpacing: 0.4),
                        ),
                      ],
                    ),
                  ),
                  _ProgressRing(done: done, total: total),
                ],
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                transitionBuilder: (c, a) => SizeTransition(sizeFactor: a, child: FadeTransition(opacity: a, child: c)),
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
                              Text('Day complete', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _gold)),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey('open')),
              ),
              if (_isToday) ...[
                const SizedBox(height: 20),
                _QuickStats(state: s),
                _UpcomingEvents(state: s),
              ],
              const SizedBox(height: 28),
              SectionTitle(
                'Habits',
                trailing: _isToday
                    ? TextButton.icon(
                        onPressed: () => setState(() => editing = !editing),
                        icon: Icon(editing ? Icons.check : Icons.tune, size: 16),
                        label: Text(editing ? 'Done' : 'Manage'),
                      )
                    : null,
              ),
              if (editing)
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorder: (o, n) => s.reorderHabits(o, n),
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
                                  padding: const EdgeInsets.fromLTRB(0, 0, 8, 0),
                                  child: Icon(Icons.drag_handle, size: 20, color: Palette.muted),
                                ),
                              ),
                            ),
                            Expanded(child: _HabitTile(habit: habits[i], state: s, editing: true, dateKey: _viewKey)),
                          ],
                        ),
                      ),
                  ],
                )
              else
                LayoutBuilder(builder: (ctx, bc) {
                  final cols = bc.maxWidth >= 440 ? 2 : 1;
                  return Column(children: [
                    for (var i = 0; i < habits.length; i += cols)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _HabitTile(key: ValueKey(habits[i].name), habit: habits[i], state: s, editing: false, dateKey: _viewKey)),
                            if (cols > 1) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: i + 1 < habits.length
                                    ? _HabitTile(key: ValueKey(habits[i + 1].name), habit: habits[i + 1], state: s, editing: false, dateKey: _viewKey)
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ]);
                }),
              if (habits.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text('No active habits. Add one below.', style: TextStyle(color: Palette.muted)),
                ),
              if (editing)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => showDialog<void>(context: context, builder: (_) => NewHabitDialog(state: s)),
                    icon: const Icon(Icons.add),
                    label: const Text('New habit'),
                  ),
                ),
              const SizedBox(height: 32),
              const SectionTitle('Tasks'),
              TextField(
                controller: _taskCtl,
                focusNode: _taskFocus,
                decoration: InputDecoration(
                  hintText: 'Add a task and press Enter',
                  prefixIcon: const Icon(Icons.add, color: Palette.accent),
                  filled: true,
                  fillColor: Palette.panel,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Palette.line)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Palette.line)),
                ),
                onSubmitted: (v) async {
                  await s.addTask(v);
                  _taskCtl.clear();
                  _taskFocus.requestFocus();
                },
              ),
              const SizedBox(height: 12),
              for (final t in s.todayTasks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _TaskTile(key: ValueKey(t.id), task: t, state: s),
                ),
              _TaskArchive(state: s),
              if (!wide) ...[
                const SizedBox(height: 28),
                _WeekStrip(state: s, viewDate: _viewDate),
                const SizedBox(height: 20),
                _GymCard(state: s),
                const SizedBox(height: 20),
                _StudyTimerCard(state: s),
              ],
            ],
          ),
        ),
        if (wide) SizedBox(
          width: 380,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(8, 28, 28, 40),
            children: [
              _WeekStrip(state: s, viewDate: _viewDate),
              const SizedBox(height: 20),
              _GymCard(state: s),
              const SizedBox(height: 20),
              _StudyTimerCard(state: s),
            ],
          ),
        ),
      ],
    );
    });
  }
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
          child: Icon(icon, size: 22, color: enabled ? Palette.muted : Palette.muted.withValues(alpha: 0.25)),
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
                        fontSize: 26, fontWeight: FontWeight.w800, color: complete ? _gold : Palette.text)),
                Text('${(v * 100).round()}%', style: const TextStyle(fontSize: 11, color: Palette.muted)),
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
  bool shouldRepaint(covariant _RingPainter old) => old.v != v || old.color != color;
}

// ------------------------------------------------------------------ check orb

/// Round check button that pops and throws out a ring when it becomes done.
class CheckOrb extends StatefulWidget {
  const CheckOrb({super.key, required this.done, required this.color, this.size = 36, this.onTap});

  final bool done;
  final Color color;
  final double size;
  final VoidCallback? onTap;

  @override
  State<CheckOrb> createState() => _CheckOrbState();
}

class _CheckOrbState extends State<CheckOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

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
            final pop = 1 + 0.28 * math.sin(math.pi * Curves.easeOut.transform(t));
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
                        border: Border.all(color: widget.color.withValues(alpha: (1 - t) * 0.9), width: 2),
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
                        border: Border.all(color: widget.done ? widget.color : Palette.muted, width: 2),
                        boxShadow: widget.done
                            ? [BoxShadow(color: widget.color.withValues(alpha: 0.6), blurRadius: 14)]
                            : const [],
                      ),
                      child: widget.done ? Icon(Icons.check_rounded, size: sz * 0.62, color: Palette.bg) : null,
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

class _HabitTile extends StatelessWidget {
  const _HabitTile({super.key, required this.habit, required this.state, required this.editing, required this.dateKey});

  final Habit habit;
  final AppState state;
  final bool editing;
  final String dateKey;

  double get _step {
    if (habit.kind == HabitKind.time) return 15;
    final g = habit.goal ?? 1;
    return g >= 20 ? 10 : 1;
  }

  @override
  Widget build(BuildContext context) {
    final h = habit;
    final color = habitTone(h);
    final e = state.entryOn(h, dateKey);
    final done = isDone(h, e);
    final value = e?.value ?? 0;
    final streak = currentStreak(h, state.today);
    final hasGoal = h.kind == HabitKind.count || h.kind == HabitKind.time;
    final g = h.goal;
    final progress = (g != null && g > 0) ? (value / g).clamp(0.0, 1.0) : (done ? 1.0 : 0.0);
    final unit = h.kind == HabitKind.time ? ' min' : (h.unit.isEmpty ? '' : ' ${h.unit}');
    final memo = e?.memo ?? '';

    final subtitle = switch (h.kind) {
      HabitKind.measure => value > 0 ? '${fmtNum(value)}$unit logged' : 'Tap to log',
      _ when hasGoal => '${fmtNum(value)} / ${fmtNum(h.goal ?? 1)}$unit',
      _ => streak > 0 ? '$streak day streak' : 'Start a streak today',
    };

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: editing ? null : () => _primary(context),
        onLongPress: editing ? null : () => _editMemo(context),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
          decoration: BoxDecoration(
            color: done ? color.withValues(alpha: 0.08) : Palette.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: done ? color.withValues(alpha: 0.55) : Palette.line,
            ),
            boxShadow: done ? [BoxShadow(color: color.withValues(alpha: 0.14), blurRadius: 10)] : const [],
          ),
          child: Row(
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
                child: Text(h.emoji.isEmpty ? '•' : h.emoji, style: const TextStyle(fontSize: 16)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(h.name.trim(),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: done ? Palette.text : Palette.text.withValues(alpha: 0.9))),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: done ? color : Palette.muted)),
                    if (memo.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(memo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Palette.muted, fontStyle: FontStyle.italic)),
                    ],
                    if (g != null && g > 0) ...[
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          height: 3,
                          decoration: BoxDecoration(color: Palette.line, borderRadius: BorderRadius.circular(3)),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: AnimatedFractionallySizedBox(
                              duration: const Duration(milliseconds: 300),
                              widthFactor: progress,
                              child: Container(color: done ? color : color.withValues(alpha: 0.7)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!editing && streak > 0 && hasGoal)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text('${streak}d', style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700)),
                ),
              if (!editing && hasGoal) ...[
                _StepButton(icon: Icons.remove, onTap: () => state.stepOn(h, -_step, dateKey)),
                _StepButton(icon: Icons.add, onTap: () => state.stepOn(h, _step, dateKey)),
              ],
              if (editing)
                TextButton.icon(
                  onPressed: () => state.archive(h),
                  icon: const Icon(Icons.archive_outlined, size: 15),
                  label: const Text('Archive', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(foregroundColor: Palette.muted),
                )
              else
                CheckOrb(done: done, color: color, size: 28, onTap: () => _primary(context)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _primary(BuildContext context) async {
    if (habit.kind == HabitKind.measure) {
      final v = await _askValue(context, habit, state.entryOn(habit, dateKey)?.value);
      if (v != null) await state.setOn(habit, v, dateKey);
      return;
    }
    await state.toggleOn(habit, dateKey);
  }

  Future<void> _editMemo(BuildContext context) async {
    final e = state.entryOn(habit, dateKey);
    final ctl = TextEditingController(text: e?.memo ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Palette.panelHi,
        title: Text('${habit.emoji}  ${habit.name.trim()} — note'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Add a note for today…'),
          onSubmitted: (_) => Navigator.pop(c, ctl.text),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Save')),
        ],
      ),
    );
    ctl.dispose();
    if (saved == null) return;
    final current = state.entryOn(habit, dateKey);
    final newMemo = saved.trim();
    if (current != null) {
      habit.entries[dateKey] = HabitEntry(current.value, newMemo);
      await state.store.saveHabits(state.habits);
      state.notifyListeners();
    }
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
  final ctl = TextEditingController(text: current == null || current == 0 ? '' : fmtNum(current));
  return showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: Palette.panelHi,
      title: Text('${h.emoji}  ${h.name.trim()}'),
      content: TextField(
        controller: ctl,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(labelText: 'Today${h.unit.isEmpty ? '' : ' (${h.unit})'}'),
        onSubmitted: (v) => Navigator.pop(c, double.tryParse(v) ?? 0),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, double.tryParse(ctl.text) ?? 0), child: const Text('Save')),
      ],
    ),
  );
}

// ------------------------------------------------------------------ tasks

class _TaskTile extends StatelessWidget {
  const _TaskTile({super.key, required this.task, required this.state});

  final Task task;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final today = state.todayKey;
    final carried = !t.done && t.created != today;
    final overdue = t.isOverdue(today);
    final overdueColor = Colors.redAccent.withValues(alpha: 0.85);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.fromLTRB(6, 2, 4, 2),
      decoration: BoxDecoration(
        color: overdue
            ? overdueColor.withValues(alpha: 0.07)
            : t.done ? Color.lerp(Palette.panel, Palette.accent, 0.08) : Palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: overdue
                ? overdueColor.withValues(alpha: 0.5)
                : t.done ? Palette.accent.withValues(alpha: 0.5) : Palette.line),
      ),
      child: Row(
        children: [
          CheckOrb(done: t.done, color: overdue ? overdueColor : Palette.accent, size: 24, onTap: () => state.toggleTask(t)),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 240),
                  style: TextStyle(
                    fontSize: 15,
                    color: t.done ? Palette.muted : Palette.text,
                    decoration: t.done ? TextDecoration.lineThrough : TextDecoration.none,
                    decorationColor: Palette.muted,
                  ),
                  child: Text(t.title),
                ),
                if (t.dueDate != null && !t.done)
                  Text(
                    overdue ? 'Overdue · due ${_fmtDue(t.dueDate!)}' : 'Due ${_fmtDue(t.dueDate!)}',
                    style: TextStyle(fontSize: 11, color: overdue ? overdueColor : Palette.muted),
                  ),
              ],
            ),
          ),
          if (carried && t.dueDate == null)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Palette.muted.withValues(alpha: 0.5)),
              ),
              child: Text('from ${shortDate(parseYmd(t.created))}',
                  style: const TextStyle(fontSize: 10, color: Palette.muted)),
            ),
          IconButton(
            tooltip: 'Set due date',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.calendar_today_outlined, size: 14, color: t.dueDate != null ? Palette.accent : Palette.muted),
            onPressed: () => _pickDueDate(context),
          ),
          IconButton(
            tooltip: 'Delete task',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 16, color: Palette.muted),
            onPressed: () => state.deleteTask(t),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDueDate(BuildContext context) async {
    final d = await showDatePicker(
      context: context,
      initialDate: task.dueDate != null ? DateTime.parse(task.dueDate!) : DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (d == null) return;
    task.dueDate = ymd(d);
    await state.store.saveTasks(state.tasks);
    state.notifyListeners();
  }

  static String _fmtDue(String yyyymmdd) {
    const mo = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    final parts = yyyymmdd.split('-');
    if (parts.length != 3) return yyyymmdd;
    return '${int.tryParse(parts[2]) ?? parts[2]} ${mo[(int.tryParse(parts[1]) ?? 1) - 1]}';
  }
}

// ------------------------------------------------------------------ quick stats

class _QuickStats extends StatelessWidget {
  const _QuickStats({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final due = state.dueCards.length;
    final today = state.todayKey;
    final kcalToday = state.foodLog
        .where((e) => e.date == today)
        .fold(0.0, (s, e) => s + e.total)
        .round();
    final lastWeight = state.weightEntries.isNotEmpty ? state.weightEntries.last.kg : null;

    if (due == 0 && kcalToday == 0 && lastWeight == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          if (due > 0)
            _StatChip(
              icon: Icons.style_outlined,
              label: '$due card${due == 1 ? '' : 's'} due',
              color: Palette.accent,
            ),
          if (kcalToday > 0)
            _StatChip(
              icon: Icons.local_fire_department_outlined,
              label: '$kcalToday kcal today',
              color: Palette.muted,
            ),
          if (lastWeight != null)
            _StatChip(
              icon: Icons.monitor_weight_outlined,
              label: '${lastWeight.toStringAsFixed(1)} kg',
              color: Palette.muted,
            ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ upcoming events

class _UpcomingEvents extends StatelessWidget {
  const _UpcomingEvents({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = todayStart.add(const Duration(days: 1));
    final tomorrow = todayEnd.add(const Duration(days: 1));

    final events = state.calendarEvents
        .where((e) => e.start.isAfter(todayStart.subtract(const Duration(seconds: 1))) && e.start.isBefore(tomorrow))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    if (events.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Today', style: TextStyle(fontSize: 11, letterSpacing: 1.1, fontWeight: FontWeight.w700, color: Palette.muted)),
          const SizedBox(height: 6),
          for (final e in events) _EventRow(event: e),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});
  final CalendarEvent event;

  @override
  Widget build(BuildContext context) {
    final timeStr = event.allDay
        ? 'All day'
        : '${_hm(event.start)}${event.end != null ? ' – ${_hm(event.end!)}' : ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Container(width: 3, height: 32, decoration: BoxDecoration(color: Palette.accent, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500), overflow: TextOverflow.ellipsis),
                Text(timeStr, style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _hm(DateTime d) {
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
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
          style: const TextStyle(fontSize: 11, letterSpacing: 2, color: Palette.muted, fontWeight: FontWeight.w600),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => state.clearOldArchivedTasks(),
              child: const Text('Clear 7d+', style: TextStyle(fontSize: 11, color: Palette.muted)),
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
                  Icon(Icons.check_circle_outline, size: 16, color: Palette.muted.withValues(alpha: 0.5)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      t.title,
                      style: const TextStyle(
                        fontSize: 14,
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
                      child: const Icon(Icons.close, size: 14, color: Palette.muted),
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
  const _WeekStrip({required this.state, required this.viewDate});

  final AppState state;
  final DateTime viewDate;

  @override
  Widget build(BuildContext context) {
    final today = state.today;
    return GlowPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('This week'),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 7; i++) Builder(builder: (_) {
                final monday = today.subtract(Duration(days: today.weekday - 1));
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
  const _DayBar({required this.day, required this.score, required this.isToday, required this.isSelected});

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
            decoration: BoxDecoration(color: Palette.empty, borderRadius: BorderRadius.circular(6)),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              width: 26,
              height: 64 * score,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(6),
                boxShadow: score > 0 ? [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 8)] : const [],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(_days[day.weekday - 1].substring(0, 1),
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: (isToday || isSelected) ? FontWeight.w800 : FontWeight.w400,
                  color: isSelected && !isToday ? Palette.accent.withValues(alpha: 0.6)
                       : isToday ? Palette.accent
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
    const red = Palette.accent;
    return GlowPanel(
      glow: red,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Next gym session'),
          if (plan.lastDate == null)
            const Text('Log a session with weights to get targets.', style: TextStyle(color: Palette.muted))
          else ...[
            Text(
              'Last: ${prettyDate(plan.lastDate!)}'
              '${plan.daysSince == 0 ? ' (today)' : plan.daysSince == 1 ? ' (yesterday)' : ' (${plan.daysSince} days ago)'}',
              style: const TextStyle(fontSize: 12, color: Palette.muted),
            ),
            const SizedBox(height: 12),
            for (final t in plan.targets)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(t.name, style: const TextStyle(fontSize: 13))),
                    Text(t.target, style: const TextStyle(fontSize: 13, color: red, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            const Text('Add 5 lbs once every set hits 10 reps; otherwise repeat the weight.',
                style: TextStyle(fontSize: 11, color: Palette.muted)),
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
    return GlowPanel(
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

  bool get _running  => s.studyTimerRunning;
  int  get _seconds  => s.studyTimerSeconds;
  bool get _countdown => s.studyTimerCountdown;
  int  get _target    => s.studyCountdownMinutes;

  int get _displaySeconds {
    if (!_countdown) return _seconds;
    final remaining = _target * 60 - _seconds;
    return remaining.clamp(0, _target * 60);
  }

  String get _fmt {
    final total = _displaySeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final sec = total % 60;
    if (h > 0) return '${h.toString().padLeft(2,'0')}:${m.toString().padLeft(2,'0')}:${sec.toString().padLeft(2,'0')}';
    return '${m.toString().padLeft(2,'0')}:${sec.toString().padLeft(2,'0')}';
  }

  double get _progress {
    if (!_countdown || _target == 0) return 0;
    return (_seconds / (_target * 60)).clamp(0.0, 1.0);
  }

  Future<void> _stopAndSave() async {
    await s.saveStudySession();
    if (mounted && _seconds ~/ 60 > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved ${_seconds ~/ 60} min study session')),
      );
    }
  }

  // ---- quick stats from sessions list ----
  String _weekTotal() {
    final cutoff = DateTime.now().toUtc().subtract(const Duration(days: 7));
    final mins = s.studySessions
        .where((e) => e.start.isAfter(cutoff))
        .fold(0, (sum, e) => sum + e.minutes);
    if (mins == 0) return '0 min';
    if (mins < 60) return '$mins min';
    return '${mins ~/ 60}h ${mins % 60}m';
  }

  @override
  Widget build(BuildContext context) {
    final accentOrMuted = _running ? Palette.accent : Palette.text;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const SectionTitle('Study'),
        const Spacer(),
        // mode toggle
        _ModeToggle(
          countdown: _countdown,
          onChanged: (v) => s.setStudyCountdownMode(v),
        ),
        const SizedBox(width: 8),
        // stats button
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => showDialog(context: context, builder: (_) => _StudyStatsDialog(state: s)),
            child: const Tooltip(
              message: 'All sessions',
              child: Icon(Icons.bar_chart, size: 18, color: Palette.muted),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      // countdown target picker (only when countdown mode and not running)
      if (_countdown && !_running) ...[
        Row(children: [
          const Text('Target', style: TextStyle(fontSize: 12, color: Palette.muted)),
          const SizedBox(width: 8),
          _CountBtn(icon: Icons.remove, onTap: () { s.setStudyCountdownMinutes(_target - 5); }),
          const SizedBox(width: 6),
          SizedBox(
            width: 42,
            child: Text('${_target}m', textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          _CountBtn(icon: Icons.add, onTap: () { s.setStudyCountdownMinutes(_target + 5); }),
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
          Text(_fmt, style: TextStyle(
            fontSize: 36,
            fontWeight: FontWeight.w700,
            fontFamily: 'monospace',
            color: accentOrMuted,
            letterSpacing: 1,
          )),
          const Spacer(),
          if (!_running)
            _TimerBtn(Icons.play_arrow, _seconds > 0 ? 'Resume' : 'Start', Palette.accent, s.startStudyTimer)
          else
            _TimerBtn(Icons.pause, 'Pause', Palette.muted, s.pauseStudyTimer),
          if (_seconds > 0) ...[
            const SizedBox(width: 8),
            _TimerBtn(Icons.stop, 'Stop & save', Palette.muted, _stopAndSave),
          ],
        ]),
      ]),
      const SizedBox(height: 6),
      // quick stat row
      Row(children: [
        Text(
          '${s.studySessions.length} session${s.studySessions.length == 1 ? '' : 's'} · ${_weekTotal()} this week',
          style: const TextStyle(fontSize: 11, color: Palette.muted),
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
          color: active ? Palette.accent.withValues(alpha: 0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(label, style: TextStyle(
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
        width: 24, height: 24,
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
          width: 36, height: 36,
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

  String _fmtDuration(int mins) {
    if (mins == 0) return '0 min';
    if (mins < 60) return '$mins min';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  int _sumMins(Iterable<StudySession> sessions) =>
      sessions.fold(0, (s, e) => s + e.minutes);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().toUtc();
    final todayStr = ymd(now);
    final weekAgo  = now.subtract(const Duration(days: 7));
    final monthAgo = now.subtract(const Duration(days: 30));

    final todayMins  = _sumMins(state.studySessions.where((e) => ymd(e.start) == todayStr));
    final weekMins   = _sumMins(state.studySessions.where((e) => e.start.isAfter(weekAgo)));
    final monthMins  = _sumMins(state.studySessions.where((e) => e.start.isAfter(monthAgo)));
    final totalMins  = _sumMins(state.studySessions);

    return Dialog(
      backgroundColor: Palette.panelHi,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: SizedBox(
        width: 480,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          // header
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
            child: Row(children: [
              const Text('Study sessions', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 18, color: Palette.muted),
                onPressed: () => Navigator.pop(context),
              ),
            ]),
          ),
          // summary row
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
            child: Row(children: [
              _StatTile('Today',    _fmtDuration(todayMins)),
              _StatTile('7 days',   _fmtDuration(weekMins)),
              _StatTile('30 days',  _fmtDuration(monthMins)),
              _StatTile('All time', _fmtDuration(totalMins)),
            ]),
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: Palette.line),
          // session list
          if (state.studySessions.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No sessions yet. Start the timer and stop it to save one.',
                  style: TextStyle(color: Palette.muted, fontSize: 13)),
            )
          else
            SizedBox(
              height: 320,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                itemCount: state.studySessions.length,
                itemBuilder: (context, i) {
                  final session = state.studySessions[i];
                  final local   = session.start.toLocal();
                  final dateStr = ymd(session.start);
                  final diff    = DateTime(now.year, now.month, now.day)
                      .difference(DateTime(local.year, local.month, local.day)).inDays;
                  final dayLabel = diff == 0 ? 'Today' : diff == 1 ? 'Yesterday' : dateStr;
                  final timeStr  = '${local.hour.toString().padLeft(2,'0')}:${local.minute.toString().padLeft(2,'0')}';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      SizedBox(
                        width: 90,
                        child: Text(dayLabel, style: const TextStyle(fontSize: 13, color: Palette.muted)),
                      ),
                      SizedBox(
                        width: 50,
                        child: Text(timeStr, style: const TextStyle(fontSize: 13, fontFamily: 'monospace')),
                      ),
                      Text(_fmtDuration(session.minutes),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ]),
                  );
                },
              ),
            ),
        ]),
      ),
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
      Text(label, style: const TextStyle(fontSize: 11, color: Palette.muted)),
      const SizedBox(height: 2),
      Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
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
  HabitKind kind = HabitKind.check;

  @override
  void dispose() {
    name.dispose();
    emoji.dispose();
    goal.dispose();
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
                    controller: emoji,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 22),
                    decoration: const InputDecoration(labelText: 'Emoji'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: name,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Name',
                      errorText: taken ? 'You already have a habit with this name' : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SegmentedButton<HabitKind>(
              segments: const [
                ButtonSegment(value: HabitKind.check, label: Text('Tick'), icon: Icon(Icons.check)),
                ButtonSegment(value: HabitKind.count, label: Text('Count'), icon: Icon(Icons.tag)),
                ButtonSegment(value: HabitKind.time, label: Text('Minutes'), icon: Icon(Icons.timer_outlined)),
              ],
              selected: {kind},
              onSelectionChanged: (v) => setState(() => kind = v.first),
            ),
            if (kind != HabitKind.check) ...[
              const SizedBox(height: 12),
              TextField(
                controller: goal,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: kind == HabitKind.time ? 'Daily goal (minutes)' : 'Daily goal'),
              ),
            ],
            const SizedBox(height: 18),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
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
                  );
                  if (context.mounted) Navigator.pop(context);
                },
          child: const Text('Add'),
        ),
      ],
    );
  }
}
