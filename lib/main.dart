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
import 'ui/liyals_page.dart';
import 'ui/notes_page.dart';
import 'ui/settings_page.dart';
import 'ui/theme.dart';
import 'ui/today_page.dart';
import 'ui/welcome.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(DataStore.standard(), LiyalsFolders.standard())..init();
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
              ExcludeFocus(excluding: !entered, child: Shell(state: widget.state)),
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
    if ((nextPos - _pos).distance > 0.3 || (nextRadius - _radius).abs() > 0.05) {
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
      RendererBinding.instance.renderViews.first.hitTest(result, position: _target);
      for (final entry in result.path) {
        final t = entry.target;
        if (t is RenderMouseRegion) {
          final c = t.cursor;
          if (c == SystemMouseCursors.click || c == SystemMouseCursors.text) return true;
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
        if (!_visible) setState(() { _visible = true; _pos = e.position; });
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
    canvas.drawCircle(c, radius + 5, Paint()
      ..color = Palette.accent.withValues(alpha: 0.15)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
    // crisp ring
    canvas.drawCircle(c, radius, Paint()
      ..color = Palette.accent.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(covariant _CirclePainter old) => old.radius != radius;
}

// ------------------------------------------------------------------ shell

class Shell extends StatefulWidget {
  const Shell({super.key, required this.state});
  final AppState state;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int index = 0;
  bool _notesFullscreen = false;
  // GlobalKey keeps NotesPage state alive when it moves between fullscreen and normal positions.
  final _notesPageKey = GlobalKey();
  bool _searchOpen = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  bool _handleKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyK &&
        HardwareKeyboard.instance.isMetaPressed) {
      setState(() => _searchOpen = true);
      return true;
    }
    return false;
  }

  static const _mainDests = [
    (Icons.home_outlined, 'Home'),
    (Icons.grid_view_rounded, 'Habits'),
    (Icons.fitness_center, 'Health'),
    (Icons.notes_outlined, 'Notes'),
    (Icons.style_outlined, 'Cards'),
    (Icons.calendar_today_outlined, 'Calendar'),
    (Icons.checkroom, 'Liyals'),
    (Icons.account_balance_wallet_outlined, 'Finances'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final title = index < _mainDests.length ? _mainDests[index].$2 : 'Settings';
    final settingsIndex = _mainDests.length; // 8

    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Stack(children: [
          Scaffold(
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
          if (_searchOpen)
            _GlobalSearch(
              state: s,
              onClose: () => setState(() => _searchOpen = false),
              onNavigate: (i) => setState(() { index = i; _searchOpen = false; }),
            ),
        ]),
    );
  }

  Widget _body(AppState s) {
    if (s.loading) return const Center(child: CircularProgressIndicator());
    if (s.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text('Could not load data:\n${s.error}', style: const TextStyle(color: Colors.redAccent)),
        ),
      );
    }
    // IndexedStack keeps all pages alive so Notes tabs and other state survive tab switches.
    return IndexedStack(
      index: index,
      children: [
        TodayPage(state: s),
        HabitsPage(state: s),
        ExercisePage(state: s),
        NotesPage(
          key: _notesPageKey,
          state: s,
          onFullscreenChange: (v) => setState(() => _notesFullscreen = v),
        ),
        FlashcardsPage(state: s),
        CalendarPage(state: s),
        LiyalsPage(state: s),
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
              selected: index == i,
              onTap: () => onSelect(i),
            ),
          const Spacer(),
          _NavItem(
            icon: Icons.settings_outlined,
            label: 'Settings',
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
  const _NavItem({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 72,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? Palette.accent.withValues(alpha: 0.1) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 22,
                  color: selected ? Palette.accent : Palette.muted),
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
          if (widget.state.lastImport != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(widget.state.lastImport!, style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ),
          IconButton(
            tooltip: 'Reload all data from disk',
            icon: _refreshing
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.muted))
                : const Icon(Icons.refresh, color: Palette.muted),
            onPressed: _refreshing ? null : () async {
              setState(() => _refreshing = true);
              await widget.state.refresh();
              if (mounted) setState(() => _refreshing = false);
            },
          ),
          IconButton(
            tooltip: 'Open imports folder',
            icon: const Icon(Icons.folder_open, color: Palette.muted),
            onPressed: widget.state.openImportsFolder,
          ),
          const SizedBox(width: 4),
          OutlinedButton.icon(
            icon: const Icon(Icons.sync, size: 18),
            label: const Text('Import latest export'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                final msg = await widget.state.importLatest();
                messenger.showSnackBar(SnackBar(content: Text(msg)));
              } catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
              }
            },
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ global search

typedef _SearchHit = ({String label, String sub, int tab, IconData icon});

class _GlobalSearch extends StatefulWidget {
  const _GlobalSearch({required this.state, required this.onClose, required this.onNavigate});
  final AppState state;
  final VoidCallback onClose;
  final ValueChanged<int> onNavigate;

  @override
  State<_GlobalSearch> createState() => _GlobalSearchState();
}

class _GlobalSearchState extends State<_GlobalSearch> {
  final _ctrl = TextEditingController();
  String _q = '';

  List<_SearchHit> get _hits {
    final q = _q.toLowerCase().trim();
    if (q.isEmpty) return [];
    final out = <_SearchHit>[];
    final s = widget.state;
    for (final n in s.notes) {
      if (n.title.toLowerCase().contains(q) || n.body.toLowerCase().contains(q)) {
        out.add((label: n.title.isEmpty ? '(untitled)' : n.title, sub: 'Note', tab: 3, icon: Icons.notes_outlined));
      }
      if (out.length >= 20) break;
    }
    for (final t in s.tasks) {
      if (!t.done && t.title.toLowerCase().contains(q)) {
        out.add((label: t.title, sub: 'Task', tab: 0, icon: Icons.check_circle_outline));
      }
      if (out.length >= 20) break;
    }
    for (final c in s.ankiCards) {
      if (c.front.toLowerCase().contains(q) || c.back.toLowerCase().contains(q)) {
        out.add((label: c.front, sub: 'Card · ${c.deck.isEmpty ? "Deck" : c.deck}', tab: 4, icon: Icons.style_outlined));
      }
      if (out.length >= 20) break;
    }
    for (final h in s.habits.values) {
      if (h.name.toLowerCase().contains(q)) {
        out.add((label: h.name, sub: 'Habit', tab: 1, icon: Icons.grid_view_rounded));
      }
      if (out.length >= 20) break;
    }
    return out.take(20).toList();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onClose,
      child: Container(
        color: Colors.black54,
        child: Center(
          child: GestureDetector(
            onTap: () {},
            child: Container(
              width: 560,
              constraints: const BoxConstraints(maxHeight: 480),
              decoration: BoxDecoration(
                color: Palette.panelHi,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Palette.line),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 40)],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: TextField(
                      controller: _ctrl,
                      autofocus: true,
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        hintText: 'Search notes, tasks, cards, habits…',
                        prefixIcon: Icon(Icons.search),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                  ),
                  const Divider(height: 1, color: Palette.line),
                  if (_hits.isEmpty && _q.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No results', style: TextStyle(color: Palette.muted)),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _hits.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, color: Palette.line),
                        itemBuilder: (_, i) {
                          final h = _hits[i];
                          return ListTile(
                            dense: true,
                            leading: Icon(h.icon, size: 18, color: Palette.muted),
                            title: Text(h.label, style: const TextStyle(fontSize: 14)),
                            trailing: Text(h.sub, style: const TextStyle(fontSize: 11, color: Palette.muted)),
                            onTap: () => widget.onNavigate(h.tab),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
