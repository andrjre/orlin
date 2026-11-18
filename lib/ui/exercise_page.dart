import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/calories.dart';
import '../core/gym.dart';
import '../core/models.dart';
import '../core/suggest.dart';
import '../core/weight.dart';
import 'charts.dart';
import 'theme.dart';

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

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final plan = nextGym(s.gym, s.today);
    final progress = weightProgress(s.gym);
    final names = exerciseNames(s.gym);
    final keys = progress.keys.toList()..sort((a, b) => (names[a] ?? a).compareTo(names[b] ?? b));
    final sel = (lift != null && progress.containsKey(lift)) ? lift : (keys.isEmpty ? null : keys.first);
    final sessions = showAll ? s.gym : s.gym.take(4).toList();

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
          children: [
            _CaloriesSection(state: s),
            const SizedBox(height: 28),
            const Divider(color: Palette.line),
            const SizedBox(height: 20),
            _NextSession(plan: plan, onLog: () => _log(context, plan)),
            if (sel != null) ...[
              const SizedBox(height: 20),
              _Progress(
                points: progress[sel]!,
                keys: keys,
                names: names,
                selected: sel,
                onChanged: (k) => setState(() => lift = k),
              ),
            ],
            const SizedBox(height: 28),
            _WeightSection(state: s),
            const SizedBox(height: 28),
            const SectionTitle('Recent sessions'),
            if (s.gym.isEmpty)
              const Text('No sessions yet. Log your first one above.', style: TextStyle(color: Palette.muted)),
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
          ],
        ),
      ),
    );
  }

  Future<void> _log(BuildContext context, GymPlan plan) async {
    final session = await showDialog<GymSession>(
      context: context,
      builder: (_) => LogSessionDialog(state: widget.state, plan: plan),
    );
    if (session != null) await widget.state.addSession(session);
  }
}

String _ago(int? days) => switch (days) {
  null => '',
  0 => 'today',
  1 => 'yesterday',
  _ => '$days days ago',
};

class _NextSession extends StatelessWidget {
  const _NextSession({required this.plan, required this.onLog});

  final GymPlan plan;
  final VoidCallback onLog;

  @override
  Widget build(BuildContext context) {
    return GlowPanel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Next session', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      plan.lastDate == null
                          ? 'Log a session with weights and targets appear here.'
                          : 'Last trained ${prettyDate(plan.lastDate!)}  ·  ${_ago(plan.daysSince)}',
                      style: const TextStyle(fontSize: 13, color: Palette.muted),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: onLog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Log session'),
              ),
            ],
          ),
          if (plan.targets.isNotEmpty) ...[
            const SizedBox(height: 18),
            for (final t in plan.targets)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Palette.line)),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(t.name, style: const TextStyle(fontSize: 15))),
                    if (t.progressed)
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.arrow_upward_rounded, size: 15, color: Palette.bright),
                      ),
                    Text(
                      t.target,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: t.progressed ? Palette.bright : Palette.text,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            const Text(
              'Arrow = go up, because every set hit 10 reps last time.',
              style: TextStyle(fontSize: 11, color: Palette.muted),
            ),
          ],
        ],
      ),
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
              const Text('Progress', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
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
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          iconColor: Palette.muted,
          collapsedIconColor: Palette.muted,
          title: Text(
            '${prettyDate(parseYmd(g.date))}${g.title.isEmpty ? '' : '  ·  ${g.title}'}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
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
      ),
    );
  }
}

class _Row {
  _Row({String name = '', double? weight, int sets = 3, int reps = 10})
    : name = TextEditingController(text: name),
      weight = TextEditingController(text: weight == null ? '' : fmtNum(weight)),
      sets = TextEditingController(text: '$sets'),
      reps = TextEditingController(text: '$reps');

  final TextEditingController name, weight, sets, reps;

  ExerciseLog? toLog() {
    final n = name.text.trim();
    if (n.isEmpty) return null;
    return ExerciseLog(
      name: n,
      weight: double.tryParse(weight.text.trim()),
      sets: int.tryParse(sets.text.trim()),
      reps: int.tryParse(reps.text.trim()),
    );
  }

  void dispose() {
    name.dispose();
    weight.dispose();
    sets.dispose();
    reps.dispose();
  }
}

/// Log a gym session. Opens prefilled with the next-session targets, so most
/// days it is: adjust what differed, remove what you skipped, save.
class LogSessionDialog extends StatefulWidget {
  const LogSessionDialog({super.key, required this.state, required this.plan});

  final AppState state;
  final GymPlan plan;

  @override
  State<LogSessionDialog> createState() => _LogSessionDialogState();
}

