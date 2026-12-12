import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/rota.dart';
import 'theme.dart';

/// Lists the training days in the rota cycle: edit, reorder, remove, add.
Future<void> showRotaEditor(BuildContext context, AppState state, {bool addNew = false}) async {
  if (addNew) {
    final made = await showSessionEditor(context, null);
    if (made != null) await state.saveRota([...state.rota, made]);
  }
  if (!context.mounted) return;
  await showDialog<void>(context: context, builder: (_) => _RotaEditor(state: state));
}

class _RotaEditor extends StatefulWidget {
  const _RotaEditor({required this.state});
  final AppState state;

  @override
  State<_RotaEditor> createState() => _RotaEditorState();
}

class _RotaEditorState extends State<_RotaEditor> {
  late List<RotaSession> days = [...widget.state.rota];

  Future<void> _save(List<RotaSession> next) async {
    setState(() => days = next);
    await widget.state.saveRota(next);
  }

  Future<void> _edit(int i) async {
    final s = await showSessionEditor(context, days[i]);
    if (s != null) await _save([...days]..[i] = s);
  }

  Future<void> _editHome(int i) async {
    final h = await showSessionEditor(context, days[i].home, gym: false);
    if (h != null) await _save([...days]..[i] = days[i].copyWith(home: h));
  }

  Future<void> _add() async {
    final s = await showSessionEditor(context, null);
    if (s != null) await _save([...days, s]);
  }

  void _move(int i, int d) {
    final j = i + d;
    if (j < 0 || j >= days.length) return;
    final next = [...days];
    final t = next[i]; next[i] = next[j]; next[j] = t;
    _save(next);
  }

  Future<void> _remove(int i) async {
    if (days.length <= 1) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${days[i].label}?'),
        content: const Text('Your logged sessions stay; only this day leaves the cycle.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) await _save([...days]..removeAt(i));
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Go back to the original plan?'),
        content: const Text('Your added and edited days will be replaced by the 8-day plan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok == true) await _save([...defaultRota]);
  }

  @override
  Widget build(BuildContext context) {
    final todayIdx = widget.state.rotaToday == null
        ? null
        : widget.state.rotaDayNumber(widget.state.today)! - 1;
    return AlertDialog(
      title: const Text('Workouts'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('The cycle runs in this order, skipping Sundays. The house button sets what to do at home instead.',
              style: TextStyle(fontSize: 12, color: Palette.muted)),
          const SizedBox(height: 10),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (var i = 0; i < days.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: Palette.line),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(children: [
                    SizedBox(width: 48, child: Text('Day ${i + 1}',
                        style: const TextStyle(fontSize: 12, color: Palette.muted))),
                    Expanded(
                      child: InkWell(
                        onTap: () => _edit(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Flexible(child: Text(days[i].title,
                                  style: const TextStyle(fontWeight: FontWeight.w600))),
                              if (i == todayIdx) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Palette.accent.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text('Today', style: TextStyle(
                                      fontSize: 10, fontWeight: FontWeight.w700, color: Palette.accent)),
                                ),
                              ],
                            ]),
                            Text(
                                '${days[i].exercises.length} exercises'
                                '${days[i].home == null ? '  ·  no home version' : '  ·  at home: ${days[i].home!.title}'}',
                                style: const TextStyle(fontSize: 11, color: Palette.muted)),
                          ]),
                        ),
                      ),
                    ),
                    if (todayIdx != null && i != todayIdx)
                      TextButton(
                        onPressed: () async {
                          await widget.state.setRotaToday(i);
                          setState(() {});
                        },
                        child: const Text('Do this today', style: TextStyle(fontSize: 11)),
                      ),
                    _Icon(Icons.arrow_upward, 'Move up', i > 0 ? () => _move(i, -1) : null),
                    _Icon(Icons.arrow_downward, 'Move down', i < days.length - 1 ? () => _move(i, 1) : null),
                    _Icon(Icons.edit_outlined, 'Edit gym workout', () => _edit(i)),
                    _Icon(Icons.home_outlined, days[i].home == null ? 'Add home version' : 'Edit home version',
                        () => _editHome(i)),
                    _Icon(Icons.delete_outline, 'Remove', days.length > 1 ? () => _remove(i) : null),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add workout'),
          ),
        ]),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(onPressed: _reset,
            child: const Text('Reset to original plan', style: TextStyle(color: Palette.muted))),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ],
    );
  }
}

class _Icon extends StatelessWidget {
  const _Icon(this.icon, this.tip, this.onTap);
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        iconSize: 16,
        color: Palette.muted,
        onPressed: onTap,
        icon: Icon(icon),
      );
}

// ── one training day ────────────────────────────────────────────────────────

