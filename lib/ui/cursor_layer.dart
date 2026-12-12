import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../core/tasks.dart';
import 'theme.dart';

/// The app's own pointer, drawn above everything (it wraps the Navigator, so
/// dialogs and menus are under it too).
///
/// - Follows hover and drags; the ring can trail smoothly (time-based, so the
///   same feel at any frame rate), a dot never lags.
/// - Reads the cursor the widget under the pointer asks for: a click cursor
///   grows the ring, a text cursor turns it into a text bar, anything else
///   (resize, move, not-allowed …) shows the real macOS cursor for that spot.
/// - Only animates while something is moving; idle, it costs nothing.
class CursorLayer extends StatefulWidget {
  const CursorLayer({super.key, required this.prefs, required this.child});
  final CursorPrefs prefs;
  final Widget child;

  @override
  State<CursorLayer> createState() => _CursorLayerState();
}

enum _Over { plain, click, text, other }

class _CursorLayerState extends State<CursorLayer> with SingleTickerProviderStateMixin {
  final _paint = _CursorModel();
  final _regionKey = GlobalKey();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  _Over _over = _Over.plain;
  MouseCursor _system = SystemMouseCursors.none;
  bool _probeQueued = false;

  CursorPrefs get p => widget.prefs;

  @override
  void dispose() {
    _ticker.dispose();
    _paint.dispose();
    super.dispose();
  }

  void _move(Offset at) {
    final m = _paint;
    m.pointer = at;
    if (!m.visible) {
      m.visible = true;
      m.ring = at;
    }
    if (p.lag == 0) m.ring = at;
    _probe();
    _wake();
    m.changed();
  }

  void _wake() {
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 1 / 60 : (now - _last).inMicroseconds / 1e6;
    _last = now;
    final m = _paint;
    var busy = false;

    // Ring follows the pointer.
    final lag = p.lag;
    if (lag == 0) {
      m.ring = m.pointer;
    } else {
      final k = 1 - math.exp(-dt / lag);
      m.ring = Offset.lerp(m.ring, m.pointer, k)!;
      if ((m.ring - m.pointer).distance > 0.2) {
        busy = true;
      } else {
        m.ring = m.pointer;
      }
    }

    // Shape: grow over buttons, bar over text, small while pressed.
    double ease(double from, double to, double tau) {
      final v = from + (to - from) * (1 - math.exp(-dt / tau));
      if ((to - v).abs() > 0.002) {
        busy = true;
        return v;
      }
      return to;
    }

    final react = p.react;
    m.grow = ease(m.grow, react && _over == _Over.click ? 1 : 0, 0.06);
    m.bar = ease(m.bar, react && _over == _Over.text ? 1 : 0, 0.05);
    m.press = ease(m.press, m.down ? 1 : 0, 0.03);

    // Click ripples.
    m.ripples.removeWhere((r) => now - (r.born ?? now) > const Duration(milliseconds: 420));
    for (final r in m.ripples) {
      r.born ??= now;
      r.t = (now - r.born!).inMicroseconds / 420000;
    }
    if (m.ripples.isNotEmpty) busy = true;

    m.changed();
    if (!busy) _ticker.stop();
  }

  /// What is under the pointer (our own region skipped). On macOS Material
  /// buttons ask for the plain arrow, so a tap handler (a button, a row, a chip)
  /// counts as clickable too, unless it covers a large area (a page that only
  /// takes taps to close something isn't a button).
  void _probe() {
    final at = _paint.pointer;
    final own = _regionKey.currentContext?.findRenderObject();
    var over = _Over.plain;
    MouseCursor sys = SystemMouseCursors.none;
    try {
      final result = HitTestResult();
      RendererBinding.instance.renderViews.first.hitTest(result, position: at);
      final path = [for (final e in result.path) e.target];
      bool textNear(int i) {
        // A text field's own tap handler sits inside its text-cursor region.
        for (var j = i + 1; j < path.length && j <= i + 16; j++) {
          final r = path[j];
          if (r is RenderMouseRegion && r.cursor == SystemMouseCursors.text) return true;
        }
        return false;
      }
      for (var i = 0; i < path.length; i++) {
        final t = path[i];
        if (t is RenderEditable) {
          over = _Over.text;
          break;
        }
        final tappable = t is RenderSemanticsGestureHandler
            ? t.onTap != null || t.onLongPress != null
            // Material buttons, InkWell and chips announce their tap here.
            : t is RenderSemanticsAnnotations &&
                (t.properties.onTap != null || (t.properties.button ?? false) || (t.properties.link ?? false));
        if (tappable) {
          final box = t as RenderBox;
          if (box.hasSize && box.size.height <= 160 && box.size.width <= 900) {
            over = textNear(i) ? _Over.text : _Over.click;
            break;
          }
          continue;
        }
        if (t is! RenderMouseRegion || identical(t, own) || !t.validForMouseTracker) continue;
        final c = t.cursor;
        if (c == MouseCursor.defer || c == SystemMouseCursors.basic || c == MouseCursor.uncontrolled ||
            c == SystemMouseCursors.none) continue;
        if (c == SystemMouseCursors.click) {
          over = _Over.click;
        } else if (c == SystemMouseCursors.text) {
          over = _Over.text;
        } else {
          over = _Over.other;
          sys = c;
        }
        break;
      }
    } catch (_) {}
    if (over != _over) _wake();
    _over = over;
    _paint.hidden = over == _Over.other;
    if (sys != _system) setState(() => _system = sys);
  }

