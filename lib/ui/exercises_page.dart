import 'dart:io';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/exercise_lib.dart';
import '../core/rota.dart';
import 'theme.dart';

/// Exercise library: the rota's exercises (and 870 more) with pictures and steps.
class ExercisesPage extends StatefulWidget {
  const ExercisesPage({super.key, required this.state});
  final AppState state;

  @override
  State<ExercisesPage> createState() => _ExercisesPageState();
}

class _ExercisesPageState extends State<ExercisesPage> {
  bool _all = false;
  final _search = TextEditingController();
  String _equip = 'all';
  String _muscle = 'all';
  // Selection: a rota exercise name, or a library id when browsing all.
  String? _rotaName;
  String? _libId;

  static const _equipChips = [
    ('all', 'All'), ('body only', 'Bodyweight'), ('dumbbell', 'Dumbbell'),
    ('machine', 'Machine'), ('cable', 'Cable'), ('barbell', 'Barbell'),
  ];

  @override
  void initState() {
    super.initState();
    widget.state.loadExerciseLib();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 380,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('My workouts')),
                  ButtonSegment(value: true, label: Text('All exercises')),
                ],
                selected: {_all},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => _all = v.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search exercises',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.line)),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.accent)),
                ),
              ),
              if (_all) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final (k, label) in _equipChips)
                    ChoiceChip(
                      label: Text(label, style: const TextStyle(fontSize: 12)),
                      selected: _equip == k,
                      onSelected: (_) => setState(() => _equip = k),
                    ),
                ]),
                const SizedBox(height: 8),
                _muscleMenu(),
              ],
            ]),
          ),
          Expanded(child: _all ? _allList(s) : _rotaList(s)),
        ]),
      ),
      const VerticalDivider(width: 1, color: Palette.line),
      Expanded(child: _detail(s)),
    ]);
  }

  Widget _muscleMenu() {
    final muscles = <String>{for (final e in widget.state.exerciseLib.all) ...e.primary}.toList()..sort();
    return DropdownButton<String>(
      value: _muscle,
      isExpanded: true,
      isDense: true,
      underline: const SizedBox.shrink(),
      style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 13, color: Palette.text),
      items: [
        const DropdownMenuItem(value: 'all', child: Text('All muscles')),
        for (final m in muscles) DropdownMenuItem(value: m, child: Text(_cap(m))),
      ],
      onChanged: (v) => setState(() => _muscle = v ?? 'all'),
    );
  }

  bool _matches(String name) {
    final q = _search.text.trim().toLowerCase();
    return q.isEmpty || q.split(RegExp(r'\s+')).every(name.toLowerCase().contains);
  }

  Widget _rotaList(AppState s) {
    final seen = <String>{};
    final groups = <(String, List<String>)>[];
    void add(RotaSession sess) {
      final names = [for (final e in sess.exercises) e.name].where(_matches).toList();
      if (names.isNotEmpty) groups.add((sess.label, names));
      seen.addAll(names);
    }
    for (final sess in s.rota) {
      add(sess);
      if (sess.home != null) add(sess.home!);
    }
    if (groups.isEmpty) return _empty('No exercises match.');
    return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
      for (final (label, names) in groups) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
          child: Text(label.toUpperCase(),
              style: const TextStyle(fontSize: 10.5, letterSpacing: 1.2, color: Palette.muted)),
        ),
        for (final n in names)
          _Tile(
            state: s,
            title: n,
            ex: _libFor(s, n),
            subtitle: _libFor(s, n)?.primary.map(_cap).join(', ') ??
                ((refFor(n)?.ids.isEmpty ?? true) ? 'Steps only, no picture' : ''),
            selected: !_all && _rotaName == n,
            onTap: () => setState(() => _rotaName = n),
          ),
      ],
    ]);
  }

  Widget _allList(AppState s) {
    if (s.exerciseLib.all.isEmpty) return _empty(s.exerciseLibError ?? 'Loading exercises...');
    final list = s.exerciseLib.all.where((e) =>
        (_equip == 'all' || e.equipment == _equip) &&
        (_muscle == 'all' || e.primary.contains(_muscle)) &&
        _matches(e.name)).toList();
    if (list.isEmpty) return _empty('No exercises match.');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 16, 4),
        child: Text('${list.length} exercises', style: const TextStyle(fontSize: 11, color: Palette.muted)),
      ),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          itemCount: list.length,
          itemExtent: 60,
          itemBuilder: (_, i) {
            final e = list[i];
            return _Tile(
              state: s,
              title: e.name,
              ex: e,
              subtitle: '${_equipLabel(e.equipment)} · ${e.primary.map(_cap).join(', ')}',
              selected: _all && _libId == e.id,
              onTap: () => setState(() => _libId = e.id),
            );
          },
        ),
      ),
    ]);
  }

  Widget _empty(String msg) => Padding(
        padding: const EdgeInsets.all(24),
        child: Text(msg, style: const TextStyle(fontSize: 13, color: Palette.muted)),
      );

  Widget _detail(AppState s) {
    if (_all) {
      final e = _libId == null ? null : s.exerciseLib.byId[_libId];
      if (e == null) return _hint();
      return ExerciseDetail(state: s, title: e.name, ex: e);
    }
    if (_rotaName == null) return _hint();
    return ExerciseDetail(state: s, title: _rotaName!, ex: _libFor(s, _rotaName!), ref: refFor(_rotaName!));
  }

  Widget _hint() => const Center(
        child: Text('Pick an exercise to see how it\'s done.',
            style: TextStyle(fontSize: 13, color: Palette.muted)),
      );
}

