import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/calories.dart';
import '../core/habit_stats.dart';
import '../core/models.dart';
import 'theme.dart';

/// The week at a glance (Monday to Sunday): habits, study, cards, workouts,
/// food and money, each against the week before. Opened from Today.
class WeekReview extends StatefulWidget {
  const WeekReview({super.key, required this.state, required this.onBack});
  final AppState state;
  final VoidCallback onBack;

  @override
  State<WeekReview> createState() => _WeekReviewState();
}

class _Week {
  _Week(this.days);
  final List<DateTime> days; // Mon..Sun, UTC midnights
  List<String> get keys => [for (final d in days) ymd(d)];
}

class _WeekReviewState extends State<WeekReview> {
  int _offset = 0; // 0 = this week, -1 = last week ...

  _Week _week(int offset) {
    final t = widget.state.today;
    final mon = t.subtract(Duration(days: t.weekday - 1)).add(Duration(days: 7 * offset));
    return _Week([for (var i = 0; i < 7; i++) mon.add(Duration(days: i))]);
  }

  // ── numbers for one week ──
  /// Each habit has one slot per day so far. Daily habits fill each day's slot
  /// by the share of that day's goal reached (1 of 2 = ½). Weekly habits fill
  /// their slots by the share of the week's target reached (capped), so a
  /// 600-minute target weighs the same as a daily habit. Monthly habits are
  /// left out: a week can't say how a month is going.
  ({double hit, int possible}) _habits(_Week w) {
    final s = widget.state;
    var hit = 0.0, possible = 0;
    final upTo = [for (final d in w.days) if (!d.isAfter(s.today)) ymd(d)];
    for (final h in s.activeHabits) {
      switch (h.period) {
        case HabitPeriod.day:
          for (final k in upTo) {
            possible++;
            hit += completion(h.asOf(k), h.entries[k]);
          }
        case HabitPeriod.week:
          if (upTo.isEmpty) continue;
          possible += upTo.length;
          hit += upTo.length * periodDone(h, upTo) / h.target;
        case HabitPeriod.month:
          break;
      }
    }
    return (hit: hit, possible: possible);
  }

  /// Minutes per day: the Study habit's value (typed or timed).
  List<double> _studyByDay(_Week w) {
    final h = widget.state.habits['Study'];
    return [for (final k in w.keys) h?.entries[k]?.value ?? 0];
  }

  ({int reviews, int correct}) _cards(_Week w) {
    var r = 0, c = 0;
    for (final k in w.keys) {
      final e = widget.state.reviewLog[k];
      if (e == null || e.length < 2) continue;
      c += e[0];
      r += e[1];
    }
    return (reviews: r, correct: c);
  }

  int _workouts(_Week w) {
    final keys = w.keys.toSet();
    return widget.state.gym.where((g) => keys.contains(g.date)).length;
  }

  ({double kcal, double protein, int logged, int onTarget}) _food(_Week w) {
    final s = widget.state;
    final byDay = {for (final k in w.keys) k: <FoodEntry>[]};
    for (final e in s.foodLog) {
      byDay[e.date]?.add(e);
    }
    final calHabit = s.habits.values.where((h) => h.name.toLowerCase().contains('calori')).firstOrNull;
    final goal = (s.healthSettings.kcalGoal ?? calHabit?.goal ?? 0).toDouble();
    final logged = [for (final k in w.keys) if (byDay[k]!.isNotEmpty) k];
    double sum(String k, double Function(FoodEntry) f) => byDay[k]!.fold(0.0, (a, e) => a + f(e));
    final kcal = logged.isEmpty ? 0.0 : logged.fold(0.0, (a, k) => a + sum(k, (e) => e.total)) / logged.length;
    final prot = logged.isEmpty ? 0.0 : logged.fold(0.0, (a, k) => a + sum(k, (e) => e.totalProtein ?? 0)) / logged.length;
    final on = goal <= 0 ? 0 : logged.where((k) => (sum(k, (e) => e.total) - goal).abs() <= goal * 0.1).length;
    return (kcal: kcal, protein: prot, logged: logged.length, onTarget: on);
  }

  double _money(_Week w) {
    final s = widget.state;
    final keys = w.keys.toSet();
    final pay = s.paychecks.where((p) => keys.contains(p.date)).fold(0.0, (a, p) => a + p.amount);
    final sales = s.appEntries
        .where((r) => r.sold != null && keys.contains(ymd(r.sold!)))
        .fold(0.0, (a, r) => a + (r.profit ?? 0));
    return pay + sales;
  }

