import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/habit_stats.dart';
import '../core/models.dart';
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
  final _taskCtl = TextEditingController();
  final _taskFocus = FocusNode();

  @override
  void dispose() {
    _taskCtl.dispose();
    _taskFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final (done, total) = s.todayProgress;
    final complete = total > 0 && done == total;
    final today = s.today;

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
                        Text(_days[today.weekday - 1],
                            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: Palette.text)),
                        Text('${today.day} ${_fullMonths[today.month - 1]}',
                            style: const TextStyle(fontSize: 16, color: Palette.muted, letterSpacing: 0.5)),
                        const SizedBox(height: 10),
                        Text(
                          complete
                              ? 'Everything done. Enjoy it.'
                              : '${total - done} left to tick today',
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
              const SizedBox(height: 28),
              SectionTitle(
                'Habits',
                trailing: TextButton.icon(
                  onPressed: () => setState(() => editing = !editing),
                  icon: Icon(editing ? Icons.check : Icons.tune, size: 16),
                  label: Text(editing ? 'Done' : 'Manage'),
                ),
              ),
              if (editing)
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorder: (o, n) => s.reorderHabits(o, n),
                  children: [
                    for (var i = 0; i < s.todayHabits.length; i++)
                      Padding(
                        key: ValueKey(s.todayHabits[i].name),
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
                            Expanded(child: _HabitTile(habit: s.todayHabits[i], state: s, editing: true)),
                          ],
                        ),
                      ),
                  ],
                )
              else
                LayoutBuilder(builder: (ctx, bc) {
                  final cols = bc.maxWidth >= 440 ? 2 : 1;
                  return Column(children: [
                    for (var i = 0; i < s.todayHabits.length; i += cols)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _HabitTile(key: ValueKey(s.todayHabits[i].name), habit: s.todayHabits[i], state: s, editing: false)),
                            if (cols > 1) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: i + 1 < s.todayHabits.length
                                    ? _HabitTile(key: ValueKey(s.todayHabits[i + 1].name), habit: s.todayHabits[i + 1], state: s, editing: false)
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ]);
                }),
              if (s.todayHabits.isEmpty)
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
                _WeekStrip(state: s),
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
              _WeekStrip(state: s),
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
  const _HabitTile({super.key, required this.habit, required this.state, required this.editing});

  final Habit habit;
  final AppState state;
  final bool editing;

  double get _step {
    if (habit.kind == HabitKind.time) return 15;
    final g = habit.goal ?? 1;
    return g >= 20 ? 10 : 1;
  }

  @override
  Widget build(BuildContext context) {
    final h = habit;
    final color = habitTone(h);
    final e = state.entryToday(h);
    final done = isDone(h, e);
    final value = e?.value ?? 0;
    final streak = currentStreak(h, state.today);
    final hasGoal = h.kind == HabitKind.count || h.kind == HabitKind.time;
    final g = h.goal;
    final progress = (g != null && g > 0) ? (value / g).clamp(0.0, 1.0) : (done ? 1.0 : 0.0);
    final unit = h.kind == HabitKind.time ? ' min' : (h.unit.isEmpty ? '' : ' ${h.unit}');

    final subtitle = switch (h.kind) {
      HabitKind.measure => value > 0 ? '${fmtNum(value)}$unit logged' : 'Tap to log',
      _ when hasGoal => '${fmtNum(value)} / ${fmtNum(h.goal ?? 1)}$unit',
      _ => streak > 0 ? '$streak day streak' : 'Start a streak today',
    };

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: editing ? null : () => _primary(context),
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
                _StepButton(icon: Icons.remove, onTap: () => state.stepToday(h, -_step)),
                _StepButton(icon: Icons.add, onTap: () => state.stepToday(h, _step)),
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
      final v = await _askValue(context, habit, state.entryToday(habit)?.value);
      if (v != null) await state.setToday(habit, v);
      return;
    }
    await state.toggleToday(habit);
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
    final carried = !t.done && t.created != state.todayKey;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.fromLTRB(6, 2, 4, 2),
      decoration: BoxDecoration(
        color: t.done ? Color.lerp(Palette.panel, Palette.accent, 0.08) : Palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.done ? Palette.accent.withValues(alpha: 0.5) : Palette.line),
      ),
      child: Row(
        children: [
          CheckOrb(done: t.done, color: Palette.accent, size: 24, onTap: () => state.toggleTask(t)),
          const SizedBox(width: 6),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 240),
              style: TextStyle(
                fontSize: 15,
                color: t.done ? Palette.muted : Palette.text,
                decoration: t.done ? TextDecoration.lineThrough : TextDecoration.none,
                decorationColor: Palette.muted,
              ),
              child: Text(t.title),
            ),
          ),
          if (carried)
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
            tooltip: 'Delete task',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 16, color: Palette.muted),
            onPressed: () => state.deleteTask(t),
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
  const _WeekStrip({required this.state});

  final AppState state;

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
  const _DayBar({required this.day, required this.score, required this.isToday});

  final DateTime day;
  final double score;
  final bool isToday;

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
                  fontWeight: isToday ? FontWeight.w800 : FontWeight.w400,
                  color: isToday ? Palette.accent : Palette.muted)),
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

