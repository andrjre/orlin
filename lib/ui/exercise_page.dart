import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/calories.dart';
import '../core/gym.dart';
import '../core/models.dart';
import '../core/rota.dart';
import 'rota_editor.dart';
import '../core/suggest.dart';
import '../core/weight.dart';
import 'charts.dart';
import '../core/exercise_catalog.dart';
import 'exercise_art.dart';
import 'food_add.dart';
import 'theme.dart';
import 'workout_mode.dart';

/// Health: calories log + gym tracker.
class ExercisePage extends StatefulWidget {
  const ExercisePage({super.key, required this.state});

  final AppState state;

  @override
  State<ExercisePage> createState() => _ExercisePageState();
}

class _ExercisePageState extends State<ExercisePage> {
  String? lift;
  bool showAll = false;
  int _tab = 0; // 0 = Workout, 1 = Exercises (library)

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
            child: Row(children: [
              PageTab(label: 'Workout', selected: _tab == 0, onTap: () => setState(() => _tab = 0)),
              const SizedBox(width: 8),
              PageTab(label: 'Exercises', selected: _tab == 1, onTap: () => setState(() => _tab = 1)),
            ]),
          ),
          const Divider(height: 13, color: Palette.line),
          Expanded(child: _tab == 1 ? const ExerciseLibrary() : _overview(context)),
        ],
      );

  Widget _overview(BuildContext context) {
    final s = widget.state;
    final plan = nextGym(s.gym, s.today);
    final progress = weightProgress(s.gym);
    final names = exerciseNames(s.gym);
    final keys = progress.keys.toList()..sort((a, b) => (names[a] ?? a).compareTo(names[b] ?? b));
    final sel = (lift != null && progress.containsKey(lift)) ? lift : (keys.isEmpty ? null : keys.first);
    final sessions = showAll ? s.gym : s.gym.take(4).toList();

    final sideChildren = <Widget>[
      if (sel != null) ...[
        _Progress(
          points: progress[sel]!,
          keys: keys,
          names: names,
          selected: sel,
          onChanged: (k) => setState(() => lift = k),
        ),
        const SizedBox(height: 24),
      ],
      _WeightSection(state: s),
      const SizedBox(height: 24),
      const SectionTitle('Recent sessions'),
      for (final g in sessions)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _SessionTile(key: ValueKey(g.id), session: g, state: s),
        ),
      if (s.gym.length > 4)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => showAll = !showAll),
            child: Text(showAll ? 'Show fewer' : 'Show all ${s.gym.length}'),
          ),
        ),
    ];
    final rota = _RotaCard(state: s, lastDate: plan.lastDate, daysSince: plan.daysSince);
    // Today's workout on the left, progress / weight / sessions on the right;
    // one column in a narrow window. Food has its own tab (FoodPage).
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < 900) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
          children: [rota, const SizedBox(height: 28), ...sideChildren],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 24, 16, 40), child: rota),
          ),
          const VerticalDivider(width: 1, color: Palette.line),
          Expanded(
            flex: 4,
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 24, 40), children: sideChildren),
          ),
        ],
      );
    });
  }

}

/// The food log on its own page (its own tab in the side nav). On a wide
/// window the week's numbers sit beside it so the page isn't half empty.
class FoodPage extends StatelessWidget {
  const FoodPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 1050) {
          return ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 40), children: [
            _CaloriesPanel(state: state),
            const SizedBox(height: 28),
            _FoodWeek(state: state),
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 5,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 16, 40),
              child: _CaloriesPanel(state: state),
            ),
          ),
          const VerticalDivider(width: 1, color: Palette.line),
          Expanded(
            flex: 3,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 24, 40),
              child: _FoodWeek(state: state),
            ),
          ),
        ]);
      });
}

/// The last seven days at a glance: calories against target per day, the
/// week's averages, and the foods that brought in the most calories.
class _FoodWeek extends StatelessWidget {
  const _FoodWeek({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final days = [for (var i = 6; i >= 0; i--) DateTime(today.year, today.month, today.day - i)];
    final keys = [for (final d in days) ymd(d)];
    final byDay = {for (final k in keys) k: <FoodEntry>[]};
    for (final e in state.foodLog) {
      byDay[e.date]?.add(e);
    }
    final kcal = {for (final k in keys) k: byDay[k]!.fold(0.0, (s, e) => s + e.total)};
    final prot = {for (final k in keys) k: byDay[k]!.fold(0.0, (s, e) => s + (e.totalProtein ?? 0))};
    final calHabit = state.habits.values.where((h) => h.name.toLowerCase().contains('calori')).firstOrNull;
    final goal = (state.healthSettings.kcalGoal ?? calHabit?.goal ?? 0).toDouble();
    final logged = keys.where((k) => byDay[k]!.isNotEmpty).toList();
    final avgK = logged.isEmpty ? 0 : logged.fold(0.0, (s, k) => s + kcal[k]!) / logged.length;
    final avgP = logged.isEmpty ? 0 : logged.fold(0.0, (s, k) => s + prot[k]!) / logged.length;
    final onTarget = goal <= 0 ? 0 : logged.where((k) => (kcal[k]! - goal).abs() <= goal * 0.1).length;
    final maxK = [goal, ...kcal.values].fold(0.0, (a, b) => a > b ? a : b);
    final top = <String, double>{};
    for (final k in keys) {
      for (final e in byDay[k]!) {
        top[e.name] = (top[e.name] ?? 0) + e.total;
      }
    }
    final topList = top.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const dim = TextStyle(fontSize: 12, color: Palette.muted);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('This week'),
      GlowPanel(
        child: Column(children: [
          for (var i = 0; i < days.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(children: [
              SizedBox(
                width: 40,
                child: Text(i == 6 ? 'Today' : wd[days[i].weekday - 1],
                    style: TextStyle(fontSize: 12, color: i == 6 ? Palette.text : Palette.muted,
                        fontWeight: i == 6 ? FontWeight.w600 : FontWeight.w400)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: LayoutBuilder(builder: (context, b) {
                  final k = kcal[keys[i]]!;
                  final over = goal > 0 && k > goal * 1.1;
                  final w = maxK <= 0 ? 0.0 : b.maxWidth * (k / maxK).clamp(0.0, 1.0);
                  final gx = maxK <= 0 || goal <= 0 ? null : b.maxWidth * (goal / maxK);
                  return SizedBox(
                    height: 14,
                    child: Stack(children: [
                      Container(decoration: BoxDecoration(color: Palette.line, borderRadius: BorderRadius.circular(4))),
                      Container(
                        width: w,
                        decoration: BoxDecoration(
                          color: over ? const Color(0xFFE25C5C) : Palette.accent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      if (gx != null)
                        Positioned(left: gx - 1, top: 0, bottom: 0, child: Container(width: 2, color: Palette.text.withValues(alpha: 0.5))),
                    ]),
                  );
                }),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 54,
                child: Text(byDay[keys[i]]!.isEmpty ? '–' : '${kcal[keys[i]]!.round()}',
                    textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              SizedBox(
                width: 46,
                child: Text(byDay[keys[i]]!.isEmpty ? '' : '${prot[keys[i]]!.round()}g',
                    textAlign: TextAlign.right, style: dim),
              ),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 24),
      const SectionTitle('Last 7 days'),
      GlowPanel(
        child: Row(children: [
          Expanded(child: Stat(logged.isEmpty ? '–' : '${avgK.round()}', 'AVG KCAL')),
          Expanded(child: Stat(logged.isEmpty ? '–' : '${avgP.round()}g', 'AVG PROTEIN')),
          Expanded(child: Stat(goal <= 0 ? '–' : '$onTarget / ${logged.length}', 'ON TARGET')),
        ]),
      ),
      if (topList.isNotEmpty) ...[
        const SizedBox(height: 24),
        const SectionTitle('Most calories this week'),
        GlowPanel(
          child: Column(children: [
            for (var i = 0; i < topList.length && i < 6; i++) ...[
              if (i > 0) const Divider(height: 16, color: Palette.line),
              Row(children: [
                Expanded(child: Text(topList[i].key, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13))),
                Text('${topList[i].value.round()} kcal', style: dim),
              ]),
            ],
          ]),
        ),
      ],
    ]);
  }
}

String _ago(int? days) => switch (days) {
  null => '',
  0 => 'today',
  1 => 'yesterday',
  _ => '${days}d ago',
};

/// Today's session from the workout rota (core/rota.dart), laid out as a table:
/// exercise, sets x reps, last time, today's target.
class _RotaCard extends StatelessWidget {
  const _RotaCard({required this.state, required this.lastDate, required this.daysSince});

  final AppState state;
  final DateTime? lastDate;
  final int? daysSince;

  static const _dim = TextStyle(fontSize: 12, color: Palette.muted);

  /// [done]: sets ticked in workout mode per item. Then only exercises with at
  /// least one ticked set are listed, with that many sets.
  Future<void> _log(BuildContext context, RotaSession session, List<RotaItem> items, [List<int>? done]) async {
    final logged = await showDialog<GymSession>(
      context: context,
      builder: (_) => LogSessionDialog(
        state: state,
        plan: GymPlan(null, null, '', const []),
        title: session.label,
        fromWorkout: done != null,
        prefill: [
          for (var k = 0; k < items.length; k++)
            if (done == null || done[k] > 0)
              (items[k].name, items[k].target, done?[k] ?? items[k].ex.setsReps.$1,
                  items[k].ex.setsReps.$2, items[k].ex.seconds),
        ],
      ),
    );
    if (logged != null) await state.addSession(logged);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, box) => _build(context, box.maxWidth < 600));

  Widget _build(BuildContext context, bool narrow) {
    final today = state.today;
    final planned = state.rotaToday;
    final session = state.sessionToday;
    final home = state.doingHomeToday;
    final dayNo = state.rotaDayNumber(today);
    // Next training day (skips Sunday).
    var nd = today.add(const Duration(days: 1));
    if (nd.weekday == DateTime.sunday) nd = nd.add(const Duration(days: 1));
    final nextNo = state.rotaDayNumber(nd)!;
    final next = state.rota[nextNo - 1];

    final controls = <Widget>[
      if (planned != null && planned.home != null) ...[
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: false, label: Text('Gym'), icon: Icon(Icons.fitness_center, size: 15)),
            ButtonSegment(value: true, label: Text('Home'), icon: Icon(Icons.home_outlined, size: 16)),
          ],
          selected: {home},
          onSelectionChanged: (v) => state.setHomeInstead(
              v.first ? planned.home!.title : null),
        ),
      ],
      if (!narrow) const Spacer(),
      if (session != null) ...[
        IconButton(
          icon: const Icon(Icons.chevron_left, size: 20),
          color: Palette.muted,
          onPressed: () => state.shiftRota(-1),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right, size: 20),
          color: Palette.muted,
          onPressed: () => state.shiftRota(1),
        ),
      ],
      Builder(builder: (context) => IconButton(
        tooltip: 'Add a workout of your own',
        icon: const Icon(Icons.add, size: 20),
        color: Palette.muted,
        onPressed: () => showRotaEditor(context, state, addNew: true),
      )),
      Builder(builder: (context) => IconButton(
        tooltip: 'Edit workouts',
        icon: const Icon(Icons.edit_note, size: 20),
        color: Palette.muted,
        onPressed: () => showRotaEditor(context, state),
      )),
    ];

    // Title, then Start / Log. They share a row only when there is room;
    // in a narrow card the buttons go under the title (side by side they
    // squeezed it to one letter per line).
    final titleCol = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(session == null ? 'Rest day' : session.label,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            WordText(
              [
                if (dayNo != null) 'Day $dayNo of ${state.rota.length}',
                if (home) 'instead of ${planned!.label}',
                if (session != null) _lastDone(session.title),
              ].join('  ·  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Palette.muted),
            ),
          ]);
    final Widget? buttons = session == null ? null :
          Builder(builder: (context) {
            final items = rotaItems(session, state.gym);
            return Row(mainAxisSize: MainAxisSize.min, children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final done = await showWorkoutMode(context, session, items);
                  if (done != null && context.mounted) await _log(context, session, items, done);
                },
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(narrow ? 'Start' : 'Start workout'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _log(context, session, items),
                icon: const Icon(Icons.add, size: 18),
                label: Text(narrow ? 'Log' : 'Log session'),
              ),
            ]);
          });
    final header = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, c) {
        if (buttons == null) return titleCol;
        if (c.maxWidth < 520) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            titleCol,
            const SizedBox(height: 10),
            buttons,
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: titleCol),
          buttons,
        ]);
      }),
      const SizedBox(height: 12),
      if (narrow)
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, runSpacing: 4,
            children: controls)
      else
        Row(children: controls),
    ]);

    if (session == null) {
      return GlowPanel(
        padding: const EdgeInsets.all(22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          header,
          const SizedBox(height: 10),
          Text('Sunday off. Tomorrow: Day $nextNo, ${next.label}.', style: _dim),
        ]),
      );
    }

    final items = rotaItems(session, state.gym);
    final rows = <Widget>[];
    var i = 0;
    for (final block in session.blocks) {
      rows.add(Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 4),
        child: Text(block.muscle.toUpperCase(),
            style: Txt.label),
      ));
      for (final _ in block.exercises) {
        rows.add(narrow ? _rowNarrow(items[i++], session.gym) : _row(items[i++], session.gym));
      }
    }

    return GlowPanel(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        header,
        const SizedBox(height: 6),
        if (session.gym && !narrow)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(flex: 5, child: SizedBox()),
              SizedBox(width: 96, child: Text('Sets', style: _dim)),
              SizedBox(width: 86, child: Text('Last', style: _dim, textAlign: TextAlign.right)),
              SizedBox(width: 86, child: Text('Today', style: _dim, textAlign: TextAlign.right)),
            ]),
          ),
        ...rows,
        const SizedBox(height: 14),
        Text('Next: Day $nextNo, ${next.label}', style: const TextStyle(fontSize: 11, color: Palette.muted)),
      ]),
    );
  }

  // Narrow column (e.g. beside the food log): name on its own line, the
  // numbers underneath.
  // When this workout (gym or home version) was last logged.
  String _lastDone(String title) {
    DateTime? last;
    for (final g in state.gym) {
      final t = g.title.trim();
      if (t != title && !t.endsWith(': $title')) continue;
      final d = parseYmd(g.date);
      if (last == null || d.isAfter(last)) last = d;
    }
    if (last == null) return 'not logged yet';
    return 'last done ${_ago(dayOnly(state.today).difference(last).inDays)}';
  }

  Widget _rowNarrow(RotaItem it, bool gym) {
    final target = it.target == null ? 'set start' : '${fmtNum(it.target!)} ${it.unit}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _HowToName(state: state, name: it.name),
        const SizedBox(height: 2),
        Row(children: [
          Text(it.ex.scheme, style: const TextStyle(fontSize: 12, color: Palette.muted)),
          if (gym) ...[
            const Spacer(),
            Text(it.last == null ? 'last –' : 'last ${fmtNum(it.last!.weight!)} ${it.unit}',
                style: const TextStyle(fontSize: 12, color: Palette.muted)),
            const SizedBox(width: 12),
            if (it.progressed)
              const Padding(
                padding: EdgeInsets.only(right: 3),
                child: Icon(Icons.arrow_upward_rounded, size: 12, color: Palette.bright),
              ),
            Text(it.target == null ? target : 'today $target',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: it.target == null ? FontWeight.w400 : FontWeight.w600,
                  color: it.target == null ? Palette.muted : (it.progressed ? Palette.bright : Palette.text),
                )),
          ],
        ]),
      ]),
    );
  }

  Widget _row(RotaItem it, bool gym) {
    final e = it.ex;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.line))),
      child: Row(children: [
        Expanded(flex: 5, child: Align(alignment: Alignment.centerLeft, child: _HowToName(state: state, name: it.name))),
        SizedBox(width: 96, child: Text(e.scheme, style: const TextStyle(fontSize: 13, color: Palette.muted))),
        if (gym) ...[
          SizedBox(
            width: 86,
            child: Text(it.last == null ? '–' : '${fmtNum(it.last!.weight!)} ${it.unit}',
                textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, color: Palette.muted)),
          ),
          SizedBox(
            width: 86,
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (it.progressed)
                const Padding(
                  padding: EdgeInsets.only(right: 3),
                  child: Icon(Icons.arrow_upward_rounded, size: 13, color: Palette.bright),
                ),
              Text(
                it.target == null ? 'set start' : '${fmtNum(it.target!)} ${it.unit}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: it.target == null ? FontWeight.w400 : FontWeight.w600,
                  color: it.target == null ? Palette.muted : (it.progressed ? Palette.bright : Palette.text),
                ),
              ),
            ]),
          ),
        ],
      ]),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.points,
    required this.keys,
    required this.names,
    required this.selected,
    required this.onChanged,
  });

  final List<ProgressPoint> points;
  final List<String> keys;
  final Map<String, String> names;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final first = points.first, last = points.last;
    final diff = last.weight - first.weight;
    final summary = points.length < 2
        ? '${fmtNum(last.weight)} ${last.unit} so far. One more session and the line starts.'
        : '${fmtNum(first.weight)} to ${fmtNum(last.weight)} ${last.unit}'
              '${diff == 0 ? '' : '  (${diff > 0 ? '+' : ''}${fmtNum(diff)})'}  over ${points.length} sessions';
    return GlowPanel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('Progress', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const Spacer(),
              DropdownButton<String>(
                value: selected,
                underline: const SizedBox.shrink(),
                dropdownColor: Palette.panelHi,
                borderRadius: BorderRadius.circular(10),
                items: [for (final k in keys) DropdownMenuItem(value: k, child: Text(names[k] ?? k))],
                onChanged: (k) {
                  if (k != null) onChanged(k);
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          TimeChart(
            points: [for (final p in points) ChartPoint(p.date, p.weight)],
            color: Palette.accent,
            unit: last.unit,
            height: 170,
          ),
          const SizedBox(height: 8),
          Text(summary, style: const TextStyle(fontSize: 12, color: Palette.muted)),
        ],
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({super.key, required this.session, required this.state});

  final GymSession session;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final g = session;
    final n = g.exercises.length;
    return Container(
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.line),
      ),
      // Its own transparent Material, so the tile's tap ripple shows over the panel colour.
      child: Material(type: MaterialType.transparency, child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          iconColor: Palette.muted,
          collapsedIconColor: Palette.muted,
          title: Text(
            '${prettyDate(parseYmd(g.date))}${g.title.isEmpty ? '' : '  ·  ${g.title}'}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          subtitle: Text(
            n == 0 ? 'No exercises recorded' : '$n exercise${n == 1 ? '' : 's'}',
            style: const TextStyle(fontSize: 12, color: Palette.muted),
          ),
          children: [
            for (final e in g.exercises)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Expanded(child: Text(e.name, style: const TextStyle(fontSize: 13))),
                    Text(e.summary, style: const TextStyle(fontSize: 13, color: Palette.muted)),
                  ],
                ),
              ),
            if (g.note.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(g.note, style: const TextStyle(fontSize: 12, color: Palette.muted)),
                ),
              ),
            if (!g.fromHabit)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => state.deleteSession(g.id),
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('Delete'),
                ),
              ),
          ],
        ),
      )),
    );
  }
}

