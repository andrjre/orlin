import 'package:flutter/material.dart';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/tasks.dart';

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
  // Status colours. Every red, amber and green in the app is one of these
  // (soft, from the same family as calendarPalette), never a stock Material
  // colour, so a meaning looks the same on every page and on the phone.
  /// Good / done / up (the phone's --done).
  static const good = Color(0xFF72B584);
  /// Done for today (a deck with nothing left to study).
  static const done = good;
  /// Bad / overdue / over a limit / delete (the phone's --warn).
  static const bad = Color(0xFFE87070);
  /// Needs attention soon: struggling cards, "Hard", due today.
  static const caution = Color(0xFFE5A84A);
  // Food: macro and water colours (bright on purpose; Andre wants Food lively).
  static const protein = Color(0xFF4FC3F7);
  static const carbs = Color(0xFFFFB74D);
  static const fat = Color(0xFFEF9A9A);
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

/// Older event colours that were too bright next to the rest, mapped to their
/// soft versions when shown. Stored colours are left as they are.
const _softer = {
  0xFF2563EB: 0xFF6B8DF5, // Cobalt
  0xFF00D4FF: 0xFF4ECACE, // Teal
  0xFFE25C5C: 0xFFE87070, // Red
};

/// The colour to show for a stored event colour.
Color eventTone(int argb) => Color(_softer[argb] ?? argb);

/// Color for the 'Orlin' local-event calendar.
const calendarLocalColor = Color(0xFFD0D4D8);

/// All habits share the accent; no per-habit colours.
Color habitTone(Habit h) => Palette.accent;

/// Caret and app font, from Settings › Typing. Every TextField takes its caret
/// from here (cursorWidth/cursorRadius/cursorColor); the font goes through the
/// theme to all text, and painted text reads [fontFamily]. OrlinApp rebuilds the
/// theme when [prefs] changes, and text fields rebuild with it.
class Typing {
  static final prefs = ValueNotifier<TypingPrefs>(TypingPrefs());

  static double get caretWidth => switch (prefs.value.caret) {
        CaretStyle.line => 2.0,
        CaretStyle.thick => 3.5,
        CaretStyle.block => 9.0,
      };
  /// Null keeps the platform's own (rounded line on macOS).
  static Radius? get caretRadius => prefs.value.caret == CaretStyle.block ? const Radius.circular(1.5) : null;
  /// See-through, so the letter under the block still shows.
  static Color? get caretColor =>
      prefs.value.caret == CaretStyle.block ? Palette.accent.withValues(alpha: 0.55) : null;

  static String? get fontFamily => switch (prefs.value.font) {
        'sfmono' => 'SF Mono',
        'menlo' => 'Menlo',
        'monaco' => 'Monaco',
        _ => null,
      };

  /// Spaces one Tab is worth in notes.
  static int get tabSize => prefs.value.tabSize;
  static String get tab => ' ' * prefs.value.tabSize;

  static const fontNames = {'system': 'System', 'sfmono': 'SF Mono', 'menlo': 'Menlo', 'monaco': 'Monaco'};

  /// SF Mono ships inside macOS but isn't reachable by name; load it from its file.
  static Future<void> loadFonts() async {
    try {
      final f = File('/System/Library/Fonts/SFNSMono.ttf');
      if (!f.existsSync()) return;
      final bytes = await f.readAsBytes();
      await (FontLoader('SF Mono')..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
    } catch (_) {}
  }
}

ThemeData buildTheme() {
  final t = _baseTheme();
  final family = Typing.fontFamily;
  if (family == null) return t;
  // The whole app: every text style in the theme, and through it the default
  // text style of every page. Painted text (charts, graph) reads Typing.fontFamily.
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamily: family),
    primaryTextTheme: t.primaryTextTheme.apply(fontFamily: family),
  );
}