class _LogSessionDialogState extends State<LogSessionDialog> {
  late DateTime date = widget.state.today;
  late final title = TextEditingController(text: widget.plan.title);
  late final rows = <_Row>[for (final t in widget.plan.targets) _Row(name: t.name, weight: t.weight)];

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
    return AlertDialog(
      backgroundColor: Palette.panelHi,
      title: const Text('Log session'),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_today, size: 16),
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: title,
                      decoration: const InputDecoration(hintText: 'Title (e.g. Upper)', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (rows.isNotEmpty)
                const Text(
                  'Filled in with today\'s targets. Change anything that went differently.',
                  style: TextStyle(fontSize: 12, color: Palette.muted),
                ),
              const SizedBox(height: 12),
              for (final r in rows) _rowEditor(r),
              TextButton.icon(
                onPressed: () => setState(() => rows.add(_Row())),
                icon: const Icon(Icons.add),
                label: const Text('Add exercise'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }

  Widget _rowEditor(_Row r) {
    final digits = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    InputDecoration dec(String l) => InputDecoration(labelText: l, isDense: true);
    return Padding(
      key: ObjectKey(r),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: TextField(controller: r.name, decoration: dec('Exercise')),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(controller: r.weight, decoration: dec('lbs'), inputFormatters: digits),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(controller: r.sets, decoration: dec('Sets'), inputFormatters: digits),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(controller: r.reps, decoration: dec('Reps'), inputFormatters: digits),
          ),
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () {
              setState(() => rows.remove(r));
              // Dispose after the frame so the removed TextFields detach first.
              WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
            },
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
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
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

// ═══════════════════════════════════════════════════════════ Calories section

String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';

class _CaloriesSection extends StatelessWidget {
  const _CaloriesSection({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final today = _ymd(DateTime.now());
    final entries = state.foodLog.where((e) => e.date == today).toList();
    final total = entries.fold(0.0, (s, e) => s + e.total).round();

    // Find goal from "Calories" habit if one exists
    final calHabit = state.habits.values.where(
        (h) => h.name.toLowerCase().contains('calori')).firstOrNull;
    final goal = calHabit?.goal ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SectionTitle('Calories'),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.add, size: 20, color: Palette.muted),
              tooltip: 'Log food',
              onPressed: () => _showAddDialog(context),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('$total', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: Palette.text)),
            const SizedBox(width: 6),
            Text(
              goal > 0 ? '/ ${goal.round()} kcal today' : 'kcal today',
              style: const TextStyle(fontSize: 14, color: Palette.muted),
            ),
          ],
        ),
        if (goal > 0) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: (total / goal).clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: Palette.line,
              valueColor: AlwaysStoppedAnimation(
                total > goal ? Colors.redAccent : Palette.accent,
              ),
            ),
          ),
        ],
        if (entries.isNotEmpty) ...[
          const SizedBox(height: 14),
          _FoodTable(entries: entries, onDelete: (id) => state.deleteFoodEntry(id)),
        ],
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Nothing logged yet today.',
                style: const TextStyle(fontSize: 13, color: Palette.muted)),
          ),
      ],
    );
  }

  void _showAddDialog(BuildContext context) {
    showDialog<void>(context: context, builder: (_) => _AddFoodDialog(state: state));
  }
}

class _FoodTable extends StatelessWidget {
  const _FoodTable({required this.entries, required this.onDelete});
  final List<FoodEntry> entries;
  final void Function(String id) onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.line),
      ),
      child: Column(
        children: [
          _header(),
          for (var i = 0; i < entries.length; i++) ...[
            const Divider(height: 1, color: Palette.line),
            _row(entries[i]),
          ],
        ],
      ),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Row(children: [
      Expanded(child: Text('FOOD', style: const TextStyle(fontSize: 10, letterSpacing: 1.1, color: Palette.muted, fontWeight: FontWeight.w700))),
      SizedBox(width: 60, child: Text('QTY', textAlign: TextAlign.right, style: const TextStyle(fontSize: 10, letterSpacing: 1.1, color: Palette.muted, fontWeight: FontWeight.w700))),
      SizedBox(width: 70, child: Text('KCAL', textAlign: TextAlign.right, style: const TextStyle(fontSize: 10, letterSpacing: 1.1, color: Palette.muted, fontWeight: FontWeight.w700))),
      const SizedBox(width: 32),
    ]),
  );

  Widget _row(FoodEntry e) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    child: Row(children: [
      Expanded(child: Text(e.name, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
      SizedBox(width: 60, child: Text(
        '${e.quantity % 1 == 0 ? e.quantity.round() : e.quantity.toStringAsFixed(1)} ${e.unit}',
        textAlign: TextAlign.right,
        style: const TextStyle(fontSize: 12, color: Palette.muted),
      )),
      SizedBox(width: 70, child: Text(
        '${e.total.round()}',
        textAlign: TextAlign.right,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      )),
      SizedBox(
        width: 32,
        child: IconButton(
          icon: const Icon(Icons.close, size: 14),
          color: Palette.muted,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          onPressed: () => onDelete(e.id),
        ),
      ),
    ]),
  );
}