class _Row {
  _Row({String name = '', double? weight, int sets = 3, int? reps = 10, int? seconds})
    : timed = seconds != null,
      name = TextEditingController(text: name),
      weight = TextEditingController(text: weight == null ? '' : fmtNum(weight)),
      sets = TextEditingController(text: '$sets'),
      amount = TextEditingController(text: seconds != null ? '$seconds' : reps == null ? '' : '$reps');

  /// Measured in seconds per set (a hold like a wall sit) instead of reps.
  bool timed;
  final TextEditingController name, weight, sets, amount;

  ExerciseLog? toLog() {
    final n = name.text.trim();
    if (n.isEmpty) return null;
    final v = int.tryParse(amount.text.trim());
    return ExerciseLog(
      name: n,
      weight: double.tryParse(weight.text.trim()),
      sets: int.tryParse(sets.text.trim()),
      reps: timed ? null : v,
      seconds: timed ? v : null,
    );
  }

  void dispose() {
    name.dispose();
    weight.dispose();
    sets.dispose();
    amount.dispose();
  }
}

/// Log a gym session. Opens prefilled with the next-session targets (or, after
/// workout mode, with what was ticked), so most days it is: adjust, save.
class LogSessionDialog extends StatefulWidget {
  const LogSessionDialog({super.key, required this.state, required this.plan, this.title, this.prefill,
      this.fromWorkout = false});

  final AppState state;
  final GymPlan plan;

  /// Overrides the plan: session title and rows (name, weight, sets, reps, seconds).
  final String? title;
  final List<(String, double?, int, int?, int?)>? prefill;
  final bool fromWorkout;

  @override
  State<LogSessionDialog> createState() => _LogSessionDialogState();
}

class _LogSessionDialogState extends State<LogSessionDialog> {
  late DateTime date = widget.state.today;
  late final title = TextEditingController(text: widget.title ?? widget.plan.title);
  late final rows = <_Row>[
    if (widget.prefill != null)
      for (final (n, w, sets, reps, secs) in widget.prefill!) _Row(name: n, weight: w, sets: sets, reps: reps, seconds: secs)
    else
      for (final t in widget.plan.targets) _Row(name: t.name, weight: t.weight),
  ];

  static const _head = Txt.label;

  @override
  void dispose() {
    title.dispose();
    for (final r in rows) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 24, 26, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                const Text('Log session', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined, size: 15),
                  label: Text(prettyDate(date)),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(2024),
                      lastDate: DateTime.now().add(const Duration(days: 1)),
                    );
                    if (d != null) setState(() => date = dayOnly(d));
                  },
                ),
              ]),
              const SizedBox(height: 14),
              TextField(
                controller: title,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(hintText: 'Title'),
              ),
              const SizedBox(height: 16),
              if (rows.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6, left: 2),
                  child: Row(children: [
                    Expanded(flex: 5, child: Text('EXERCISE', style: _head)),
                    SizedBox(width: 8),
                    Expanded(flex: 2, child: Text('WEIGHT', style: _head)),
                    SizedBox(width: 8),
                    Expanded(flex: 1, child: Text('SETS', style: _head)),
                    SizedBox(width: 8),
                    Expanded(flex: 2, child: Text('EACH SET', style: _head)),
                    SizedBox(width: 36),
                  ]),
                ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(children: [for (final r in rows) _rowEditor(r)]),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => rows.add(_Row())),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add exercise'),
                ),
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                const SizedBox(width: 8),
                FilledButton(onPressed: _save, child: const Text('Save')),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rowEditor(_Row r) {
    final digits = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    final ints = [FilteringTextInputFormatter.digitsOnly];
    // Tapping the unit switches the row between reps and seconds.
    final unit = Tooltip(
      message: r.timed ? 'Measured in time. Click for reps.' : 'Measured in reps. Click for time.',
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => setState(() => r.timed = !r.timed),
        child: Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Palette.accent.withValues(alpha: 0.35)),
          ),
          child: Text(r.timed ? 'sec' : 'reps',
              style: const TextStyle(fontSize: 11, color: Palette.accent, fontWeight: FontWeight.w600)),
        ),
      ),
    );
    return Padding(
      key: ObjectKey(r),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(flex: 5, child: TextField(controller: r.name, decoration: const InputDecoration(hintText: 'Exercise'))),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              controller: r.weight,
              inputFormatters: digits,
              decoration: const InputDecoration(hintText: 'body', suffixText: 'lbs'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(flex: 1, child: TextField(controller: r.sets, inputFormatters: ints, textAlign: TextAlign.center)),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              controller: r.amount,
              inputFormatters: ints,
              decoration: InputDecoration(
                suffixIcon: unit,
                suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
              ),
            ),
          ),
          SizedBox(
            width: 36,
            child: IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close, size: 16),
              color: Palette.muted,
              onPressed: () {
                setState(() => rows.remove(r));
                // Dispose after the frame so the removed TextFields detach first.
                WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
              },
            ),
          ),
        ],
      ),
    );
  }

  void _save() {
    final logs = rows.map((r) => r.toLog()).whereType<ExerciseLog>().toList();
    if (logs.isEmpty) {
      Navigator.pop(context);
      return;
    }
    Navigator.pop(
      context,
      GymSession(
        id: 'app-${DateTime.now().millisecondsSinceEpoch}',
        date: ymd(date),
        title: title.text.trim(),
        exercises: logs,
      ),
    );
  }
}

// ── weight section ────────────────────────────────────────────────────────────

class _WeightSection extends StatelessWidget {
  const _WeightSection({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final entries = state.weightEntries;
    final recent = entries.length > 10 ? entries.sublist(entries.length - 10) : entries;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(
        'Body weight',
        trailing: TextButton.icon(
          onPressed: () => _logWeight(context),
          icon: const Icon(Icons.add, size: 15),
          label: const Text('Log', style: TextStyle(fontSize: 12)),
          style: TextButton.styleFrom(foregroundColor: Palette.accent, padding: EdgeInsets.zero),
        ),
      ),
      if (entries.isEmpty)
        const Text('No weight logged yet.', style: TextStyle(color: Palette.muted, fontSize: 13))
      else ...[
        // mini sparkline row
        if (recent.length >= 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SizedBox(
              height: 48,
              child: CustomPaint(
                painter: _WeightSparkline(recent),
                size: Size.infinite,
              ),
            ),
          ),
        // table of recent entries
        Container(
          decoration: BoxDecoration(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Palette.line),
          ),
          child: Column(children: [
            for (var i = recent.length - 1; i >= 0; i--) ...[
              if (i < recent.length - 1)
                const Divider(height: 1, color: Palette.line),
              _WeightRow(
                entry: recent[i],
                onDelete: () => state.deleteWeightEntry(recent[i].date),
              ),
            ],
          ]),
        ),
      ],
    ]);
  }

  Future<void> _logWeight(BuildContext context) async {
    final kgCtrl = TextEditingController();
    var date = DateTime.now();
    final dateCtrl = TextEditingController(text: _fmtDate(date));

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => AlertDialog(
        title: const Text('Log weight'),
        content: SizedBox(
          width: 260,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: kgCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Weight (kg)', isDense: true, suffixText: 'kg'),
              onSubmitted: (_) => _save(ctx, kgCtrl, date),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () async {
                final d = await showDatePicker(
                  context: ctx,
                  initialDate: date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 1)),
                );
                if (d != null) setS(() { date = d; dateCtrl.text = _fmtDate(d); });
              },
              child: Text(dateCtrl.text),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => _save(ctx, kgCtrl, date), child: const Text('Save')),
        ],
      )),
    );
    kgCtrl.dispose();
    dateCtrl.dispose();
  }

  void _save(BuildContext ctx, TextEditingController kgCtrl, DateTime date) {
    final kg = double.tryParse(kgCtrl.text.trim());
    if (kg == null || kg <= 0) return;
    state.logWeight(ymd(date), kg);
    Navigator.pop(ctx);
  }

  static String _fmtDate(DateTime d) {
    const mo = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${d.day} ${mo[d.month - 1]} ${d.year}';
  }
}

class _WeightRow extends StatelessWidget {
  const _WeightRow({required this.entry, required this.onDelete});
  final WeightEntry entry;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final parts = entry.date.split('-');
    const mo = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    final label = '${int.parse(parts[2])} ${mo[int.parse(parts[1]) - 1]}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Palette.muted)),
        const SizedBox(width: 16),
        Text('${entry.kg.toStringAsFixed(1)} kg',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const Spacer(),
        IconButton(
          icon: const Icon(Icons.delete_outline, size: 14),
          color: Palette.muted,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          onPressed: onDelete,
        ),
      ]),
    );
  }
}

class _WeightSparkline extends CustomPainter {
  const _WeightSparkline(this.entries);
  final List<WeightEntry> entries;

