import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/habit_stats.dart' show weekStart;
import '../core/models.dart' show dayOnly;
import 'theme.dart';

/// GitHub-style calendar heatmap: one column per week (Mon at top).
/// Hovering a day highlights it and shows [tooltip] for that day.
class Heatmap extends StatefulWidget {
  const Heatmap({
    super.key,
    required this.start,
    required this.end,
    required this.intensity,
    required this.color,
    this.tooltip,
    this.cell = 11,
    this.gap = 3,
    this.showMonths = true,
  });

  final DateTime start;
  final DateTime end;

  /// 0 = empty, 1 = full colour.
  final double Function(DateTime day) intensity;
  final String Function(DateTime day)? tooltip;
  final Color color;
  final double cell;
  final double gap;
  final bool showMonths;

  int get _weeks => dayOnly(end).difference(weekStart(start)).inDays ~/ 7 + 1;
  double get _top => showMonths ? 14 : 0;

  @override
  State<Heatmap> createState() => _HeatmapState();
}

class _HeatmapState extends State<Heatmap> {
  final _portal = OverlayPortalController();
  DateTime? _hover;
  Offset _anchor = Offset.zero;

  DateTime? _dayAt(Offset p) {
    final m = widget;
    final step = m.cell + m.gap;
    final col = (p.dx / step).floor();
    final row = ((p.dy - m._top) / step).floor();
    if (col < 0 || col >= m._weeks || row < 0 || row > 6) return null;
    final day = weekStart(m.start).add(Duration(days: col * 7 + row));
    if (day.isBefore(dayOnly(m.start)) || day.isAfter(dayOnly(m.end))) return null;
    return day;
  }

  void _onHover(PointerHoverEvent e) {
    final d = _dayAt(e.localPosition);
    if (d == _hover) return;
    if (d != null) {
      final m = widget;
      final step = m.cell + m.gap;
      final idx = d.difference(weekStart(m.start)).inDays;
      final origin = e.position - e.localPosition;
      _anchor = origin + Offset((idx ~/ 7) * step, m._top + (idx % 7) * step);
    }
    setState(() => _hover = d);
    (d != null && widget.tooltip != null) ? _portal.show() : _portal.hide();
  }

  void _onExit(PointerExitEvent e) {
    setState(() => _hover = null);
    _portal.hide();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget;
    final w = m._weeks * (m.cell + m.gap);
    final h = m._top + 7 * (m.cell + m.gap);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (ctx) {
          final day = _hover;
          if (day == null || m.tooltip == null) return const SizedBox.shrink();
          final screen = MediaQuery.of(ctx).size;
          final left = (_anchor.dx - 12).clamp(8.0, screen.width - 260);
          final top = _anchor.dy - 38 < 8 ? _anchor.dy + m.cell + 6 : _anchor.dy - 38;
          return Positioned(
            left: left,
            top: top,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Palette.panelHi,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: m.color.withValues(alpha: 0.7)),
                  boxShadow: [BoxShadow(color: m.color.withValues(alpha: 0.25), blurRadius: 12)],
                ),
                child: Text(m.tooltip!(day), style: const TextStyle(fontSize: 12, color: Palette.text)),
              ),
            ),
          );
        },
        child: MouseRegion(
          onHover: _onHover,
          onExit: _onExit,
          child: CustomPaint(size: Size(w, h), painter: _HeatmapPainter(m, _hover)),
        ),
      ),
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  _HeatmapPainter(this.m, this.hover);

  final Heatmap m;
  final DateTime? hover;

  @override
  void paint(Canvas canvas, Size size) {
    final first = weekStart(m.start);
    final s = dayOnly(m.start), e = dayOnly(m.end);
    final paint = Paint();
    var lastMonth = -1;
    for (var w = 0; w < m._weeks; w++) {
      final colStart = first.add(Duration(days: w * 7));
      if (m.showMonths && colStart.month != lastMonth) {
        lastMonth = colStart.month;
        _label(canvas, months[colStart.month - 1], Offset(w * (m.cell + m.gap), 0));
      }
      for (var d = 0; d < 7; d++) {
        final day = colStart.add(Duration(days: d));
        if (day.isBefore(s) || day.isAfter(e)) continue;
        final v = m.intensity(day).clamp(0.0, 1.0);
        paint.color = v <= 0 ? Palette.empty : Color.lerp(Palette.empty, m.color, 0.35 + 0.65 * v)!;
        final r = Rect.fromLTWH(w * (m.cell + m.gap), m._top + d * (m.cell + m.gap), m.cell, m.cell);
        final rr = RRect.fromRectAndRadius(r, const Radius.circular(2.5));
        canvas.drawRRect(rr, paint);
        if (hover == day) {
          canvas.drawRRect(
            rr.inflate(1.5),
            Paint()
              ..color = Palette.text
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5,
          );
        }
      }
    }
  }

  void _label(Canvas canvas, String text, Offset at) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: const TextStyle(fontSize: 9, color: Palette.muted)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter old) => true;
}