ThemeData _baseTheme() {
  const scheme = ColorScheme.dark(
    primary: Palette.accent,
    secondary: Palette.accent,
    surface: Palette.panel,
    onSurface: Palette.text,
    // Borders of fields, outlined buttons and segmented buttons: a quiet line,
    // not Material's bright grey.
    outline: Color(0xFF2E343B),
    outlineVariant: Palette.line,
    surfaceContainerHigh: Palette.panelHi,
  );
  const fieldRadius = BorderRadius.all(Radius.circular(8));
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.bg,
    dividerColor: Palette.line,
    // Text fields: a rounded box with a quiet border (accent when focused).
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(borderRadius: fieldRadius),
      hintStyle: TextStyle(color: Palette.muted),
      labelStyle: TextStyle(color: Palette.muted),
      suffixStyle: TextStyle(color: Palette.muted, fontSize: 12),
    ),
    dialogTheme: DialogThemeData(
      titleTextStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Palette.text),
      backgroundColor: Palette.panelHi,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Palette.line),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.text,
        side: const BorderSide(color: Color(0xFF2E343B)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    // Pop-up messages ("Saved 44 min to Study"): a small dark panel floating at
    // the bottom, not Material's default near-white full-width bar.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      width: 380,
      backgroundColor: Palette.panelHi,
      elevation: 0,
      contentTextStyle: const TextStyle(color: Palette.text, fontSize: 13),
      actionTextColor: Palette.accent,
      closeIconColor: Palette.muted,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Palette.accent.withValues(alpha: 0.25)),
      ),
    ),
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
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Color.alphaBlend(glow.withValues(alpha: 0.12), Palette.line)),
        boxShadow: [BoxShadow(color: glow.withValues(alpha: glowStrength * 0.6), blurRadius: 16)],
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

/// Builds its child knowing whether the mouse is over it. Used to show a row's
/// action icons only on hover, so lists stay quiet.
class HoverBuilder extends StatefulWidget {
  const HoverBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, bool hovering) builder;

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: widget.builder(context, _hover),
      );
}

/// Text styles shared by every page, so headers look the same everywhere.
class Txt {
  /// Section headers on a page (SectionTitle): HABITS, FOCUS, CEX SHIFTS.
  static const section =
      TextStyle(fontSize: 12, letterSpacing: 2.5, color: Palette.muted, fontWeight: FontWeight.w600);

  /// Smaller headers inside sidebars and panels: NOTES, DECKS, KEYWORDS · 4.
  static const label =
      TextStyle(fontSize: 11, letterSpacing: 1.6, color: Palette.muted, fontWeight: FontWeight.w600);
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
          Text(text.toUpperCase(), style: Txt.section),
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

// ── text that shortens between words ─────────────────────────────────────────

/// Like `Text(..., overflow: TextOverflow.ellipsis)`, but when it doesn't
/// fit it drops whole words: "Introduction to Formal…" rather than
/// "Introduction to Formal R…". A single word too long for the space still
/// falls back to a normal ellipsis.
class WordText extends LeafRenderObjectWidget {
  const WordText(this.data, {super.key, this.style, this.maxLines, this.textAlign, this.overflow});

  final String data;
  final TextStyle? style;
  final int? maxLines; // null = one line, as with Text + ellipsis
  final TextAlign? textAlign;
  final TextOverflow? overflow; // accepted for drop-in use; always ellipsis

  TextStyle _style(BuildContext context) => DefaultTextStyle.of(context).style.merge(style);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWordText(
        full: data,
        style: _style(context),
        lines: maxLines ?? 1,
        textAlign: textAlign ?? TextAlign.start,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      );

  @override
  void updateRenderObject(BuildContext context, _RenderWordText r) {
    r
      ..full = data
      ..wordStyle = _style(context)
      ..lines = maxLines ?? 1
      ..textAlign = textAlign ?? TextAlign.start
      ..textDirection = Directionality.of(context)
      ..textScaler = MediaQuery.textScalerOf(context);
  }
}

class _RenderWordText extends RenderBox {
  _RenderWordText({
    required String full,
    required TextStyle style,
    required int lines,
    required TextAlign textAlign,
    required TextDirection textDirection,
    required TextScaler textScaler,
  })  : _full = full, _style = style, _lines = lines, _align = textAlign,
        _dir = textDirection, _scaler = textScaler;

  String _full;
  TextStyle _style;
  int _lines;
  TextAlign _align;
  TextDirection _dir;
  TextScaler _scaler;
  final TextPainter _tp = TextPainter(ellipsis: '…');

  set full(String v) { if (v != _full) { _full = v; markNeedsLayout(); markNeedsSemanticsUpdate(); } }
  set wordStyle(TextStyle v) { if (v != _style) { _style = v; markNeedsLayout(); } }
  set lines(int v) { if (v != _lines) { _lines = v; markNeedsLayout(); } }
  set textAlign(TextAlign v) { if (v != _align) { _align = v; markNeedsLayout(); } }
  set textDirection(TextDirection v) { if (v != _dir) { _dir = v; markNeedsLayout(); } }
  set textScaler(TextScaler v) { if (v != _scaler) { _scaler = v; markNeedsLayout(); } }