  @override
  void paint(Canvas canvas, Size size) {
    if (entries.length < 2) return;
    final min = entries.map((e) => e.kg).reduce((a, b) => a < b ? a : b);
    final max = entries.map((e) => e.kg).reduce((a, b) => a > b ? a : b);
    final range = (max - min).abs();
    final span = range < 0.5 ? 1.0 : range * 1.3;
    final mid = (min + max) / 2;

    double x(int i) => i / (entries.length - 1) * size.width;
    double y(double kg) => size.height - ((kg - (mid - span / 2)) / span * size.height).clamp(4.0, size.height - 4);

    final path = Path()..moveTo(x(0), y(entries[0].kg));
    for (var i = 1; i < entries.length; i++) path.lineTo(x(i), y(entries[i].kg));

    canvas.drawPath(path, Paint()
      ..color = Palette.accent.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);

    // dots
    for (var i = 0; i < entries.length; i++) {
      canvas.drawCircle(Offset(x(i), y(entries[i].kg)), 3, Paint()..color = Palette.accent);
    }

    // latest value label
    final last = entries.last;
    final tp = TextPainter(
      text: TextSpan(text: '${last.kg.toStringAsFixed(1)} kg',
          style: const TextStyle(fontSize: 10, color: Palette.accent, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - tp.width - 2, 0));
  }

  @override
  bool shouldRepaint(_WeightSparkline old) => old.entries != entries;
}


// ═══════════════════════════════════════════════════════════ Calories panel

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Right-click menu at [pos]. Returns the chosen value or null.
Future<String?> _ctxMenu(BuildContext context, Offset pos, List<(String, String)> items) {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  return showMenu<String>(
    context: context,
    position: RelativeRect.fromRect(pos & const Size(1, 1), Offset.zero & overlay.size),
    items: [
      for (final (value, label) in items)
        PopupMenuItem(value: value, height: 36, child: Text(label, style: const TextStyle(fontSize: 13))),
    ],
  );
}

String _foodQty(FoodEntry e) {
  final q = e.quantity;
  final fmt = q % 1 == 0 ? q.round().toString() : q.toStringAsFixed(1);
  return switch (e.unit) {
    'g'    => '${q.round()}g',
    'ml'   => '${q.round()}ml',
    'oz'   => '${fmt}oz',
    'tsp'  => '$fmt tsp',
    'tbsp' => '$fmt tbsp',
    'cup'  => '$fmt cup',
    _      => '×$fmt',
  };
}

class _CaloriesPanel extends StatefulWidget {
  const _CaloriesPanel({required this.state});
  final AppState state;
  @override
  State<_CaloriesPanel> createState() => _CaloriesPanelState();
}

class _CaloriesPanelState extends State<_CaloriesPanel> {
  final _searchCtrl    = TextEditingController();
  final _qtyCtrl       = TextEditingController();
  final _manNameCtrl   = TextEditingController();
  final _manKcalCtrl   = TextEditingController();
  final _manProtCtrl   = TextEditingController();
  final _manCarbCtrl   = TextEditingController();
  final _manFatCtrl    = TextEditingController();
  final _mealNameCtrl  = TextEditingController();
  final _barcodeCtrl   = TextEditingController();
  List<OffProduct> _results = [];
  bool _searching = false;
  bool _manualMode = false;
  String? _manMeal; // meal picked in the manual form (else the open meal or time of day)
  bool _mealMode = false;
  bool _barcodeMode = false;
  bool _savingMeal = false;
  bool _favMode = false; // pending item will be saved as a favourite, not logged
  bool _barcodeSearching = false;
  String? _barcodeProblem;
  String? _brandFilter;
  List<FoodEntry> _mealItems = [];
  OffProduct? _pending;
  Timer? _debounce;
  String? _activeMeal;
  final _kcalTargetCtrl    = TextEditingController();
  final _proteinTargetCtrl = TextEditingController();
  final _fatTargetCtrl     = TextEditingController();
  // Selected date for viewing/adding entries; null = today.
  DateTime? _selectedDay;
  // Manage mode: select logged foods to move, copy or delete in a batch.
  bool _managing = false;
  final Set<String> _sel = {};

  void _toggleSel(String id) => setState(() => _sel.contains(id) ? _sel.remove(id) : _sel.add(id));

  void _toggleSelAll(Iterable<FoodEntry> group) => setState(() {
        final ids = group.map((e) => e.id).toSet();
        if (ids.every(_sel.contains)) {
          _sel.removeAll(ids);
        } else {
          _sel.addAll(ids);
        }
      });

  static String _dayLabel(DateTime d) {
    final today = DateTime.now();
    final t = DateTime(today.year, today.month, today.day);
    final diff = DateTime(d.year, d.month, d.day).difference(t).inDays;
    if (diff == 0) return 'Today';
    if (diff == -1) return 'Yesterday';
    if (diff == 1) return 'Tomorrow';
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${wd[d.weekday - 1]} ${d.day}/${d.month}';
  }

