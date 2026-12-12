import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/goals.dart';
import 'theme.dart';

// Goals: on the Habits page (GoalsSection) and on Today (TodayGoalsCard).
// Tracked goals fill in from habits, workouts, study, cards, liyals profit or
// body weight (core/goals.dart); "By hand" goals are counted up here.

const _good = Color(0xFF72B584);

String _fmtDate(DateTime d) => '${d.day} ${months[d.month - 1]} ${d.year}';

String _amount(GoalProgress p, double v) {
  if (p.money) return '£${v == v.roundToDouble() ? v.round() : v.toStringAsFixed(2)}';
  return fmtNum(v);
}

/// "2 / 3 workouts this week", "£120 / £500", "78.4 kg, aiming for 75 kg".
String goalLine(Goal g, GoalProgress p) {
  final t = g.target;
  final unit = p.unit.isEmpty ? '' : ' ${p.unit}';
  if (g.track == 'weight') {
    return t == null ? '${fmtNum(p.value)} kg' : '${fmtNum(p.value)} kg, aiming for ${fmtNum(t)} kg';
  }
  final now = t == null ? '${_amount(p, p.value)}$unit' : '${_amount(p, p.value)} / ${_amount(p, t)}$unit';
  return p.periodLabel.isEmpty ? now : '$now ${p.periodLabel}';
}

/// "Hit 4 of 6 weeks" for periodic goals.
String? goalHistory(Goal g, GoalProgress p) {
  if (p.of == null) return null;
  final what = g.period == 'week' ? (p.of == 1 ? 'week' : 'weeks') : (p.of == 1 ? 'month' : 'months');
  return 'hit ${p.hit} of ${p.of} $what';
}

(String, Color)? _due(Goal g) {
  final du = g.daysUntil;
  if (g.dueDate == null || du == null) return null;
  if (du < 0) return ('Overdue', Palette.warn);
  if (du == 0) return ('Due today', Palette.warn);
  if (du <= 7) return ('$du days left', Palette.warn);
  return (g.period == 'all' ? 'Due ${_fmtDate(g.dueDate!)}' : 'Until ${_fmtDate(g.dueDate!)}', Palette.muted);
}

/// Active goals, soonest deadline first.
List<Goal> sortedGoals(List<Goal> goals) => goals.where((g) => !g.done).toList()
  ..sort((a, b) {
    final ad = a.daysUntil, bd = b.daysUntil;
    if (ad != null && bd != null) return ad.compareTo(bd);
    if (ad != null) return -1;
    if (bd != null) return 1;
    return a.createdAt.compareTo(b.createdAt);
  });

// ── editor ──────────────────────────────────────────────────────────────────