class ChartPoint {
  const ChartPoint(this.x, this.y);
  final DateTime x;
  final double y;
}

enum ChartStyle { line, bars }

/// Simple time-series chart (line or bars) with min/max gridlines.
class TimeChart extends StatelessWidget {
  const TimeChart({
    super.key,
    required this.points,
    required this.color,
    this.style = ChartStyle.line,
    this.height = 180,
    this.unit = '',
    this.zeroBased = false,
  });

  final List<ChartPoint> points;
  final Color color;
  final ChartStyle style;
  final double height;
  final String unit;

  /// Start the y axis at 0 (bars always do).
  final bool zeroBased;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return SizedBox(
        height: height,
        child: const Center(child: Text('No data yet', style: TextStyle(color: Palette.muted))),
      );
    }
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _TimeChartPainter(this)),
    );
  }
}

class _TimeChartPainter extends CustomPainter {
  _TimeChartPainter(this.c);

  final TimeChart c;

  static const _left = 44.0, _bottom = 20.0, _top = 8.0, _right = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = c.points;
    final ys = pts.map((p) => p.y);
    var lo = (c.zeroBased || c.style == ChartStyle.bars) ? 0.0 : ys.reduce(math.min);
    var hi = ys.reduce(math.max);
    if (hi == lo) {
      hi += 1;
      lo = math.max(0, lo - 1);
    }
    final pad = (hi - lo) * 0.08;
    hi += pad;
    if (!(c.zeroBased || c.style == ChartStyle.bars)) lo = math.max(0, lo - pad);

    final plot = Rect.fromLTRB(_left, _top, size.width - _right, size.height - _bottom);
    final grid = Paint()
      ..color = Palette.line
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final v = lo + (hi - lo) * i / 3;
      final y = plot.bottom - plot.height * i / 3;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      _text(canvas, '${fmtNum(_round(v))}${c.unit.isEmpty ? '' : ' ${c.unit}'}', Offset(0, y - 6), 9);
    }

    final x0 = pts.first.x, x1 = pts.last.x;
    final span = math.max(1, x1.difference(x0).inDays);
    double xOf(DateTime d) =>
        pts.length == 1 ? plot.center.dx : plot.left + plot.width * d.difference(x0).inDays / span;
    double yOf(double v) => plot.bottom - plot.height * (v - lo) / (hi - lo);

    if (c.style == ChartStyle.bars) {
      final bw = math.max(2.0, math.min(14.0, plot.width / (span / 7 + 1) * 0.7));
      final bar = Paint()..color = c.color.withValues(alpha: 0.85);
      for (final p in pts) {
        final x = xOf(p.x);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTRB(x - bw / 2, yOf(p.y), x + bw / 2, plot.bottom), const Radius.circular(2)),
          bar,
        );
      }
    } else {
      final path = Path();
      for (var i = 0; i < pts.length; i++) {
        final o = Offset(xOf(pts[i].x), yOf(pts[i].y));
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = c.color.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = c.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      final dot = Paint()..color = c.color;
      for (final p in pts) {
        canvas.drawCircle(Offset(xOf(p.x), yOf(p.y)), 3.5, dot);
      }
    }

    _text(canvas, shortDate(x0), Offset(plot.left, plot.bottom + 5), 9);
    if (pts.length > 1) {
      final label = '${shortDate(x1)} ${x1.year}';
      _text(canvas, label, Offset(plot.right - label.length * 5.2, plot.bottom + 5), 9);
    }
  }

  double _round(double v) => v >= 100 ? v.roundToDouble() : (v * 10).round() / 10;

  void _text(Canvas canvas, String s, Offset at, double size) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: Palette.muted)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(covariant _TimeChartPainter old) => true;
}
