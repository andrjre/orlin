import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/exercise_catalog.dart';
import 'theme.dart';

const _artColours = [
  Color(0xFFD2DBE3), // near body
  Color(0xFF66727D), // far limbs
  Color(0xFF262C33), // prop fill
  Color(0xFF46505A), // prop edge / floor
  Color(0xFF93A6B7), // weight
  Color(0xFFD2DBE3), // head
  Color(0xFF15181C), // background (outline around a head in front of the body)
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
        case 3:
          fill.color = _artColours[o[1].toInt()];
          final path = Path()..moveTo(o[2].toDouble(), o[3].toDouble());
          for (var i = 4; i + 1 < o.length; i += 2) {
            path.lineTo(o[i].toDouble(), o[i + 1].toDouble());
          }
          canvas.drawPath(path..close(), fill);
        case 4:
          fill.color = _artColours[o[7].toInt()];
          canvas.drawPath(_capsule(o), fill);
        default:
          fill.color = _artColours[o[6].toInt()];
          canvas.drawRRect(
              RRect.fromRectAndRadius(Rect.fromLTWH(o[1].toDouble(), o[2].toDouble(), o[3].toDouble(), o[4].toDouble()),
                  Radius.circular(o[5].toDouble())),
              fill);
      }
    }
  }

  /// Tapered capsule: round end r1 at (x1,y1), r2 at (x2,y2). Same shape as
  /// capsule_path in tool/exercise_art.py.
  static Path _capsule(List<num> o) {
    final x1 = o[1].toDouble(), y1 = o[2].toDouble(), x2 = o[3].toDouble(), y2 = o[4].toDouble();
    final r1 = o[5].toDouble(), r2 = o[6].toDouble();
    final dx = x2 - x1, dy = y2 - y1;
    final l = (dx * dx + dy * dy) == 0 ? 0.01 : math.sqrt(dx * dx + dy * dy);
    final nx = -dy / l, ny = dx / l;
    return Path()
      ..moveTo(x1 + nx * r1, y1 + ny * r1)
      ..lineTo(x2 + nx * r2, y2 + ny * r2)
      ..arcToPoint(Offset(x2 - nx * r2, y2 - ny * r2), radius: Radius.circular(r2), clockwise: false)
      ..lineTo(x1 - nx * r1, y1 - ny * r1)
      ..arcToPoint(Offset(x1 + nx * r1, y1 + ny * r1), radius: Radius.circular(r1), clockwise: false)
      ..close();
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.ops != ops;
}

/// Exercises tab: tile grid on the left, the picked exercise on the right.
class ExerciseLibrary extends StatefulWidget {
  const ExerciseLibrary({super.key});
  @override
  State<ExerciseLibrary> createState() => _ExerciseLibraryState();
}

class _ExerciseLibraryState extends State<ExerciseLibrary> {
  String? _id;

  @override
  Widget build(BuildContext context) {
    final cat = ExerciseCatalog.instance;
    final ex = cat.byId[_id] ?? (cat.all.toList()..sort((a, b) => a.name.compareTo(b.name))).first;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 20, 20, 40),
          child: ExerciseTiles(selected: ex.id, onSelect: (e) => setState(() => _id = e.id)),
        ),
      ),
      const VerticalDivider(width: 1, color: Palette.line),
      SizedBox(
        width: 440,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 26, 40),
          child: ExerciseDetail(ex: ex, onPick: (e) => setState(() => _id = e.id)),
        ),
      ),
    ]);
  }
}

/// Tiles for every exercise, filterable by muscle group and gym/home.
class ExerciseTiles extends StatefulWidget {
  const ExerciseTiles({super.key, this.selected, this.onSelect});
  final String? selected;
  final ValueChanged<CatExercise>? onSelect;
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
        .where((e) => (_group == 'All' || e.group == _group) &&
            (_where == 'all' || (_where == 'cali' ? e.calisthenics : e.where == _where)))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final g in _groups)
          ChoiceChip(
            label: Text(g, style: const TextStyle(fontSize: 12)),
            selected: _group == g,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => setState(() => _group = g),
          ),
        Container(width: 1, height: 20, color: Palette.line, margin: const EdgeInsets.symmetric(horizontal: 6)),
        for (final (k, l) in const [('all', 'Gym + calisthenics'), ('cali', 'Calisthenics'), ('gym', 'Gym')])
          ChoiceChip(
            label: Text(l, style: const TextStyle(fontSize: 12)),
            selected: _where == k,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => setState(() => _where = k),
          ),
      ]),
      const SizedBox(height: 6),
      Text('${list.length} exercises', style: const TextStyle(fontSize: 11, color: Palette.muted)),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (_, c) {
        const gap = 12.0;
        final cols = (c.maxWidth / 170).floor().clamp(2, 8);
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final e in list)
            SizedBox(
              width: w,
              child: _Tile(
                ex: e,
                selected: widget.selected == e.id,
                onTap: () => widget.onSelect != null ? widget.onSelect!(e) : showExerciseSteps(context, e),
              ),
            ),
        ]);
      }),
    ]);
  }
}

