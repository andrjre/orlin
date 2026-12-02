// Workout mode: today's session one exercise at a time, full screen.
// Big start/finish drawings, the steps, set circles with a rest timer,
// Previous / Next. Finishing opens the Log session dialog.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/exercise_catalog.dart';
import '../core/rota.dart';
import 'exercise_art.dart';
import 'theme.dart';

const _artBg = Color(0xFF15181C);
const _restSecs = 90;

/// Opens workout mode. On Finish (or "Log it") returns the sets ticked for
/// each item, in order; null when left without logging.
Future<List<int>?> showWorkoutMode(BuildContext context, RotaSession session, List<RotaItem> items) async {
  final r = await Navigator.of(context).push<List<int>>(PageRouteBuilder(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (_, __, ___) => WorkoutMode(session: session, items: items),
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  ));
  return r;
}

class WorkoutMode extends StatefulWidget {
  const WorkoutMode({super.key, required this.session, required this.items});
  final RotaSession session;
  final List<RotaItem> items;

  @override
  State<WorkoutMode> createState() => _WorkoutModeState();
}

class _WorkoutModeState extends State<WorkoutMode> {
  final _started = DateTime.now();
  final _focus = FocusNode();
  late final List<int> _setsDone = List.filled(widget.items.length, 0);
  late final List<String> _muscle = [
    for (final b in widget.session.blocks)
      for (final _ in b.exercises) b.muscle,
  ];
  int _i = 0;
  int? _held; // frame pinned by a click, else it alternates
  DateTime? _restUntil;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      if (_restUntil != null && DateTime.now().isAfter(_restUntil!)) {
        _restUntil = null;
        SystemSound.play(SystemSoundType.alert);
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _focus.dispose();
    super.dispose();
  }

  RotaItem get _it => widget.items[_i];
  int get _frame => _held ?? (DateTime.now().millisecondsSinceEpoch ~/ 1500) % 2;
  int get _sets => _it.ex.setsReps.$1;
  bool get _last => _i == widget.items.length - 1;

  void _go(int d) {
    final n = _i + d;
    if (n < 0) return;
    if (n >= widget.items.length) {
      Navigator.pop(context, List<int>.of(_setsDone));
      return;
    }
    setState(() {
      _i = n;
      _held = null;
      _restUntil = null;
    });
  }

  void _tapSet(int k) => setState(() {
        if (k < _setsDone[_i]) {
          // Untick back to this set.
          _setsDone[_i] = k;
          _restUntil = null;
        } else {
          _setsDone[_i] = k + 1;
          // Rest between sets, not after the last one.
          _restUntil = _setsDone[_i] < _sets ? DateTime.now().add(const Duration(seconds: _restSecs)) : null;
        }
      });

  void _tickNextSet() {
    if (_setsDone[_i] < _sets) _tapSet(_setsDone[_i]);
  }