LibExercise? _libFor(AppState s, String rotaName) {
  final ids = refFor(rotaName)?.ids ?? const [];
  return ids.isEmpty ? null : s.exerciseLib.byId[ids.first];
}

String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

String _equipLabel(String e) => switch (e) {
      'body only' => 'Bodyweight',
      'e-z curl bar' => 'EZ bar',
      _ => _cap(e),
    };

/// Opens the how-to for a rota exercise in a dialog (used from the Health tab).
Future<void> showExerciseHowTo(BuildContext context, AppState s, String name) async {
  s.loadExerciseLib();
  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 760),
        child: ListenableBuilder(
          listenable: s,
          builder: (_, __) => Stack(children: [
            ExerciseDetail(state: s, title: name, ex: _libFor(s, name), ref: refFor(name)),
            Positioned(
              top: 12, right: 12,
              child: IconButton(
                icon: const Icon(Icons.close, size: 20),
                color: Palette.muted,
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.state, required this.title, required this.ex,
    required this.subtitle, required this.selected, required this.onTap,
  });
  final AppState state;
  final String title;
  final LibExercise? ex;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? Palette.panelHi : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 44, height: 44,
                  child: ex == null
                      ? Container(color: Palette.panel,
                          child: const Icon(Icons.accessibility_new, size: 20, color: Palette.muted))
                      : _LibImage(state: state, ex: ex!, index: 0, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: selected ? Palette.bright : Palette.text)),
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: Palette.muted)),
                ]),
              ),
            ]),
          ),
        ),
      );
}

/// Pictures, muscles, steps and a Darebee link for one exercise.
class ExerciseDetail extends StatelessWidget {
  const ExerciseDetail({super.key, required this.state, required this.title, this.ex, this.ref});
  final AppState state;
  final String title;
  final LibExercise? ex;
  final ExRef? ref;