  /// Content can move under a still pointer (scrolling, a dialog opening).
  void _probeSoon() {
    if (_probeQueued) return;
    _probeQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _probeQueued = false;
      if (!mounted || !_paint.visible) return;
      _probe();
      _paint.changed();
    });
  }

  @override
  void didUpdateWidget(CursorLayer old) {
    super.didUpdateWidget(old);
    _paint.prefs = p;
    _paint.changed();
  }

  @override
  Widget build(BuildContext context) {
    _paint.prefs = p;
    if (p.style == CursorStyle.system) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: (e) => _move(e.position),
      onPointerMove: (e) => _move(e.position),
      onPointerDown: (e) {
        _paint.down = true;
        if (p.ripple) _paint.ripples.add(_Ripple(e.position));
        _move(e.position);
      },
      onPointerUp: (e) {
        _paint.down = false;
        _move(e.position);
        _probeSoon();
      },
      onPointerCancel: (_) {
        _paint.down = false;
        _wake();
      },
      onPointerSignal: (e) {
        if (e is PointerScrollEvent) _probeSoon();
      },
      onPointerPanZoomUpdate: (_) => _probeSoon(),
      child: Stack(
        children: [
          widget.child,
          // Above the content, so its cursor wins: none, or the real cursor
          // where the content wants one we don't draw (resize and so on).
          Positioned.fill(
            child: MouseRegion(
              key: _regionKey,
              cursor: _system,
              hitTestBehavior: HitTestBehavior.translucent,
              onEnter: (e) => _move(e.position),
              onExit: (_) {
                _paint.visible = false;
                _paint.changed();
              },
              child: const SizedBox.expand(),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(child: CustomPaint(painter: _CursorPainter(_paint))),
            ),
          ),
        ],
      ),
    );
  }
}

class _Ripple {
  _Ripple(this.at);
  final Offset at;
  Duration? born;
  double t = 0;
}

class _CursorModel extends ChangeNotifier {
  CursorPrefs prefs = CursorPrefs();
  Offset pointer = Offset.zero;
  Offset ring = Offset.zero;
  bool visible = false;
  bool hidden = false;
  bool down = false;
  double grow = 0, bar = 0, press = 0;
  final ripples = <_Ripple>[];

  void changed() => notifyListeners();
}

class _CursorPainter extends CustomPainter {
  _CursorPainter(this.m) : super(repaint: m);
  final _CursorModel m;

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  void paint(Canvas canvas, Size size) {
    if (!m.visible || m.hidden) return;
    final p = m.prefs;
    final s = p.scale;
    final col = Palette.accent;

    for (final r in m.ripples) {
      final t = Curves.easeOut.transform(r.t.clamp(0, 1));
      canvas.drawCircle(
        r.at,
        _lerp(6, 30, t) * s,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = col.withValues(alpha: 0.5 * (1 - t)),
      );
    }

    final hasRing = p.style == CursorStyle.ring || p.style == CursorStyle.ringDot;
    final hasDot = p.style == CursorStyle.dot || p.style == CursorStyle.ringDot;
    final bar = m.bar;
    final press = m.press;

    if (hasRing) {
      // The ring: 11 px, 17 over a button, smaller while pressed; becomes a text
      // bar (2 x 20) over text.
      final r = _lerp(11, 17, m.grow) * _lerp(1, 0.8, press) * s;
      final w = _lerp(r * 2, 2.0, bar);
      final h = _lerp(r * 2, 20 * s, bar);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: m.ring, width: w, height: h),
        Radius.circular(_lerp(r, 1, bar)),
      );
      if (p.glow) {
        canvas.drawRRect(
          rect.inflate(4),
          Paint()
            ..color = col.withValues(alpha: 0.13 + 0.07 * m.grow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }
      if (m.grow > 0.01 && bar < 0.5) {
        canvas.drawRRect(rect, Paint()..color = col.withValues(alpha: 0.10 * m.grow));
      }
      canvas.drawRRect(
        rect,
        Paint()
          ..color = col.withValues(alpha: 0.9)
          ..style = bar > 0.6 ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    if (hasDot && !(hasRing && bar > 0.5)) {
      // The dot sits exactly on the pointer, never smoothed.
      final dotR = (hasRing ? 2.2 : _lerp(4, 6, m.grow)) * _lerp(1, 0.75, press) * s;
      final at = m.pointer;
      if (!hasRing && bar > 0.01) {
        // Dot only: morph into the text bar itself.
        final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: at, width: _lerp(dotR * 2, 2, bar), height: _lerp(dotR * 2, 20 * s, bar)),
          Radius.circular(_lerp(dotR, 1, bar)),
        );
        canvas.drawRRect(rect, Paint()..color = col);
      } else {
        if (p.glow && !hasRing) {
          canvas.drawCircle(at, dotR + 4,
              Paint()
                ..color = col.withValues(alpha: 0.18)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        }
        canvas.drawCircle(at, dotR, Paint()..color = col);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CursorPainter old) => old.m != m;
}