  /// Asks where to move or copy the selected foods. Returns (date, meal);
  /// meal null means each food keeps its own meal.
  Future<(DateTime, String?)?> _pickTarget({required bool copy}) {
    final from = _selectedDay ?? DateTime.now();
    var day = DateTime(from.year, from.month, from.day);
    String? meal;
    const meals = [(null, 'Keep meal'), ('breakfast', 'Breakfast'), ('lunch', 'Lunch'),
                   ('dinner', 'Dinner'), ('snack', 'Snacks')];
    return showDialog<(DateTime, String?)>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final noop = !copy && _ymd(day) == _ymd(from) && meal == null;
        return AlertDialog(
          title: Text('${copy ? 'Copy' : 'Move'} ${_sel.length} '
              '${_sel.length == 1 ? 'item' : 'items'}', style: const TextStyle(fontSize: 15)),
          content: SizedBox(
            width: 340,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Day', style: TextStyle(fontSize: 11, color: Palette.muted)),
              Row(children: [
                IconButton(icon: const Icon(Icons.chevron_left, size: 20), color: Palette.muted,
                    onPressed: () => setS(() => day = day.subtract(const Duration(days: 1)))),
                Expanded(
                  child: TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(context: ctx, initialDate: day,
                          firstDate: DateTime(2023), lastDate: DateTime.now().add(const Duration(days: 365)));
                      if (d != null) setS(() => day = d);
                    },
                    child: Text(_dayLabel(day), style: const TextStyle(fontSize: 13)),
                  ),
                ),
                IconButton(icon: const Icon(Icons.chevron_right, size: 20), color: Palette.muted,
                    onPressed: () => setS(() => day = day.add(const Duration(days: 1)))),
              ]),
              const SizedBox(height: 10),
              const Text('Meal', style: TextStyle(fontSize: 11, color: Palette.muted)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (k, label) in meals)
                  ChoiceChip(
                    label: Text(label, style: const TextStyle(fontSize: 12)),
                    selected: meal == k,
                    onSelected: (_) => setS(() => meal = k),
                  ),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: noop ? null : () => Navigator.pop(ctx, (day, meal)),
              child: Text(copy ? 'Copy' : 'Move'),
            ),
          ],
        );
      }),
    );
  }

  Future<void> _batch(String action) async {
    if (_sel.isEmpty) return;
    final n = _sel.length;
    final what = '$n ${n == 1 ? 'item' : 'items'}';
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text('Delete $what?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
          ],
        ),
      );
      if (ok != true) return;
      await widget.state.deleteFoodEntries({..._sel});
      setState(_sel.clear);
      _toast('Deleted $what');
      return;
    }
    final copy = action == 'copy';
    final t = await _pickTarget(copy: copy);
    if (t == null) return;
    final (day, meal) = t;
    if (copy) {
      await widget.state.copyFoodEntries({..._sel}, _ymd(day), meal: meal);
    } else {
      await widget.state.moveFoodEntries({..._sel}, _ymd(day), meal: meal);
    }
    setState(_sel.clear);
    _toast('${copy ? 'Copied' : 'Moved'} $what to ${_dayLabel(day)}'
        '${meal == null ? '' : ', ${meal == 'snack' ? 'snacks' : meal}'}');
  }

  Future<void> _editTargets(double goal) async {
    final hs = widget.state.healthSettings;
    final w = widget.state.weightEntries;
    final kg = w.isNotEmpty ? (w.toList()..sort((a, b) => a.date.compareTo(b.date))).last.kg : 70.0;
    _kcalTargetCtrl.text    = goal > 0 ? goal.round().toString() : '';
    _proteinTargetCtrl.text = hs.proteinTarget?.toString() ?? '';
    _fatTargetCtrl.text     = hs.fatTarget?.toString() ?? '';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final kcal = int.tryParse(_kcalTargetCtrl.text.trim()) ?? 0;
        final autoP = (kg * 2.0).round();
        final autoF = (kcal * 0.25 / 9).round();
        final p = int.tryParse(_proteinTargetCtrl.text.trim()) ?? autoP;
        final f = int.tryParse(_fatTargetCtrl.text.trim()) ?? autoF;
        final c = ((kcal - p * 4 - f * 9) / 4).clamp(0, double.infinity).round();
        void save() => Navigator.pop(ctx, true);
        Widget row(String label, TextEditingController ctrl, String unit, {String? hint, bool autofocus = false}) =>
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 13))),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: ctrl,
                    autofocus: autofocus,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 13),
                    onChanged: (_) => setS(() {}),
                    onSubmitted: (_) => save(),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: hint,
                      hintStyle: const TextStyle(fontSize: 13, color: Palette.muted),
                      suffixIcon: Padding(
                        padding: const EdgeInsets.only(left: 4, right: 10),
                        child: Text(unit, style: const TextStyle(fontSize: 12, color: Palette.muted)),
                      ),
                      suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Palette.line),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Palette.accent),
                      ),
                    ),
                  ),
                ),
              ]),
            );
        return AlertDialog(
          title: const Text('Daily targets', style: TextStyle(fontSize: 15)),
          content: SizedBox(
            width: 300,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              row('Calories', _kcalTargetCtrl, 'kcal', autofocus: true),
              row('Protein', _proteinTargetCtrl, 'g', hint: '$autoP'),
              row('Fat', _fatTargetCtrl, 'g', hint: '$autoF'),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  const SizedBox(width: 90, child: Text('Carbs', style: TextStyle(fontSize: 13, color: Palette.muted))),
                  SizedBox(
                    width: 110,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text('$c g', textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 13, color: Palette.muted)),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: save, child: const Text('Save')),
          ],
        );
      }),
    );
    if (saved != true) return;
    await widget.state.saveHealthSettings(HealthSettings(
      kcalGoal:      int.tryParse(_kcalTargetCtrl.text.trim()),
      proteinTarget: int.tryParse(_proteinTargetCtrl.text.trim()),
      fatTarget:     int.tryParse(_fatTargetCtrl.text.trim()),
    ));
  }

  Widget _manageBar(List<FoodEntry> entries) {
    final all = entries.isNotEmpty && entries.every((e) => _sel.contains(e.id));
    final has = _sel.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.accent.withValues(alpha: 0.5)),
      ),
      child: Row(children: [
        InkWell(
          onTap: entries.isEmpty ? null : () => _toggleSelAll(entries),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(children: [
              _SelectCircle(on: all),
              const SizedBox(width: 8),
              const Text('Select all', style: TextStyle(fontSize: 13)),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        Text(has ? '${_sel.length} selected' : '',
            style: const TextStyle(fontSize: 12, color: Palette.muted)),
        const Spacer(),
        TextButton.icon(
          onPressed: has ? () => _batch('move') : null,
          icon: const Icon(Icons.drive_file_move_outline, size: 16),
          label: const Text('Move'),
        ),
        TextButton.icon(
          onPressed: has ? () => _batch('copy') : null,
          icon: const Icon(Icons.copy_outlined, size: 16),
          label: const Text('Copy'),
        ),
        TextButton.icon(
          onPressed: has ? () => _batch('delete') : null,
          icon: const Icon(Icons.delete_outline, size: 16),
          label: const Text('Delete'),
        ),
      ]),
    );
  }

  String get _activeDate => _selectedDay != null ? _ymd(_selectedDay!) : _ymd(DateTime.now());
  bool get _isToday => _selectedDay == null || _ymd(_selectedDay!) == _ymd(DateTime.now());

  void _shiftDay(int delta) {
    final base = _selectedDay ?? DateTime.now();
    final next = base.add(Duration(days: delta));
    setState(() {
      _selectedDay = _ymd(next) == _ymd(DateTime.now()) ? null : next;
      _sel.clear();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _qtyCtrl.dispose();
    _manNameCtrl.dispose();
    _manKcalCtrl.dispose();
    _manProtCtrl.dispose();
    _manCarbCtrl.dispose();
    _manFatCtrl.dispose();
    _mealNameCtrl.dispose();
    _barcodeCtrl.dispose();
    _kcalTargetCtrl.dispose();
    _proteinTargetCtrl.dispose();
    _fatTargetCtrl.dispose();
    _wholeWheelCtrl.dispose();
    _fracWheelCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  static String _foodEmoji(String n) {
    if (n.contains('potato') || n.contains('chips') || n.contains('crisps') ||
        n.contains('walkers') || n.contains('pringles') || n.contains('doritos') ||
        n.contains('kettle') || n.contains('wedge')) return '🥔';
    if (n.contains('chicken') || n.contains('kfc') || n.contains('nando') ||
        n.contains('poultry') || n.contains('chickenjoy') || n.contains('katsu')) return '🍗';
    if (n.contains('egg')) return '🥚';
    if (n.contains('salmon') || n.contains('tuna') || n.contains('cod') ||
        n.contains('haddock') || n.contains('mackerel') || n.contains('sardine') ||
        n.contains('prawn') || n.contains('shrimp') || n.contains('seafood') ||
        n.contains('fish')) return '🐟';
    if (n.contains('steak') || n.contains('beef') || n.contains('lamb') ||
        n.contains('venison') || n.contains('mince')) return '🥩';
    if (n.contains('bacon') || n.contains('pork') || n.contains('ham') ||
        n.contains('sausage') || n.contains('hot dog') || n.contains('chorizo')) return '🥓';
    if (n.contains('turkey')) return '🦃';
    if (n.contains('rice') || n.contains('biryani') || n.contains('jollof') ||
        n.contains('risotto')) return '🍚';
    if (n.contains('pasta') || n.contains('spaghetti') || n.contains('penne') ||
        n.contains('lasagne') || n.contains('lasagna') || n.contains('mac') && n.contains('cheese')) return '🍝';
    if (n.contains('noodle') || n.contains('ramen') || n.contains('udon') ||
        n.contains('soba') || n.contains('pad thai')) return '🍜';
    if (n.contains('bread') || n.contains('toast') || n.contains('bagel') ||
        n.contains('baguette') || n.contains('roll') || n.contains('naan') ||
        n.contains('pitta') || n.contains('wrap') || n.contains('tortilla')) return '🍞';
    if (n.contains('oat') || n.contains('porridge') || n.contains('granola') ||
        n.contains('cereal') || n.contains('muesli')) return '🥣';
    if (n.contains('milk') || n.contains('yogurt') || n.contains('yoghurt') ||
        n.contains('kefir')) return '🥛';
    if (n.contains('cheese')) return '🧀';
    if (n.contains('butter') || n.contains('cream')) return '🧈';
    if (n.contains('avocado')) return '🥑';
    if (n.contains('broccoli')) return '🥦';
    if (n.contains('spinach') || n.contains('kale') || n.contains('lettuce') ||
        n.contains('cabbage') || n.contains('chard')) return '🥬';
    if (n.contains('carrot')) return '🥕';
    if (n.contains('tomato')) return '🍅';
    if (n.contains('pepper') && !n.contains('black pepper')) return '🫑';
    if (n.contains('onion') || n.contains('garlic') || n.contains('leek')) return '🧅';
    if (n.contains('mushroom')) return '🍄';
    if (n.contains('sweetcorn') || n.contains('corn')) return '🌽';
    if (n.contains('pea') || n.contains('edamame') || n.contains('bean') ||
        n.contains('lentil') || n.contains('chickpea') || n.contains('tofu') ||
        n.contains('hummus')) return '🫘';
    if (n.contains('salad')) return '🥗';
    if (n.contains('soup') || n.contains('stew') || n.contains('broth')) return '🍲';
    if (n.contains('curry') || n.contains('tikka') || n.contains('korma') ||
        n.contains('masala') || n.contains('dal') || n.contains('dhal')) return '🍛';
    if (n.contains('sushi') || n.contains('maki') || n.contains('nigiri')) return '🍣';
    if (n.contains('sandwich') || n.contains('sub') || n.contains('blt')) return '🥪';
    if (n.contains('burger') || n.contains('mcdonald') || n.contains('five guys') ||
        n.contains('byron') || n.contains('shake shack')) return '🍔';
    if (n.contains('pizza') || n.contains('domino')) return '🍕';
    if (n.contains('taco') || n.contains('burrito') || n.contains('fajita')) return '🌮';
    if (n.contains('fries') || n.contains('chips')) return '🍟';
    if (n.contains('banana')) return '🍌';
    if (n.contains('apple')) return '🍎';
    if (n.contains('orange') || n.contains('mandarin') || n.contains('clementine')) return '🍊';
    if (n.contains('berry') || n.contains('strawberry') || n.contains('blueberry') ||
        n.contains('raspberry') || n.contains('blackberry')) return '🍓';
    if (n.contains('grape')) return '🍇';
    if (n.contains('mango') || n.contains('peach') || n.contains('apricot')) return '🍑';
    if (n.contains('pineapple')) return '🍍';
    if (n.contains('watermelon') || n.contains('melon')) return '🍉';
    if (n.contains('lemon') || n.contains('lime')) return '🍋';
    if (n.contains('cherry')) return '🍒';
    if (n.contains('kiwi')) return '🥝';
    if (n.contains('nut') || n.contains('almond') || n.contains('cashew') ||
        n.contains('walnut') || n.contains('pecan') || n.contains('pistachio') ||
        n.contains('peanut') || n.contains('peanut butter')) return '🥜';
    if (n.contains('chocolate') || n.contains('cadbury') || n.contains('mars') ||
        n.contains('kitkat') || n.contains('twix') || n.contains('snickers') ||
        n.contains('bounty') || n.contains('kinder') || n.contains('ferrero') ||
        n.contains('toblerone') || n.contains('lindt') || n.contains('wispa') ||
        n.contains('flake') || n.contains('dairy milk')) return '🍫';
    if (n.contains('ice cream') || n.contains('gelato') || n.contains('sorbet')) return '🍦';
    if (n.contains('cake') || n.contains('brownie') || n.contains('cheesecake') ||
        n.contains('tiramisu') || n.contains('muffin') || n.contains('cupcake')) return '🎂';
    if (n.contains('biscuit') || n.contains('cookie') || n.contains('cracker')) return '🍪';
    if (n.contains('donut') || n.contains('doughnut') || n.contains('krispy')) return '🍩';
    if (n.contains('candy') || n.contains('sweet') || n.contains('haribo') ||
        n.contains('gummy') || n.contains('skittles') || n.contains('starburst') ||
        n.contains('jelly') || n.contains('wine gum') || n.contains('lollipop') ||
        n.contains('fudge') || n.contains('toffee')) return '🍬';
    if (n.contains('protein') || n.contains('shake') || n.contains('whey') ||
        n.contains('creatine') || n.contains('pre-workout') || n.contains('pre workout')) return '💪';
    if (n.contains('coffee') || n.contains('latte') || n.contains('cappuccino') ||
        n.contains('espresso') || n.contains('americano') || n.contains('macchiato') ||
        n.contains('starbucks') || n.contains('costa') || n.contains('matcha')) return '☕';
    if (n.contains('tea')) return '🍵';
    if (n.contains('juice') || n.contains('smoothie') || n.contains('coca') ||
        n.contains('pepsi') || n.contains('fanta') || n.contains('sprite') ||
        n.contains('red bull') || n.contains('monster') || n.contains('lucozade') ||
        n.contains('ribena')) return '🥤';
    if (n.contains('water')) return '💧';
    if (n.contains('beer') || n.contains('lager') || n.contains('cider') ||
        n.contains('guinness')) return '🍺';
    if (n.contains('wine') || n.contains('prosecco') || n.contains('champagne') ||
        n.contains('aperol') || n.contains('rosé')) return '🍷';
    if (n.contains('vodka') || n.contains('gin') || n.contains('whisky') ||
        n.contains('rum') || n.contains('tequila') || n.contains('cocktail') ||
        n.contains('mojito') || n.contains('baileys')) return '🍸';
    return '🍽';
  }

  static Color _foodEmojiBackground(String emoji) {
    switch (emoji) {
      case '🥔': return const Color(0xFF3A2D00);
      case '🍗': case '🦃': return const Color(0xFF2D3A1F);
      case '🥚': return const Color(0xFF3A3000);
      case '🐟': return const Color(0xFF1A2D3A);
      case '🥩': case '🥓': return const Color(0xFF3A1A1A);
      case '🍚': case '🍝': case '🍜': return const Color(0xFF2D2200);
      case '🍞': case '🥣': return const Color(0xFF3A2800);
      case '🥛': case '🧀': case '🧈': return const Color(0xFF3A3A2D);
      case '🥑': case '🥦': case '🥬': case '🥕': case '🌽': case '🧅':
      case '🍄': case '🫑': case '🫘': case '🥗': return const Color(0xFF1A3A1A);
      case '🍅': return const Color(0xFF3A1A1A);
      case '🍲': case '🍛': return const Color(0xFF2D2200);
      case '🍣': case '🌮': return const Color(0xFF1A2D3A);
      case '🥪': case '🍔': case '🍕': case '🍟': return const Color(0xFF3D2800);
      case '🍌': case '🍎': case '🍊': case '🍓': case '🍇': case '🍑':
      case '🍍': case '🍉': case '🍋': case '🍒': case '🥝': return const Color(0xFF1A3A1A);
      case '🥜': return const Color(0xFF2D2200);
      case '🍫': case '🍦': case '🎂': case '🍪': case '🍩': case '🍬': return const Color(0xFF3D1A3D);
      case '💪': return const Color(0xFF1A1A3A);
      case '☕': case '🍵': return const Color(0xFF3D2B1F);
      case '🥤': case '💧': return const Color(0xFF1A3A4A);
      case '🍺': case '🍷': case '🍸': return const Color(0xFF3D2B1F);
      default: return Palette.line;
    }
  }

  Widget _foodIcon(OffProduct p, {double size = 44}) {
    final n = p.name.toLowerCase();
    if (p.isLocal) {
      final emoji = _foodEmoji(n);
      final bg = _foodEmojiBackground(emoji);
      return Container(
        width: size, height: size,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        alignment: Alignment.center,
        child: Text(emoji, style: TextStyle(fontSize: size * 0.46)),
      );
    }
    // Branded / non-local fallback: material icon.
    final IconData icon;
    final Color bg;
    if (n.contains('beer') || n.contains('wine') || n.contains('vodka') ||
        n.contains('gin') || n.contains('whisky') || n.contains('cider') ||
        n.contains('lager') || n.contains('prosecco') || n.contains('guinness') ||
        n.contains('mojito') || n.contains('aperol') || n.contains('baileys')) {
      icon = Icons.local_bar; bg = const Color(0xFF3D2B1F);
    } else if (n.contains('coffee') || n.contains('latte') || n.contains('starbucks') ||
        n.contains('costa') || n.contains('cappuccino') || n.contains('espresso') ||
        n.contains('americano') || n.contains('matcha')) {
      icon = Icons.local_cafe; bg = const Color(0xFF3D2B1F);
    } else if (n.contains('coca') || n.contains('pepsi') || n.contains('fanta') ||
        n.contains('sprite') || n.contains('red bull') || n.contains('monster') ||
        n.contains('lucozade') || n.contains('juice') || n.contains('smoothie')) {
      icon = Icons.local_drink; bg = const Color(0xFF1A3A4A);
    } else if (n.contains('mcdonald') || n.contains('burger') || n.contains('subway') ||
        n.contains('greggs') || n.contains('domino') || n.contains('pizza') ||
        n.contains('five guys') || n.contains('taco') || n.contains('popeyes') ||
        n.contains('krispy') || n.contains('pret')) {
      icon = Icons.fastfood; bg = const Color(0xFF3D2800);
    } else if (n.contains('chicken') || n.contains('kfc') || n.contains('nando') ||
        n.contains('wagamama') || n.contains('katsu')) {
      icon = Icons.set_meal; bg = const Color(0xFF2D3A1F);
    } else if (n.contains('cake') || n.contains('biscuit') || n.contains('chocolate') ||
        n.contains('sweet') || n.contains('brownie') || n.contains('cookie') ||
        n.contains('donut') || n.contains('ice cream') || n.contains('dessert')) {
      icon = Icons.cake; bg = const Color(0xFF3D1A3D);
    } else if (n.contains('salad') || n.contains('broccoli') || n.contains('spinach') ||
        n.contains('kale') || n.contains('veg') || n.contains('carrot') ||
        n.contains('banana') || n.contains('apple') || n.contains('fruit') ||
        n.contains('berry') || n.contains('mango')) {
      icon = Icons.eco; bg = const Color(0xFF1A3A1A);
    } else if (n.contains('curry') || n.contains('rice') || n.contains('naan') ||
        n.contains('tikka') || n.contains('biryani') || n.contains('ramen') ||
        n.contains('noodle') || n.contains('sushi')) {
      icon = Icons.rice_bowl; bg = const Color(0xFF2D2200);
    } else {
      icon = Icons.inventory_2; bg = Palette.line;
    }
    return Container(
      width: size, height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Icon(icon, size: size * 0.45, color: Colors.white.withValues(alpha: 0.7)),
    );
  }

  static bool _foodNameMatches(String name, String query) {
    final n = name.toLowerCase();
    final q = query.toLowerCase().trim();
    if (n.contains(q)) return true;
    final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final tokens = n.split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();
    return words.every((w) => tokens.any((t) => t.startsWith(w)));
  }

  List<OffProduct> _searchLocalWithCustom(String q) {
    final built = searchLocal(q);
    final custom = widget.state.customFoods
        .where((f) => _foodNameMatches(f.name, q))
        .toList();
    final builtNames = built.map((f) => f.name.toLowerCase()).toSet();
    return [...custom.where((f) => !builtNames.contains(f.name.toLowerCase())), ...built];
  }

  void _onSearchChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() { _results = []; _pending = null; _searching = false; });
      return;
    }
    final local = _searchLocalWithCustom(q);
    setState(() { _results = local; _searching = true; });
    _debounce = Timer(const Duration(milliseconds: 600), () => _doSearch(q, local));
  }

  static const _brandPrefixes = {
    'sainsburys': 'sainsbury-s', "sainsbury's": 'sainsbury-s', 'sainsbury': 'sainsbury-s',
    'walkers': 'walkers', 'morrisons': 'morrisons',
    'lidl': 'lidl', 'tesco': 'tesco', 'asda': 'asda',
    'waitrose': 'waitrose', 'm&s': 'marks-spencer',
    'marks and spencer': 'marks-spencer', 'marks & spencer': 'marks-spencer',
    'aldi': 'aldi', 'co-op': 'the-co-operative', 'coop': 'the-co-operative',
  };

  Future<void> _doSearch(String q, List<OffProduct> local) async {
    // Auto-detect brand name typed as a prefix ("Waitrose nduja" → brand=waitrose)
    var searchQ = q.trim()
        .replaceAll('‘', "'").replaceAll('’', "'") // curly ' ' → straight '
        .replaceAll('“', '"').replaceAll('”', '"'); // curly " " → "
    var brand = _brandFilter;
    if (brand == null) {
      // Brand anywhere in the query ("waitrose nduja", "nduja waitrose")
      final lower = ' ${searchQ.toLowerCase()} ';
      for (final kv in _brandPrefixes.entries) {
        final i = lower.indexOf(' ${kv.key} ');
        if (i >= 0) {
          brand = kv.value;
          searchQ = (lower.substring(0, i) + lower.substring(i + kv.key.length + 1)).trim();
          break;
        }
      }
    }
    var off = await searchFood(searchQ, brand: brand);
    // If brand-filtered search returns nothing, retry without brand filter
    if (off.isEmpty && brand != null) {
      off = await searchFood(searchQ);
    }
    if (!mounted) return;
    if (_searchCtrl.text.trim() != q.trim()) return; // stale result guard
    final localNames = local.map((f) => f.name.toLowerCase()).toSet();
    final offExtra = off
        .where((p) => !localNames.contains(p.name.toLowerCase()))
        .toList();
    final merged = [...local, ...offExtra];
    setState(() { _results = merged; _searching = false; });
  }

  String _unit = 'g'; // active measurement unit for non-serving foods
  bool _itemMode = false; // true = quantity is item count, not grams

  final _wholeWheelCtrl = FixedExtentScrollController(initialItem: 1);
  final _fracWheelCtrl  = FixedExtentScrollController();
  static const _fracValues = [
    ('0', 0.0), ('¼', 0.25), ('⅓', 0.333), ('½', 0.5), ('¾', 0.75),
  ];

  void _updateQtyFromWheels() {
    final whole = _wholeWheelCtrl.selectedItem;
    final frac  = _fracValues[_fracWheelCtrl.selectedItem].$2;
    final total = whole + frac;
    if (total > 0) _qtyCtrl.text = total == total.truncateToDouble() ? total.toInt().toString() : total.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  /// Search hits carry only a name and photo; load the nutrition first.
  Future<bool> _pickProduct(OffProduct p) async {
    if (!p.needsDetails) { _selectProduct(p); return true; }
    setState(() => _searching = true);
    final full = await productDetails(p);
    if (!mounted) return false;
    setState(() => _searching = false);
    if (full != null && full.kcalPer100g > 0) { _selectProduct(full); return true; }
    if (full == null && p.kcalPer100g > 0) {
      // Product details refused (rate limit): use the kcal from the search hit.
      _selectProduct(OffProduct(name: p.name, kcalPer100g: p.kcalPer100g, imageUrl: p.imageUrl,
          protein: p.protein, servingGrams: p.servingGrams, servingName: p.servingName,
          brand: p.brand, code: p.code));
      _toast('Only kcal and protein loaded; Open Food Facts is busy');
      return true;
    }
    _toast(full == null
        ? "Couldn't load ${p.name} from Open Food Facts. Try again in a minute."
        : '${p.name} has no calories on Open Food Facts. Add it manually.');
    return false;
  }

  void _selectProduct(OffProduct p) {
    _manProtCtrl.clear();
    _manCarbCtrl.clear();
    _manFatCtrl.clear();
    setState(() {
      _pending = p;
      _favMode = false;
      _unit = 'g';
      _itemMode = !p.perServing && p.servingName != null && p.servingGrams != null;
      if (_itemMode) {
        _wholeWheelCtrl.jumpToItem(1);
        _fracWheelCtrl.jumpToItem(0);
      }
      if (p.perServing) {
        _qtyCtrl.text = '1';
      } else if (_itemMode) {
        _qtyCtrl.text = '1';
      } else if (p.servingGrams != null) {
        _qtyCtrl.text = p.servingGrams!.round().toString();
      } else {
        _qtyCtrl.text = '100';
      }
      _results = [];
    });
  }

  static const _unitGrams = {
    'g': 1.0, 'oz': 28.35, 'ml': 1.0,
    'tsp': 5.0, 'tbsp': 15.0, 'cup': 240.0,
  };

  // Quick-pick chips: (display label, qty string)
  static const _servingChips = [
    ('¼', '0.25'), ('⅓', '0.33'), ('½', '0.5'), ('¾', '0.75'),
    ('1', '1'), ('1½', '1.5'), ('2', '2'), ('3', '3'),
  ];
  static const _gramChips = [
    ('25g', '25'), ('50g', '50'), ('75g', '75'), ('100g', '100'),
    ('150g', '150'), ('200g', '200'), ('300g', '300'),
  ];
  static const _unitChips = [
    ('½', '0.5'), ('1', '1'), ('1½', '1.5'), ('2', '2'), ('3', '3'),
  ];

  FoodEntry _buildEntry(OffProduct p, double qty) {
    if (p.perServing) {
      return FoodEntry(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        date: _activeDate, name: p.name, meal: _activeMeal,
        kcal: p.kcalPer100g, quantity: qty, unit: 'serving',
        protein: p.protein, carbs: p.carbs, fat: p.fat,
      );
    }
    if (_itemMode && p.servingGrams != null) {
      final sg = p.servingGrams!;
      return FoodEntry(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        date: _activeDate, name: p.name, meal: _activeMeal,
        kcal: p.kcalPer100g * sg / 100.0,
        quantity: qty, unit: p.servingName ?? 'item',
        protein: p.protein != null ? p.protein! * sg / 100.0 : null,
        carbs:   p.carbs   != null ? p.carbs!   * sg / 100.0 : null,
        fat:     p.fat     != null ? p.fat!     * sg / 100.0 : null,
      );
    }
    final factor = _unitGrams[_unit] ?? 1.0;
    return FoodEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      date: _activeDate, name: p.name, meal: _activeMeal,
      kcal: p.kcalPer100g * factor / 100.0,
      quantity: qty, unit: _unit,
      protein: p.protein != null ? p.protein! * factor / 100.0 : null,
      carbs:   p.carbs   != null ? p.carbs!   * factor / 100.0 : null,
      fat:     p.fat     != null ? p.fat!     * factor / 100.0 : null,
    );
  }

  Future<void> _confirm() async {
    final p = _pending;
    if (p == null) return;
    final qty = double.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty <= 0) return;
    var entry = _buildEntry(p, qty);
    // Apply manually-entered macros when the product had none
    if (p.protein == null) {
      final prot = double.tryParse(_manProtCtrl.text.trim());
      final carb = double.tryParse(_manCarbCtrl.text.trim());
      final fat  = double.tryParse(_manFatCtrl.text.trim());
      if (prot != null || carb != null || fat != null) {
        entry = FoodEntry(
          id: entry.id, date: entry.date, name: entry.name,
          kcal: entry.kcal, quantity: entry.quantity, unit: entry.unit, meal: entry.meal,
          protein: prot, carbs: carb, fat: fat,
        );
      }
    }
    // Save OFF items to local custom foods so they appear instantly next time
    if (!p.isLocal) unawaited(widget.state.saveCustomFood(p));
    if (_favMode) {
      await widget.state.addFavourite(entry);
      _toast('Added ${entry.name} (${_foodQty(entry)}) to favourites');
      setState(() { _pending = null; _favMode = false; });
      return;
    }
    if (_mealMode) {
      setState(() { _mealItems.add(entry); _pending = null; _searchCtrl.clear(); _results = []; });
    } else {
      await widget.state.addFoodEntry(entry);
      // Keep the search open in the same meal section so the user can add more
      setState(() { _pending = null; _searchCtrl.clear(); _results = []; });
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  Future<void> _logFavourite(FoodEntry f) async {
    final e = FoodEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      date: _activeDate, name: f.name, meal: _activeMeal,
      kcal: f.kcal, quantity: f.quantity, unit: f.unit,
      protein: f.protein, carbs: f.carbs, fat: f.fat,
    );
    if (_mealMode) {
      setState(() => _mealItems.add(e));
    } else {
      await widget.state.addFoodEntry(e);
    }
  }

  /// Right-click on a search result: pick the quantity, then save as favourite.
  Future<void> _productMenu(OffProduct p, Offset pos) async {
    final c = await _ctxMenu(context, pos, [('fav', 'Add to favourites…')]);
    if (c != 'fav' || !mounted) return;
    if (await _pickProduct(p)) setState(() => _favMode = true);
  }

  Future<void> _favouriteMenu(FoodEntry f, Offset pos) async {
    final c = await _ctxMenu(context, pos, [('qty', 'Change quantity'), ('del', 'Remove from favourites')]);
    if (!mounted) return;
    if (c == 'del') {
      await widget.state.removeFavourite(f.id);
    } else if (c == 'qty') {
      final ctrl = TextEditingController(text: f.quantity % 1 == 0 ? f.quantity.round().toString() : '${f.quantity}');
      final v = await showDialog<double>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(f.name, style: const TextStyle(fontSize: 15)),
          content: TextField(
            controller: ctrl, autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: f.unit == 'serving' ? 'servings' : f.unit),
            onSubmitted: (t) => Navigator.pop(ctx, double.tryParse(t.trim())),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text.trim())), child: const Text('Save')),
          ],
        ),
      );
      if (v != null && v > 0) await widget.state.setFavouriteQty(f.id, v);
    }
  }

  Future<void> _logMeal() async {
    if (_mealItems.isEmpty) return;
    final base = DateTime.now().millisecondsSinceEpoch;
    final entries = _mealItems.asMap().entries.map((kv) {
      final e = kv.value;
      return FoodEntry(
        id: '$base${kv.key}',
        date: _activeDate,
        name: e.name,
        kcal: e.kcal,
        quantity: e.quantity,
        unit: e.unit,
        meal: _activeMeal,
        protein: e.protein,
        carbs: e.carbs,
        fat: e.fat,
      );
    }).toList();
    await widget.state.addFoodEntries(entries);
    setState(() { _mealItems = []; _mealMode = false; _savingMeal = false; _mealNameCtrl.clear(); });
  }

  Future<void> _saveAndLogMeal() async {
    final name = _mealNameCtrl.text.trim();
    if (name.isEmpty || _mealItems.isEmpty) return;
    final meal = SavedMeal(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      items: List.from(_mealItems),
    );
    await widget.state.saveMeal(meal);
    await _logMeal();
  }

  Future<void> _logSavedMeal(SavedMeal meal) async {
    final base = DateTime.now().millisecondsSinceEpoch;
    final entries = meal.items.asMap().entries.map((kv) {
      final e = kv.value;
      return FoodEntry(
        id: '$base${kv.key}',
        date: _activeDate,
        name: e.name,
        kcal: e.kcal,
        quantity: e.quantity,
        unit: e.unit,
        meal: _activeMeal,
        protein: e.protein,
        carbs: e.carbs,
        fat: e.fat,
      );
    }).toList();
    await widget.state.addFoodEntries(entries);
  }

  Future<void> _lookupBarcode() async {
    final code = _barcodeCtrl.text.trim();
    if (code.isEmpty) return;
    setState(() { _barcodeSearching = true; _barcodeProblem = null; });
    final r = await lookupBarcode(code);
    if (!mounted) return;
    if (r.product != null) {
      _selectProduct(r.product!);
      setState(() { _barcodeMode = false; _barcodeCtrl.clear(); _barcodeSearching = false; });
    } else {
      setState(() { _barcodeSearching = false; _barcodeProblem = r.problem; });
    }
  }

  Future<void> _addManual() async {
    final name = _manNameCtrl.text.trim();
    final kcal = double.tryParse(_manKcalCtrl.text.trim());
    if (name.isEmpty || kcal == null || kcal <= 0) return;
    final entry = FoodEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      date: _activeDate,
      name: name, kcal: kcal, quantity: 1.0, unit: 'kcal',
      meal: _manMeal ?? _activeMeal ?? AppState.guessMeal(),
      protein: double.tryParse(_manProtCtrl.text.trim()),
      carbs:   double.tryParse(_manCarbCtrl.text.trim()),
      fat:     double.tryParse(_manFatCtrl.text.trim()),
    );
    if (_mealMode) {
      setState(() {
        _mealItems.add(entry);
        _manNameCtrl.clear(); _manKcalCtrl.clear();
        _manProtCtrl.clear(); _manCarbCtrl.clear(); _manFatCtrl.clear();
      });
    } else {
      await widget.state.addFoodEntry(entry);
      setState(() {
        _manNameCtrl.clear(); _manKcalCtrl.clear();
        _manProtCtrl.clear(); _manCarbCtrl.clear(); _manFatCtrl.clear();
        _manualMode = false;
        _manMeal = null;
      });
    }
  }

  Widget _macroField(TextEditingController ctrl, String label) => SizedBox(
    width: 58,
    child: TextField(
      controller: ctrl,
      decoration: InputDecoration(
        labelText: label, isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(fontSize: 12),
    ),
  );

  Widget _searchBox() {
    return Container(
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Search row — collapses Manual/Barcode to icons at narrow widths
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: LayoutBuilder(builder: (ctx, bc) {
              final narrow = bc.maxWidth.isInfinite || bc.maxWidth < 380;
              return Row(children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: _mealMode
                          ? 'Add item to meal…'
                          : _activeMeal != null
                              ? 'Add to ${_activeMeal == "snack" ? "snacks" : _activeMeal}…'
                              : 'Search food…',
                      hintStyle: const TextStyle(fontSize: 13, color: Palette.muted),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      prefixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.only(right: 10),
                              child: SizedBox(width: 16, height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Palette.muted)),
                            )
                          : const Icon(Icons.search, size: 18, color: Palette.muted),
                      prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 0),
                    ),
                    style: const TextStyle(fontSize: 13),
                    onChanged: _onSearchChanged,
                    onSubmitted: (q) { if (q.trim().isNotEmpty) { _debounce?.cancel(); _doSearch(q, _searchLocalWithCustom(q)); } },
                  ),
                ),
                const SizedBox(width: 4),
                if (narrow) ...[
                  IconButton(
                    onPressed: () => setState(() { _manualMode = !_manualMode; _results = []; _pending = null; }),
                    icon: Icon(Icons.edit_note, size: 20,
                        color: _manualMode ? Palette.accent : Palette.muted),
                    tooltip: 'Manual entry',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  ),
                  IconButton(
                    onPressed: () => setState(() { _barcodeMode = !_barcodeMode; _barcodeCtrl.clear(); _barcodeProblem = null; }),
                    icon: Icon(Icons.qr_code_scanner, size: 20,
                        color: _barcodeMode ? Palette.accent : Palette.muted),
                    tooltip: 'Barcode',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  ),
                ] else ...[
                  TextButton(
                    onPressed: () => setState(() { _manualMode = !_manualMode; _results = []; _pending = null; }),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        foregroundColor: _manualMode ? Palette.accent : Palette.muted),
                    child: const Text('Manual', style: TextStyle(fontSize: 12)),
                  ),
                  TextButton(
                    onPressed: () => setState(() { _barcodeMode = !_barcodeMode; _barcodeCtrl.clear(); _barcodeProblem = null; }),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        foregroundColor: _barcodeMode ? Palette.accent : Palette.muted),
                    child: const Text('Barcode', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ]);
            }),
          ),

          // Brand filter chips
          const Divider(height: 1, color: Palette.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Wrap(
              spacing: 6,
              children: [
                for (final b in const [
                  ('Sainsbury\'s', 'sainsbury\'s'), ('Lidl', 'lidl'),
                  ('Tesco', 'tesco'), ('Asda', 'asda'),
                  ('Waitrose', 'waitrose'), ('M&S', 'marks-spencer'),
                  ('Aldi', 'aldi'), ('Co-op', 'the-co-operative'),
                ])
                  _BrandChip(
                    label: b.$1,
                    selected: _brandFilter == b.$2,
                    onTap: () {
                      setState(() { _brandFilter = _brandFilter == b.$2 ? null : b.$2; _results = []; });
                      final q = _searchCtrl.text.trim();
                      if (q.isNotEmpty) _onSearchChanged(q);
                    },
                  ),
              ],
            ),
          ),

          // Barcode lookup
          if (_barcodeMode) ...[
            const Divider(height: 1, color: Palette.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(children: [
                const Icon(Icons.qr_code_scanner, size: 18, color: Palette.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _barcodeCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Type barcode number (EAN/UPC)…',
                      hintStyle: TextStyle(fontSize: 13, color: Palette.muted),
                      isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.zero,
                    ),
                    style: const TextStyle(fontSize: 13),
                    keyboardType: TextInputType.number,
                    onSubmitted: (_) => _lookupBarcode(),
                  ),
                ),
                if (_barcodeSearching)
                  const SizedBox(width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Palette.muted))
                else
                  TextButton(
                    onPressed: _lookupBarcode,
                    style: TextButton.styleFrom(minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        foregroundColor: Palette.accent),
                    child: const Text('Look up', style: TextStyle(fontSize: 12)),
                  ),
              ]),
            ),
            if (_barcodeProblem != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(42, 0, 14, 10),
                child: Row(children: [
                  Expanded(child: Text(_barcodeProblem!,
                      style: const TextStyle(fontSize: 12, color: Palette.warn))),
                  TextButton(
                    onPressed: () => setState(() {
                      _barcodeMode = false; _barcodeProblem = null; _barcodeCtrl.clear(); _manualMode = true;
                    }),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        foregroundColor: Palette.accent),
                    child: const Text('Add manually', style: TextStyle(fontSize: 12)),
                  ),
                ]),
              ),
          ],

          // Favourites: one click logs them with their saved quantity
          if (_searchCtrl.text.trim().isEmpty && !_barcodeMode && !_manualMode && _pending == null &&
              widget.state.favouriteFoods.isNotEmpty) ...[
            const Divider(height: 1, color: Palette.line),
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 2),
              child: Text('Favourites', style: TextStyle(
                  fontSize: 11, color: Palette.muted, fontWeight: FontWeight.w600)),
            ),
            for (final f in widget.state.favouriteFoods) ...[
              GestureDetector(
                onSecondaryTapDown: (d) => _favouriteMenu(f, d.globalPosition),
                child: InkWell(
                  onTap: () => _logFavourite(f),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Row(children: [
                      const Icon(Icons.star_rounded, size: 16, color: Palette.accent),
                      const SizedBox(width: 10),
                      Expanded(child: WordText(f.name,
                          style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
                      Text(_foodQty(f), style: const TextStyle(fontSize: 11, color: Palette.muted)),
                      const SizedBox(width: 8),
                      SizedBox(width: 60, child: Text('${f.total.round()} kcal',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 12, color: Palette.muted))),
                      const SizedBox(width: 6),
                      const Icon(Icons.add, size: 16, color: Palette.muted),
                    ]),
                  ),
                ),
              ),
            ],
          ],

          // Recent foods (shown when search is empty)
          if (_searchCtrl.text.trim().isEmpty && !_barcodeMode && !_manualMode && _pending == null) ...[
            () {
              // Build recency+frequency ranked list from food log
              final log = widget.state.foodLog;
              final freq = <String, int>{};
              final lastEntry = <String, FoodEntry>{};
              for (final e in log) {
                freq[e.name] = (freq[e.name] ?? 0) + 1;
                if (lastEntry[e.name] == null || e.date.compareTo(lastEntry[e.name]!.date) > 0) {
                  lastEntry[e.name] = e;
                }
              }
              final names = lastEntry.keys.toList()
                ..sort((a, b) {
                  final fd = lastEntry[b]!.date.compareTo(lastEntry[a]!.date);
                  if (fd != 0) return fd;
                  return (freq[b] ?? 0) - (freq[a] ?? 0);
                });
              final recent = names.take(10).map((n) => lastEntry[n]!).toList();
              if (recent.isEmpty) return const SizedBox.shrink();
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Divider(height: 1, color: Palette.line),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                  child: Text('Recent', style: const TextStyle(
                      fontSize: 11, color: Palette.muted, fontWeight: FontWeight.w600)),
                ),
                for (int i = 0; i < recent.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: Palette.line),
                  GestureDetector(
                    onSecondaryTapDown: (d) async {
                      final e = recent[i];
                      final c = await _ctxMenu(context, d.globalPosition,
                          [('fav', 'Add to favourites (${_foodQty(e)})')]);
                      if (c == 'fav') {
                        await widget.state.addFavourite(e);
                        _toast('Added ${e.name} (${_foodQty(e)}) to favourites');
                      }
                    },
                    child: InkWell(
                    onTap: () {
                      final e = recent[i];
                      final p = OffProduct(
                        name: e.name,
                        kcalPer100g: e.kcal,
                        isLocal: true,
                        perServing: true,
                        protein: e.protein,
                        carbs: e.carbs,
                        fat: e.fat,
                      );
                      _selectProduct(p);
                      final qty = e.quantity;
                      _qtyCtrl.text = qty == qty.truncateToDouble()
                          ? qty.toInt().toString()
                          : qty.toStringAsFixed(1);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(children: [
                        _foodIcon(OffProduct(name: recent[i].name, kcalPer100g: 0, isLocal: true)),
                        const SizedBox(width: 10),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          WordText(recent[i].name,
                              style: const TextStyle(fontSize: 13),
                              overflow: TextOverflow.ellipsis),
                          Text('${recent[i].kcal.round()} kcal · last: ${recent[i].quantity % 1 == 0 ? recent[i].quantity.toInt() : recent[i].quantity} ${recent[i].unit}',
                              style: const TextStyle(fontSize: 11, color: Palette.muted)),
                        ])),
                        Icon(Icons.history, size: 14, color: Palette.muted.withValues(alpha: 0.5)),
                      ]),
                    ),
                  )),
                ],
              ]);
            }(),
          ],

          // Search results: portions first, then per-100g, then branded (OFF photos)
          if (_results.isNotEmpty) ...[
            () {
              final portions  = _results.where((p) => p.isLocal && p.perServing).toList();
              final per100    = _results.where((p) => p.isLocal && !p.perServing).toList();
              final branded   = _results.where((p) => !p.isLocal).toList();

              Widget _row(OffProduct p) => GestureDetector(
                onSecondaryTapDown: (d) => _productMenu(p, d.globalPosition),
                child: InkWell(
                onTap: () => _pickProduct(p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(children: [
                    p.imageUrl != null
                        ? _FoodImage(url: p.imageUrl!, size: 44, placeholder: _foodIcon(p))
                        : _foodIcon(p),
                    const SizedBox(width: 10),
                    Expanded(child: WordText(p.name,
                        style: const TextStyle(fontSize: 13),
                        overflow: TextOverflow.ellipsis)),
                    _SearchMacros(p: p),
                  ]),
                ),
              ));

              Widget _section(String title, List<OffProduct> items, {bool scroll = false}) {
                if (items.isEmpty) return const SizedBox.shrink();
                final rows = items.map(_row).toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Divider(height: 1, color: Palette.line),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                      child: Text(title,
                          style: const TextStyle(fontSize: 11, color: Palette.muted,
                              fontWeight: FontWeight.w600)),
                    ),
                    if (scroll)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: rows.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, color: Palette.line),
                          itemBuilder: (_, i) => rows[i],
                        ),
                      )
                    else
                      for (int i = 0; i < rows.length; i++) ...[
                        if (i > 0) const Divider(height: 1, color: Palette.line),
                        rows[i],
                      ],
                  ],
                );
              }

              // Grid card for branded products
              Widget _brandCard(OffProduct p) => GestureDetector(
                onSecondaryTapDown: (d) => _productMenu(p, d.globalPosition),
                child: InkWell(
                onTap: () => _pickProduct(p),
                borderRadius: BorderRadius.circular(8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: p.imageUrl != null
                        ? _FoodImage(url: p.imageUrl!, size: 80, placeholder: _foodIcon(p, size: 80))
                        : _foodIcon(p, size: 80),
                  ),
                  const SizedBox(height: 4),
                  WordText(p.name,
                    style: const TextStyle(fontSize: 11),
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center),
                  Text(p.kcalPer100g > 0 ? '${p.kcalPer100g.round()} kcal/100g' : 'kcal on tap',
                    style: const TextStyle(fontSize: 10, color: Palette.muted)),
                ]),
              ));

              Widget _brandedGrid(List<OffProduct> items) {
                if (items.isEmpty) return const SizedBox.shrink();
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Divider(height: 1, color: Palette.line),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                    child: Text('Branded products',
                        style: const TextStyle(fontSize: 11, color: Palette.muted,
                            fontWeight: FontWeight.w600)),
                  ),
                  SizedBox(
                    height: 148,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (_, i) => SizedBox(width: 104, child: _brandCard(items[i])),
                    ),
                  ),
                ]);
              }

              // Built-in foods matching only some words ("tomato" for "tomato and
              // mascarpone") go below Open Food Facts results.
              const filler = {'and', 'with', 'the', 'of', 'in', '&'};
              final words = _searchCtrl.text.toLowerCase().split(RegExp(r'\s+'))
                  .where((w) => w.isNotEmpty && !filler.contains(w)).toList();
              bool full(OffProduct p) => words.every((w) => p.name.toLowerCase().contains(w));
              final strong = [...portions, ...per100].any(full);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (!strong) _brandedGrid(branded),
                _section('Portions', portions),
                _section('Per 100g', per100),
                if (strong) _brandedGrid(branded),
              ]);
            }(),
          ],

          // Empty state: searched but nothing found
          if (!_searching && _results.isEmpty && _searchCtrl.text.trim().isNotEmpty && _pending == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Not found in database.', style: TextStyle(fontSize: 13, color: Palette.muted)),
                const SizedBox(height: 6),
                Row(children: [
                  TextButton.icon(
                    onPressed: () => setState(() { _barcodeMode = true; _manualMode = false; }),
                    icon: const Icon(Icons.qr_code_scanner, size: 16),
                    label: const Text('Scan barcode'),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: Palette.accent),
                  ),
                  const SizedBox(width: 16),
                  TextButton.icon(
                    onPressed: () => setState(() { _manualMode = true; _barcodeMode = false; }),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Enter manually'),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: Palette.muted),
                  ),
                ]),
              ]),
            ),

          // Pending: quantity entry
          if (_pending != null) ...[
            const Divider(height: 1, color: Palette.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Quick-pick fraction/amount chips
                  () {
                    final p = _pending!;
                    // If serving size is known, generate serving-based chips
                    final List<(String, String)> chips;
                    if (p.perServing) {
                      chips = _servingChips;
                    } else if (_itemMode && p.servingName != null) {
                      chips = const [];
                    } else if (p.servingGrams != null) {
                      final sg = p.servingGrams!;
                      chips = [
                        ('½ (${(sg * 0.5).round()}g)', (sg * 0.5).round().toString()),
                        ('1 (${sg.round()}g)', sg.round().toString()),
                        ('1½ (${(sg * 1.5).round()}g)', (sg * 1.5).round().toString()),
                        ('2 (${(sg * 2).round()}g)', (sg * 2).round().toString()),
                        ('3 (${(sg * 3).round()}g)', (sg * 3).round().toString()),
                      ];
                    } else if (_unit == 'g') {
                      chips = _gramChips;
                    } else {
                      chips = _unitChips;
                    }
                    if (_itemMode && p.servingName != null) {
                      // Two drum wheels: whole numbers + fractions
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SizedBox(
                          height: 110,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _WheelPicker(
                                controller: _wholeWheelCtrl,
                                items: [for (int i = 0; i <= 10; i++) '$i'],
                                onChanged: (_) => setState(_updateQtyFromWheels),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: Text(p.servingName!,
                                    style: const TextStyle(fontSize: 13, color: Palette.muted)),
                              ),
                              _WheelPicker(
                                controller: _fracWheelCtrl,
                                items: [for (final (label, _) in _fracValues) label],
                                onChanged: (_) => setState(_updateQtyFromWheels),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          for (final (label, qty) in chips)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: GestureDetector(
                                onTap: () => setState(() => _qtyCtrl.text = qty),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: _qtyCtrl.text == qty
                                        ? Palette.accent.withValues(alpha: 0.15)
                                        : Palette.line,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: _qtyCtrl.text == qty ? Palette.accent : Colors.transparent,
                                    ),
                                  ),
                                  child: Text(label, style: TextStyle(
                                    fontSize: 12,
                                    color: _qtyCtrl.text == qty ? Palette.accent : Palette.muted,
                                    fontWeight: _qtyCtrl.text == qty ? FontWeight.w600 : FontWeight.w400,
                                  )),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    );
                  }(),
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        WordText(_pending!.name,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis),
                        // Macro info line
                        () {
                          final p = _pending!;
                          final parts = <String>[];
                          if (p.protein != null) parts.add('P ${p.protein!.round()}g');
                          if (p.carbs   != null) parts.add('C ${p.carbs!.round()}g');
                          if (p.fat     != null) parts.add('F ${p.fat!.round()}g');
                          final macroStr = parts.isNotEmpty ? '  ·  ${parts.join('  ')}' : '';
                          final kcalLabel = p.perServing
                              ? '${p.kcalPer100g.round()} kcal/serving'
                              : _itemMode && p.servingName != null && p.servingGrams != null
                                  ? '${(p.kcalPer100g * p.servingGrams! / 100).round()} kcal/${p.servingName}  ·  ${p.kcalPer100g.round()} kcal/100g'
                                  : p.servingGrams != null
                                      ? '${(p.kcalPer100g * p.servingGrams! / 100).round()} kcal/serving  ·  ${p.kcalPer100g.round()} kcal/100g'
                                      : '${p.kcalPer100g.round()} kcal/100g';
                          return Text(kcalLabel + macroStr,
                            style: const TextStyle(fontSize: 11, color: Palette.muted));
                        }(),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    // Item/grams toggle when serving name known
                    if (!_pending!.perServing && _pending!.servingName != null && _pending!.servingGrams != null)
                      GestureDetector(
                        onTap: () => setState(() {
                          _itemMode = !_itemMode;
                          _qtyCtrl.text = _itemMode ? '1' : _pending!.servingGrams!.round().toString();
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Palette.line,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            _itemMode ? '/ ${_pending!.servingName}' : '/ g',
                            style: const TextStyle(fontSize: 12, color: Palette.muted),
                          ),
                        ),
                      ),
                    // Unit dropdown (only for per-100g foods without a named serving)
                    if (!_pending!.perServing && _pending!.servingName == null)
                      DropdownButton<String>(
                        value: _unit,
                        isDense: true,
                        underline: const SizedBox.shrink(),
                        style: const TextStyle(fontSize: 12, color: Palette.muted),
                        items: const [
                          DropdownMenuItem(value: 'g',    child: Text('g')),
                          DropdownMenuItem(value: 'oz',   child: Text('oz')),
                          DropdownMenuItem(value: 'ml',   child: Text('ml')),
                          DropdownMenuItem(value: 'tsp',  child: Text('tsp')),
                          DropdownMenuItem(value: 'tbsp', child: Text('tbsp')),
                          DropdownMenuItem(value: 'cup',  child: Text('cup')),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() {
                            _unit = v;
                            if (v == 'g') {
                              _qtyCtrl.text = '100';
                            } else if (v == 'cup') {
                              _qtyCtrl.text = '1';
                            } else {
                              _qtyCtrl.text = '1';
                            }
                          });
                        },
                      ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 65,
                      child: TextField(
                        controller: _qtyCtrl,
                        decoration: InputDecoration(
                          labelText: _pending!.perServing ? 'qty' : _unit,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        autofocus: true,
                        onSubmitted: (_) => _confirm(),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Live kcal preview (updates on every parent setState via ValueListenableBuilder)
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _qtyCtrl,
                      builder: (_, val, __) {
                        final q = double.tryParse(val.text) ?? 0;
                        final int k;
                        if (_pending!.perServing) {
                          k = (_pending!.kcalPer100g * q).round();
                        } else if (_itemMode && _pending!.servingGrams != null) {
                          k = (_pending!.kcalPer100g * _pending!.servingGrams! / 100.0 * q).round();
                        } else {
                          k = (_pending!.kcalPer100g * (_unitGrams[_unit] ?? 1.0) / 100.0 * q).round();
                        }
                        return SizedBox(
                          width: 52,
                          child: Text(k > 0 ? '= $k' : '',
                              style: const TextStyle(fontSize: 12, color: Palette.accent, fontWeight: FontWeight.w600)),
                        );
                      },
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      onPressed: _confirm,
                      style: FilledButton.styleFrom(minimumSize: const Size(56, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 12)),
                      child: Text(_favMode ? 'Save favourite' : _mealMode ? 'Add to meal' : 'Add'),
                    ),
                    const SizedBox(width: 4),
                    TextButton(
                      onPressed: () => setState(() { _pending = null; _favMode = false; }),
                      style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                      child: const Text('×'),
                    ),
                  ]),
                  // Macro override row: shown when product has no macro data
                  if (_pending!.protein == null) ...[
                    const SizedBox(height: 6),
                    Row(children: [
                      Text('Macros  ',
                          style: const TextStyle(fontSize: 11, color: Palette.muted)),
                      _macroField(_manProtCtrl, 'P g'),
                      const SizedBox(width: 6),
                      _macroField(_manCarbCtrl, 'C g'),
                      const SizedBox(width: 6),
                      _macroField(_manFatCtrl, 'F g'),
                    ]),
                  ],
                ],
              ),
            ),
          ],

          // Manual entry
          if (_manualMode) ...[
            const Divider(height: 1, color: Palette.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _manNameCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Food name', isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 0, vertical: 6),
                        border: InputBorder.none,
                      ),
                      style: const TextStyle(fontSize: 13),
                      autofocus: true,
                      onSubmitted: (_) => _addManual(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 70,
                    child: TextField(
                      controller: _manKcalCtrl,
                      decoration: const InputDecoration(
                        labelText: 'kcal', isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onSubmitted: (_) => _addManual(),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _addManual,
                    style: FilledButton.styleFrom(minimumSize: const Size(60, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 14)),
                    child: Text(_mealMode ? 'Add to meal' : 'Add'),
                  ),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  if (!_mealMode) ...[
                    // Which meal it goes in.
                    DropdownButton<String>(
                      value: _manMeal ?? _activeMeal ?? AppState.guessMeal(),
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      style: const TextStyle(fontSize: 12, color: Palette.text),
                      items: const [
                        DropdownMenuItem(value: 'breakfast', child: Text('Breakfast')),
                        DropdownMenuItem(value: 'lunch', child: Text('Lunch')),
                        DropdownMenuItem(value: 'dinner', child: Text('Dinner')),
                        DropdownMenuItem(value: 'snack', child: Text('Snacks')),
                      ],
                      onChanged: (v) => setState(() => _manMeal = v),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Text('Macros  ',
                      style: const TextStyle(fontSize: 11, color: Palette.muted)),
                  _macroField(_manProtCtrl, 'P g'),
                  const SizedBox(width: 6),
                  _macroField(_manCarbCtrl, 'C g'),
                  const SizedBox(width: 6),
                  _macroField(_manFatCtrl, 'F g'),
                ]),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeDate = _activeDate;
    final entries = widget.state.foodLog.where((e) => e.date == activeDate).toList();
    final total = entries.fold(0.0, (s, e) => s + e.total).round();
    final calHabit = widget.state.habits.values
        .where((h) => h.name.toLowerCase().contains('calori'))
        .firstOrNull;
    final hs = widget.state.healthSettings;
    final goal = (hs.kcalGoal ?? calHabit?.goal ?? 0).toDouble();
    final meals = widget.state.savedMeals;
    final displayDay = _selectedDay ?? DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Date nav ──────────────────────────────────────────────
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left, size: 20),
              color: Palette.muted,
              onPressed: () => _shiftDay(-1),
              tooltip: 'Previous day',
            ),
            GestureDetector(
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: displayDay,
                  firstDate: DateTime(2023),
                  lastDate: DateTime.now(),
                );
                if (d != null) {
                  setState(() {
                    _selectedDay = _ymd(d) == _ymd(DateTime.now()) ? null : d;
                    _sel.clear();
                  });
                }
              },
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Text(
                  _isToday ? 'Today' : '${displayDay.day}/${displayDay.month}/${displayDay.year}',
                  style: TextStyle(
                    fontSize: 13,
                    color: _isToday ? Palette.accent : Palette.text,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right, size: 20),
              color: _isToday ? Palette.line : Palette.muted,
              onPressed: _isToday ? null : () => _shiftDay(1),
              tooltip: 'Next day',
            ),
            const Spacer(),
            _HeaderButton(
              icon: Icons.tune,
              label: 'Targets',
              onTap: () => _editTargets(goal),
            ),
            const SizedBox(width: 4),
            _HeaderButton(
              icon: _managing ? Icons.check : Icons.checklist,
              label: _managing ? 'Done' : 'Manage',
              active: _managing,
              onTap: () => setState(() {
                _managing = !_managing;
                _sel.clear();
                if (_managing) { _activeMeal = null; _pending = null; _results = []; _searchCtrl.clear(); }
              }),
            ),
          ],
        ),
        if (_managing) _manageBar(entries),
        // ── Total + progress ──────────────────────────────────────
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('$total',
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: Palette.text, height: 1)),
            const SizedBox(width: 8),
            Text(
              goal > 0 ? '/ ${goal.round()} kcal' : 'kcal',
              style: const TextStyle(fontSize: 15, color: Palette.muted),
            ),
          ],
        ),
        if (goal > 0) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: (total / goal).clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: Palette.line,
              valueColor: AlwaysStoppedAnimation(
                total > goal ? Colors.redAccent : Palette.accent,
              ),
            ),
          ),
          const SizedBox(height: 6),
          () {
            final remaining = goal.round() - total;
            if (remaining > 0) {
              return Text('$remaining kcal remaining',
                  style: const TextStyle(fontSize: 11, color: Palette.muted));
            } else {
              return Text('${(-remaining)} kcal over target',
                  style: const TextStyle(fontSize: 11, color: Colors.redAccent));
            }
          }(),
        ],
        // Macro targets
        if (goal > 0) () {
          final tp = entries.fold<double>(0, (s, e) => s + (e.totalProtein ?? 0));
          final tc = entries.fold<double>(0, (s, e) => s + (e.totalCarbs ?? 0));
          final tf = entries.fold<double>(0, (s, e) => s + (e.totalFat ?? 0));
          final latestKg = widget.state.weightEntries.isNotEmpty
              ? (widget.state.weightEntries..sort((a, b) => a.date.compareTo(b.date))).last.kg
              : 70.0;
          final proteinTarget = (hs.proteinTarget ?? (latestKg * 2.0).round()).toDouble();
          final fatTarget     = (hs.fatTarget     ?? (goal * 0.25 / 9).round()).toDouble();
          final carbsTarget   = ((goal - proteinTarget * 4 - fatTarget * 9) / 4).clamp(0.0, double.infinity).roundToDouble();
          final proteinRemaining = (proteinTarget - tp).round();
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _MacroBar(label: 'P', current: tp, target: proteinTarget,
                  color: const Color(0xFF4FC3F7), barHeight: 7),
              if (proteinRemaining > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 3, left: 18),
                  child: Text('${proteinRemaining}g protein to go',
                      style: const TextStyle(fontSize: 11,
                          color: Color(0xFF4FC3F7), fontWeight: FontWeight.w600)),
                ),
              const SizedBox(height: 6),
              _MacroBar(label: 'C', current: tc, target: carbsTarget,
                  color: const Color(0xFFFFB74D)),
              const SizedBox(height: 6),
              _MacroBar(label: 'F', current: tf, target: fatTarget,
                  color: const Color(0xFFEF9A9A)),
            ]),
          );
        }(),
        const SizedBox(height: 20),

        // ── Meal sections ─────────────────────────────────────────
        for (final mealKey in const ['breakfast', 'lunch', 'dinner', 'snack']) ...[
          () {
            final parts = activeDate.split('-');
            final d = DateTime(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
            final prevDate = ymd(d.subtract(const Duration(days: 1)));
            final yesterdayEntries = widget.state.foodLog.where((e) => e.date == prevDate && e.meal == mealKey).toList();
            return _MealSection(
              label: mealKey == 'snack' ? 'Snacks' : '${mealKey[0].toUpperCase()}${mealKey.substring(1)}',
              icon: mealKey == 'breakfast' ? Icons.wb_sunny_outlined
                  : mealKey == 'lunch' ? Icons.lunch_dining_outlined
                  : mealKey == 'dinner' ? Icons.dinner_dining_outlined
                  : Icons.cookie_outlined,
              entries: entries.where((e) => e.meal == mealKey).toList(),
              isActive: _activeMeal == mealKey,
              hasYesterday: yesterdayEntries.isNotEmpty,
              onAdd: () => showFoodAdd(context, widget.state, date: activeDate, meal: mealKey),
              onCopyYesterday: () async {
                final now = DateTime.now().millisecondsSinceEpoch;
                final copied = yesterdayEntries.asMap().entries.map((kv) => FoodEntry(
                  id: '${now}_${kv.key}',
                  date: activeDate, name: kv.value.name, meal: kv.value.meal,
                  kcal: kv.value.kcal, quantity: kv.value.quantity, unit: kv.value.unit,
                  protein: kv.value.protein, carbs: kv.value.carbs, fat: kv.value.fat,
                )).toList();
                await widget.state.addFoodEntries(copied);
              },
              onDelete: widget.state.deleteFoodEntry,
              onEdit: widget.state.editFoodEntry,
              onFavourite: (e) async {
                await widget.state.addFavourite(e);
                _toast('Added ${e.name} (${_foodQty(e)}) to favourites');
              },
              selecting: _managing,
              selected: _sel,
              onToggle: _toggleSel,
              onToggleAll: () => _toggleSelAll(entries.where((e) => e.meal == mealKey)),
            );
          }(),
          // Search box appears inline right below the section it belongs to
          if (_activeMeal == mealKey) ...[
            const SizedBox(height: 4),
            _searchBox(),
          ],
          const SizedBox(height: 14),
        ],

        // ── Saved meals quick-log ─────────────────────────────────
        if (meals.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Saved meals', style: const TextStyle(fontSize: 11, color: Palette.muted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6, runSpacing: 6,
            children: [
              for (final m in meals)
                _MealChip(
                  meal: m,
                  onLog: () => _logSavedMeal(m),
                  onDelete: () => widget.state.deleteMeal(m.id),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],

        // ── Meal builder staging ──────────────────────────────────
        if (_mealMode && _mealItems.isNotEmpty) ...[
          Container(
            decoration: BoxDecoration(
              color: Palette.panel,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Palette.accent.withValues(alpha: 0.4)),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: Row(children: [
                    const Text('Building meal', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Palette.accent)),
                    const Spacer(),
                    Text(
                      '${_mealItems.fold(0.0, (s, e) => s + e.total).round()} kcal',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Palette.accent),
                    ),
                  ]),
                ),
                for (final item in _mealItems) ...[
                  const Divider(height: 1, color: Palette.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    child: Row(children: [
                      Expanded(child: WordText(item.name, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
                      Text('${item.total.round()} kcal', style: const TextStyle(fontSize: 12, color: Palette.muted)),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () => setState(() => _mealItems.remove(item)),
                        child: const Icon(Icons.close, size: 14, color: Palette.muted),
                      ),
                    ]),
                  ),
                ],
                const Divider(height: 1, color: Palette.line),
                if (_savingMeal)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _mealNameCtrl,
                          autofocus: true,
                          decoration: const InputDecoration(
                            hintText: 'Meal name',
                            isDense: true, border: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                            hintStyle: TextStyle(fontSize: 13, color: Palette.muted),
                          ),
                          style: const TextStyle(fontSize: 13),
                          onSubmitted: (_) => _saveAndLogMeal(),
                        ),
                      ),
                      TextButton(
                        onPressed: _saveAndLogMeal,
                        style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 10), foregroundColor: Palette.accent),
                        child: const Text('Save & log', style: TextStyle(fontSize: 12)),
                      ),
                      TextButton(
                        onPressed: () => setState(() { _savingMeal = false; _mealNameCtrl.clear(); }),
                        style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8), foregroundColor: Palette.muted),
                        child: const Text('×', style: TextStyle(fontSize: 13)),
                      ),
                    ]),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                    child: Row(children: [
                      FilledButton(
                        onPressed: _logMeal,
                        style: FilledButton.styleFrom(minimumSize: const Size(80, 32), padding: const EdgeInsets.symmetric(horizontal: 14)),
                        child: const Text('Log meal', style: TextStyle(fontSize: 12)),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => setState(() { _savingMeal = true; }),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(80, 32), padding: const EdgeInsets.symmetric(horizontal: 14), foregroundColor: Palette.accent),
                        child: const Text('Save & log', style: TextStyle(fontSize: 12)),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setState(() { _mealItems = []; }),
                        style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8), foregroundColor: Palette.muted),
                        child: const Text('Clear', style: TextStyle(fontSize: 12)),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // ── Water tracking ────────────────────────────────────────
        () {
          const goalMl = 2000;
          final logged = widget.state.waterLog[activeDate] ?? 0;
          final pct = (logged / goalMl).clamp(0.0, 1.0);
          final over = logged > goalMl;
          return Container(
            decoration: BoxDecoration(
              color: Palette.panel,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Palette.line),
            ),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.water_drop_outlined, size: 15, color: Color(0xFF4FC3F7)),
                const SizedBox(width: 6),
                Text('Water', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const Spacer(),
                Text(
                  logged >= 1000 ? '${(logged / 1000).toStringAsFixed(2)}L' : '${logged}ml',
                  style: TextStyle(
                    fontSize: 13,
                    color: over ? Palette.accent : Palette.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(' / ${goalMl ~/ 1000}L', style: const TextStyle(fontSize: 12, color: Palette.muted)),
              ]),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 5,
                  backgroundColor: Palette.line,
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF4FC3F7)),
                ),
              ),
              const SizedBox(height: 10),
              Row(children: [
                for (final ml in const [150, 250, 500, 750]) ...[
                  if (ml != 150) const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => widget.state.addWater(activeDate, ml),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 30),
                        padding: EdgeInsets.zero,
                        foregroundColor: const Color(0xFF4FC3F7),
                        side: const BorderSide(color: Color(0xFF4FC3F7), width: 0.5),
                      ),
                      child: Text(ml >= 1000 ? '${ml ~/ 1000}L' : '${ml}ml',
                          style: const TextStyle(fontSize: 11)),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () => _customWater(context, widget.state, activeDate, logged),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: const Color(0xFF4FC3F7),
                    side: const BorderSide(color: Color(0xFF4FC3F7), width: 0.5),
                  ),
                  child: const Text('Custom', style: TextStyle(fontSize: 11)),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: logged > 0 ? () => widget.state.removeWater(activeDate, 250) : null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(32, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: Palette.muted,
                    side: const BorderSide(color: Palette.line),
                  ),
                  child: const Icon(Icons.remove, size: 14),
                ),
              ]),
            ]),
          );
        }(),
        const SizedBox(height: 20),

      ],
    );
  }
}