Future<void> showGoalEditor(BuildContext context, AppState state, {Goal? goal}) async {
  final g = goal;
  final title = TextEditingController(text: g?.title ?? '');
  final target = TextEditingController(text: g?.target == null ? '' : fmtNum(g!.target!));
  final current = TextEditingController(text: g == null || g.current == 0 ? '' : fmtNum(g.current));
  final metric = TextEditingController(text: g?.metric ?? '');
  var track = g?.track ?? 'manual';
  final habits = state.activeHabits;
  var habit = g?.habit ?? (habits.isEmpty ? null : habits.first.name);
  var byAmount = g?.byAmount ?? false;
  var period = g?.period ?? 'all';
  DateTime? due = g?.dueDate;
  String? error;

  InputDecoration deco(String label) => InputDecoration(labelText: label, isDense: true);
  Widget field(TextEditingController c, String label, {bool number = false, bool autofocus = false}) => TextField(
        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
        controller: c,
        autofocus: autofocus,
        decoration: deco(label),
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      );

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final h = habits.where((x) => x.name == habit).firstOrNull;
      final hasAmount = h != null && h.unit.isNotEmpty;
      final periodic = track != 'manual' && track != 'weight';
      final targetLabel = switch (track) {
        'profit' => 'Target £',
        'weight' => 'Target kg',
        'study' => 'Target hours',
        _ => 'Target',
      };
      return AlertDialog(
        title: Text(g == null ? 'New goal' : 'Edit goal'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            field(title, 'Title', autofocus: g == null),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: track,
              decoration: deco('Progress from'),
              items: [
                for (final t in goalTracks)
                  if (t != 'habit' || habits.isNotEmpty) DropdownMenuItem(value: t, child: Text(goalTrackNames[t]!)),
              ],
              onChanged: (v) => setS(() {
                track = v ?? 'manual';
                if (track == 'manual' || track == 'weight') period = 'all';
              }),
            ),
            if (track == 'habit') ...[
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: habit,
                    decoration: deco('Habit'),
                    items: [for (final x in habits) DropdownMenuItem(value: x.name, child: Text(x.name))],
                    onChanged: (v) => setS(() => habit = v),
                  ),
                ),
                if (hasAmount) ...[
                  const SizedBox(width: 12),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: [
                      const ButtonSegment(value: false, label: Text('Days')),
                      ButtonSegment(value: true, label: Text(h.unit)),
                    ],
                    selected: {byAmount},
                    onSelectionChanged: (v) => setS(() => byAmount = v.first),
                  ),
                ],
              ]),
            ],
            if (periodic) ...[
              const SizedBox(height: 14),
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: [for (final p in goalPeriods) ButtonSegment(value: p, label: Text(goalPeriodNames[p]!))],
                selected: {period},
                onSelectionChanged: (v) => setS(() => period = v.first),
              ),
            ],
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: field(target, targetLabel, number: true)),
              if (track == 'manual') ...[
                const SizedBox(width: 12),
                Expanded(child: field(metric, 'Unit')),
                const SizedBox(width: 12),
                Expanded(child: field(current, 'Done so far', number: true)),
              ],
            ]),
            const SizedBox(height: 14),
            Row(children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today, size: 15),
                label: Text(due != null ? _fmtDate(due!) : 'No deadline'),
                onPressed: () async {
                  final p = await showDatePicker(
                    context: ctx,
                    initialDate: due ?? DateTime.now().add(const Duration(days: 30)),
                    firstDate: DateTime.now().subtract(const Duration(days: 365)),
                    lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                  );
                  if (p != null) setS(() => due = p);
                },
              ),
              if (due != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => setS(() => due = null),
                  child: const Text('Clear', style: TextStyle(color: Palette.muted)),
                ),
              ],
            ]),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(error!, style: const TextStyle(fontSize: 12, color: Palette.warn)),
            ],
          ]),
        ),
        actions: [
          if (g != null) ...[
            TextButton(
              onPressed: () { state.deleteGoal(g.id); Navigator.pop(ctx); },
              child: const Text('Delete', style: TextStyle(color: Palette.warn)),
            ),
          ],
          TextButton(onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Palette.muted))),
          FilledButton(
            onPressed: () {
              final t = title.text.trim();
              final tg = double.tryParse(target.text.trim());
              if (t.isEmpty) return setS(() => error = 'The goal needs a title.');
              if (track != 'manual' && tg == null) return setS(() => error = 'Enter a target.');
              if (track == 'weight' && state.latestKg == null && g?.startKg == null) {
                return setS(() => error = 'Log your weight on the Exercise page first.');
              }
              final m = metric.text.trim();
              final out = Goal(
                id: g?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                title: t,
                dueDate: due,
                metric: track == 'manual' && m.isNotEmpty ? m : null,
                target: tg,
                current: track == 'manual' ? (double.tryParse(current.text.trim()) ?? 0) : 0,
                done: g?.done ?? false,
                createdAt: g?.createdAt ?? DateTime.now(),
                track: track,
                habit: track == 'habit' ? habit : null,
                byAmount: track == 'habit' && hasAmount && byAmount,
                period: track == 'manual' || track == 'weight' ? 'all' : period,
                startKg: track == 'weight' ? (g?.track == 'weight' ? g?.startKg : null) ?? state.latestKg : null,
              );
              g == null ? state.addGoal(out) : state.updateGoal(out);
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      );
    }),
  );
  disposeAfterClose([title, target, current, metric]);
}

// ── one goal ────────────────────────────────────────────────────────────────

class _Bar extends StatelessWidget {
  const _Bar(this.f);
  final double f;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: f,
          minHeight: 4,
          backgroundColor: Palette.line,
          valueColor: AlwaysStoppedAnimation<Color>(f >= 1 ? _good : Palette.accent),
        ),
      );
}

