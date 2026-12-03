import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/goals.dart';
import '../core/habit_stats.dart';
import '../core/models.dart';
import 'charts.dart';
import 'theme.dart';

class HabitsPage extends StatelessWidget {
  const HabitsPage({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final active = state.activeHabits.toList()
      ..sort((a, b) {
        final ad = goalHit(a, state.entryToday(a)) ? 0 : 1;
        final bd = goalHit(b, state.entryToday(b)) ? 0 : 1;
        if (ad != bd) return ad.compareTo(bd);
        final s = currentStreak(b, state.today).compareTo(currentStreak(a, state.today));
        return s != 0 ? s : a.name.compareTo(b.name);
      });
    final archived = state.archivedHabits;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _Overview(state: state),
        const SizedBox(height: 20),
        SectionTitle('Active  ·  ${active.length}'),
        Wrap(spacing: 12, runSpacing: 10, children: [for (final h in active) HabitCard(habit: h, state: state)]),
        const SizedBox(height: 32),
        _GoalsSection(state: state),
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 32),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              iconColor: Palette.muted,
              collapsedIconColor: Palette.muted,
              title: Text('ARCHIVED  ·  ${archived.length}',
                  style: const TextStyle(fontSize: 12, letterSpacing: 2, color: Palette.muted, fontWeight: FontWeight.w600)),
              subtitle: const Text('Not logged for 3+ weeks, or archived by you. History is kept.',
                  style: TextStyle(fontSize: 11, color: Palette.muted)),
              children: [
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [for (final h in archived) HabitCard(habit: h, state: state, dim: true)],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Today's checklist across active habits.
class _Overview extends StatelessWidget {
  const _Overview({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final today = state.today;
    final active = state.activeHabits.where((h) => !h.quit && h.kind != HabitKind.measure).toList();
    final yesterday = today.subtract(const Duration(days: 1));
    final doneY = active.where((h) => doneOn(h, yesterday)).length;
    final best = active.isEmpty
        ? null
        : active.reduce((a, b) => currentStreak(a, today) >= currentStreak(b, today) ? a : b);
    return GlowPanel(
      child: Row(
        children: [
          Stat('${state.habits.length}', 'HABITS TRACKED'),
          const SizedBox(width: 40),
          Stat('$doneY / ${active.length}', 'DONE YESTERDAY', color: Palette.accent),
          const SizedBox(width: 40),
          if (best != null) Stat('${currentStreak(best, today)}d', 'LONGEST LIVE STREAK · ${best.name.trim()}'),
          const Spacer(),
          Text(
            'Data since ${_firstDate()}',
            style: const TextStyle(color: Palette.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  String _firstDate() {
    final firsts = state.habits.values.map((h) => h.firstDate).whereType<String>().toList()..sort();
    return firsts.isEmpty ? '-' : prettyDate(parseYmd(firsts.first));
  }
}

class HabitCard extends StatelessWidget {
  const HabitCard({super.key, required this.habit, required this.state, this.dim = false});

  final Habit habit;
  final AppState state;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final today = state.today;
    final color = habitTone(habit);
    final cur = currentStreak(habit, today);
    return Opacity(
      opacity: dim ? 0.6 : 1,
      child: GlowPanel(
        width: 240,
        padding: const EdgeInsets.all(12),
        glow: color,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => HabitDetailPage(habit: habit, state: state)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(habit.emoji, style: const TextStyle(fontSize: 18)),
                const SizedBox(width: 8),
                Expanded(
                  child: WordText(habit.name.trim(),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Palette.text)),
                ),
                Text('${cur}d', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color)),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              'best ${bestStreak(habit)}d  ·  30d ${(completionRate(habit, today, 30) * 100).round()}%'
              '${habit.quit ? '  ·  quit' : ''}',
              style: const TextStyle(fontSize: 10, color: Palette.muted),
            ),
            const SizedBox(height: 8),
            Heatmap(
              start: today.subtract(const Duration(days: 7 * 10)),
              end: today,
              color: color,
              cell: 8,
              gap: 2,
              showMonths: false,
              intensity: (d) => dayIntensityOn(habit, ymd(d)),
              tooltip: (d) => habitTip(habit, d),
            ),
          ],
        ),
      ),
    );
  }
}

/// Edit a habit's name, emoji and daily goal (goal only for habits that have an amount).
Future<void> showEditHabitDialog(BuildContext context, AppState state, Habit h) async {
  final name = TextEditingController(text: h.name.trim());
  final emoji = TextEditingController(text: h.emoji);
  // Every habit except quit ones has a daily goal: 1 is a simple tick, more makes
  // it a count (e.g. post 2 items a day).
  final hasGoal = !h.quit;
  final unitCtrl = TextEditingController(text: h.unit);
  final goal = TextEditingController(text: fmtNum(h.goal ?? 1));
  // Parts (sub-habits): the habit is done when all are ticked.
  final parts = [for (final p in h.parts) TextEditingController(text: p)];
  bool hasParts() => parts.any((c) => c.text.trim().isNotEmpty);
  final today = state.todayKey;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        Future<void> save() async {
          final g = double.tryParse(goal.text.trim());
          if (hasGoal && !hasParts() && (g == null || g <= 0)) return setS(() => error = 'Enter a goal above 0.');
          final ok = await state.editHabit(h,
              name: name.text, emoji: emoji.text,
              goal: hasParts() ? null : g, unit: hasGoal && !hasParts() ? unitCtrl.text : null,
              parts: [for (final c in parts) c.text]);
          if (!ok) return setS(() => error = 'That name is empty or already used.');
          if (ctx.mounted) Navigator.pop(ctx);
        }
        return AlertDialog(
          backgroundColor: Palette.panelHi,
          title: const Text('Edit habit'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                SizedBox(
                  width: 56,
                  child: TextField(controller: emoji, textAlign: TextAlign.center,
                      decoration: const InputDecoration(hintText: 'Icon', isDense: true)),
                ),
                const SizedBox(width: 12),
                Expanded(child: TextField(controller: name, autofocus: true,
                    decoration: const InputDecoration(labelText: 'Name', isDense: true))),
              ]),
              if (hasGoal && !hasParts()) ...[
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: goal,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setS(() {}),
                      onSubmitted: (_) => save(),
                      decoration: const InputDecoration(
                          labelText: 'Daily goal', helperText: '1 = a simple tick', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: unitCtrl,
                      onChanged: (_) => setS(() {}),
                      onSubmitted: (_) => save(),
                      decoration: const InputDecoration(
                          labelText: 'Unit', hintText: 'items, min', helperText: 'optional', isDense: true),
                    ),
                  ),
                ]),
                Builder(builder: (_) {
                  final g = double.tryParse(goal.text.trim());
                  final u = unitCtrl.text.trim();
                  final changed = (g != null && g != h.goal) || u != h.unit;
                  final before = h.changedOn == today && h.history.isNotEmpty ? h.history.last : null;
                  final oldUnit = before?.unit ?? h.unit, oldGoal = before?.goal ?? h.goal;
                  if (!changed) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      'Applies from today. Earlier days stay as they were logged'
                      '${oldGoal == null ? '' : ', against ${fmtNum(oldGoal)}${oldUnit.isEmpty ? '' : ' $oldUnit'}'}.',
                      style: const TextStyle(fontSize: 12, color: Palette.muted, height: 1.4),
                    ),
                  );
                }),
              ],
              if (!h.quit) ...[
                const SizedBox(height: 18),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('PARTS', style: TextStyle(fontSize: 11, color: Palette.muted, letterSpacing: 0.8, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 4),
                Align(alignment: Alignment.centerLeft, child: Text(
                  textAlign: TextAlign.left,
                  hasParts()
                      ? 'Done when all ${parts.where((c) => c.text.trim().isNotEmpty).length} are ticked. Each is ticked on its own.'
                      : 'Optional. Split this habit into things you tick separately, e.g. Vitamin D3 and Fish oil.',
                  style: const TextStyle(fontSize: 12, color: Palette.muted, height: 1.4),
                )),
                const SizedBox(height: 8),
                for (final c in parts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          controller: c,
                          onChanged: (_) => setS(() {}),
                          decoration: const InputDecoration(hintText: 'Part', isDense: true),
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
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setS(() => parts.add(TextEditingController())),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add part'),
                  ),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
              ],
            ])),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: save, child: const Text('Save')),
          ],
        );
      },
    ),
  );
  name.dispose(); emoji.dispose(); goal.dispose(); unitCtrl.dispose();
  for (final c in parts) {
    c.dispose();
  }
}

