import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import 'theme.dart';

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Opening screen: one big breathing circle in the middle of an empty
/// screen. Click it (or press any key) and it swells open into the app.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.state, required this.onEnter});

  final AppState state;
  final VoidCallback onEnter;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> with TickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))..repeat();
  late final _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();
  late final _exit = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  final _focus = FocusNode();
  bool _hover = false;
  bool _leaving = false;

  @override
  void dispose() {
    _pulse.dispose();
    _intro.dispose();
    _exit.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    await _exit.forward();
    widget.onEnter();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    final part = h < 5 ? 'Still up' : (h < 12 ? 'Good morning' : (h < 18 ? 'Good afternoon' : 'Good evening'));
    final user = Platform.environment['USER'] ?? '';
    if (user.isEmpty) return part;
    return '$part, ${user[0].toUpperCase()}${user.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final s = widget.state;
    final (done, total) = s.loading ? (0, 0) : s.todayProgress;

    return KeyboardListener(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (e) {
        if (e is KeyDownEvent) _enter();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _enter,
        child: AnimatedBuilder(
          animation: Listenable.merge([_pulse, _intro, _exit]),
          builder: (context, _) {
            final out = Curves.easeInCubic.transform(_exit.value);
            final intro = Curves.easeOutCubic.transform(_intro.value);
            final breathe = 1 + 0.025 * math.sin(_pulse.value * 2 * math.pi * 2);
            return Opacity(
              opacity: (1 - out).clamp(0.0, 1.0),
              child: Material(
                color: Palette.bg,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(painter: _RipplePainter(_pulse.value, intro * (1 - out))),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Transform.scale(
                            scale: (0.86 + 0.14 * intro) * breathe * (1 + 5 * out),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              onEnter: (_) => setState(() => _hover = true),
                              onExit: (_) => setState(() => _hover = false),
                              child: AnimatedScale(
                                scale: _hover ? 1.06 : 1,
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOut,
                                child: _Orb(glow: _hover ? 0.34 : 0.2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 44),
                          Opacity(
                            opacity: intro * (1 - out),
                            child: Column(
                              children: [
                                Text(_greeting,
                                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: Palette.text)),
                                const SizedBox(height: 6),
                                Text(
                                  '${_days[now.weekday - 1]} ${now.day} ${_monthNames[now.month - 1]}'
                                  '${total > 0 ? '   ·   $done of $total ticked today' : ''}',
                                  style: const TextStyle(fontSize: 14, color: Palette.muted, letterSpacing: 0.4),
                                ),
                                const SizedBox(height: 30),
                                Opacity(
                                  opacity: 0.45 + 0.4 * (0.5 + 0.5 * math.sin(_pulse.value * 2 * math.pi * 2)),
                                  child: const Text('CLICK OR PRESS ANY KEY',
                                      style: TextStyle(fontSize: 11, letterSpacing: 3.2, color: Palette.accent)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Orb extends StatelessWidget {
  const _Orb({required this.glow});

  final double glow;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: 280,
      height: 280,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [Color(0xFF20262D), Color(0xFF12161A)],
          stops: [0.2, 1],
        ),
        border: Border.all(color: Palette.bright.withValues(alpha: 0.85), width: 6),
        boxShadow: [
          BoxShadow(color: Palette.accent.withValues(alpha: glow), blurRadius: 60, spreadRadius: 6),
        ],
      ),
      child: const Text(
        'Dashboard',
        style: TextStyle(fontSize: 38, fontWeight: FontWeight.w700, letterSpacing: 1, color: Palette.text),
      ),
    );
  }
}

/// Slow rings drifting outward from the centre.
class _RipplePainter extends CustomPainter {
  _RipplePainter(this.t, this.strength);

  final double t;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0) return;
    final c = size.center(const Offset(0, -70));
    final reach = math.max(size.width, size.height) * 0.55;
    const rings = 4;
    for (var i = 0; i < rings; i++) {
      final phase = (t + i / rings) % 1;
      final r = 150 + (reach - 150) * Curves.easeOut.transform(phase);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Palette.accent.withValues(alpha: 0.22 * (1 - phase) * strength),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RipplePainter old) => old.t != t || old.strength != strength;
}
