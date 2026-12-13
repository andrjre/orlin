import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/habit_stats.dart';
import '../core/models.dart';
import 'charts.dart';
import 'goals_ui.dart';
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
        _CardGrid(habits: active, state: state),
        const SizedBox(height: 32),
        GoalsSection(state: state),
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 32),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              iconColor: Palette.muted,
              collapsedIconColor: Palette.muted,
              title: Text('ARCHIVED  ·  ${archived.length}',
                  style: Txt.section),
              children: [
                const SizedBox(height: 8),
                _CardGrid(habits: archived, state: state, dim: true),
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

/// Habit cards in columns that fill the width (no ragged gap on the right).
class _CardGrid extends StatelessWidget {
  const _CardGrid({required this.habits, required this.state, this.dim = false});
  final List<Habit> habits;
  final AppState state;
  final bool dim;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 12.0, minW = 230.0;
        final cols = ((box.maxWidth + gap) / (minW + gap)).floor().clamp(1, 8);
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final h in habits) HabitCard(habit: h, state: state, dim: dim, width: w),
        ]);
      });
}

class HabitCard extends StatelessWidget {
  const HabitCard({super.key, required this.habit, required this.state, this.dim = false, this.width = 240});

  final Habit habit;
  final AppState state;
  final bool dim;
  final double width;

