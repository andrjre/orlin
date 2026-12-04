import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'core/liyals_files.dart';
import 'core/store.dart';
import 'ui/calendar_page.dart';
import 'ui/exercise_page.dart';
import 'ui/finances_page.dart';
import 'ui/flashcards_page.dart';
import 'ui/habits_page.dart';
import 'ui/notes_page.dart';
import 'ui/note_switcher.dart';
import 'ui/settings_page.dart';
import 'ui/theme.dart';
import 'ui/today_page.dart';
import 'ui/welcome.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(DataStore.standard(), LiyalsFolders.standard())
    ..init();
  runApp(OrlinApp(state: state));
}

class OrlinApp extends StatelessWidget {
  const OrlinApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Orlin',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: _Root(state: state),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root({required this.state});
  final AppState state;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  bool entered = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final glow = widget.state.settings.cursorGlow;
        return _GlowCursor(
          enabled: glow,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeFocus(
                  excluding: !entered, child: Shell(state: widget.state)),
              if (!entered)
                WelcomeScreen(
                  state: widget.state,
                  onEnter: () => setState(() => entered = true),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------ glow cursor

class _GlowCursor extends StatefulWidget {
  const _GlowCursor({required this.child, required this.enabled});
  final Widget child;
  final bool enabled;

  @override
  State<_GlowCursor> createState() => _GlowCursorState();
}

class _GlowCursorState extends State<_GlowCursor> {
  Offset _target = Offset.zero;
  Offset _pos = Offset.zero;
  double _radius = 11.0;
  bool _clickable = false;
  bool _visible = false;
  Offset? _lastChecked;
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Ticker(_onTick)..start();
  }

  void _onTick(Duration _) {
    final nextPos = Offset(
      _pos.dx + (_target.dx - _pos.dx) * 0.25,
      _pos.dy + (_target.dy - _pos.dy) * 0.25,
    );
    // Only re-run hit test when the target actually moved.
    if (_lastChecked != _target) {
      _lastChecked = _target;
      _clickable = _hitTestClickable();
    }
    final targetRadius = _clickable ? 17.0 : 11.0;
    final nextRadius = _radius + (targetRadius - _radius) * 0.25;
    if ((nextPos - _pos).distance > 0.3 ||
        (nextRadius - _radius).abs() > 0.05) {
      setState(() {
        _pos = nextPos;
        _radius = nextRadius;
      });
    }
  }

  /// Independent hit test: finds whether anything at [_target] declares a
  /// click/text cursor, ignoring our own suppression overlay.
  bool _hitTestClickable() {
    try {
      final result = HitTestResult();
      RendererBinding.instance.renderViews.first
          .hitTest(result, position: _target);
      for (final entry in result.path) {
        final t = entry.target;
        if (t is RenderMouseRegion) {
          final c = t.cursor;
          if (c == SystemMouseCursors.click || c == SystemMouseCursors.text)
            return true;
        }
      }
    } catch (_) {}
    return false;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: (e) {
        _target = e.position;
        if (!_visible)
          setState(() {
            _visible = true;
            _pos = e.position;
          });
      },
      child: Stack(
        children: [
          widget.child,
          // Full-screen overlay placed ABOVE the content so it is the
          // innermost hit-test annotation — cursor:none wins over every
          // button/link cursor beneath it.  translucent so clicks still
          // reach widget.child.
          Positioned.fill(
            child: MouseRegion(
              cursor: SystemMouseCursors.none,
              hitTestBehavior: HitTestBehavior.translucent,
              onExit: (_) => setState(() => _visible = false),
              child: const SizedBox.expand(),
            ),
          ),
          if (_visible)
            Positioned(
              left: _pos.dx - 20,
              top: _pos.dy - 20,
              child: IgnorePointer(
                child: CustomPaint(
                  size: const Size(40, 40),
                  painter: _CirclePainter(_radius),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CirclePainter extends CustomPainter {
  const _CirclePainter(this.radius);
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    // soft outer glow scales with radius
    canvas.drawCircle(
        c,
        radius + 5,
        Paint()
          ..color = Palette.accent.withValues(alpha: 0.15)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
    // crisp ring
    canvas.drawCircle(
        c,
        radius,
        Paint()
          ..color = Palette.accent.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(covariant _CirclePainter old) => old.radius != radius;
}

// ------------------------------------------------------------------ shell

class Shell extends StatefulWidget {
  const Shell({super.key, required this.state, this.initialIndex = 0});
  final AppState state;

  /// Page shown first (index into the side nav); 0 = Today.
  final int initialIndex;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late int index = widget.initialIndex;
  bool _notesFullscreen = false;
  // GlobalKey keeps NotesPage state alive when it moves between fullscreen and normal positions.
  final _notesPageKey = GlobalKey();
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Cmd+Z undoes the last change (AppState.undo). Not while typing: a text
  /// field keeps Cmd+Z for its own text.
  static const _digits = [
    LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7, LogicalKeyboardKey.digit8, LogicalKeyboardKey.digit9,
  ];

  bool get _typing {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null && (ctx.widget is EditableText || ctx.findAncestorStateOfType<EditableTextState>() != null);
  }

  bool _onKey(KeyEvent e) {
    // 1-8 open the pages in the side nav, 9 Settings. Plain digits only when not
    // typing (they are text then); Cmd+digit works anywhere.
    if (e is KeyDownEvent && _digits.contains(e.logicalKey)) {
      final kb = HardwareKeyboard.instance;
      if (kb.isShiftPressed || kb.isControlPressed || kb.isAltPressed) return false;
      if (!kb.isMetaPressed && _typing) return false;
      // A screen using the number keys itself (flashcard study) keeps plain digits.
      if (!kb.isMetaPressed && digitKeysClaimed.value > 0 &&
          index < _mainDests.length && _mainDests[index].$2 == 'Cards') return false;
      if (!mounted || _notesFullscreen || ModalRoute.of(context)?.isCurrent == false) return false; // dialog open / note full screen
      final i = _digits.indexOf(e.logicalKey);
      // In a note, Cmd+1-3 are headings.
      if (_typing && index == 4 && i < 3) return false;
      setState(() => index = i < _mainDests.length ? i : _mainDests.length);
      return true;
    }
    // Cmd+P: jump to a note from anywhere.
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.keyP) {
      final kb = HardwareKeyboard.instance;
      if (!kb.isMetaPressed || kb.isShiftPressed || kb.isAltPressed || kb.isControlPressed) return false;
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
      showNoteSwitcher(context, widget.state).then((p) {
        if (p == null || !mounted) return;
        setState(() => index = 4);
        widget.state.requestOpenNote(p.note.id, find: p.find, index: p.index);
      });
      return true;
    }
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.keyZ)
      return false;
    final kb = HardwareKeyboard.instance;
    if (!kb.isMetaPressed ||
        kb.isShiftPressed ||
        kb.isControlPressed ||
        kb.isAltPressed) return false;
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx != null &&
        (ctx.widget is EditableText ||
            ctx.findAncestorStateOfType<EditableTextState>() != null))
      return false;
    _undo();
    return true;
  }

  Future<void> _undo() async {
    final label = await widget.state.undo();
    final m = _messenger.currentState;
    if (m == null) return;
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      duration: const Duration(seconds: 2),
      content: Text(label == null ? 'Nothing to undo' : 'Undone: $label'),
    ));
  }

  static const _mainDests = [
    (Icons.check_circle_outline, 'Today'),
    (Icons.grid_view_rounded, 'Habits'),
    (Icons.restaurant_outlined, 'Food'),
    (Icons.fitness_center, 'Exercise'),
    (Icons.notes_outlined, 'Notes'),
    (Icons.style_outlined, 'Cards'),
    (Icons.calendar_today_outlined, 'Calendar'),
    (Icons.account_balance_wallet_outlined, 'Finances'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final title = index < _mainDests.length ? _mainDests[index].$2 : 'Settings';
    final settingsIndex = _mainDests.length; // 8

    return ScaffoldMessenger(
      key: _messenger,
      child: ListenableBuilder(
        listenable: s,
        builder: (context, _) => Scaffold(
          body: _notesFullscreen
              ? _body(s)
              : Row(
                  children: [
                    _SideNav(
                      index: index,
                      onSelect: (i) => setState(() => index = i),
                      dests: _mainDests,
                      settingsIndex: settingsIndex,
                    ),
                    const VerticalDivider(width: 1, color: Palette.line),
                    Expanded(
                      child: Column(
                        children: [
                          _TopBar(title: title, state: s),
                          const Divider(height: 1, color: Palette.line),
                          Expanded(child: _body(s)),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _body(AppState s) {
    if (s.loading) return const Center(child: CircularProgressIndicator());
    if (s.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text('Could not load data:\n${s.error}',
              style: const TextStyle(color: Colors.redAccent)),
        ),
      );
    }
    // IndexedStack keeps all pages alive so Notes tabs and other state survive tab switches.
    return IndexedStack(
      index: index,
      children: [
        TodayPage(state: s),
        HabitsPage(state: s),
        FoodPage(state: s),
        ExercisePage(state: s),
        NotesPage(
          key: _notesPageKey,
          state: s,
          onFullscreenChange: (v) => setState(() => _notesFullscreen = v),
        ),
        FlashcardsPage(state: s),
        CalendarPage(state: s),
        FinancesPage(state: s),
        SettingsPage(state: s),
      ],
    );
  }
}

// ------------------------------------------------------------------ side nav

class _SideNav extends StatelessWidget {
  const _SideNav({
    required this.index,
    required this.onSelect,
    required this.dests,
    required this.settingsIndex,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final List<(IconData, String)> dests;
  final int settingsIndex;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Icon(Icons.blur_on, color: Palette.accent, size: 30),
          ),
          for (var i = 0; i < dests.length; i++)
            _NavItem(
              icon: dests[i].$1,
              label: dests[i].$2,
              key1: i + 1,
              selected: index == i,
              onTap: () => onSelect(i),
            ),
          const Spacer(),
          _NavItem(
            icon: Icons.settings_outlined,
            label: 'Settings',
            key1: 9,
            selected: index == settingsIndex,
            onTap: () => onSelect(settingsIndex),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem(
      {required this.icon,
      required this.label,
      required this.selected,
      required this.onTap,
      this.key1});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Number key that opens this page (shown on hover).
  final int? key1;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: key1 == null ? label : '$label  ·  $key1',
      waitDuration: const Duration(milliseconds: 600),
      child: _item(context),
    );
  }

  Widget _item(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 72,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? Palette.accent.withValues(alpha: 0.1)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 22, color: selected ? Palette.accent : Palette.muted),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  color: selected ? Palette.accent : Palette.muted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ top bar

class _TopBar extends StatefulWidget {
  const _TopBar({required this.title, required this.state});

  final String title;
  final AppState state;

  @override
  State<_TopBar> createState() => _TopBarState();
}

class _TopBarState extends State<_TopBar> {
  bool _refreshing = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
      child: Row(
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
          const Spacer(),
          IconButton(
            tooltip: 'Reload all data from disk',
            icon: _refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Palette.muted))
                : const Icon(Icons.refresh, color: Palette.muted),
            onPressed: _refreshing
                ? null
                : () async {
                    setState(() => _refreshing = true);
                    await widget.state.refresh();
                    if (mounted) setState(() => _refreshing = false);
                  },
          ),
        ],
      ),
    );
  }
}
