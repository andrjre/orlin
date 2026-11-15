import 'package:flutter/material.dart';

import '../core/models.dart';

/// Neutral palette: near-black with a soft slate accent and quiet glows.
class Palette {
  static const bg = Color(0xFF0A0B0D);
  static const panel = Color(0xFF111316);
  static const panelHi = Color(0xFF181B1F);
  static const accent = Color(0xFF93A6B7);
  static const bright = Color(0xFFB9C8D4);
  static const text = Color(0xFFDDE1E5);
  static const muted = Color(0xFF737B83);
  static const line = Color(0xFF20242A);
  static const empty = Color(0xFF171A1E);
  static const warn = Color(0xFFC9B48F);
}

/// Per-calendar feed colors — cycle through these by feed index.
const calendarPalette = [
  Color(0xFF6B8DF5), // blue
  Color(0xFFE87070), // rose
  Color(0xFF72B584), // green
  Color(0xFFE5A84A), // amber
  Color(0xFFB06EC8), // purple
  Color(0xFF4ECACE), // teal
  Color(0xFFE87A50), // orange
  Color(0xFF90A4AE), // grey-blue
];

/// Color for the 'Orlin' local-event calendar.
const calendarLocalColor = Color(0xFFD0D4D8);

/// All habits share the accent; no per-habit colours.
Color habitTone(Habit h) => Palette.accent;

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: Palette.accent,
    secondary: Palette.accent,
    surface: Palette.panel,
    onSurface: Palette.text,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.bg,
    dividerColor: Palette.line,
    textTheme: const TextTheme(
      headlineSmall: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.5, color: Palette.text),
      titleMedium: TextStyle(fontWeight: FontWeight.w600, color: Palette.text),
      bodyMedium: TextStyle(color: Palette.text),
      bodySmall: TextStyle(color: Palette.muted),
    ),
  );
}

/// Dark panel with a soft glowing border. [glow] defaults to the accent.
class GlowPanel extends StatelessWidget {
  const GlowPanel({
    super.key,
    required this.child,
    this.glow = Palette.accent,
    this.glowStrength = 0.07,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.width,
  });

  final Widget child;
  final Color glow;
  final double glowStrength;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final panel = Container(
      width: width,
      padding: padding,
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: glow.withValues(alpha: 0.22)),
        boxShadow: [BoxShadow(color: glow.withValues(alpha: glowStrength), blurRadius: 18, spreadRadius: 0.5)],
      ),
      child: child,
    );
    if (onTap == null) return panel;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: panel),
    );
  }
}

/// Big number with a small caption underneath.
class Stat extends StatelessWidget {
  const Stat(this.value, this.label, {super.key, this.color = Palette.text});

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color)),
        Text(label, style: const TextStyle(fontSize: 11, color: Palette.muted, letterSpacing: 0.4)),
      ],
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Text(text.toUpperCase(),
              style: const TextStyle(fontSize: 12, letterSpacing: 2.5, color: Palette.muted, fontWeight: FontWeight.w600)),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String prettyDate(DateTime d) => '${_weekdays[d.weekday - 1]} ${d.day} ${months[d.month - 1]} ${d.year}';
String shortDate(DateTime d) => '${d.day} ${months[d.month - 1]}';

String fmtNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