  @override
  Widget build(BuildContext context) {
    final today = state.today;
    final color = habitTone(habit);
    final cur = currentStreak(habit, today);
    return Opacity(
      opacity: dim ? 0.6 : 1,
      child: GlowPanel(
        width: width,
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
                habit.period == HabitPeriod.day
                    ? Text('${cur}d', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color))
                    : Text(periodLabel(habit, today),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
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
  var period = h.period;
  // A habit with an amount (minutes, posts) has a weekly / monthly total;
  // a tick habit (or one with parts) a number of days.
  bool hasAmount() =>
      !hasParts() && (unitCtrl.text.trim().isNotEmpty || (double.tryParse(goal.text.trim()) ?? 1) > 1);
  final target = TextEditingController(
      text: h.period != HabitPeriod.day ? '${h.target}' : hasAmount() ? fmtNum((h.goal ?? 1) * 7) : '3');
  String targetLabel() => hasAmount()
      ? (period == HabitPeriod.week ? 'Per week' : 'Per month')
      : (period == HabitPeriod.week ? 'Times a week' : 'Times a month');
  String? error;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        Future<void> save() async {
          final daily = h.quit || period == HabitPeriod.day;
          final amount = hasAmount();
          var g = double.tryParse(goal.text.trim());
          if (daily && hasGoal && !hasParts() && (g == null || g <= 0)) return setS(() => error = 'Enter a goal above 0.');
          // A number in Unit was meant as the goal ("Post an item" ended up "0 / 1 2").
          if (RegExp(r'^\s*[0-9.,]+\s*$').hasMatch(unitCtrl.text)) {
            return setS(() => error = 'The number goes in Goal; Unit is a word like min or pages.');
          }
          final t = int.tryParse(target.text.trim());
          if (!daily) {
            if (t == null || t < 1) return setS(() => error = 'Enter a number above 0.');
            if (!amount && t > (period == HabitPeriod.week ? 7 : 31)) {
              return setS(() => error = period == HabitPeriod.week ? 'Times a week is 1 to 7.' : 'Times a month is 1 to 31.');
            }
            // The total is the goal of an amount habit; a tick habit is ticked once a day.
            g = amount ? t.toDouble() : 1;
          }
          final ok = await state.editHabit(h,
              name: name.text, emoji: emoji.text,
              goal: hasParts() ? null : g,
              unit: hasGoal && !hasParts() ? (daily || amount ? unitCtrl.text : '') : null,
              parts: [for (final c in parts) c.text],
              period: h.quit ? null : period, target: t);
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
                  child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: emoji, textAlign: TextAlign.center,
                      decoration: const InputDecoration(hintText: 'Icon', isDense: true)),
                ),
                const SizedBox(width: 12),
                Expanded(child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: name, autofocus: true,
                    decoration: const InputDecoration(labelText: 'Name', isDense: true))),
              ]),
              if (!h.quit) ...[
                const SizedBox(height: 14),
                HabitPeriodSwitch(period: period, onPeriod: (p) => setS(() => period = p)),
              ],
              // One number: the daily goal, or the week's / month's days or total.
              if (hasGoal && (period != HabitPeriod.day || !hasParts())) ...[
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: period == HabitPeriod.day
                        ? TextField(
                            key: const ValueKey('goal'),
                            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                            controller: goal,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setS(() {}),
                            onSubmitted: (_) => save(),
                            decoration: const InputDecoration(labelText: 'Goal', isDense: true),
                          )
                        : TextField(
                            key: const ValueKey('target'),
                            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                            controller: target,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            onSubmitted: (_) => save(),
                            decoration: InputDecoration(labelText: targetLabel(), isDense: true),
                          ),
                  ),
                  if (!hasParts()) ...[
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                      controller: unitCtrl,
                      onChanged: (_) => setS(() {}),
                      onSubmitted: (_) => save(),
                      decoration: const InputDecoration(
                          labelText: 'Unit', isDense: true),
                    ),
                  ),
                  ],
                ]),
              ],
              if (!h.quit) ...[
                const SizedBox(height: 18),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('PARTS', style: Txt.label),
                ),
                const SizedBox(height: 8),
                for (final c in parts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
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
  disposeAfterClose([name, emoji, goal, unitCtrl, ...parts]);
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

  static String prettyShort(DateTime d) => '${d.day} ${months[d.month - 1]} ${d.year}';

  Widget _valueChart(Habit h, DateTime today, Color color) {
    if (h.kind == HabitKind.measure) {
      final from = today.subtract(const Duration(days: 120));
      final pts = [
        for (final e in h.entries.entries)
          if (!parseYmd(e.key).isBefore(from) && e.value.value > 0) ChartPoint(parseYmd(e.key), e.value.value),
      ];
      return TimeChart(points: pts, color: color, unit: h.unit);
    }
    // One chart for the year; a second only if the unit changed (units are
    // never added together). Goal changes show as steps in the goal line.
    final yearAgo = weekStart(today).subtract(const Duration(days: 51 * 7));
    final runs = weeklyRuns(h, yearAgo, today);
    final parts = <Widget>[];
    for (final r in runs) {
      if (runs.length > 1) {
        final label = r.unit.isEmpty ? '' : '  ·  ${r.unit}';
        parts.add(Padding(
          padding: EdgeInsets.only(top: parts.isEmpty ? 0 : 18, bottom: 6),
          child: Text('${prettyShort(r.from)} – ${prettyShort(r.to)}$label',
              style: const TextStyle(fontSize: 12, color: Palette.muted)),
        ));
      }
      // Weekly minutes read better as hours.
      var top = 0.0;
      for (final w in r.weeks) {
        top = math.max(top, math.max(w.value, w.goal ?? 0));
      }
      final hours = r.unit == 'min' && top > 120;
      parts.add(WeekBars(
        weeks: r.weeks,
        color: color,
        unit: hours ? 'h' : r.unit,
        scale: hours ? 60 : 1,
      ));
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

/// Day / Week / Month switch for the New habit and Edit habit dialogs.
class HabitPeriodSwitch extends StatelessWidget {
  const HabitPeriodSwitch({super.key, required this.period, required this.onPeriod});

  final HabitPeriod period;
  final ValueChanged<HabitPeriod> onPeriod;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<HabitPeriod>(
          segments: const [
            ButtonSegment(value: HabitPeriod.day, label: Text('Every day')),
            ButtonSegment(value: HabitPeriod.week, label: Text('Weekly')),
            ButtonSegment(value: HabitPeriod.month, label: Text('Monthly')),
          ],
          selected: {period},
          showSelectedIcon: false,
          onSelectionChanged: (v) => onPeriod(v.first),
        ),
      );
}
