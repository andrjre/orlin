import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/gym.dart';
import '../core/models.dart';
import '../core/suggest.dart';
import 'charts.dart';
import 'theme.dart';

/// One calm column: what to lift next, how one lift is going, recent sessions.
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