  @override
  Widget build(BuildContext context) {
    final e = ex;
    // Own steps win when there's no picture match or the picture is only a close variant.
    final steps = ref?.howTo ?? e?.instructions ?? const <String>[];
    final pics = e == null ? 0 : e.images.length.clamp(0, 2);
    final loading = e == null && (ref?.ids.isNotEmpty ?? false) && state.exerciseLib.all.isEmpty;
    return ListView(padding: const EdgeInsets.fromLTRB(28, 24, 28, 32), children: [
      Padding(
        padding: const EdgeInsets.only(right: 40),
        child: Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
      ),
      if (e != null) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _Tag(_equipLabel(e.equipment)),
          if (e.level.isNotEmpty) _Tag(_cap(e.level)),
          for (final m in e.primary) _Tag(_cap(m), strong: true),
          for (final m in e.secondary) _Tag(_cap(m)),
        ]),
      ],
      const SizedBox(height: 18),
      if (loading)
        Text(state.exerciseLibError ?? 'Loading pictures...',
            style: const TextStyle(fontSize: 13, color: Palette.muted))
      else if (pics > 0)
        LayoutBuilder(builder: (_, c) {
          final w = ((c.maxWidth - 12) / 2).clamp(0.0, 360.0);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < pics; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              SizedBox(
                width: w,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: AspectRatio(
                      aspectRatio: 850 / 567,
                      child: Container(
                        color: Colors.white,
                        child: _LibImage(state: state, ex: e!, index: i, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(i == 0 ? 'Start' : 'Finish',
                      style: const TextStyle(fontSize: 11, color: Palette.muted)),
                ]),
              ),
            ],
          ]);
        }),
      if (ref?.note != null) ...[
        const SizedBox(height: 12),
        Text(ref!.note!, style: const TextStyle(fontSize: 13, color: Palette.warn, height: 1.4)),
      ],
      const SizedBox(height: 20),
      if (steps.isNotEmpty) ...[
        const Text('HOW TO', style: TextStyle(fontSize: 10.5, letterSpacing: 1.2, color: Palette.muted)),
        const SizedBox(height: 8),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 24,
                child: Text('${i + 1}', style: const TextStyle(fontSize: 13, color: Palette.accent, fontWeight: FontWeight.w600)),
              ),
              Expanded(child: Text(steps[i], style: const TextStyle(fontSize: 14, height: 1.45))),
            ]),
          ),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => Process.run('open', [darebeeUrl(title, ref)]),
          icon: const Icon(Icons.open_in_new, size: 15),
          label: Text(ref?.darebee != null ? 'Open on Darebee' : 'Search Darebee'),
        ),
      ),
      if (e != null)
        const Padding(
          padding: EdgeInsets.only(top: 4, left: 12),
          child: Text('Pictures: free-exercise-db (public domain)',
              style: TextStyle(fontSize: 10.5, color: Palette.muted)),
        ),
    ]);
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.strong = false});
  final String text;
  final bool strong;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: strong ? Palette.accent.withValues(alpha: 0.18) : Palette.panel,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: strong ? Palette.accent.withValues(alpha: 0.4) : Palette.line),
        ),
        child: Text(text, style: TextStyle(fontSize: 11.5, color: strong ? Palette.bright : Palette.muted)),
      );
}

// Futures per picture so rebuilds don't refetch.
final _picFutures = <String, Future<File?>>{};

class _LibImage extends StatelessWidget {
  const _LibImage({required this.state, required this.ex, required this.index, required this.fit});
  final AppState state;
  final LibExercise ex;
  final int index;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (index >= ex.images.length) return const SizedBox.shrink();
    final key = ex.images[index];
    final fut = _picFutures.putIfAbsent(key, () => state.exerciseLib.image(ex, index).then((f) {
          if (f == null) _picFutures.remove(key); // retry next time it's shown
          return f;
        }));
    return FutureBuilder<File?>(
      future: fut,
      builder: (_, snap) {
        final f = snap.data;
        if (f == null) {
          return Container(
            color: Palette.panel,
            alignment: Alignment.center,
            child: snap.connectionState == ConnectionState.done
                ? const Icon(Icons.image_not_supported_outlined, size: 18, color: Palette.muted)
                : const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.5)),
          );
        }
        return Image.file(f, fit: fit, gaplessPlayback: true);
      },
    );
  }
}
