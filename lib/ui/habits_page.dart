import 'package:flutter/material.dart';

import '../app_state.dart';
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
        final ad = isDone(a, state.entryToday(a)) ? 0 : 1;
        final bd = isDone(b, state.entryToday(b)) ? 0 : 1;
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
                  child: Text(habit.name.trim(),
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
              intensity: (d) => dayIntensity(habit, habit.entries[ymd(d)]),
              tooltip: (d) => habitTip(habit, d),
            ),
          ],
        ),
      ),
    );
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
                  Stat('${fmtNum(h.goal!)}${h.unit.isEmpty ? '' : ' ${h.unit}'}', 'CURRENT GOAL'),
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
                  intensity: (d) => dayIntensity(h, h.entries[ymd(d)]),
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
    final weeks = weeklyTotals(h, from: today.subtract(const Duration(days: 364)));
    return TimeChart(
      points: [for (final w in weeks) ChartPoint(w.key, w.value)],
      color: color,
      style: ChartStyle.bars,
      unit: h.unit,
    );
  }
}

/// Hover text for one day of a habit.
String habitTip(Habit h, DateTime d) {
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