class GoalRow extends StatelessWidget {
  const GoalRow({super.key, required this.goal, required this.state});
  final Goal goal;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final g = goal;
    final p = state.goalProgressOf(g);
    final due = _due(g);
    final hist = goalHistory(g, p);
    final line = [
      if (g.target != null || g.tracked) goalLine(g, p),
      if (hist != null) hist,
    ].join('  ·  ');
    return HoverBuilder(builder: (context, hover) => GestureDetector(
      onTap: () => showGoalEditor(context, state, goal: g),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            GestureDetector(
              onTap: () => state.updateGoal(g.copyWith(done: !g.done)),
              child: Container(
                width: 20, height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: g.done ? Palette.accent.withValues(alpha: 0.2) : Colors.transparent,
                  border: Border.all(color: g.done ? Palette.accent : Palette.muted, width: 1.5),
                ),
                child: g.done ? const Icon(Icons.check, size: 12, color: Palette.accent) : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(g.title,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: g.done ? Palette.muted : Palette.text,
                            decoration: g.done ? TextDecoration.lineThrough : null)),
                  ),
                  if (due != null && !g.done) Text(due.$1, style: TextStyle(fontSize: 11, color: due.$2)),
                ]),
                if (line.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(line, style: const TextStyle(fontSize: 11, color: Palette.muted)),
                ],
                if (g.target != null && !g.done) ...[
                  const SizedBox(height: 6),
                  _Bar(p.fraction),
                ],
              ]),
            ),
            if (!g.tracked && g.target != null && !g.done) ...[
              const SizedBox(width: 10),
              Opacity(
                opacity: hover ? 1 : 0.6,
                child: IconButton(
                  tooltip: 'Add one',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add, size: 16, color: Palette.accent),
                  onPressed: () => state.updateGoal(g.copyWith(current: g.current + 1)),
                ),
              ),
            ],
          ]),
        ),
      ),
    ));
  }
}

// ── Habits page ─────────────────────────────────────────────────────────────

class GoalsSection extends StatelessWidget {
  const GoalsSection({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final active = sortedGoals(state.goals);
    final done = state.goals.where((g) => g.done).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle('Goals', trailing: TextButton.icon(
        onPressed: () => showGoalEditor(context, state),
        icon: const Icon(Icons.add, size: 16),
        label: const Text('New goal'),
      )),
      if (active.isNotEmpty)
        GlowPanel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            for (var i = 0; i < active.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: Palette.line),
              GoalRow(goal: active[i], state: state),
            ],
          ]),
        ),
      if (done.isNotEmpty) ...[
        const SizedBox(height: 8),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            iconColor: Palette.muted,
            collapsedIconColor: Palette.muted,
            title: Text('COMPLETED  ·  ${done.length}', style: Txt.label),
            children: [for (final g in done) GoalRow(goal: g, state: state)],
          ),
        ),
      ],
    ]);
  }
}

// ── Today ───────────────────────────────────────────────────────────────────

/// Goals with a target, on Today. Hidden when there are none.
class TodayGoalsCard extends StatelessWidget {
  const TodayGoalsCard({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final gs = sortedGoals(state.goals).where((g) => g.target != null).take(5).toList();
    if (gs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: GlowPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SectionTitle('Goals'),
          for (var i = 0; i < gs.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _TodayGoal(goal: gs[i], state: state),
          ],
        ]),
      ),
    );
  }
}

class _TodayGoal extends StatelessWidget {
  const _TodayGoal({required this.goal, required this.state});
  final Goal goal;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p = state.goalProgressOf(goal);
    return GestureDetector(
      onTap: () => showGoalEditor(context, state, goal: goal),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: WordText(goal.title, maxLines: 1,
                  style: const TextStyle(fontSize: 13, color: Palette.text)),
            ),
            const SizedBox(width: 8),
            Text(goalLine(goal, p), style: TextStyle(fontSize: 11, color: p.reached ? _good : Palette.muted)),
          ]),
          const SizedBox(height: 5),
          _Bar(p.fraction),
        ]),
      ),
    );
  }
}