// ─────────────────────────────────────────────────── Meal section widget

class _MealSection extends StatefulWidget {
  const _MealSection({
    required this.label,
    required this.icon,
    required this.entries,
    required this.isActive,
    required this.onAdd,
    required this.onDelete,
    required this.onEdit,
    this.onCopyYesterday,
    this.hasYesterday = false,
    this.onFavourite,
    this.selecting = false,
    this.selected = const {},
    this.onToggle,
    this.onToggleAll,
  });
  final bool selecting;
  final Set<String> selected;
  final void Function(String id)? onToggle;
  final VoidCallback? onToggleAll;
  final String label;
  final IconData icon;
  final List<FoodEntry> entries;
  final bool isActive;
  final VoidCallback onAdd;
  final Future<void> Function(String id) onDelete;
  final Future<void> Function(String id, double qty) onEdit;
  final VoidCallback? onCopyYesterday;
  final bool hasYesterday;
  final Future<void> Function(FoodEntry e)? onFavourite;

  @override
  State<_MealSection> createState() => _MealSectionState();
}

class _MealSectionState extends State<_MealSection> {
  String? _editingId;
  final _editCtrl = TextEditingController();

  @override
  void dispose() {
    _editCtrl.dispose();
    super.dispose();
  }

  void _startEdit(FoodEntry e) {
    final display = e.quantity % 1 == 0 ? e.quantity.round().toString() : e.quantity.toStringAsFixed(2);
    setState(() { _editingId = e.id; _editCtrl.text = display; });
  }

