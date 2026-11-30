import 'dart:io';

import 'package:flutter/material.dart';

import '../core/exercise_catalog.dart';
import 'theme.dart';

const _artColours = [
  Color(0xFFC9D5DF), // near body
  Color(0xFF5E6A75), // far limbs
  Color(0xFF262C33), // prop fill
  Color(0xFF46505A), // prop edge / floor
  Color(0xFF93A6B7), // weight
  Color(0xFFC9D5DF), // head
];

/// Paints one frame of an exercise drawing (120 x 84 canvas, scaled to fit).
class ExerciseArt extends StatelessWidget {
  const ExerciseArt({super.key, required this.ex, this.frame = 0});
  final CatExercise ex;
  final int frame;

  @override
  Widget build(BuildContext context) {
    final frames = ExerciseCatalog.instance.art[ex.art];
    return AspectRatio(
      aspectRatio: 120 / 84,
      child: CustomPaint(painter: _ArtPainter(frames == null ? const [] : frames[frame])),
    );
  }
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.ops);
  final List<List<num>> ops;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 120;
    canvas.scale(k);
    final stroke = Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round;
    final fill = Paint()..style = PaintingStyle.fill;
    for (final o in ops) {
      switch (o[0]) {
        case 0:
          stroke..color = _artColours[o[5].toInt()]..strokeWidth = o[6].toDouble();
          canvas.drawLine(Offset(o[1].toDouble(), o[2].toDouble()), Offset(o[3].toDouble(), o[4].toDouble()), stroke);
        case 1:
          fill.color = _artColours[o[4].toInt()];
          canvas.drawCircle(Offset(o[1].toDouble(), o[2].toDouble()), o[3].toDouble(), fill);
        default:
          fill.color = _artColours[o[6].toInt()];
          canvas.drawRRect(
              RRect.fromRectAndRadius(Rect.fromLTWH(o[1].toDouble(), o[2].toDouble(), o[3].toDouble(), o[4].toDouble()),
                  Radius.circular(o[5].toDouble())),
              fill);
      }
    }
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.ops != ops;
}

/// Tiles for every exercise, filterable by muscle group. Click one for its steps.
class ExerciseTiles extends StatefulWidget {
  const ExerciseTiles({super.key});
  @override
  State<ExerciseTiles> createState() => _ExerciseTilesState();
}

class _ExerciseTilesState extends State<ExerciseTiles> {
  String _group = 'All';
  String _where = 'all';
  static const _groups = ['All', 'Chest', 'Back', 'Shoulders', 'Arms', 'Legs', 'Core'];

  @override
  Widget build(BuildContext context) {
    final list = ExerciseCatalog.instance.all
        .where((e) => (_group == 'All' || e.group == _group) && (_where == 'all' || e.where == _where))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final g in _groups)
          ChoiceChip(
            label: Text(g, style: const TextStyle(fontSize: 12)),
            selected: _group == g,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => setState(() => _group = g),
          ),
        const SizedBox(width: 8),
        for (final (k, l) in const [('all', 'Gym + home'), ('home', 'Home'), ('gym', 'Gym')])
          ChoiceChip(
            label: Text(l, style: const TextStyle(fontSize: 12)),
            selected: _where == k,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => setState(() => _where = k),
          ),
      ]),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (_, c) {
        const gap = 10.0;
        final cols = (c.maxWidth / 150).floor().clamp(2, 6);
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final e in list) SizedBox(width: w, child: _Tile(ex: e)),
        ]);
      }),
    ]);
  }
}

class _Tile extends StatefulWidget {
  const _Tile({required this.ex});
  final CatExercise ex;
  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: () => showExerciseSteps(context, widget.ex),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              color: Palette.panel,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _hover ? Palette.accent.withValues(alpha: 0.6) : Palette.line),
            ),
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: ColoredBox(color: const Color(0xFF15181C), child: ExerciseArt(ex: widget.ex, frame: _hover ? 1 : 0)),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(widget.ex.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, height: 1.25)),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 2, top: 2),
                child: Text('${widget.ex.group} · ${widget.ex.where == 'home' ? 'Home' : 'Gym'}',
                    style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ),
            ]),
          ),
        ),
      );
}

/// Start + finish drawings and the steps for one exercise.
Future<void> showExerciseSteps(BuildContext context, CatExercise ex) => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(26, 22, 26, 22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(child: Text(ex.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600))),
                IconButton(icon: const Icon(Icons.close, size: 20), color: Palette.muted,
                    onPressed: () => Navigator.pop(ctx)),
              ]),
              Text('${ex.group} · ${ex.where == 'home' ? 'Home, no equipment' : 'Gym'}',
                  style: const TextStyle(fontSize: 12, color: Palette.muted)),
              const SizedBox(height: 14),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var i = 0; i < 2; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: ColoredBox(color: const Color(0xFF15181C), child: ExerciseArt(ex: ex, frame: i)),
                      ),
                      const SizedBox(height: 5),
                      Text(i == 0 ? 'Start' : 'Finish', style: const TextStyle(fontSize: 11, color: Palette.muted)),
                    ]),
                  ),
                ],
              ]),
              const SizedBox(height: 16),
              for (var i = 0; i < ex.steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: 22,
                      child: Text('${i + 1}', style: const TextStyle(fontSize: 13.5, color: Palette.accent, fontWeight: FontWeight.w600)),
                    ),
                    Expanded(child: Text(ex.steps[i], style: const TextStyle(fontSize: 14, height: 1.45))),
                  ]),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => Process.run('open', [ex.darebeeUrl]),
                  icon: const Icon(Icons.open_in_new, size: 15),
                  label: Text(ex.darebee != null ? 'Open on Darebee' : 'Search Darebee'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