class HabitDetailPage extends StatefulWidget {
  const HabitDetailPage({super.key, required this.habit, required this.state});

  final Habit habit;
  final AppState state;

  @override
  State<HabitDetailPage> createState() => _HabitDetailPageState();
}

class _HabitDetailPageState extends State<HabitDetailPage> {
  late int year = widget.state.today.year;

  @override
  Widget build(BuildContext context) {
    final h = widget.habit;
    final today = widget.state.today;
    final color = habitTone(h);
    final firstYear = h.firstDate == null ? today.year : parseYmd(h.firstDate!).year;
    final memos = h.entries.entries.where((e) => e.value.memo.isNotEmpty).toList().reversed.take(20).toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.bg,
        title: Text('${h.emoji}  ${h.name.trim()}'),
        actions: [
          if (widget.state.isArchived(h))
            TextButton.icon(
              icon: const Icon(Icons.unarchive_outlined, size: 18),
              label: const Text('Restore to active'),
              onPressed: () async {
                await widget.state.unarchive(h);
                if (mounted) setState(() {});
              },
            )
          else
            TextButton.icon(
              icon: const Icon(Icons.archive_outlined, size: 18),
              label: const Text('Archive'),
              onPressed: () async {
                await widget.state.archive(h);
                if (mounted) setState(() {});
              },
            ),
          TextButton.icon(
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit'),
            onPressed: () async {
              await showEditHabitDialog(context, widget.state, h);
              if (mounted) setState(() {});
            },
          ),
          IconButton(
            tooltip: 'Delete habit',
            icon: const Icon(Icons.delete_outline, color: Palette.muted),
            onPressed: () => _confirmDelete(context, h),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          GlowPanel(
            glow: color,
            child: Wrap(
              spacing: 40,
              runSpacing: 16,
              children: [
                Stat('${currentStreak(h, today)}d', 'CURRENT STREAK', color: color),
                Stat('${bestStreak(h)}d', 'BEST STREAK'),
                Stat('${totalDoneDays(h)}', 'DAYS DONE'),
                Stat('${(completionRate(h, today, 30) * 100).round()}%', 'LAST 30 DAYS'),
                Stat('${(completionRate(h, today, 90) * 100).round()}%', 'LAST 90 DAYS'),
                if (h.goal != null && h.kind != HabitKind.check && h.kind != HabitKind.measure)
                  Stat('${fmtNum(h.goal!)}${h.unit.isEmpty ? '' : ' ${h.unit}'}',
                      h.changedOn == null
                          ? 'CURRENT GOAL'
                          : 'GOAL SINCE ${parseYmd(h.changedOn!).day} ${months[parseYmd(h.changedOn!).month - 1].toUpperCase()}'),
              ],
            ),
          ),
          const SizedBox(height: 20),
          GlowPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionTitle(
                  'Calendar',
                  trailing: Wrap(
                    spacing: 6,
                    children: [
                      for (var y = firstYear; y <= today.year; y++)
                        ChoiceChip(
                          label: Text('$y'),
                          selected: y == year,
                          onSelected: (_) => setState(() => year = y),
                        ),
                    ],
                  ),
                ),
                Heatmap(
                  start: DateTime.utc(year, 1, 1),
                  end: year == today.year ? today : DateTime.utc(year, 12, 31),
                  color: color,
                  cell: 14,
                  gap: 3,
                  intensity: (d) => dayIntensityOn(h, ymd(d)),
                  tooltip: (d) => habitTip(h, d),
                ),
              ],
            ),
          ),
          if (h.kind != HabitKind.check && !h.quit) ...[
            const SizedBox(height: 20),
            GlowPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionTitle(h.kind == HabitKind.measure ? 'Logged values · last 120 days' : 'Weekly total · last year'),
                  _valueChart(h, today, color),
                ],
              ),
            ),
          ],
          if (memos.isNotEmpty) ...[
            const SizedBox(height: 20),
            GlowPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle('Notes'),
                  for (final m in memos)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 130,
                            child: Text(prettyDate(parseYmd(m.key)),
                                style: const TextStyle(color: Palette.muted, fontSize: 12)),
                          ),
                          Expanded(child: Text(m.value.memo)),
                        ],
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

  Future<void> _confirmDelete(BuildContext context, Habit h) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Palette.panelHi,
        title: Text('Delete ${h.name.trim()}?'),
        content: const Text('This removes it and its history from the dashboard. '
            'If it still exists in the Habit app, the next import brings it back. Archive keeps the history instead.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await widget.state.deleteHabit(h);
    if (context.mounted) Navigator.of(context).pop();
  }

  Widget _valueChart(Habit h, DateTime today, Color color) {
    if (h.kind == HabitKind.measure) {
      final from = today.subtract(const Duration(days: 120));
      final pts = [
        for (final e in h.entries.entries)
          if (!parseYmd(e.key).isBefore(from) && e.value.value > 0) ChartPoint(parseYmd(e.key), e.value.value),
      ];
      return TimeChart(points: pts, color: color, unit: h.unit);
    }
    // One chart per unit/goal period, newest first, so different units are
    // never added together. Periods that ended over a year ago are left out.
    final yearAgo = today.subtract(const Duration(days: 364));
    final parts = <Widget>[];
    var to = today;
    String? label;
    var unit = h.unit;
    for (var k = h.history.length; k >= 0; k--) {
      final start = k == 0 ? yearAgo : parseYmd(h.history[k - 1].until);
      final from = start.isBefore(yearAgo) ? yearAgo : start;
      if (!to.isBefore(from)) {
        final weeks = weeklyTotals(h, from: from, to: to);
        if (weeks.isNotEmpty || parts.isEmpty) {
          if (label != null) {
            parts.add(Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 6),
              child: Text(label, style: const TextStyle(fontSize: 12, color: Palette.muted)),
            ));
          }
          parts.add(TimeChart(
            points: [for (final w in weeks) ChartPoint(w.key, w.value)],
            color: color,
            style: ChartStyle.bars,
            unit: unit,
          ));
        }
      }
      if (k == 0) break;
      final p = h.history[k - 1];
      to = parseYmd(p.until).subtract(const Duration(days: 1));
      unit = p.unit;
      final d = parseYmd(p.until);
      label = 'Before ${d.day} ${months[d.month - 1]} ${d.year}${p.unit.isEmpty ? '' : ', in ${p.unit}'}';
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: parts);
  }
}