/// Edit (or, with null, create) a training day. Returns null if cancelled.
/// [gym] false edits a workout's home version.
Future<RotaSession?> showSessionEditor(BuildContext context, RotaSession? s, {bool gym = true}) =>
    showDialog<RotaSession>(context: context, builder: (_) => _SessionEditor(initial: s, gym: gym));

class _ExDraft {
  _ExDraft(RotaExercise e)
      : src = e,
        name = TextEditingController(text: e.name),
        scheme = TextEditingController(text: e.scheme),
        alt = TextEditingController(text: e.alt ?? ''),
        swap = TextEditingController(text: e.swap ?? ''),
        showMore = (e.alt ?? e.swap) != null;
  final RotaExercise src; // keeps the check/optional flags
  final TextEditingController name, scheme, alt, swap;
  bool showMore;

  RotaExercise? build() {
    final n = name.text.trim();
    if (n.isEmpty) return null;
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return RotaExercise(n,
        scheme: scheme.text.trim().isEmpty ? '3 x 8-12' : scheme.text.trim(),
        alt: opt(alt),
        swap: opt(swap),
        check: src.check && n == src.name,
        optional: src.optional);
  }

  void dispose() { name.dispose(); scheme.dispose(); alt.dispose(); swap.dispose(); }
}

class _BlockDraft {
  _BlockDraft(RotaBlock b)
      : muscle = TextEditingController(text: b.muscle),
        exercises = [for (final e in b.exercises) _ExDraft(e)];
  final TextEditingController muscle;
  final List<_ExDraft> exercises;
  void dispose() { muscle.dispose(); for (final e in exercises) { e.dispose(); } }
}

class _SessionEditor extends StatefulWidget {
  const _SessionEditor({required this.initial, required this.gym});
  final RotaSession? initial;
  final bool gym;

  @override
  State<_SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends State<_SessionEditor> {
  late final title = TextEditingController(text: widget.initial?.title ?? '');
  late final bool gym = widget.gym;
  late final List<_BlockDraft> blocks = [
    for (final b in widget.initial?.blocks ?? const [RotaBlock('', [RotaExercise('')])]) _BlockDraft(b),
  ];
  String? error;

  @override
  void dispose() {
    title.dispose();
    for (final b in blocks) { b.dispose(); }
    super.dispose();
  }

  void _save() {
    final t = title.text.trim();
    final out = <RotaBlock>[];
    for (final b in blocks) {
      final ex = [for (final e in b.exercises) e.build()].whereType<RotaExercise>().toList();
      if (ex.isNotEmpty) out.add(RotaBlock(b.muscle.text.trim().isEmpty ? 'Other' : b.muscle.text.trim(), ex));
    }
    if (t.isEmpty) return setState(() => error = 'Give the day a name.');
    if (out.isEmpty) return setState(() => error = 'Add at least one exercise.');
    Navigator.pop(context, RotaSession(t, gym, out, home: widget.initial?.home));
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint, isDense: true,
        hintStyle: const TextStyle(color: Palette.muted, fontSize: 13),
      );

  Widget _exRow(_BlockDraft b, int i) {
    final e = b.exercises[i];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(children: [
        Row(children: [
          Expanded(flex: 5, child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: e.name, decoration: _dec('Exercise'),
              style: const TextStyle(fontSize: 13))),
          const SizedBox(width: 8),
          SizedBox(width: 90, child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: e.scheme, decoration: _dec('3 x 8-12'),
              style: const TextStyle(fontSize: 13))),
          _Icon(Icons.close, 'Remove exercise', () => setState(() {
            b.exercises.removeAt(i).dispose();
          })),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null
          ? (gym ? 'New workout' : 'New home version')
          : 'Edit ${widget.initial!.label}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: title, autofocus: widget.initial == null,
                  decoration: const InputDecoration(labelText: 'Name', isDense: true))),
            ]),
            const SizedBox(height: 16),
            for (var bi = 0; bi < blocks.length; bi++) ...[
              Row(children: [
                Expanded(child: TextField(
                  cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                  controller: blocks[bi].muscle,
                  decoration: _dec('Muscle group'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Palette.accent),
                )),
                _Icon(Icons.delete_outline, 'Remove group', blocks.length > 1
                    ? () => setState(() => blocks.removeAt(bi).dispose())
                    : null),
              ]),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Column(children: [
                  for (var i = 0; i < blocks[bi].exercises.length; i++) _exRow(blocks[bi], i),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() =>
                          blocks[bi].exercises.add(_ExDraft(const RotaExercise('')))),
                      icon: const Icon(Icons.add, size: 14),
                      label: const Text('Exercise', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton.icon(
              onPressed: () => setState(() =>
                  blocks.add(_BlockDraft(const RotaBlock('', [RotaExercise('')])))),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Muscle group'),
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