  /// 2, 2½, 2.3: whole and half days read as such.
  String _days(double d) {
    final r = (d * 10).round() / 10;
    if (r == r.roundToDouble()) return '${r.round()}';
    if ((r - r.floor() - 0.5).abs() < 0.01) return '${r.floor() == 0 ? '' : r.floor()}½';
    return r.toStringAsFixed(1);
  }

  String _hm(double mins) {
    final m = mins.round();
    if (m < 60) return '${m}m';
    return '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';
  }

  String _delta(double now, double before, String Function(double) fmt) {
    final d = now - before;
    if (d.abs() < 0.5) return 'same as last week';
    return '${d > 0 ? '+' : '−'}${fmt(d.abs())} on last week';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final w = _week(_offset);
    // This week so far is compared with the same days of last week.
    var prev = _week(_offset - 1);
    if (_offset == 0) prev = _Week(prev.days.take(s.today.weekday).toList());
    final hab = _habits(w), habP = _habits(prev);
    final study = _studyByDay(w), studyP = _studyByDay(prev);
    final studyT = study.fold(0.0, (a, b) => a + b), studyPT = studyP.fold(0.0, (a, b) => a + b);
    final cards = _cards(w), cardsP = _cards(prev);
    final gyms = _workouts(w), gymsP = _workouts(prev);
    final food = _food(w), foodP = _food(prev);
    final foodWas = foodP.logged == 0 ? '' : ' · was ${foodP.kcal.round()}';
    final money = _money(w), moneyP = _money(prev);
    String pct(num a, int b) => b == 0 ? '–' : '${(a * 100 / b).round()}%';
    final first = w.days.first, last = w.days.last;
    final range = first.month == last.month
        ? '${first.day} – ${last.day} ${months[last.month - 1]}'
        : '${first.day} ${months[first.month - 1]} – ${last.day} ${months[last.month - 1]}';

    Widget tile(String big, String label, String sub) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(big, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(label.toUpperCase(), style: Txt.label),
            const SizedBox(height: 4),
            Text(sub, style: const TextStyle(fontSize: 11, color: Palette.muted)),
          ]),
        );

    const wd = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final habits = s.activeHabits;
    final maxStudy = study.fold(60.0, (a, b) => a > b ? a : b);

    // Study by note (timer sessions started from a note).
    final keys = w.keys.toSet();
    final byNote = <String, int>{};
    for (final ss in s.studySessions) {
      if (ss.note == null || !keys.contains(ymd(ss.start.toLocal()))) continue;
      byNote[ss.note!] = (byNote[ss.note!] ?? 0) + ss.minutes;
    }
    final noteRows = byNote.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final sessions = s.gym.where((g) => keys.contains(g.date)).toList()..sort((a, b) => a.date.compareTo(b.date));

    return ListView(padding: const EdgeInsets.fromLTRB(32, 20, 32, 40), children: [
      Row(children: [
        TextButton.icon(
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back, size: 15),
          label: const Text('Today'),
          style: TextButton.styleFrom(foregroundColor: Palette.muted),
        ),
        const Spacer(),
        IconButton(
          icon: const Icon(Icons.chevron_left, size: 20),
          color: Palette.muted,
          onPressed: () => setState(() => _offset--),
        ),
        SizedBox(
          width: 230,
          child: Text(_offset == 0 ? 'This week · $range' : range,
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right, size: 20),
          color: Palette.muted,
          onPressed: _offset < 0 ? () => setState(() => _offset++) : null,
        ),
      ]),
      const SizedBox(height: 14),
      GlowPanel(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        child: Row(children: [
          tile(pct(hab.hit, hab.possible), 'Habits', '${_days(hab.hit)} of ${hab.possible} ticks · was ${pct(habP.hit, habP.possible)}'),
          tile(_hm(studyT), 'Study', _delta(studyT, studyPT, _hm)),
          tile('${cards.reviews}', 'Cards reviewed',
              '${pct(cards.correct, cards.reviews)} right · ${_delta(cards.reviews.toDouble(), cardsP.reviews.toDouble(), (d) => d.round().toString())}'),
          tile('$gyms', 'Workouts', _delta(gyms.toDouble(), gymsP.toDouble(), (d) => d.round().toString())),
          tile(food.logged == 0 ? '–' : food.kcal.round().toString(), 'Avg kcal',
              food.logged == 0 ? 'nothing logged' : '${food.protein.round()}g protein · ${food.onTarget}/${food.logged} on target$foodWas'),
          tile('£${money.toStringAsFixed(2)}', 'Money in', _delta(money, moneyP, (d) => '£${d.toStringAsFixed(0)}')),
        ]),
      ),
      const SizedBox(height: 26),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // ── habits table ──
        Expanded(
          flex: 3,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionTitle('Habits'),
            GlowPanel(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
              child: Column(children: [
                Row(children: [
                  const Expanded(child: SizedBox()),
                  for (var i = 0; i < 7; i++)
                    SizedBox(width: 30, child: Text(wd[i], textAlign: TextAlign.center, style: Txt.label)),
                  SizedBox(width: 54, child: Text('', style: Txt.label)),
                ]),
                const SizedBox(height: 6),
                for (final h in habits) ...[
                  const Divider(height: 1, color: Palette.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(children: [
                      Expanded(
                        child: Text(h.name.trim(),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                      ),
                      ...() {
                        if (h.period != HabitPeriod.day) {
                          // Week / month habits: progress instead of the dot row.
                          final last = w.days.lastWhere((d) => !d.isAfter(s.today), orElse: () => w.days.first);
                          final p = periodProgress(h, last);
                          final when = h.period == HabitPeriod.week
                              ? (_offset == 0 ? 'this week' : '')
                              : (_offset == 0 && last.month == s.today.month ? 'this month' : 'in ${months[last.month - 1]}');
                          return [
                            SizedBox(
                              width: 30.0 * 7 + 54,
                              child: Text(
                                  '${_days(p.done)} / ${p.target}'
                                  '${periodCountsDays(h) || h.unit.isEmpty ? '' : ' ${h.unit}'}${when.isEmpty ? '' : ' $when'}',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                      fontSize: 12, color: p.done >= p.target ? Palette.accent : Palette.muted)),
                            ),
                          ];
                        }
                        var n = 0.0, days = 0;
                        final cells = <Widget>[];
                        for (final d in w.days) {
                          final k = ymd(d);
                          final future = d.isAfter(s.today);
                          final e = h.entries[k];
                          final c = future ? 0.0 : completion(h.asOf(k), e);
                          final hit = c >= 1;
                          final part = c > 0 && !hit;
                          if (!future) days++;
                          n += c;
                          cells.add(SizedBox(
                            width: 30,
                            child: Center(
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: hit
                                      ? Palette.accent
                                      : part
                                          ? Palette.accent.withValues(alpha: completionStrength(c))
                                          : future
                                              ? Colors.transparent
                                              : Palette.empty,
                                  border: future ? Border.all(color: Palette.line) : null,
                                ),
                              ),
                            ),
                          ));
                        }
                        cells.add(SizedBox(
                          width: 54,
                          child: Text('${_days(n)} / $days',
                              textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: Palette.muted)),
                        ));
                        return cells;
                      }(),
                    ]),
                  ),
                ],
              ]),
            ),
          ]),
        ),
        const SizedBox(width: 24),
        // ── study, workouts ──
        Expanded(
          flex: 2,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionTitle('Study'),
            GlowPanel(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  height: 90,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Tooltip(
                          message: _hm(study[i]),
                          child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 6),
                              height: (64 * study[i] / maxStudy).clamp(2.0, 64.0),
                              decoration: BoxDecoration(
                                color: study[i] > 0 ? Palette.accent : Palette.empty,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(wd[i], style: Txt.label),
                          ]),
                        ),
                      ),
                  ]),
                ),
                if (noteRows.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final e in noteRows.take(5)) ...[
                    const Divider(height: 1, color: Palette.line),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(children: [
                        Expanded(
                          child: Text(
                            s.notes.where((n) => n.id == e.key).firstOrNull?.title ?? '(deleted note)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(_hm(e.value.toDouble()), style: const TextStyle(fontSize: 12, color: Palette.muted)),
                      ]),
                    ),
                  ],
                ],
              ]),
            ),
            const SizedBox(height: 24),
            const SectionTitle('Workouts'),
            GlowPanel(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
              child: sessions.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text('None this week', style: TextStyle(fontSize: 13, color: Palette.muted)),
                    )
                  : Column(children: [
                      for (var i = 0; i < sessions.length; i++) ...[
                        if (i > 0) const Divider(height: 1, color: Palette.line),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(children: [
                            SizedBox(
                              width: 54,
                              child: Text(
                                ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][parseYmd(sessions[i].date).weekday - 1],
                                style: const TextStyle(fontSize: 12, color: Palette.muted),
                              ),
                            ),
                            Expanded(
                              child: Text(sessions[i].title.isEmpty ? 'Workout' : sessions[i].title,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                            ),
                            Text('${sessions[i].exercises.length} exercises',
                                style: const TextStyle(fontSize: 12, color: Palette.muted)),
                          ]),
                        ),
                      ],
                    ]),
            ),
          ]),
        ),
      ]),
    ]);
  }
}