  TextPainter _painter(String s) => TextPainter(
        text: TextSpan(text: s, style: _style),
        textDirection: _dir,
        textScaler: _scaler,
        maxLines: _lines,
      );

  bool _fits(String s, double maxWidth) {
    final tp = _painter(s)..layout(maxWidth: maxWidth);
    final ok = !tp.didExceedMaxLines && tp.width <= maxWidth + 0.5;
    tp.dispose();
    return ok;
  }

  String _shorten(double maxWidth) {
    if (_fits(_full, maxWidth)) return _full;
    final words = _full.split(' ');
    String cut(int k) =>
        '${words.take(k).join(' ').replaceAll(RegExp(r'[\s,;:.\-–—(/]+$'), '')}…';
    var lo = 1, hi = words.length - 1, best = 0;
    while (lo <= hi) {
      final mid = (lo + hi) ~/ 2;
      if (_fits(cut(mid), maxWidth)) { best = mid; lo = mid + 1; } else { hi = mid - 1; }
    }
    return best == 0 ? _full : cut(best); // one long word: normal ellipsis
  }

  void _layoutPainter(BoxConstraints c) {
    final shown = c.maxWidth.isFinite ? _shorten(c.maxWidth) : _full;
    _tp
      ..text = TextSpan(text: shown, style: _style)
      ..textAlign = _align
      ..textDirection = _dir
      ..textScaler = _scaler
      ..maxLines = _lines;
    final fill = _align != TextAlign.start && _align != TextAlign.left && c.maxWidth.isFinite;
    _tp.layout(minWidth: fill ? c.maxWidth : 0, maxWidth: c.maxWidth);
  }

  double _intrinsic(bool max) {
    final tp = _painter(_full)..layout();
    final w = max ? tp.maxIntrinsicWidth : tp.minIntrinsicWidth;
    tp.dispose();
    return w;
  }

  @override
  double computeMinIntrinsicWidth(double height) => _intrinsic(false);
  @override
  double computeMaxIntrinsicWidth(double height) => _intrinsic(true);
  @override
  double computeMinIntrinsicHeight(double width) { _layoutPainter(BoxConstraints(maxWidth: width)); return _tp.height; }
  @override
  double computeMaxIntrinsicHeight(double width) => computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    _layoutPainter(constraints);
    return constraints.constrain(_tp.size);
  }

  @override
  void performLayout() {
    _layoutPainter(constraints);
    size = constraints.constrain(_tp.size);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    _layoutPainter(constraints);
    return _tp.computeDistanceToActualBaseline(baseline);
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final clip = _tp.width > size.width || _tp.height > size.height;
    if (clip) {
      context.canvas.save();
      context.canvas.clipRect(offset & size);
    }
    _tp.paint(context.canvas, offset);
    if (clip) context.canvas.restore();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..label = _full
      ..textDirection = _dir;
  }

  @override
  void dispose() {
    _tp.dispose();
    super.dispose();
  }

  String get shownText => (_tp.text as TextSpan?)?.text ?? _full;
}

/// Pill-shaped tab used at the top of pages (Finances, Health).
class PageTab extends StatelessWidget {
  const PageTab({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? Palette.accent.withValues(alpha: 0.15) : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? Palette.accent : Palette.line),
      ),
      child: Text(label, style: TextStyle(
        fontSize: 13, fontWeight: FontWeight.w600,
        color: selected ? Palette.accent : Palette.muted,
      )),
    ),
  );
}

/// Disposes a dialog's text controllers once it has finished closing. Disposing
/// them straight after `await showDialog` broke the closing animation's frames
/// (the fields still drew with them).
void disposeAfterClose(Iterable<ChangeNotifier> controllers) {
  final list = controllers.toList();
  Future.delayed(const Duration(milliseconds: 600), () {
    for (final c in list) {
      c.dispose();
    }
  });
}

/// Screens that use the number keys themselves (flashcard study rates with
/// 1-4) hold this while open, so the 1-9 page shortcuts leave the keys alone.
final digitKeysClaimed = ValueNotifier<int>(0);