/// Hover text for one day of a habit.
String habitTip(Habit habit, DateTime d) {
  final h = habit.asOf(ymd(d)); // unit and goal as they were that day
  final e = h.entries[ymd(d)];
  final date = prettyDate(d);
  if (e == null) return '$date  ·  nothing logged';
  String body;
  if (h.quit) {
    body = isDone(h, e) ? 'avoided' : '${fmtNum(e.value)} times';
  } else if (h.kind == HabitKind.check) {
    body = isDone(h, e) ? 'done' : 'not done';
  } else {
    final unit = h.unit.isEmpty ? '' : ' ${h.unit}';
    final goal = (h.goal != null && h.kind != HabitKind.measure) ? ' / ${fmtNum(h.goal!)}' : '';
    body = '${fmtNum(e.value)}$goal$unit';
  }
  final memo = e.memo.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
  final short = memo.length > 40 ? '${memo.substring(0, 40)}...' : memo;
  return '$date  ·  $body${short.isEmpty ? '' : '  ·  $short'}';
}

// ── Goals ─────────────────────────────────────────────────────────────────────

class _GoalsSection extends StatelessWidget {
  const _GoalsSection({required this.state});
  final AppState state;

  static const _months = ['Jan','Feb','Mar','Apr','May','Jun',
                           'Jul','Aug','Sep','Oct','Nov','Dec'];

