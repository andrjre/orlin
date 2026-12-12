// Notes › Graph: every note as a dot, joined by [[links]] and by keywords
// (a keyword made in one note and used in another). Colour = folder. Drag the
// background to pan, scroll or pinch to zoom, drag a dot to move it, hover to
// see what it is joined to, click to open it.

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../app_state.dart';
import '../core/keyword_graph.dart';
import '../core/notes.dart';
import 'theme.dart';

/// Folder colours, bright on the dark background (same family as Food).
const _folderColours = [
  Color(0xFF4FC3F7), Color(0xFFFFB74D), Color(0xFFEF9A9A), Color(0xFF81C784),
  Color(0xFFBA68C8), Color(0xFFFFD54F), Color(0xFF4DB6AC), Color(0xFF9FA8DA),
];

class _Node {
  _Node(this.note, this.pos);
  final Note note;
  Offset pos;
  Offset vel = Offset.zero;
  bool pinned = false;
  int degree = 0;
  double get radius => 5 + math.sqrt(degree.toDouble()) * 2.2;
}

class NoteGraphView extends StatefulWidget {
  const NoteGraphView({super.key, required this.state, required this.onOpen});
  final AppState state;
  final void Function(Note) onOpen;

  @override
  State<NoteGraphView> createState() => _NoteGraphViewState();
}