class _Tile extends StatefulWidget {
  const _Tile({required this.ex, required this.selected, required this.onTap});
  final CatExercise ex;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final on = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: on ? Palette.panelHi : Palette.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: on ? Palette.accent : (_hover ? Palette.accent.withValues(alpha: 0.5) : Palette.line)),
          ),
          padding: const EdgeInsets.fromLTRB(7, 7, 7, 9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(color: _artBg, child: ExerciseArt(ex: widget.ex, frame: _hover ? 1 : 0)),
            ),
            const SizedBox(height: 7),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(widget.ex.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, height: 1.25, color: on ? Palette.bright : Palette.text)),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 2, top: 2),
              child: Text('${widget.ex.group} · ${widget.ex.whereShort}',
                  style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ),
          ]),
        ),
      ),
    );
  }
}

const _artBg = Color(0xFF15181C);

/// Name, start + finish drawings and steps for one exercise.
class ExerciseDetail extends StatelessWidget {
  const ExerciseDetail({super.key, required this.ex, this.onClose, this.onPick});
  final CatExercise ex;
  final VoidCallback? onClose;
  /// Opens another exercise (an easier or harder version).
  final ValueChanged<CatExercise>? onPick;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Expanded(child: Text(ex.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600))),
            if (onClose != null)
              IconButton(icon: const Icon(Icons.close, size: 20), color: Palette.muted, onPressed: onClose),
          ]),
          const SizedBox(height: 2),
          Text('${ex.group} · ${ex.whereLong}',
              style: const TextStyle(fontSize: 12, color: Palette.muted)),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < 2; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ColoredBox(color: _artBg, child: ExerciseArt(ex: ex, frame: i)),
                  ),
                  const SizedBox(height: 5),
                  Text(i == 0 ? 'Start' : 'Finish', style: const TextStyle(fontSize: 11, color: Palette.muted)),
                ]),
              ),
            ],
          ]),
          const SizedBox(height: 18),
          for (var i = 0; i < ex.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 22,
                  child: Text('${i + 1}',
                      style: const TextStyle(fontSize: 13, color: Palette.accent, fontWeight: FontWeight.w600)),
                ),
                Expanded(child: Text(ex.steps[i], style: const TextStyle(fontSize: 13, height: 1.45))),
              ]),
            ),
          for (final (label, ids) in [('Easier', ex.easier), ('Harder', ex.harder)])
            if (ids.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: 60,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(label, style: const TextStyle(fontSize: 12, color: Palette.muted)),
                    ),
                  ),
                  Expanded(
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final id in ids)
                        if (ExerciseCatalog.instance.byId[id] case final o?)
                          ActionChip(
                            label: Text(o.name, style: const TextStyle(fontSize: 12)),
                            visualDensity: VisualDensity.compact,
                            onPressed: onPick == null ? null : () => onPick!(o),
                          ),
                    ]),
                  ),
                ]),
              ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () => Process.run('open', [ex.darebeeUrl]),
            icon: const Icon(Icons.open_in_new, size: 15),
            label: Text(ex.darebee != null ? 'Open on Darebee' : 'Search Darebee'),
          ),
        ],
      );
}

/// The same detail in a dialog (used from today's workout).
Future<void> showExerciseSteps(BuildContext context, CatExercise ex) => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(26, 22, 26, 22),
            child: StatefulBuilder(builder: (_, set) => ExerciseDetail(
                ex: ex, onClose: () => Navigator.pop(ctx), onPick: (e) => set(() => ex = e))),
          ),
        ),
      ),
    );