  Future<void> _saveEdit(FoodEntry e) async {
    final newQty = double.tryParse(_editCtrl.text.trim());
    if (newQty != null && newQty > 0) await widget.onEdit(e.id, newQty);
    setState(() => _editingId = null);
  }

  void _cancelEdit() => setState(() => _editingId = null);

  String _qtyLabel(FoodEntry e) => _foodQty(e);

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final total = entries.fold(0.0, (s, e) => s + e.total).round();
    return Container(
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: widget.isActive ? Palette.accent.withValues(alpha: 0.5) : Palette.line,
        ),
      ),
      child: Column(
        children: [
          // Header row
          InkWell(
            onTap: widget.selecting
                ? (entries.isEmpty ? null : widget.onToggleAll)
                : widget.onAdd,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(children: [
                if (widget.selecting && entries.isNotEmpty) ...[
                  _SelectCircle(on: entries.every((e) => widget.selected.contains(e.id))),
                  const SizedBox(width: 10),
                ],
                Icon(widget.icon, size: 16, color: widget.isActive ? Palette.accent : Palette.muted),
                const SizedBox(width: 8),
                Text(widget.label, style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600,
                  color: widget.isActive ? Palette.accent : Palette.text,
                )),
                const Spacer(),
                if (total > 0)
                  Text('$total kcal', style: const TextStyle(fontSize: 12, color: Palette.muted)),
                if (widget.hasYesterday && !widget.isActive && !widget.selecting) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Copy from yesterday',
                    child: InkWell(
                      onTap: widget.onCopyYesterday,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.copy_all_outlined, size: 15, color: Palette.muted),
                      ),
                    ),
                  ),
                ],
                if (!widget.selecting) ...[
                  const SizedBox(width: 4),
                  Icon(
                    widget.isActive ? Icons.close : Icons.add,
                    size: 18,
                    color: widget.isActive ? Palette.accent : Palette.muted,
                  ),
                ],
              ]),
            ),
          ),
          // Items
          if (entries.isNotEmpty) ...[
            const Divider(height: 1, color: Palette.line),
            for (final e in entries) ...[
              if (_editingId == e.id && !widget.selecting)
                // ── Inline edit row ──────────────────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
                  child: Row(children: [
                    Expanded(
                      child: WordText(e.name, style: const TextStyle(fontSize: 13),
                          overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 64,
                      child: TextField(
                        controller: _editCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        autofocus: true,
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          suffixText: e.unit == 'serving' ? '' : e.unit,
                          suffixStyle: const TextStyle(fontSize: 11, color: Palette.muted),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: const BorderSide(color: Palette.line),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: const BorderSide(color: Palette.accent),
                          ),
                        ),
                        onSubmitted: (_) => _saveEdit(e),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      icon: const Icon(Icons.check, size: 16),
                      color: Palette.accent,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => _saveEdit(e),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      color: Palette.muted,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: _cancelEdit,
                    ),
                  ]),
                )
              else
                // ── Normal display row ──────────────────────────────
                GestureDetector(
                  onSecondaryTapDown: widget.onFavourite == null || widget.selecting ? null : (d) async {
                    final c = await _ctxMenu(context, d.globalPosition,
                        [('fav', 'Add to favourites (${_qtyLabel(e)})'), ('edit', 'Change quantity'), ('del', 'Delete')]);
                    if (c == 'fav') {
                      await widget.onFavourite!(e);
                    } else if (c == 'edit') {
                      _startEdit(e);
                    } else if (c == 'del') {
                      await widget.onDelete(e.id);
                    }
                  },
                  child: InkWell(
                  onTap: widget.selecting ? () => widget.onToggle?.call(e.id) : () => _startEdit(e),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 7, 10, 7),
                    child: Row(children: [
                      if (widget.selecting) ...[
                        _SelectCircle(on: widget.selected.contains(e.id)),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            WordText(e.name, style: const TextStyle(fontSize: 13),
                                overflow: TextOverflow.ellipsis),
                            if (e.totalProtein != null || e.totalCarbs != null || e.totalFat != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Row(children: [
                                  if (e.totalProtein != null)
                                    _MacroTag(label: 'P', value: e.totalProtein!, color: const Color(0xFF4FC3F7)),
                                  if (e.totalCarbs != null) ...[
                                    const SizedBox(width: 5),
                                    _MacroTag(label: 'C', value: e.totalCarbs!, color: const Color(0xFFFFB74D)),
                                  ],
                                  if (e.totalFat != null) ...[
                                    const SizedBox(width: 5),
                                    _MacroTag(label: 'F', value: e.totalFat!, color: const Color(0xFFEF9A9A)),
                                  ],
                                ]),
                              ),
                          ],
                        ),
                      ),
                      Text(_qtyLabel(e),
                        style: const TextStyle(fontSize: 11, color: Palette.muted)),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 54,
                        child: Text('${e.total.round()} kcal',
                            style: const TextStyle(fontSize: 12, color: Palette.muted),
                            textAlign: TextAlign.right),
                      ),
                      if (!widget.selecting) ...[
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(Icons.close, size: 14),
                          color: Palette.muted,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => widget.onDelete(e.id),
                        ),
                      ],
                    ]),
                  ),
                ),
                ),
              if (e != entries.last) const Divider(height: 1, color: Palette.line),
            ],
          ],
        ],
      ),
    );
  }
}