// ─────────────────────────────────────────────── Add food dialog

class _AddFoodDialog extends StatefulWidget {
  const _AddFoodDialog({required this.state});
  final AppState state;
  @override
  State<_AddFoodDialog> createState() => _AddFoodDialogState();
}

class _AddFoodDialogState extends State<_AddFoodDialog> {
  final _searchCtrl = TextEditingController();
  final _nameCtrl   = TextEditingController();
  final _kcalCtrl   = TextEditingController();
  final _qtyCtrl    = TextEditingController(text: '100');
  final _unitCtrl   = TextEditingController(text: 'g');

  List<OffProduct> _results = [];
  bool _searching = false;
  bool _manual = false;
  OffProduct? _selected;

  @override
  void dispose() {
    _searchCtrl.dispose(); _nameCtrl.dispose();
    _kcalCtrl.dispose(); _qtyCtrl.dispose(); _unitCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    if (q.trim().isEmpty) return;
    setState(() { _searching = true; _results = []; _selected = null; });
    final r = await searchFood(q);
    if (!mounted) return;
    setState(() { _results = r; _searching = false; });
  }

  void _pick(OffProduct p) {
    setState(() {
      _selected = p;
      _nameCtrl.text = p.name;
      _kcalCtrl.text = p.kcalPer100g.round().toString();
      _qtyCtrl.text = '100';
      _unitCtrl.text = 'g';
      _manual = true;
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final kcal = double.tryParse(_kcalCtrl.text.trim());
    final qty  = double.tryParse(_qtyCtrl.text.trim()) ?? 1.0;
    final unit = _unitCtrl.text.trim();
    if (name.isEmpty || kcal == null || kcal <= 0) return;

    // kcal field is per 100g when unit is g/ml, otherwise per serving
    final kcalPerUnit = (unit == 'g' || unit == 'ml') ? kcal / 100.0 : kcal;

    final entry = FoodEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      date: _ymd(DateTime.now()),
      name: name,
      kcal: kcalPerUnit,
      quantity: qty,
      unit: unit,
    );
    await widget.state.addFoodEntry(entry);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Log food'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!_manual) ...[
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(hintText: 'Search Open Food Facts…', isDense: true),
                    onSubmitted: _search,
                  ),
                ),
                const SizedBox(width: 8),
                _searching
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : IconButton(
                        icon: const Icon(Icons.search, size: 20),
                        onPressed: () => _search(_searchCtrl.text),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
              ]),
              if (_results.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  constraints: const BoxConstraints(maxHeight: 200),
                  decoration: BoxDecoration(
                    border: Border.all(color: Palette.line),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: min(_results.length, 10),
                    separatorBuilder: (_, __) => const Divider(height: 1, color: Palette.line),
                    itemBuilder: (_, i) {
                      final p = _results[i];
                      return InkWell(
                        onTap: () => _pick(p),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          child: Row(children: [
                            Expanded(child: Text(p.name, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
                            Text('${p.kcalPer100g.round()} kcal/100g',
                                style: const TextStyle(fontSize: 11, color: Palette.muted)),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (!_searching && _results.isEmpty && _searchCtrl.text.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('No results. Try manual entry below.',
                      style: TextStyle(fontSize: 12, color: Palette.muted)),
                ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => setState(() { _manual = true; }),
                child: const Text('Manual entry'),
              ),
            ],
            if (_manual) ...[
              if (_selected != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(_selected!.name,
                      style: const TextStyle(fontSize: 12, color: Palette.muted)),
                ),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Food name', isDense: true),
                autofocus: _selected == null,
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _kcalCtrl,
                    decoration: InputDecoration(
                      labelText: (_unitCtrl.text == 'g' || _unitCtrl.text == 'ml')
                          ? 'kcal per 100 ${_unitCtrl.text}' : 'kcal',
                      isDense: true,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 70,
                  child: TextField(
                    controller: _qtyCtrl,
                    decoration: const InputDecoration(labelText: 'Qty', isDense: true),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 60,
                  child: TextField(
                    controller: _unitCtrl,
                    decoration: const InputDecoration(labelText: 'Unit', isDense: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              Text(
                () {
                  final kcal = double.tryParse(_kcalCtrl.text) ?? 0;
                  final qty = double.tryParse(_qtyCtrl.text) ?? 0;
                  final unit = _unitCtrl.text.trim();
                  final total = (unit == 'g' || unit == 'ml')
                      ? (kcal / 100 * qty).round()
                      : (kcal * qty).round();
                  return total > 0 ? '= $total kcal' : '';
                }(),
                style: const TextStyle(fontSize: 13, color: Palette.accent, fontWeight: FontWeight.w600),
              ),
              if (_selected != null || !_manual)
                TextButton(
                  onPressed: () => setState(() { _manual = false; _selected = null; }),
                  child: const Text('← Back to search'),
                ),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Add')),
      ],
    );
  }
}