  Future<void> _end() async {
    final done = _setsDone.any((s) => s > 0);
    if (!done) {
      Navigator.pop(context);
      return;
    }
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End workout?', style: TextStyle(fontSize: 16)),
        content: const Text('You can log what you did, or leave without logging.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Keep going')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'leave'), child: const Text('Leave')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'log'), child: const Text('Log it')),
        ],
      ),
    );
    if (!mounted || r == null) return;
    Navigator.pop(context, r == 'log' ? List<int>.of(_setsDone) : null);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.enter) {
      _go(1);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _go(-1);
    } else if (k == LogicalKeyboardKey.space) {
      _tickNextSet();
    } else if (k == LogicalKeyboardKey.escape) {
      _end();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Palette.bg,
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _key,
          child: SafeArea(
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 900;
              return Padding(
                padding: EdgeInsets.fromLTRB(wide ? 36 : 18, 18, wide ? 36 : 18, 20),
                child: Column(children: [
                  _topBar(),
                  const SizedBox(height: 14),
                  _progress(),
                  SizedBox(height: wide ? 26 : 16),
                  Expanded(child: wide ? _wideBody() : _narrowBody()),
                  const SizedBox(height: 16),
                  _bottomBar(wide),
                ]),
              );
            }),
          ),
        ),
      );

  Widget _topBar() {
    final secs = DateTime.now().difference(_started).inSeconds;
    return Row(children: [
      IconButton(
        tooltip: 'End workout (Esc)',
        icon: const Icon(Icons.close, size: 22),
        color: Palette.muted,
        onPressed: _end,
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(widget.session.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, color: Palette.muted)),
      ),
      const Icon(Icons.timer_outlined, size: 16, color: Palette.muted),
      const SizedBox(width: 6),
      Text(_mmss(secs),
          style: const TextStyle(fontSize: 15, color: Palette.text, fontFeatures: [FontFeature.tabularFigures()])),
      const SizedBox(width: 18),
      Text('${_i + 1} of ${widget.items.length}', style: const TextStyle(fontSize: 15, color: Palette.text)),
    ]);
  }

  Widget _progress() => Row(children: [
        for (var k = 0; k < widget.items.length; k++) ...[
          if (k > 0) const SizedBox(width: 4),
          Expanded(
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => setState(() {
                  _i = k;
                  _held = null;
                  _restUntil = null;
                }),
                child: Container(
                  height: 5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: k == _i
                        ? Palette.bright
                        : _setsDone[k] >= widget.items[k].ex.setsReps.$1
                            ? Palette.accent.withValues(alpha: 0.55)
                            : _setsDone[k] > 0
                                ? Palette.accent.withValues(alpha: 0.28)
                                : Palette.line,
                  ),
                ),
              ),
            ),
          ),
        ],
      ]);

  CatExercise? get _cat => ExerciseCatalog.instance.forRotaName(_it.name);

  /// One big drawing that switches between start and finish every 1.5 s, so
  /// the movement reads. Click it to hold the current frame.
  Widget _art() {
    final ex = _cat;
    if (ex == null) {
      return AspectRatio(
        aspectRatio: 120 / 84,
        child: DecoratedBox(
          decoration: BoxDecoration(color: _artBg, borderRadius: BorderRadius.circular(16)),
          child: const Center(
              child: Text('No drawing for this one yet', style: TextStyle(color: Palette.muted))),
        ),
      );
    }
    final f = _frame;
    Widget chip(int k, String label) => MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => setState(() {
              _held = _held == k ? null : k;
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: f == k ? Palette.panelHi : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: f == k ? Palette.accent.withValues(alpha: 0.5) : Palette.line),
              ),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 11.5, letterSpacing: 1.3, color: f == k ? Palette.bright : Palette.muted)),
            ),
          ),
        );
    return LayoutBuilder(builder: (context, box) {
      // Fit the 120:84 drawing in the space, leaving room for the chips.
      var w = box.maxWidth;
      if (box.hasBoundedHeight) w = w.clamp(0.0, (box.maxHeight - 44) * 120 / 84).toDouble();
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => setState(() => _held = _held == null ? f : null),
            child: SizedBox(
              width: w,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: ColoredBox(
                  color: _artBg,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    child: ExerciseArt(key: ValueKey('${ex.id}$f'), ex: ex, frame: f),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          chip(0, 'START'),
          const SizedBox(width: 8),
          chip(1, 'FINISH'),
          const SizedBox(width: 12),
          if (_held != null)
            const Text('held, click to play', style: TextStyle(fontSize: 11.5, color: Palette.muted)),
        ]),
      ]);
    });
  }

  Widget _heading() {
    final it = _it;
    final target = it.target == null ? null : '${fmtNum(it.target!)} ${it.unit}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_muscle[_i].toUpperCase(),
          style: const TextStyle(fontSize: 11, letterSpacing: 1.5, color: Palette.muted)),
      const SizedBox(height: 6),
      Text(it.name, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, height: 1.15)),
      const SizedBox(height: 10),
      Wrap(spacing: 18, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.end, children: [
        Text(it.ex.scheme, style: const TextStyle(fontSize: 22, color: Palette.bright, fontWeight: FontWeight.w600)),
        if (widget.session.gym && target != null)
          Text('today $target', style: const TextStyle(fontSize: 17, color: Palette.text)),
        if (widget.session.gym && it.last != null)
          Text('last ${fmtNum(it.last!.weight!)} ${it.unit}',
              style: const TextStyle(fontSize: 15, color: Palette.muted)),
      ]),
    ]);
  }

  Widget _setsRow() {
    final done = _setsDone[_i];
    final rest = _restUntil == null ? 0 : _restUntil!.difference(DateTime.now()).inSeconds + 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        for (var k = 0; k < _sets; k++) ...[
          if (k > 0) const SizedBox(width: 12),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _tapSet(k),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: k < done ? Palette.accent : Colors.transparent,
                  border: Border.all(color: k < done ? Palette.accent : Palette.muted.withValues(alpha: 0.6), width: 2),
                ),
                child: k < done
                    ? const Icon(Icons.check_rounded, size: 24, color: Palette.bg)
                    : Text('${k + 1}', style: const TextStyle(fontSize: 17, color: Palette.text)),
              ),
            ),
          ),
        ],
        const SizedBox(width: 18),
        if (rest > 0) ...[
          const Icon(Icons.hourglass_bottom_rounded, size: 18, color: Palette.warn),
          const SizedBox(width: 6),
          Text('Rest ${_mmss(rest)}',
              style: const TextStyle(
                  fontSize: 20, color: Palette.warn, fontFeatures: [FontFeature.tabularFigures()])),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => setState(() => _restUntil = _restUntil!.add(const Duration(seconds: 30))),
            child: const Text('+30s'),
          ),
          TextButton(onPressed: () => setState(() => _restUntil = null), child: const Text('Skip')),
        ] else if (done >= _sets)
          const Text('All sets done', style: TextStyle(fontSize: 15, color: Palette.accent)),
      ]),
      const SizedBox(height: 6),
      const Text('Tap a circle (or press Space) after each set', style: TextStyle(fontSize: 11.5, color: Palette.muted)),
    ]);
  }

  Widget _steps() {
    final ex = _cat;
    if (ex == null) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var k = 0; k < ex.steps.length; k++)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 28,
              child: Text('${k + 1}',
                  style: const TextStyle(fontSize: 17, color: Palette.accent, fontWeight: FontWeight.w600)),
            ),
            Expanded(child: Text(ex.steps[k], style: const TextStyle(fontSize: 17, height: 1.45))),
          ]),
        ),
    ]);
  }

  Widget _wideBody() => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 11, child: Align(alignment: Alignment.topLeft, child: _art())),
        const SizedBox(width: 40),
        Expanded(
          flex: 8,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _heading(),
              const SizedBox(height: 24),
              _setsRow(),
              const SizedBox(height: 28),
              _steps(),
            ]),
          ),
        ),
      ]);

  Widget _narrowBody() => SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.42),
            child: _art(),
          ),
          const SizedBox(height: 18),
          _heading(),
          const SizedBox(height: 18),
          _setsRow(),
          const SizedBox(height: 22),
          _steps(),
        ]),
      );

  Widget _bottomBar(bool wide) {
    final next = _last ? null : widget.items[_i + 1].name;
    return Row(children: [
      OutlinedButton.icon(
        onPressed: _i == 0 ? null : () => _go(-1),
        icon: const Icon(Icons.arrow_back, size: 18),
        label: const Text('Previous'),
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16)),
      ),
      const Spacer(),
      if (wide && next != null)
        Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Text('Up next: $next', style: const TextStyle(fontSize: 14, color: Palette.muted)),
        ),
      FilledButton.icon(
        onPressed: () => _go(1),
        icon: Icon(_last ? Icons.check : Icons.arrow_forward, size: 20),
        label: Text(_last ? 'Finish workout' : 'Next', style: const TextStyle(fontSize: 16)),
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18)),
      ),
    ]);
  }
}