class _SelectCircle extends StatelessWidget {
  const _SelectCircle({required this.on});
  final bool on;
  @override
  Widget build(BuildContext context) => Icon(
        on ? Icons.check_circle : Icons.radio_button_unchecked,
        size: 18,
        color: on ? Palette.accent : Palette.muted,
      );
}

// In-memory image cache keyed by URL.
final _imgCache = <String, Uint8List>{};

Future<Uint8List?> _fetchImage(String url) async {
  if (_imgCache.containsKey(url)) return _imgCache[url];
  try {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 6);
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('User-Agent', 'OrlinApp/1.0');
    final res = await req.close();
    if (res.statusCode != 200) { client.close(); return null; }
    final builder = BytesBuilder();
    await for (final chunk in res) { builder.add(chunk); }
    final bytes = builder.takeBytes();
    client.close();
    _imgCache[url] = bytes;
    return bytes;
  } catch (_) {
    return null;
  }
}

class _FoodImage extends StatefulWidget {
  const _FoodImage({required this.url, required this.size, required this.placeholder});
  final String url;
  final double size;
  final Widget placeholder;

  @override
  State<_FoodImage> createState() => _FoodImageState();
}

class _FoodImageState extends State<_FoodImage> {
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_FoodImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) { _bytes = null; _failed = false; _load(); }
  }

  void _load() {
    _fetchImage(widget.url).then((b) {
      if (!mounted) return;
      setState(() { _bytes = b; _failed = b == null; });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.placeholder;
    if (_bytes == null) return Container(width: widget.size, height: widget.size,
        decoration: BoxDecoration(color: Palette.line, borderRadius: BorderRadius.circular(8)));
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.memory(_bytes!, width: widget.size, height: widget.size,
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => widget.placeholder),
    );
  }
}