  static String _fmtDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

  Future<void> _showAddDialog(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final metricCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    DateTime? dueDate;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('New goal'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Title', isDense: true,
                      hintText: 'e.g. Run a marathon'),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: metricCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Unit (optional)', isDense: true,
                          hintText: 'books, km, sessions…'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: targetCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Target (optional)', isDense: true,
                          hintText: '12'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 15),
                  label: Text(dueDate != null ? _fmtDate(dueDate!) : 'No deadline'),
                  onPressed: () async {
                    final p = await showDatePicker(
                      context: ctx,
                      initialDate: dueDate ?? DateTime.now().add(const Duration(days: 30)),
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                    );
                    if (p != null) setS(() => dueDate = p);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: Palette.muted))),
            OutlinedButton(
              onPressed: () {
                final t = titleCtrl.text.trim();
                if (t.isEmpty) return;
                final tgt = double.tryParse(targetCtrl.text.trim());
                state.addGoal(Goal(
                  id: DateTime.now().millisecondsSinceEpoch.toString(),
                  title: t,
                  dueDate: dueDate,
                  metric: metricCtrl.text.trim().isEmpty ? null : metricCtrl.text.trim(),
                  target: tgt,
                  current: 0,
                  createdAt: DateTime.now(),
                ));
                Navigator.pop(ctx);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    metricCtrl.dispose();
    targetCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = state.goals.where((g) => !g.done).toList()
      ..sort((a, b) {
        final ad = a.daysUntil, bd = b.daysUntil;
        if (ad != null && bd != null) return ad.compareTo(bd);
        if (ad != null) return -1;
        if (bd != null) return 1;
        return a.createdAt.compareTo(b.createdAt);
      });
    final done = state.goals.where((g) => g.done).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Text('GOALS', style: TextStyle(fontSize: 12, letterSpacing: 2,
            color: Palette.muted, fontWeight: FontWeight.w600)),
        const Spacer(),
        TextButton.icon(
          onPressed: () => _showAddDialog(context),
          icon: const Icon(Icons.add, size: 16),
          label: const Text('Add'),
        ),
      ]),
      const SizedBox(height: 10),
      if (active.isEmpty && done.isEmpty)
        const Text('No goals yet. Add one to track your progress.',
            style: TextStyle(fontSize: 13, color: Palette.muted)),
      for (final g in active) ...[
        _GoalTile(goal: g, state: state),
        const SizedBox(height: 8),
      ],
      if (done.isNotEmpty) ...[
        const SizedBox(height: 8),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            iconColor: Palette.muted,
            collapsedIconColor: Palette.muted,
            title: Text('COMPLETED  ·  ${done.length}',
                style: const TextStyle(fontSize: 11, letterSpacing: 1.5,
                    color: Palette.muted, fontWeight: FontWeight.w600)),
            children: [
              for (final g in done) ...[
                _GoalTile(goal: g, state: state, dim: true),
                const SizedBox(height: 6),
              ],
            ],
          ),
        ),
      ],
    ]);
  }
}