class _StudyTimerCard extends StatefulWidget {
  const _StudyTimerCard({required this.state});
  final AppState state;

  @override
  State<_StudyTimerCard> createState() => _StudyTimerCardState();
}

class _StudyTimerCardState extends State<_StudyTimerCard> {
  bool get _running => widget.state.studyTimerRunning;
  int  get _seconds => widget.state.studyTimerSeconds;

  void _start() => widget.state.startStudyTimer();
  void _pause() => widget.state.pauseStudyTimer();

  Future<void> _stop() async {
    widget.state.pauseStudyTimer();
    if (_seconds < 60) { widget.state.resetStudyTimer(); return; }
    final minutes = _seconds ~/ 60;
    final habits = widget.state.activeHabits
        .where((h) => h.kind == HabitKind.time || h.kind == HabitKind.count)
        .toList()..sort((a, b) => a.name.compareTo(b.name));

    if (!mounted) return;
    String? chosen = habits.isNotEmpty ? habits.first.name : null;
    for (final h in habits) {
      final l = h.name.toLowerCase();
      if (l.contains('study') || l.contains('learn') || l.contains('read')) { chosen = h.name; break; }
    }

    final result = await showDialog<String>(
      context: context,
      builder: (_) => _LogTimeDialog(minutes: minutes, habits: habits.map((h) => h.name).toList(), initial: chosen),
    );
    if (result != null && result.isNotEmpty) {
      await widget.state.logStudyTime(result, minutes);
      if (mounted) ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Logged $minutes min to "$result"')));
    }
    widget.state.resetStudyTimer();
  }

  String get _fmt {
    final m = _seconds ~/ 60;
    final s = _seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return GlowPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle('Study timer'),
        const SizedBox(height: 10),
        Row(children: [
          Text(_fmt, style: TextStyle(
            fontSize: 36,
            fontWeight: FontWeight.w700,
            fontFamily: 'monospace',
            color: _running ? Palette.accent : Palette.text,
          )),
          const Spacer(),
          if (!_running)
            _TimerBtn(Icons.play_arrow, 'Start', Palette.accent, _start)
          else
            _TimerBtn(Icons.pause, 'Pause', Palette.muted, _pause),
          if (_seconds > 0) ...[
            const SizedBox(width: 8),
            _TimerBtn(Icons.stop, 'Stop & log', Palette.muted, _stop),
          ],
        ]),
        if (_seconds > 0) ...[
          const SizedBox(height: 8),
          Text('${_seconds ~/ 60} min logged — press stop to save to a habit',
              style: const TextStyle(fontSize: 11, color: Palette.muted)),
        ],
      ]),
    );
  }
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
          width: 40, height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            shape: BoxShape.circle,
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
      ),
    ),
  );
}

class _LogTimeDialog extends StatefulWidget {
  const _LogTimeDialog({required this.minutes, required this.habits, this.initial});
  final int minutes;
  final List<String> habits;
  final String? initial;

  @override
  State<_LogTimeDialog> createState() => _LogTimeDialogState();
}

class _LogTimeDialogState extends State<_LogTimeDialog> {
  late String? _selected;

  @override
  void initState() { super.initState(); _selected = widget.initial ?? (widget.habits.isNotEmpty ? widget.habits.first : null); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Log ${widget.minutes} min'),
    content: SizedBox(
      width: 300,
      child: widget.habits.isEmpty
          ? const Text('No time-based habits found. Add one on the Habits tab.')
          : Column(mainAxisSize: MainAxisSize.min, children: [
              for (final h in widget.habits)
                RadioListTile<String>(
                  dense: true, contentPadding: EdgeInsets.zero,
                  title: Text(h, style: const TextStyle(fontSize: 13)),
                  value: h, groupValue: _selected,
                  onChanged: (v) => setState(() => _selected = v),
                ),
            ]),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Skip')),
      if (widget.habits.isNotEmpty)
        TextButton(onPressed: () => Navigator.pop(context, _selected), child: const Text('Log')),
    ],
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