class _BrandChip extends StatelessWidget {
  const _BrandChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? Palette.accent.withValues(alpha: 0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? Palette.accent : Palette.line,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? Palette.accent : Palette.muted,
          ),
        ),
      ),
    );
  }
}

// Compact kcal + optional P/C/F for a search result row.
class _SearchMacros extends StatelessWidget {
  const _SearchMacros({required this.p});
  final OffProduct p;

  @override
  Widget build(BuildContext context) {
    final kcalLabel = p.kcalPer100g <= 0
        ? 'kcal on tap'
        : p.perServing
            ? '${p.kcalPer100g.round()} kcal'
            : '${p.kcalPer100g.round()} kcal/100g';
    if (p.protein == null && p.carbs == null && p.fat == null) {
      return Text(kcalLabel, style: const TextStyle(fontSize: 11, color: Palette.muted));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text(kcalLabel, style: const TextStyle(fontSize: 11, color: Palette.muted)),
      const SizedBox(height: 2),
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (p.protein != null) ...[
          Text('P${p.protein!.round()}', style: const TextStyle(fontSize: 10, color: Color(0xFF4FC3F7))),
          const SizedBox(width: 4),
        ],
        if (p.carbs != null) ...[
          Text('C${p.carbs!.round()}', style: const TextStyle(fontSize: 10, color: Color(0xFFFFB74D))),
          const SizedBox(width: 4),
        ],
        if (p.fat != null)
          Text('F${p.fat!.round()}', style: const TextStyle(fontSize: 10, color: Color(0xFFEF9A9A))),
      ]),
    ]);
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, required this.label, required this.onTap, this.active = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  @override
  Widget build(BuildContext context) {
    final color = active ? Palette.accent : Palette.muted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 13, color: color)),
        ]),
      ),
    );
  }
}

class _MacroBar extends StatelessWidget {
  const _MacroBar({required this.label, required this.current, required this.target, required this.color, this.barHeight = 4});
  final String label;
  final double current;
  final double target;
  final Color color;
  final double barHeight;

  @override
  Widget build(BuildContext context) {
    final pct = target > 0 ? (current / target).clamp(0.0, 1.0) : 0.0;
    final over = current > target && target > 0;
    final barColor = over ? Colors.redAccent : color;
    return Row(children: [
      SizedBox(width: 12, child: Text(label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color))),
      const SizedBox(width: 6),
      SizedBox(width: 36, child: Text('${current.round()}g',
        style: TextStyle(fontSize: 11, color: over ? Colors.redAccent : Palette.text),
        textAlign: TextAlign.right)),
      const SizedBox(width: 4),
      Text('/ ${target.round()}g',
        style: const TextStyle(fontSize: 11, color: Palette.muted)),
      const SizedBox(width: 10),
      Expanded(child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: pct,
          minHeight: barHeight,
          backgroundColor: Palette.line,
          valueColor: AlwaysStoppedAnimation(barColor),
        ),
      )),
    ]);
  }
}

class _MacroTag extends StatelessWidget {
  const _MacroTag({required this.label, required this.value, required this.color});
  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    '$label ${value.round()}g',
    style: TextStyle(fontSize: 10, color: color.withValues(alpha: 0.85)),
  );
}

class _MealChip extends StatelessWidget {
  const _MealChip({required this.meal, required this.onLog, required this.onDelete});
  final SavedMeal meal;
  final VoidCallback onLog;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Palette.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onLog,
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.add_circle_outline, size: 14, color: Palette.accent),
                const SizedBox(width: 5),
                Text(meal.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                const SizedBox(width: 5),
                Text('${meal.totalKcal} kcal', style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ]),
            ),
          ),
          InkWell(
            onTap: onDelete,
            borderRadius: const BorderRadius.horizontal(right: Radius.circular(20)),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(4, 6, 10, 6),
              child: Icon(Icons.close, size: 12, color: Palette.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _WheelPicker extends StatelessWidget {
  const _WheelPicker({required this.controller, required this.items, required this.onChanged});
  final FixedExtentScrollController controller;
  final List<String> items;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 110,
      child: Stack(children: [
        // Selection highlight
        Center(
          child: Container(
            height: 36,
            decoration: BoxDecoration(
              color: Palette.accent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Palette.accent.withValues(alpha: 0.3)),
            ),
          ),
        ),
        ListWheelScrollView.useDelegate(
          controller: controller,
          itemExtent: 36,
          diameterRatio: 1.4,
          overAndUnderCenterOpacity: 0.3,
          physics: const FixedExtentScrollPhysics(),
          onSelectedItemChanged: onChanged,
          childDelegate: ListWheelChildListDelegate(
            children: [
              for (final label in items)
                Center(
                  child: Text(label,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}


/// Asks for any amount of water in ml, then adds it (or takes it off).
Future<void> _customWater(BuildContext context, AppState state, String date, int logged) async {
  final ctrl = TextEditingController();
  int? amount() {
    final v = int.tryParse(ctrl.text.trim().toLowerCase().replaceAll('ml', '').trim());
    return v != null && v > 0 && v <= 5000 ? v : null;
  }
  final result = await showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('Water'),
        content: SizedBox(
          width: 260,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Amount', suffixText: 'ml', isDense: true),
            onChanged: (_) => setS(() {}),
            onSubmitted: (_) { final a = amount(); if (a != null) Navigator.pop(ctx, a); },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: amount() != null && logged > 0 ? () => Navigator.pop(ctx, -amount()!) : null,
            child: const Text('Remove'),
          ),
          TextButton(
            onPressed: amount() != null ? () => Navigator.pop(ctx, amount()) : null,
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
  // ctrl is left to the GC: disposing it here would race the dialog's close animation.
  if (result == null) return;
  if (result > 0) {
    await state.addWater(date, result);
  } else {
    await state.removeWater(date, -result);
  }
}

/// Exercise name that opens its pictures and steps when clicked.
class _HowToName extends StatefulWidget {
  const _HowToName({required this.state, required this.name});
  final AppState state;
  final String name;
  @override
  State<_HowToName> createState() => _HowToNameState();
}

class _HowToNameState extends State<_HowToName> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: () {
            final ex = ExerciseCatalog.instance.forRotaName(widget.name);
            if (ex != null) showExerciseSteps(context, ex);
          },
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: widget.name),
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(Icons.info_outline, size: 13,
                      color: _hover ? Palette.accent : Palette.muted.withValues(alpha: 0.6)),
                ),
              ),
            ]),
            style: TextStyle(fontSize: 13, color: _hover ? Palette.bright : Palette.text),
          ),
        ),
      );
}