class _GoalTile extends StatelessWidget {
  const _GoalTile({required this.goal, required this.state, this.dim = false});
  final Goal goal;
  final AppState state;
  final bool dim;

  static const _months = ['Jan','Feb','Mar','Apr','May','Jun',
                           'Jul','Aug','Sep','Oct','Nov','Dec'];

  static String _fmtDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

  Future<void> _showEditDialog(BuildContext context) async {
    final titleCtrl = TextEditingController(text: goal.title);
    final metricCtrl = TextEditingController(text: goal.metric ?? '');
    final targetCtrl = TextEditingController(text: goal.target?.toString() ?? '');
    final currentCtrl = TextEditingController(text: goal.current > 0 ? goal.current.toString() : '');
    DateTime? dueDate = goal.dueDate;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Edit goal'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: titleCtrl, autofocus: true,
                  decoration: const InputDecoration(labelText: 'Title', isDense: true)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextField(controller: metricCtrl,
                    decoration: const InputDecoration(labelText: 'Unit', isDense: true))),
                const SizedBox(width: 12),
                Expanded(child: TextField(controller: targetCtrl,
                    decoration: const InputDecoration(labelText: 'Target', isDense: true),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true))),
              ]),
              const SizedBox(height: 12),
              TextField(controller: currentCtrl,
                  decoration: const InputDecoration(labelText: 'Current progress', isDense: true),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              const SizedBox(height: 14),
              Row(children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 15),
                  label: Text(dueDate != null ? _fmtDate(dueDate!) : 'No deadline'),
                  onPressed: () async {
                    final p = await showDatePicker(
                      context: ctx,
                      initialDate: dueDate ?? DateTime.now().add(const Duration(days: 30)),
                      firstDate: DateTime.now().subtract(const Duration(days: 365)),
                      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                    );
                    if (p != null) setS(() => dueDate = p);
                  },
                ),
                if (dueDate != null) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => setS(() => dueDate = null),
                    child: const Text('Clear', style: TextStyle(color: Palette.muted)),
                  ),
                ],
              ]),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () { state.deleteGoal(goal.id); Navigator.pop(ctx); },
              child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
            ),
            const Spacer(),
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: Palette.muted))),
            OutlinedButton(
              onPressed: () {
                final t = titleCtrl.text.trim();
                if (t.isEmpty) return;
                state.updateGoal(goal.copyWith(
                  title: t,
                  dueDate: dueDate,
                  clearDueDate: dueDate == null,
                  metric: metricCtrl.text.trim().isEmpty ? null : metricCtrl.text.trim(),
                  clearMetric: metricCtrl.text.trim().isEmpty,
                  target: double.tryParse(targetCtrl.text.trim()),
                  clearTarget: targetCtrl.text.trim().isEmpty,
                  current: double.tryParse(currentCtrl.text.trim()) ?? goal.current,
                ));
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose(); metricCtrl.dispose();
    targetCtrl.dispose(); currentCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final du = goal.daysUntil;
    Color dueColor = Palette.muted;
    String dueLabel = '';
    if (goal.dueDate != null) {
      if (du != null && du < 0) { dueLabel = 'Overdue'; dueColor = Colors.redAccent; }
      else if (du == 0) { dueLabel = 'Due today'; dueColor = Colors.orangeAccent; }
      else if (du! <= 7) { dueLabel = 'Due in $du days'; dueColor = Colors.orangeAccent; }
      else { dueLabel = 'Due ${_fmtDate(goal.dueDate!)}'; }
    }

    return GestureDetector(
      onTap: () => _showEditDialog(context),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: goal.done
                ? Palette.line.withValues(alpha: 0.4)
                : Palette.line),
          ),
          child: Row(children: [
            // done toggle
            GestureDetector(
              onTap: () => state.updateGoal(goal.copyWith(done: !goal.done)),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 20, height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: goal.done ? Palette.accent.withValues(alpha: 0.2) : Colors.transparent,
                    border: Border.all(
                        color: goal.done ? Palette.accent : Palette.muted,
                        width: 1.5),
                  ),
                  child: goal.done
                      ? const Icon(Icons.check, size: 12, color: Palette.accent)
                      : null,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(goal.title,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: dim ? Palette.muted : Palette.text,
                        decoration: goal.done ? TextDecoration.lineThrough : null)),
                if (goal.target != null || dueLabel.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    if (dueLabel.isNotEmpty)
                      Text(dueLabel, style: TextStyle(fontSize: 11, color: dueColor)),
                    if (goal.target != null && dueLabel.isNotEmpty)
                      const Text('  ·  ', style: TextStyle(fontSize: 11, color: Palette.muted)),
                    if (goal.target != null)
                      Text(
                        '${_fmtVal(goal.current)} / ${_fmtVal(goal.target!)}${goal.metric != null ? ' ${goal.metric}' : ''}',
                        style: const TextStyle(fontSize: 11, color: Palette.muted),
                      ),
                  ]),
                ],
                if (goal.target != null && !goal.done) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: goal.progress,
                      minHeight: 4,
                      backgroundColor: Palette.line,
                      valueColor: AlwaysStoppedAnimation<Color>(
                          goal.progress >= 1 ? const Color(0xFF72B584) : Palette.accent),
                    ),
                  ),
                ],
              ]),
            ),
            if (goal.target != null && !goal.done) ...[
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () {
                  final inc = goal.target != null && goal.target! > 20 ? 1.0 : 0.5;
                  state.updateGoal(goal.copyWith(
                    current: (goal.current + inc).clamp(0, goal.target! * 2),
                  ));
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Palette.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text('+1', style: TextStyle(fontSize: 12, color: Palette.accent)),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  static String _fmtVal(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);
}