class _NoteGraphViewState extends State<NoteGraphView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _nodes = <String, _Node>{};
  List<GraphEdge> _edges = const [];
  final _folderColour = <String, Color>{};
  String _sig = '';

  // View: graph point p is drawn at p * _zoom + _pan.
  double _zoom = 1;
  Offset _pan = Offset.zero;
  Size _size = Size.zero;
  bool _centred = false;
  /// Zoomed or panned by hand: don't fit the view any more by itself.
  bool _moved = false;
  bool _fitted = false;

  /// Cools from 1 to 0; the layout stops moving at 0 (dragging warms it up).
  double _heat = 1;
  String? _hover;
  _Node? _dragging;
  Offset? _lastFocal;
  double _startZoom = 1;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _rebuildGraph();
    _ticker.start();
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    _ticker.dispose();
    super.dispose();
  }

  void _onState() {
    if (!_rebuildGraph()) return;
    if (!_ticker.isActive) _ticker.start();
    if (mounted) setState(() {});
  }

  /// Rebuilds nodes and edges when notes or keywords change (positions kept).
  /// True if anything changed.
  bool _rebuildGraph() {
    final s = widget.state;
    final notes = s.notes;
    final sig = '${notes.length}|${notes.map((n) => '${n.id}${n.modified.millisecondsSinceEpoch}${n.folder}').join()}'
        '|${s.keywords.map((k) => '${k.word}${k.global}${k.aliases.join()}').join()}';
    if (sig == _sig) return false;
    _sig = sig;
    final folders = {for (final n in notes) n.folder}.toList()..sort();
    _folderColour
      ..clear()
      ..addAll({
        for (var i = 0; i < folders.length; i++)
          folders[i]: folders[i].isEmpty ? Palette.muted : _folderColours[i % _folderColours.length],
      });
    final rnd = math.Random(7);
    final keep = Map.of(_nodes);
    _nodes.clear();
    for (final n in notes) {
      final old = keep[n.id];
      if (old != null) {
        _nodes[n.id] = _Node(n, old.pos)..pinned = old.pinned;
      } else {
        // Start each folder in its own part of the circle, so they settle as clusters.
        final fi = folders.indexOf(n.folder);
        final a = fi / math.max(1, folders.length) * math.pi * 2 + rnd.nextDouble() * 0.8;
        final r = 160 + rnd.nextDouble() * 80;
        _nodes[n.id] = _Node(n, Offset(math.cos(a) * r, math.sin(a) * r));
      }
    }
    _edges = buildNoteGraph(notes, s.keywords, unlinked: s.settings.kwUnlinked)
        .where((e) => _nodes.containsKey(e.a) && _nodes.containsKey(e.b))
        .toList();
    for (final e in _edges) {
      _nodes[e.a]!.degree++;
      _nodes[e.b]!.degree++;
    }
    _heat = 1;
    return true;
  }

  void _tick(Duration _) {
    if (_heat <= 0.002 && _dragging == null) {
      _ticker.stop();
      return;
    }
    _step();
    _heat *= 0.985;
    // Once the layout has mostly settled, fill the screen with it (once).
    if (!_fitted && !_moved && _heat < 0.25) {
      _fitted = true;
      _fit();
    }
    setState(() {});
  }

  /// One step of the layout: nodes push apart, edges pull together, a weak
  /// pull to the middle keeps loose notes in view.
  void _step() {
    final list = _nodes.values.toList();
    const repel = 5200.0, spring = 0.03, rest = 110.0, centre = 0.012;
    for (var i = 0; i < list.length; i++) {
      for (var j = i + 1; j < list.length; j++) {
        final a = list[i], b = list[j];
        var d = a.pos - b.pos;
        var dist2 = d.distanceSquared;
        if (dist2 < 0.01) {
          d = Offset(math.Random().nextDouble() - 0.5, math.Random().nextDouble() - 0.5);
          dist2 = 0.25;
        }
        final f = d / math.sqrt(dist2) * (repel / dist2);
        a.vel += f;
        b.vel -= f;
      }
    }
    for (final e in _edges) {
      final a = _nodes[e.a]!, b = _nodes[e.b]!;
      final d = b.pos - a.pos;
      final dist = math.max(d.distance, 0.1);
      final strength = spring * (0.6 + math.min(e.weight, 6) * 0.15);
      final f = d / dist * ((dist - rest) * strength);
      a.vel += f;
      b.vel -= f;
    }
    for (final n in list) {
      n.vel -= n.pos * centre;
      if (n.pinned || identical(n, _dragging)) {
        n.vel = Offset.zero;
        continue;
      }
      final v = n.vel * (0.5 + _heat * 0.5);
      final speed = v.distance;
      n.pos += speed > 30 ? v / speed * 30 : v;
      n.vel *= 0.55;
    }
  }

  Offset _toGraph(Offset s) => (s - _pan) / _zoom;

  /// Zooms and pans so every note is on screen with a margin.
  void _fit() {
    if (_nodes.isEmpty || _size.isEmpty) return;
    var r = Rect.fromCircle(center: _nodes.values.first.pos, radius: 1);
    for (final n in _nodes.values) {
      r = r.expandToInclude(Rect.fromCircle(center: n.pos, radius: n.radius + 40));
    }
    final room = Size(_size.width - 300, _size.height - 120); // legend and hover card
    _zoom = math.min(room.width / r.width, room.height / r.height).clamp(0.25, 2.5);
    _pan = Offset(_size.width / 2, _size.height / 2) - r.center * _zoom;
  }

  _Node? _nodeAt(Offset screen) {
    final g = _toGraph(screen);
    _Node? best;
    var bestD = double.infinity;
    for (final n in _nodes.values) {
      final d = (n.pos - g).distance;
      if (d <= n.radius + 6 / _zoom && d < bestD) {
        best = n;
        bestD = d;
      }
    }
    return best;
  }

  void _zoomAt(Offset focal, double factor) {
    _moved = true;
    final z = (_zoom * factor).clamp(0.25, 4.0);
    final g = _toGraph(focal);
    setState(() {
      _zoom = z;
      _pan = focal - g * _zoom;
    });
  }

  /// The ids joined to [id].
  Set<String> _neighbours(String id) => {
        for (final e in _edges)
          if (e.a == id) e.b else if (e.b == id) e.a,
      };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      _size = box.biggest;
      if (!_centred && _size.width > 0) {
        _centred = true;
        _pan = Offset(_size.width / 2, _size.height / 2);
      }
      final hoverNode = _hover == null ? null : _nodes[_hover];
      return Stack(children: [
        Positioned.fill(
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) _zoomAt(e.localPosition, e.scrollDelta.dy > 0 ? 0.9 : 1.1);
            },
            child: MouseRegion(
              cursor: _hover != null ? SystemMouseCursors.click : SystemMouseCursors.grab,
              onHover: (e) {
                final n = _nodeAt(e.localPosition);
                if (n?.note.id != _hover) setState(() => _hover = n?.note.id);
              },
              onExit: (_) => setState(() => _hover = null),
              child: GestureDetector(
                onTapUp: (d) {
                  final n = _nodeAt(d.localPosition);
                  if (n != null) widget.onOpen(n.note);
                },
                onScaleStart: (d) {
                  _lastFocal = d.localFocalPoint;
                  _startZoom = _zoom;
                  _dragging = d.pointerCount == 1 ? _nodeAt(d.localFocalPoint) : null;
                  if (_dragging != null) {
                    _heat = math.max(_heat, 0.4);
                    if (!_ticker.isActive) _ticker.start();
                  }
                },
                onScaleUpdate: (d) {
                  final last = _lastFocal ?? d.localFocalPoint;
                  _lastFocal = d.localFocalPoint;
                  setState(() {
                    if (_dragging != null) {
                      _dragging!.pos = _toGraph(d.localFocalPoint);
                      _heat = math.max(_heat, 0.3);
                    } else if (d.scale != 1.0) {
                      _moved = true;
                      final g = _toGraph(d.localFocalPoint);
                      _zoom = (_startZoom * d.scale).clamp(0.25, 4.0);
                      _pan = d.localFocalPoint - g * _zoom;
                    } else {
                      _moved = true;
                      _pan += d.localFocalPoint - last;
                    }
                  });
                },
                onScaleEnd: (_) {
                  if (_dragging != null) _dragging!.pinned = true; // stays where it was put
                  _dragging = null;
                  _lastFocal = null;
                },
                child: CustomPaint(
                  painter: _GraphPainter(
                    nodes: _nodes,
                    edges: _edges,
                    colour: _folderColour,
                    zoom: _zoom,
                    pan: _pan,
                    hover: _hover,
                    near: _hover == null ? const {} : _neighbours(_hover!),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Folder colours.
        Positioned(
          left: 20,
          top: 14,
          child: Wrap(direction: Axis.vertical, spacing: 5, children: [
            for (final e in _folderColour.entries)
              if (_nodes.values.any((n) => n.note.folder == e.key))
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 9, height: 9, decoration: BoxDecoration(color: e.value, shape: BoxShape.circle)),
                  const SizedBox(width: 7),
                  Text(e.key.isEmpty ? 'No folder' : e.key.split('/').last,
                      style: const TextStyle(fontSize: 11, color: Palette.muted)),
                ]),
          ]),
        ),
        // What the hovered note is joined to.
        if (hoverNode != null)
          Positioned(
            right: 20,
            top: 14,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: BoxDecoration(
                color: Palette.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Palette.line),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(hoverNode.note.title.isEmpty ? 'Untitled' : hoverNode.note.title,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                if (hoverNode.note.folder.isNotEmpty)
                  Text(hoverNode.note.folder, style: const TextStyle(fontSize: 11, color: Palette.muted)),
                const SizedBox(height: 6),
                for (final e in _edges.where((e) => e.a == _hover || e.b == _hover).take(8))
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '${_nodes[e.a == _hover ? e.b : e.a]!.note.title}'
                      '${e.keywords.isEmpty ? '' : '  ·  ${e.keywords.take(3).join(', ')}${e.keywords.length > 3 ? '…' : ''}'}'
                      '${e.linked ? '  ·  link' : ''}',
                      style: const TextStyle(fontSize: 11, color: Palette.muted),
                    ),
                  ),
                if (_edges.every((e) => e.a != _hover && e.b != _hover))
                  const Text('Not joined to other notes yet', style: TextStyle(fontSize: 11, color: Palette.muted)),
              ]),
            ),
          ),
        Positioned(
          right: 16,
          bottom: 14,
          child: Row(children: [
            IconButton(
              tooltip: 'Zoom out',
              icon: const Icon(Icons.remove, size: 18, color: Palette.muted),
              onPressed: () => _zoomAt(Offset(_size.width / 2, _size.height / 2), 0.8),
            ),
            IconButton(
              tooltip: 'Fit',
              icon: const Icon(Icons.center_focus_strong_outlined, size: 18, color: Palette.muted),
              onPressed: () => setState(_fit),
            ),
            IconButton(
              tooltip: 'Zoom in',
              icon: const Icon(Icons.add, size: 18, color: Palette.muted),
              onPressed: () => _zoomAt(Offset(_size.width / 2, _size.height / 2), 1.25),
            ),
          ]),
        ),
      ]);
    });
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.nodes,
    required this.edges,
    required this.colour,
    required this.zoom,
    required this.pan,
    required this.hover,
    required this.near,
  });
  final Map<String, _Node> nodes;
  final List<GraphEdge> edges;
  final Map<String, Color> colour;
  final double zoom;
  final Offset pan;
  final String? hover;
  final Set<String> near;

  Offset _s(Offset p) => p * zoom + pan;

  @override
  void paint(Canvas canvas, Size size) {
    final focus = hover != null;
    for (final e in edges) {
      final a = nodes[e.a]!, b = nodes[e.b]!;
      final lit = focus && (e.a == hover || e.b == hover);
      final alpha = focus ? (lit ? 0.85 : 0.06) : (0.18 + math.min(e.weight, 6) * 0.05);
      canvas.drawLine(
        _s(a.pos),
        _s(b.pos),
        Paint()
          ..color = (lit ? Palette.accent : Palette.text).withValues(alpha: alpha)
          ..strokeWidth = (e.linked ? 1.6 : 1.0) * (lit ? 1.4 : 1),
      );
    }
    for (final n in nodes.values) {
      final id = n.note.id;
      final on = !focus || id == hover || near.contains(id);
      final c = colour[n.note.folder] ?? Palette.muted;
      final p = _s(n.pos);
      final r = n.radius * math.sqrt(zoom);
      if (id == hover) {
        canvas.drawCircle(p, r + 5, Paint()..color = c.withValues(alpha: 0.25));
      }
      canvas.drawCircle(p, r, Paint()..color = c.withValues(alpha: on ? 1 : 0.18));
      // Names: always for the hovered one and its neighbours, else once zoomed in
      // enough or for well-joined notes.
      final showName = focus ? on : (zoom >= 0.9 || n.degree >= 3);
      if (showName) {
        final tp = TextPainter(
          text: TextSpan(
            text: n.note.title.isEmpty ? 'Untitled' : n.note.title,
            style: TextStyle(
              fontSize: 11,
              color: (id == hover ? Palette.text : Palette.muted).withValues(alpha: on ? 1 : 0.3),
              fontWeight: id == hover ? FontWeight.w600 : FontWeight.w400,
              fontFamily: Typing.fontFamily,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: 160);
        tp.paint(canvas, p + Offset(-tp.width / 2, r + 4));
      }
    }
  }

  @override
  bool shouldRepaint(_GraphPainter old) => true;
}
