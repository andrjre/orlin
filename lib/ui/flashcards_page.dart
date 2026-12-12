import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_state.dart';
import '../core/flashcard.dart';
import 'enter_field.dart';
import 'theme.dart';

class FlashcardsPage extends StatefulWidget {
  const FlashcardsPage({super.key, required this.state});
  final AppState state;

  @override
  State<FlashcardsPage> createState() => _FlashcardsPageState();
}

enum _View { browse, study, stats, toWrite }

class _FlashcardsPageState extends State<FlashcardsPage> {
  _View _view = _View.browse;
  String? _filterDeck; // null = All
  String? _filterTag; // a field (card tag): study / browse one field across decks
  bool _filterLeeches = false;
  String _search = '';
  final _searchCtrl = TextEditingController();
  bool _cramMode = false;
  bool _extraMode = false; // "Study more": past the daily new-card limit, or review ahead
  int _sessionKey = 0;     // bumped to start a fresh _StudyView

  static const int _preLeechThreshold = 4; // warn before auto-suspend at 8

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Flashcard> get _cards {
    var cards = widget.state.ankiCards.toList();
    if (_filterDeck != null) cards = cards.where((c) => c.deck == _filterDeck).toList();
    if (_filterTag != null) cards = cards.where((c) => c.tags.contains(_filterTag)).toList();
    if (_filterLeeches) cards = cards.where((c) => c.lapses >= _preLeechThreshold).toList();
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      cards = cards.where((c) =>
          c.front.toLowerCase().contains(q) || c.back.toLowerCase().contains(q)).toList();
    }
    return cards;
  }

  List<Flashcard> get _dueCards {
    var cards = widget.state.ankiCards.where((c) => c.isDue).toList();
    if (_filterDeck != null) cards = cards.where((c) => c.deck == _filterDeck).toList();
    if (_filterTag != null) cards = cards.where((c) => c.tags.contains(_filterTag)).toList();
    return cards;
  }

  List<CardToWrite> get _toWriteHere =>
      widget.state.cardsToWrite.where((q) => _filterDeck == null || q.deck == _filterDeck).toList();

  /// Inside a deck that uses fields (Concepts): All · stats · ml … and To write, as one
  /// quiet tab row over the list. Other decks show nothing here.
  List<Widget> _fieldBar(AppState s) {
    final deck = _filterDeck;
    if (deck == null) return const [];
    final fields = s.cardTagsIn(deck);
    final toWrite = _toWriteHere.length;
    if (fields.isEmpty && toWrite == 0) return const [];
    Widget tab(String label, bool on, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(right: 18),
          child: InkWell(
            onTap: tap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(
                  color: on ? Palette.accent : Colors.transparent, width: 2))),
              child: Text(label, style: TextStyle(fontSize: 13,
                  color: on ? Palette.text : Palette.muted, fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
            ),
          ),
        );
    final browse = _view != _View.toWrite;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
        child: Row(children: [
          tab('All', browse && _filterTag == null, () => setState(() { _filterTag = null; _view = _View.browse; })),
          for (final t in fields)
            tab(t, browse && _filterTag == t, () => setState(() { _filterTag = t; _view = _View.browse; })),
          const Spacer(),
          if (toWrite > 0)
            tab('To write  $toWrite', !browse, () => setState(() { _filterTag = null; _view = _View.toWrite; })),
        ]),
      ),
      const Divider(height: 1, color: Palette.line),
    ];
  }

  void _startStudy({bool extra = false}) => setState(() {
        _cramMode = false;
        _extraMode = extra;
        _sessionKey++;
        _view = _View.study;
      });

  // All deck names: explicit decks + any inferred from cards
  List<String> get _allDecks {
    return widget.state.allDecks; // in the order arranged here
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final due = _dueCards.where((c) => !c.isNew).length;
    final total = _cards.length;
    final newCardsTotal = _cards.where((c) => c.isNew).length;
    final newCardsToday = math.max(0,
        AppState.newCardDailyLimit - s.newCardsStartedToday).clamp(0, newCardsTotal);
    final suspendedCount = s.ankiCards.where((c) => c.suspended).length;
    final preLeechCount  = s.ankiCards.where((c) => c.lapses >= _preLeechThreshold && !c.suspended).length;

    return Row(children: [
      // ── left sidebar ──────────────────────────────────────────────
      SizedBox(
        width: 220,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _StatRow('Due today', due, due > 0 ? Palette.accent : Palette.muted),
              const SizedBox(height: 6),
              _StatRow('New left today', newCardsToday, Palette.muted),
              const SizedBox(height: 6),
              _StatRow('Total', total, Palette.muted),
              if (suspendedCount > 0) ...[
                const SizedBox(height: 6),
                _StatRow('Suspended', suspendedCount, Palette.muted),
              ],
              if (preLeechCount > 0) ...[
                const SizedBox(height: 6),
                _StatRow('Struggling', preLeechCount, Colors.orange),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: due > 0 || newCardsToday > 0
                      ? () => _startStudy()
                      : _cards.any((c) => !c.suspended) ? () => _startStudy(extra: true) : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: Palette.accent,
                    foregroundColor: Palette.bg,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text(due > 0 ? 'Study ($due due)' : newCardsToday > 0 ? 'Study new' : 'Study more',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(height: 10),
              // Secondary actions as a quiet list; only Study is a button.
              _SideAction(icon: Icons.bar_chart, label: 'Stats', selected: _view == _View.stats,
                  onTap: () => setState(() => _view = _View.stats)),
              _SideAction(icon: Icons.fitness_center, label: 'Cram all',
                  onTap: _cards.isNotEmpty ? () => setState(() { _cramMode = true; _view = _View.study; }) : null),
              _SideAction(icon: Icons.add, label: 'New card', onTap: () => _newCard(defaultDeck: _filterDeck ?? '')),
              _SideAction(icon: Icons.file_upload_outlined, label: 'Import Anki', onTap: _importAnki),
            ]),
          ),
          const Divider(height: 1, color: Palette.line),
          // ── deck list ─────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
            child: Row(children: [
              const Text('DECKS', style: Txt.label),
              const Spacer(),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: _newDeck,
                  child: const Icon(Icons.add, size: 14, color: Palette.muted),
                ),
              ),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _DeckTile(
                  label: 'All',
                  count: s.ankiCards.length,
                  selected: _filterDeck == null && _filterTag == null && !_filterLeeches,
                  onTap: () => setState(() { _filterDeck = null; _filterTag = null; _filterLeeches = false; _view = _View.browse; }),
                ),
                if (preLeechCount > 0)
                  _DeckTile(
                    label: 'Struggling',
                    count: preLeechCount,
                    selected: _filterLeeches,
                    color: Colors.orange,
                    onTap: () => setState(() { _filterDeck = null; _filterTag = null; _filterLeeches = true; _view = _View.browse; }),
                  ),
                for (final deck in _allDecks)
                  _DeckTile(
                    label: deck,
                    count: s.ankiCards.where((c) => c.deck == deck).length,
                    selected: _filterDeck == deck,
                    onTap: () => setState(() { _filterDeck = deck; _filterTag = null; _filterLeeches = false; _view = _View.browse; }),
                    onDelete: () => _confirmDeleteDeck(deck),
                    onRename: () => _renameDeck(deck),
                    onPlace: (from, after) => s.placeDeck(from, deck, after: after),
                    onMove: (d) => s.moveDeckBy(deck, d),
                  ),
              ],
            ),
          ),
        ]),
      ),
      const VerticalDivider(width: 1, color: Palette.line),
      // ── right: study / stats / browse ────────────────────────────
      Expanded(
        child: Column(children: [
          if (_view != _View.study) ..._fieldBar(s),
          Expanded(child: switch (_view) {
          _View.study => _StudyView(
              key: ValueKey(_sessionKey),
              cards: _cramMode || _extraMode ? _cards : _dueCards,
              state: s,
              cramMode: _cramMode,
              extraMode: _extraMode,
              onDone: () => setState(() { _cramMode = false; _extraMode = false; _view = _View.browse; }),
              onMore: () {
                final more = _dueCards.any((c) => !c.isNew) ||
                    (_dueCards.any((c) => c.isNew) &&
                        s.newCardsStartedToday < AppState.newCardDailyLimit);
                _startStudy(extra: !more);
              },
            ),
          _View.toWrite => _ToWriteView(state: s, decks: _allDecks, deck: _filterDeck, onChanged: () => setState(() {
                if (_toWriteHere.isEmpty) _view = _View.browse;
              })),
          _View.stats => _StatsView(
              cards: _cards,
              deckLabel: _filterDeck ?? 'All',
              state: s,
            ),
          _View.browse => _BrowseView(
              cards: _cards,
              decks: _allDecks,
              search: _search,
              searchCtrl: _searchCtrl,
              onSearch: (v) => setState(() => _search = v),
              onEdit: (c) => _editCard(c),
              onDelete: (c) async {
                await s.deleteFlashcard(c);
                setState(() {});
              },
              onSuspend: (c) async {
                await s.suspendCard(c);
                setState(() {});
              },
            ),
        }),
        ]),
      ),
    ]);
  }

  Future<void> _newCard({String defaultDeck = ''}) async {
    await openCardDialog(context, widget.state, decks: _allDecks, deck: defaultDeck);
    if (mounted) setState(() {});
  }

  Future<void> _editCard(Flashcard card) async {
    await openCardDialog(context, widget.state, decks: _allDecks, card: card);
    if (mounted) setState(() {});
  }

  Future<void> _newDeck() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(title: 'New deck', hint: 'Deck name'),
    );
    if (name == null || name.trim().isEmpty) return;
    await widget.state.createDeck(name.trim());
    setState(() => _filterDeck = name.trim());
  }

  Future<void> _renameDeck(String oldName) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(title: 'Rename deck', hint: 'New name', initial: oldName),
    );
    if (newName == null || newName.trim().isEmpty || newName.trim() == oldName) return;
    await widget.state.renameDeck(oldName, newName.trim());
    if (_filterDeck == oldName) setState(() => _filterDeck = newName.trim());
    else setState(() {});
  }

  Future<void> _confirmDeleteDeck(String name) async {
    final count = widget.state.ankiCards.where((c) => c.deck == name).length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Delete "$name"?'),
        content: Text(count > 0
            ? '$count ${count == 1 ? 'card' : 'cards'} will move to All (not deleted).'
            : 'This deck is empty.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.state.deleteDeck(name);
    if (_filterDeck == name) setState(() => _filterDeck = null);
    else setState(() {});
  }

  Future<void> _importAnki() async {
    // Native macOS file picker — accepts .apkg and .txt
    String? pickedPath;
    try {
      final r = await Process.run('osascript', [
        '-e',
        'return POSIX path of (choose file with prompt "Select Anki deck (.apkg or .txt):")',
      ]);
      final out = (r.stdout as String).trim();
      if (out.isNotEmpty) pickedPath = out;
    } on ProcessException {
      return;
    }
    if (pickedPath == null) return;

    final isApkg = pickedPath.toLowerCase().endsWith('.apkg');

    // For .apkg, try to auto-detect deck name from the database first,
    // then confirm with the user. For .txt, suggest from filename.
    String suggested = '';
    if (!isApkg) {
      final basename = pickedPath.split('/').last;
      suggested = basename.endsWith('.txt')
          ? basename.substring(0, basename.length - 4)
          : basename;
    }
    // For .apkg we pass '' as the initial — parseApkg will fill it,
    // and we confirm after. But we need to show the dialog before importing.
    // Use filename as fallback suggestion for .apkg too.
    if (isApkg && suggested.isEmpty) {
      final basename = pickedPath.split('/').last;
      suggested = basename.endsWith('.apkg')
          ? basename.substring(0, basename.length - 5)
          : basename;
    }

    if (!mounted) return;
    final deckName = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'Name this deck',
        hint: 'Deck name (leave blank for no deck)',
        initial: suggested,
        confirmLabel: 'Import',
      ),
    );
    if (deckName == null) return;

    try {
      if (isApkg) {
        final stats = await widget.state.importApkg(pickedPath, deck: deckName.trim());
        if (!mounted) return;
        final used = stats.deckName.isNotEmpty ? stats.deckName : deckName.trim();
        final deckNote = used.isNotEmpty ? ' into "$used"' : '';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Added ${stats.added} cards$deckNote'
                '${stats.duplicates > 0 ? ' (${stats.duplicates} skipped)' : ''}')));
        if (used.isNotEmpty) setState(() => _filterDeck = used);
      } else {
        final file = File(pickedPath);
        if (!file.existsSync()) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('File not found: $pickedPath')));
          return;
        }
        final content = file.readAsStringSync();
        final stats = await widget.state.importAnki(content, deck: deckName.trim());
        if (!mounted) return;
        final deckNote = deckName.trim().isNotEmpty ? ' into "${deckName.trim()}"' : '';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Added ${stats.added} cards$deckNote'
                '${stats.duplicates > 0 ? ' (${stats.duplicates} skipped)' : ''}')));
        if (deckName.trim().isNotEmpty) setState(() => _filterDeck = deckName.trim());
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')));
    }
  }
}

// ── deck tile ────────────────────────────────────────────────────────────────

class _DeckTile extends StatefulWidget {
  const _DeckTile({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.onDelete,
    this.onRename,
    this.color,
    this.onPlace,
    this.onMove,
  });
  /// A deck dragged onto this one: put it above (or below, when after).
  final void Function(String deck, bool after)? onPlace;
  /// Move up (-1) / down (1), from the right-click menu.
  final void Function(int delta)? onMove;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onRename;
  final Color? color;

  @override
  State<_DeckTile> createState() => _DeckTileState();
}

class _DeckTileState extends State<_DeckTile> {
  bool _hovered = false;
  /// While a deck is dragged over: -1 drop above, 1 below, 0 none.
  int _drop = 0;

  int _zone(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return 1;
    return box.globalToLocal(global).dy < box.size.height / 2 ? -1 : 1;
  }

  Future<void> _menu(Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    PopupMenuItem<String> item(String v, IconData i, String t) => PopupMenuItem(
          value: v, height: 34,
          child: Row(children: [Icon(i, size: 15, color: Palette.muted), const SizedBox(width: 10),
            Text(t, style: const TextStyle(fontSize: 13))]));
    final v = await showMenu<String>(
      context: context,
      color: Palette.panelHi,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        item('up', Icons.arrow_upward, 'Move up'),
        item('down', Icons.arrow_downward, 'Move down'),
        item('rename', Icons.drive_file_rename_outline, 'Rename…'),
        item('delete', Icons.delete_outline, 'Delete…'),
      ],
    );
    switch (v) {
      case 'up': widget.onMove?.call(-1);
      case 'down': widget.onMove?.call(1);
      case 'rename': widget.onRename?.call();
      case 'delete': widget.onDelete?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tile = _tile();
    if (widget.onPlace == null) return tile;
    const edge = BorderSide(color: Palette.accent, width: 2);
    return DragTarget<_DeckDrag>(
      onWillAcceptWithDetails: (d) => d.data.name != widget.label,
      onMove: (d) { final z = _zone(d.offset); if (z != _drop) setState(() => _drop = z); },
      onLeave: (_) => setState(() => _drop = 0),
      onAcceptWithDetails: (d) {
        final z = _zone(d.offset);
        setState(() => _drop = 0);
        widget.onPlace!(d.data.name, z > 0);
      },
      builder: (_, __, ___) => GestureDetector(
        onSecondaryTapDown: (d) => _menu(d.globalPosition),
        child: Draggable<_DeckDrag>(
          data: _DeckDrag(widget.label),
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
              decoration: BoxDecoration(
                color: Palette.panelHi,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Palette.accent.withValues(alpha: 0.5)),
              ),
              child: Text(widget.label, style: const TextStyle(fontSize: 12, color: Palette.text)),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: tile),
          child: Container(
            decoration: BoxDecoration(border: Border(
              top: _drop < 0 ? edge : BorderSide.none,
              bottom: _drop > 0 ? edge : BorderSide.none,
            )),
            child: tile,
          ),
        ),
      ),
    );
  }

  Widget _tile() {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          color: widget.selected ? Palette.accent.withValues(alpha: 0.08) : Colors.transparent,
          padding: const EdgeInsets.fromLTRB(16, 7, 8, 7),
          child: Row(children: [
            Expanded(
              child: WordText(widget.label,
                  style: TextStyle(fontSize: 12,
                      color: widget.selected
                          ? (widget.color ?? Palette.accent)
                          : (widget.color ?? Palette.text),
                      fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (_hovered && widget.onRename != null) ...[
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: widget.onRename,
                  child: const Icon(Icons.drive_file_rename_outline, size: 13, color: Palette.muted),
                ),
              ),
              const SizedBox(width: 4),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: widget.onDelete,
                  child: const Icon(Icons.delete_outline, size: 13, color: Palette.muted),
                ),
              ),
              const SizedBox(width: 4),
            ] else ...[
              Text('${widget.count}',
                  style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// A deck being dragged in the sidebar.
class _DeckDrag {
  const _DeckDrag(this.name);
  final String name;
}

// ── stats view ───────────────────────────────────────────────────────────────

class _StatsView extends StatelessWidget {
  const _StatsView({required this.cards, required this.deckLabel, required this.state});
  final List<Flashcard> cards;
  final String deckLabel;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);

    // "Due" means what's actually waiting today: reviews that are due, plus
    // new cards still allowed under the daily limit. Unseen cards beyond the
    // limit are not due; they're counted under "Not started".
    final reviewsDue     = cards.where((c) => c.isDue && !c.isNew).length;
    final newCount       = cards.where((c) => c.isNew && !c.suspended).length;
    final newLeft        = math.min(newCount,
        math.max(0, AppState.newCardDailyLimit - state.newCardsStartedToday));
    final dueCount       = reviewsDue + newLeft;
    final youngCount     = cards.where((c) => !c.isNew && c.learningStep == 0 && c.interval < 21).length;
    final matureCount    = cards.where((c) => !c.isNew && c.learningStep == 0 && c.interval >= 21).length;
    final suspendedCount  = cards.where((c) => c.suspended).length;
    final strugglingCount = cards.where((c) => c.lapses >= _FlashcardsPageState._preLeechThreshold && !c.suspended).length;

    final reviewed = cards.where((c) => !c.isNew).toList();
    final avgInterval = reviewed.isEmpty ? 0.0
        : reviewed.map((c) => c.interval).fold(0, (a, b) => a + b) / reviewed.length;

    // Retention from review log (last 30 days)
    final log = state.reviewLog;
    int logCorrect = 0, logTotal = 0;
    for (var i = 0; i < 30; i++) {
      final d = today.subtract(Duration(days: i));
      final key = '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
      final entry = log[key];
      if (entry != null) { logCorrect += entry[0]; logTotal += entry[1]; }
    }
    final retention = logTotal > 0 ? (logCorrect / logTotal * 100).round() : null;

    // Today's review count
    final todayKey = '${today.year}-${today.month.toString().padLeft(2,'0')}-${today.day.toString().padLeft(2,'0')}';
    final todayCount = log[todayKey]?[1] ?? 0;

    // Study streak: consecutive days (from yesterday backwards) with at least 1 review
    int streak = todayCount > 0 ? 1 : 0;
    if (streak > 0) {
      for (var i = 1; i <= 365; i++) {
        final d = today.subtract(Duration(days: i));
        final k = '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
        if ((log[k]?[1] ?? 0) > 0) streak++;
        else break;
      }
    }

    // 7-day forecast: today = all due cards (incl. overdue); future days from due field
    final forecastDays = List.generate(7, (i) => today.add(Duration(days: i)));
    final forecastCounts = {for (final d in forecastDays) d: 0};
    forecastCounts[today] = dueCount;
    for (final c in cards) {
      if (c.due != null && !c.isDue) {
        final d = DateTime.utc(c.due!.year, c.due!.month, c.due!.day);
        if (forecastCounts.containsKey(d)) forecastCounts[d] = forecastCounts[d]! + 1;
      }
    }
    // Plus each later day's share of new cards (the daily limit, until they run out).
    var newPool = newCount - newLeft;
    for (final d in forecastDays.skip(1)) {
      final n = math.min(newPool, AppState.newCardDailyLimit);
      forecastCounts[d] = forecastCounts[d]! + n;
      newPool -= n;
    }
    final maxForecast = forecastCounts.values.fold(1, math.max);

    const hdr = Txt.label;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(deckLabel, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Palette.muted)),
        const SizedBox(height: 14),

        // ── plain answer: is anything due? ───────────────────────────────────
        () {
          final tomorrow = forecastCounts[today.add(const Duration(days: 1))]!;
          final done = dueCount == 0;
          final parts = [
            if (reviewsDue > 0) '$reviewsDue review${reviewsDue == 1 ? '' : 's'}',
            if (newLeft > 0) '$newLeft new',
          ];
          final c = done ? const Color(0xFF66BB6A) : Palette.accent;
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: c.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.withValues(alpha: 0.35)),
            ),
            child: Row(children: [
              Icon(done ? Icons.check_circle_outline : Icons.style_outlined, size: 20, color: c),
              const SizedBox(width: 12),
              Expanded(child: Text(
                done
                    ? 'Nothing due. You\'re done for today'
                        '${todayCount > 0 ? ' ($todayCount reviewed)' : ''}.'
                        ' Tomorrow: $tomorrow card${tomorrow == 1 ? '' : 's'}.'
                    : '$dueCount card${dueCount == 1 ? '' : 's'} to study now: ${parts.join(' and ')}.',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              )),
            ]),
          );
        }(),
        const SizedBox(height: 14),

        // ── top stat tiles ────────────────────────────────────────────────────
        Row(children: [
          _StatTile('Due now', dueCount, dueCount > 0 ? Palette.accent : null, prominent: true),
          const SizedBox(width: 10),
          _StatTile('Not started', newCount, null),
          const SizedBox(width: 10),
          _StatTile('Young', youngCount, null),
          const SizedBox(width: 10),
          _StatTile('Mature', matureCount, null),
        ]),

        const SizedBox(height: 10),
        Row(children: [
          _StatTile('Reviewed today', todayCount > 0 ? todayCount : null, null,
              suffix: todayCount == 0 ? '—' : null),
          const SizedBox(width: 10),
          _StatTile('Retention', null, retention != null ? Palette.accent : null,
              suffix: retention != null ? '$retention%' : '—'),
          const SizedBox(width: 10),
          _StatTile('Streak', streak > 0 ? streak : null, streak > 0 ? Palette.accent : null,
              suffix: streak == 0 ? '—' : null,
              suffixLabel: streak > 0 ? (streak == 1 ? 'day' : 'days') : null),
          const SizedBox(width: 10),
          _StatTile('Suspended', suspendedCount > 0 ? suspendedCount : null, null,
              suffix: suspendedCount == 0 ? '—' : null),
          const SizedBox(width: 10),
          _StatTile('Struggling', strugglingCount > 0 ? strugglingCount : null,
              strugglingCount > 0 ? Colors.orange : null,
              suffix: strugglingCount == 0 ? '—' : null,
              suffixLabel: strugglingCount > 0 ? (strugglingCount == 1 ? 'card' : 'cards') : null),
        ]),

        const SizedBox(height: 10),
        Row(children: [
          _StatTile('Avg interval', null, null, suffix: avgInterval == 0 ? '—' : '${avgInterval.toStringAsFixed(1)}d'),
          const SizedBox(width: 10),
          Expanded(child: Container()),
          const SizedBox(width: 10),
          Expanded(child: Container()),
          const SizedBox(width: 10),
          Expanded(child: Container()),
        ]),

        const SizedBox(height: 28),

        // ── 7-day forecast ────────────────────────────────────────────────────
        const Text('NEXT 7 DAYS  ·  REVIEWS + NEW', style: hdr),
        const SizedBox(height: 10),
        for (var i = 0; i < forecastDays.length; i++) ...[
          _ForecastRow(
            label: i == 0 ? 'Today' : i == 1 ? 'Tomorrow' : _fmtDate(forecastDays[i]),
            count: forecastCounts[forecastDays[i]]!,
            fraction: forecastCounts[forecastDays[i]]! / maxForecast,
            highlight: i == 0,
          ),
          if (i < forecastDays.length - 1)
            const Divider(height: 1, color: Palette.line),
        ],

        const SizedBox(height: 28),

        // ── activity heatmap ──────────────────────────────────────────────────
        const Text('ACTIVITY', style: hdr),
        const SizedBox(height: 10),
        _ActivityHeatmap(reviewLog: state.reviewLog),
      ]),
    );
  }

  static String _fmtDate(DateTime d) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile(this.label, this.value, this.color,
      {this.suffix, this.suffixLabel, this.prominent = false});
  final String label;
  final int? value;
  final Color? color;
  final String? suffix;
  final String? suffixLabel; // small unit next to value (e.g. "days")
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final valColor = color ?? Palette.text;
    final display = suffix ?? (value != null ? '$value' : '—');
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: prominent && (value ?? 0) > 0
              ? Palette.accent.withValues(alpha: 0.08)
              : Palette.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: prominent && (value ?? 0) > 0 ? Palette.accent.withValues(alpha: 0.3) : Palette.line,
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic, children: [
            Text(display,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: valColor,
                    letterSpacing: -0.5)),
            if (suffixLabel != null) ...[
              const SizedBox(width: 4),
              Text(suffixLabel!,
                  style: const TextStyle(fontSize: 12, color: Palette.muted)),
            ],
          ]),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11, color: Palette.muted)),
        ]),
      ),
    );
  }
}

class _ForecastRow extends StatelessWidget {
  const _ForecastRow({required this.label, required this.count, required this.fraction, required this.highlight});
  final String label;
  final int count;
  final double fraction;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final labelColor = highlight ? Palette.accent : Palette.text;
    final barColor   = highlight ? Palette.accent : Palette.muted;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(children: [
        SizedBox(
          width: 110,
          child: Text(label,
              style: TextStyle(fontSize: 13,
                  color: labelColor,
                  fontWeight: highlight ? FontWeight.w600 : FontWeight.w400)),
        ),
        SizedBox(
          width: 32,
          child: Text('$count',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                  color: count > 0 ? labelColor : Palette.muted)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: count > 0
              ? FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fraction.clamp(0.02, 1.0),
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: barColor.withValues(alpha: highlight ? 0.7 : 0.35),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ]),
    );
  }
}


// ── study view ───────────────────────────────────────────────────────────────

class _StudyView extends StatefulWidget {
  const _StudyView({super.key, required this.cards, required this.state, required this.onDone,
      required this.onMore, this.cramMode = false, this.extraMode = false});
  final List<Flashcard> cards;
  final AppState state;
  final VoidCallback onDone;
  final VoidCallback onMore;
  final bool cramMode;
  final bool extraMode;

  /// Size of a "Study more" session.
  static const int extraNew = 10;
  static const int extraAhead = 20;

  @override
  State<_StudyView> createState() => _StudyViewState();
}

class _StudyViewState extends State<_StudyView> {
  int _idx = 0;
  bool _flipped = false;
  final _counts = [0, 0, 0, 0];
  late final List<Flashcard> _queue;
  late final FocusNode _focus;
  late final DateTime _sessionStart;
  bool _sessionSaved = false;
  // undo stack: snapshot of card state + session state before each rating
  final _undo = <({int idx, List<int> counts, String cardId, Map<String, dynamic> snap, bool reinserted})>[];

  @override
  void initState() {
    super.initState();
    digitKeysClaimed.value++; // 1-4 rate the card here, not switch pages
    _focus = FocusNode();
    _sessionStart = DateTime.now();
    _buildQueue();
  }

  void _buildQueue() {
    if (widget.cramMode) {
      _queue = List.of(widget.cards)..shuffle();
      return;
    }
    if (widget.extraMode) {
      final usable = widget.cards.where((c) => !c.suspended).toList();
      // Due/learning cards first, if any appeared since the last session.
      final dueNow = usable.where((c) => c.isDue && !c.isNew).toList();
      // Then extra new cards beyond the daily limit; with none left, review ahead
      // the cards that come due soonest.
      final newAvail = usable.where((c) => c.isNew).toList()..shuffle();
      final extra = newAvail.isNotEmpty
          ? newAvail.take(_StudyView.extraNew).toList()
          : (usable.where((c) => !c.isNew && !c.isDue).toList()
                ..sort((a, b) => a.due!.compareTo(b.due!)))
              .take(_StudyView.extraAhead)
              .toList();
      _queue = [...dueNow, ...extra];
      return;
    }
    final cards = widget.cards;
    // 1. Due review cards (overdue first)
    final reviews = cards.where((c) => !c.isNew && c.learningStep == 0).toList()
        ..sort((a, b) => a.due!.compareTo(b.due!));
    // 2. Cards currently in learning
    final learning = cards.where((c) => c.learningStep > 0).toList();
    // 3. New cards, limited by daily cap
    final newAvail = cards.where((c) => c.isNew).toList()..shuffle();
    final todayStarted = widget.state.newCardsStartedToday;
    final newAllowed = math.max(0, AppState.newCardDailyLimit - todayStarted);
    final newCards = newAvail.take(newAllowed).toList();
    _queue = [...reviews, ...learning, ...newCards];
  }

  @override
  void dispose() {
    digitKeysClaimed.value--;
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      // Space turns the card over, and back again.
      if (_idx < _queue.length) setState(() => _flipped = !_flipped);
      return KeyEventResult.handled;
    }
    if (_flipped && _idx < _queue.length) {
      if (key == LogicalKeyboardKey.digit1) { _rate(0); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.digit2) { _rate(1); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.digit3) { _rate(2); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.digit4) { _rate(3); return KeyEventResult.handled; }
    }
    if (key == LogicalKeyboardKey.keyZ &&
        (HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed)) {
      _undoLast();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyE) {
      _editCurrentCard();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB) {
      _buryCurrentCard();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _undoLast() async {
    if (_undo.isEmpty) return;
    final prev = _undo.removeLast();
    // Remove any reinserted copy (search backwards from current idx)
    if (prev.reinserted) {
      for (var i = _queue.length - 1; i > prev.idx; i--) {
        if (_queue[i].id == prev.cardId) { _queue.removeAt(i); break; }
      }
    }
    // If card was removed (bury/leech), put it back at prev.idx
    if (prev.idx >= _queue.length || _queue[prev.idx].id != prev.cardId) {
      final card = widget.state.ankiCards.firstWhere(
          (c) => c.id == prev.cardId, orElse: () => _queue.isNotEmpty ? _queue.first : throw StateError('card gone'));
      _queue.insert(prev.idx.clamp(0, _queue.length), card);
    }
    // Restore card state to the snapshot
    final card = _queue[prev.idx];
    await widget.state.restoreCard(card, prev.snap);
    setState(() {
      _idx = prev.idx;
      _flipped = false;
      for (var i = 0; i < 4; i++) _counts[i] = prev.counts[i];
    });
  }

  String _intervalLabel(Flashcard card, int rating) {
    final days = card.previewInterval(rating);
    if (days == 0) return 'again'; // stays in session
    if (days == 1) return '1d';
    if (days < 7) return '${days}d';
    if (days < 30) return '${(days / 7).round()}w';
    return '${(days / 30).round()}mo';
  }

  @override
  Widget build(BuildContext context) {
    if (_idx >= _queue.length) {
      final total = _counts.fold(0, (a, b) => a + b);
      final elapsed = DateTime.now().difference(_sessionStart);
      final mins = elapsed.inMinutes;
      final secs = elapsed.inSeconds % 60;
      final timeLabel = mins > 0 ? '${mins}m ${secs}s' : '${secs}s';
      if (!_sessionSaved && mins > 0) {
        _sessionSaved = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.state.addStudySession(_sessionStart, mins);
        });
      }
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.auto_awesome, color: Palette.accent, size: 40),
          const SizedBox(height: 16),
          Text('Session done! $total cards reviewed.',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Time: $timeLabel', style: const TextStyle(fontSize: 13, color: Palette.muted)),
          const SizedBox(height: 20),
          _SessionStatsRow(counts: _counts),
          const SizedBox(height: 28),
          Row(mainAxisSize: MainAxisSize.min, children: [
            OutlinedButton(onPressed: widget.onDone, child: const Text('Back to deck')),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: widget.onMore,
              style: FilledButton.styleFrom(backgroundColor: Palette.accent, foregroundColor: Palette.bg),
              child: const Text('Study more'),
            ),
          ]),
        ]),
      );
    }

    final card = _queue[_idx];
    final remaining = _queue.length - _idx;

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Column(children: [
      LinearProgressIndicator(
        value: _idx / _queue.length,
        backgroundColor: Palette.line,
        valueColor: const AlwaysStoppedAnimation<Color>(Palette.accent),
        minHeight: 2,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
        child: Row(children: [
          Text('$remaining left', style: const TextStyle(fontSize: 12, color: Palette.muted)),
          const SizedBox(width: 12),
          if (_idx > 0) _MiniStats(counts: _counts),
          const Spacer(),
          if (_idx < _queue.length) ...[
            // Source note badge
            () {
              final noteTag = card.tags
                  .where((t) => t.startsWith('note:'))
                  .map((t) => t.substring(5))
                  .firstOrNull;
              if (noteTag == null) return const SizedBox.shrink();
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  color: Palette.line,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(noteTag,
                    style: const TextStyle(fontSize: 10, color: Palette.muted)),
              );
            }(),
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 16, color: Palette.muted),
              padding: EdgeInsets.zero, constraints: const BoxConstraints(),
              tooltip: 'Edit card (E)',
              onPressed: _editCurrentCard,
            ),
            const SizedBox(width: 10),
            IconButton(
              icon: const Icon(Icons.alarm_off_outlined, size: 16, color: Palette.muted),
              padding: EdgeInsets.zero, constraints: const BoxConstraints(),
              tooltip: 'Bury until tomorrow (B)',
              onPressed: _buryCurrentCard,
            ),
            const SizedBox(width: 12),
          ],
          if (_idx < _queue.length && card.deck.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: Palette.line,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(card.deck.split('::').last,
                  style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ),
          TextButton(onPressed: widget.onDone, child: const Text('End session', style: TextStyle(fontSize: 12))),
        ]),
      ),
      Expanded(
        child: Center(
          child: GestureDetector(
            onTap: () => setState(() => _flipped = true),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _flipped
                  ? _CardFace(key: const ValueKey('back'), text: card.back, label: 'Answer',
                      example: card.example, color: Palette.accent.withValues(alpha: 0.08))
                  : _CardFace(key: const ValueKey('front'), text: card.front, label: 'Space / tap to reveal'),
            ),
          ),
        ),
      ),
      AnimatedOpacity(
        opacity: _flipped ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        child: IgnorePointer(
          ignoring: !_flipped,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            child: Row(children: [
              _RatingBtn('Again', '1d',                               Colors.redAccent,          () => _rate(0), keyHint: '1'),
              const SizedBox(width: 10),
              _RatingBtn('Hard',  _intervalLabel(card, 1),            Colors.orange,             () => _rate(1), keyHint: '2'),
              const SizedBox(width: 10),
              _RatingBtn('Good',  _intervalLabel(card, 2),            Palette.accent,            () => _rate(2), keyHint: '3'),
              const SizedBox(width: 10),
              _RatingBtn('Easy',  _intervalLabel(card, 3),            const Color(0xFF72B584),   () => _rate(3), keyHint: '4'),
            ]),
          ),
        ),
      ),
    ]));
  }

  Future<void> _rate(int rating) async {
    final card = _queue[_idx];
    final snap = card.toJson();
    final countsBefore = List.of(_counts);
    final wasSuspended = card.suspended;
    _counts[rating]++;
    await widget.state.reviewCard(card, rating);

    // Leech detection
    final becameLeech = !wasSuspended && card.suspended;
    if (becameLeech) {
      final front = card.front.length > 50 ? '${card.front.substring(0, 50)}…' : card.front;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Leech: "$front" suspended (${card.lapses} lapses)'),
          backgroundColor: Colors.orange.shade800,
          duration: const Duration(seconds: 4),
        ));
      }
      _undo.add((idx: _idx, counts: countsBefore, cardId: card.id, snap: snap, reinserted: false));
      if (_undo.length > 20) _undo.removeAt(0);
      setState(() { _idx++; _flipped = false; });
      return;
    }

    // After reviewCard, card.learningStep reflects the new state
    final reinserted = card.learningStep > 0;
    if (reinserted) {
      // Step 1 → short gap (5 cards); step 2 → near end of queue
      final remaining = _queue.length - _idx - 1;
      final gap = card.learningStep == 1
          ? math.min(5, remaining)
          : remaining;
      _queue.insert(math.min(_idx + 1 + gap, _queue.length), card);
    }
    _undo.add((idx: _idx, counts: countsBefore, cardId: card.id, snap: snap, reinserted: reinserted));
    if (_undo.length > 20) _undo.removeAt(0);
    setState(() { _idx++; _flipped = false; });
  }

  Future<void> _editCurrentCard() async {
    if (_idx >= _queue.length) return;
    final card = _queue[_idx];
    await openCardDialog(context, widget.state, decks: widget.state.flashcardDecks, card: card);
    if (mounted) setState(() {});
  }

  Future<void> _buryCurrentCard() async {
    if (_idx >= _queue.length) return;
    final card = _queue[_idx];
    final snap = card.toJson();
    final countsBefore = List.of(_counts);
    _queue.removeAt(_idx);
    await widget.state.buryCard(card);
    _undo.add((idx: _idx, counts: countsBefore, cardId: card.id, snap: snap, reinserted: false));
    if (_undo.length > 20) _undo.removeAt(0);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Card buried until tomorrow.'),
        duration: Duration(seconds: 2),
      ));
      setState(() { _flipped = false; });
    }
  }
}

class _SessionStatsRow extends StatelessWidget {
  const _SessionStatsRow({required this.counts});
  final List<int> counts;

  @override
  Widget build(BuildContext context) {
    final labels = ['Again', 'Hard', 'Good', 'Easy'];
    final colors = [Colors.redAccent, Colors.orange, Palette.accent, const Color(0xFF72B584)];
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 4; i++) ...[
        if (i > 0) const SizedBox(width: 24),
        Column(children: [
          Text('${counts[i]}', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: colors[i])),
          const SizedBox(height: 2),
          Text(labels[i], style: const TextStyle(fontSize: 11, color: Palette.muted)),
        ]),
      ],
    ]);
  }
}

class _MiniStats extends StatelessWidget {
  const _MiniStats({required this.counts});
  final List<int> counts;

  @override
  Widget build(BuildContext context) {
    final colors = [Colors.redAccent, Colors.orange, Palette.accent, const Color(0xFF72B584)];
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 4; i++)
        if (counts[i] > 0) ...[
          Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: colors[i].withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('${counts[i]}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colors[i])),
          ),
        ],
    ]);
  }
}

class _CardFace extends StatelessWidget {
  const _CardFace({super.key, required this.text, required this.label, this.example = '', this.color});
  final String text;
  final String label;
  final String example;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 500,
      constraints: const BoxConstraints(minHeight: 200),
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: color ?? Palette.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Palette.line),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(label.toUpperCase(),
            style: Txt.label),
        const SizedBox(height: 20),
        _RichCardText(text: text),
        if (example.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('E.g. $example', textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: Palette.muted, height: 1.4)),
        ],
      ]),
    );
  }
}

class _RatingBtn extends StatelessWidget {
  const _RatingBtn(this.label, this.interval, this.color, this.onTap, {this.keyHint = ''});
  final String label;
  final String interval;
  final Color color;
  final VoidCallback onTap;
  final String keyHint;

  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (keyHint.isNotEmpty) ...[
                Container(
                  width: 16, height: 16,
                  margin: const EdgeInsets.only(right: 5),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Center(child: Text(keyHint,
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: color))),
                ),
              ],
              Text(label, textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
            ]),
            const SizedBox(height: 2),
            Text(interval, textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10, color: color.withValues(alpha: 0.7))),
          ]),
        ),
      ),
    ),
  );
}

// ── browse view ──────────────────────────────────────────────────────────────

/// Questions saved while reading whose answers aren't written yet: a table;
/// click one to write its answer (it then becomes a card).
class _ToWriteView extends StatelessWidget {
  const _ToWriteView({required this.state, required this.decks, required this.deck, required this.onChanged});
  final AppState state;
  final String? deck;
  final List<String> decks;
  final VoidCallback onChanged;

  static const _dim = TextStyle(fontSize: 12, color: Palette.muted);

  @override
  Widget build(BuildContext context) {
    final list = [...state.cardsToWrite.where((q) => deck == null || q.deck == deck)]
      ..sort((a, b) => a.created.compareTo(b.created));
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), children: [
      GlowPanel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 12, 8),
            child: Row(children: [
              Expanded(flex: 5, child: Text('QUESTION', style: Txt.label)),
              Expanded(flex: 3, child: Text('PAPER', style: Txt.label)),
              Expanded(flex: 2, child: Text('FIELD', style: Txt.label)),
              SizedBox(width: 40),
            ]),
          ),
          for (final c in list) ...[
            const Divider(height: 1, color: Palette.line),
            HoverBuilder(builder: (context, hover) => InkWell(
              onTap: () async {
                await openCardDialog(context, state, decks: decks, toWrite: c);
                onChanged();
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 12, 10),
                child: Row(children: [
                  Expanded(flex: 5, child: Text(c.front, style: const TextStyle(fontSize: 13))),
                  Expanded(flex: 3, child: Text(c.paper, style: _dim, overflow: TextOverflow.ellipsis)),
                  Expanded(flex: 2, child: Text(c.tags.join(', '), style: _dim)),
                  SizedBox(
                    width: 40,
                    child: hover
                        ? IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.close, size: 16, color: Palette.muted),
                            onPressed: () async { await state.deleteCardToWrite(c.id); onChanged(); },
                          )
                        : null,
                  ),
                ]),
              ),
            )),
          ],
        ]),
      ),
    ]);
  }
}

class _BrowseView extends StatelessWidget {
  const _BrowseView({
    required this.cards,
    required this.decks,
    required this.search,
    required this.searchCtrl,
    required this.onSearch,
    required this.onEdit,
    required this.onDelete,
    required this.onSuspend,
  });
  final List<Flashcard> cards;
  final List<String> decks;
  final String search;
  final TextEditingController searchCtrl;
  final ValueChanged<String> onSearch;
  final void Function(Flashcard) onEdit;
  final Future<void> Function(Flashcard) onDelete;
  final Future<void> Function(Flashcard) onSuspend;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
        child: TextField(
          cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
          controller: searchCtrl,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Search cards…',
            prefixIcon: const Icon(Icons.search, size: 16, color: Palette.muted),
            suffixIcon: search.isNotEmpty
                ? IconButton(icon: const Icon(Icons.close, size: 14), color: Palette.muted,
                    padding: EdgeInsets.zero, onPressed: () { searchCtrl.clear(); onSearch(''); })
                : null,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 9),
            filled: true, fillColor: Palette.panel,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.line)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.accent)),
          ),
          onChanged: onSearch,
        ),
      ),
      if (cards.isEmpty)
        const Expanded(child: Center(child: Text('No cards.',
            style: TextStyle(color: Palette.muted, fontSize: 13))))
      else
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
            itemCount: cards.length,
            separatorBuilder: (_, __) => const Divider(height: 1, color: Palette.line),
            itemBuilder: (_, i) => _BrowseRow(
              card: cards[i],
              onEdit: () => onEdit(cards[i]),
              onDelete: () => onDelete(cards[i]),
              onSuspend: () => onSuspend(cards[i]),
            ),
          ),
        ),
    ]);
  }
}

class _BrowseRow extends StatefulWidget {
  const _BrowseRow({required this.card, required this.onEdit, required this.onDelete, required this.onSuspend});
  final Flashcard card;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onSuspend;

  @override
  State<_BrowseRow> createState() => _BrowseRowState();
}

class _BrowseRowState extends State<_BrowseRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final due = card.due;
    String dueLabel;
    Color dueColor;
    if (card.suspended) {
      dueLabel = 'Suspended';
      dueColor = Colors.redAccent;
    } else if (card.isNew) {
      dueLabel = 'New';
      dueColor = Palette.muted;
    } else if (card.isDue) {
      dueLabel = 'Due';
      dueColor = Palette.accent;
    } else {
      final days = due!.difference(DateTime.now().toUtc()).inDays + 1;
      dueLabel = card.buriedUntil != null ? 'Buried' : 'In ${days}d';
      dueColor = Palette.muted;
    }

    return HoverBuilder(builder: (context, hover) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              WordText(card.front,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: card.suspended ? Palette.muted : Palette.text,
                  ),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              WordText(card.back, style: const TextStyle(fontSize: 11, color: Palette.muted),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 12),
          if (card.deck.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(card.deck, style: const TextStyle(fontSize: 10, color: Palette.muted)),
            ),
          if (!card.suspended && card.lapses >= _FlashcardsPageState._preLeechThreshold)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('${card.lapses} lapses',
                    style: const TextStyle(fontSize: 10, color: Colors.orange, fontWeight: FontWeight.w600)),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: dueColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(dueLabel, style: TextStyle(fontSize: 10, color: dueColor, fontWeight: FontWeight.w600)),
          ),
          // Actions show on hover (a suspended card keeps its marker), so the list stays quiet.
          SizedBox(width: 108, child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (hover || card.suspended) IconButton(
            icon: Icon(card.suspended ? Icons.visibility_off : Icons.visibility_outlined, size: 15),
            color: card.suspended ? Colors.redAccent : Palette.muted,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            tooltip: card.suspended ? 'Unsuspend' : 'Suspend',
            onPressed: widget.onSuspend,
          ),
          if (hover) ...[
          const SizedBox(width: 10),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 15),
            color: Palette.muted,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            tooltip: 'Edit',
            onPressed: widget.onEdit,
          ),
          const SizedBox(width: 10),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 15),
            color: Palette.muted,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            tooltip: 'Delete',
            onPressed: widget.onDelete,
          ),
          ],
          if (hover || _expanded) ...[
          const SizedBox(width: 10),
          IconButton(
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 15),
            color: Palette.muted,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            tooltip: _expanded ? 'Less' : 'Details',
            onPressed: () => setState(() => _expanded = !_expanded),
          ),
          ],
          ])),
        ]),
      ),
      if (_expanded)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Row(children: [
            Text(
              '${card.reviews} reviews · ${card.lapses} lapses · ease ${card.easeFactor.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 11, color: Palette.muted),
            ),
            const SizedBox(width: 12),
            for (final h in card.reviewHistory) ...[
              _RatingDot(rating: (h['r'] as num).toInt()),
              const SizedBox(width: 3),
            ],
          ]),
        ),
    ]));
  }
}

// ── small helpers ─────────────────────────────────────────────────────────────

/// A row in the Cards sidebar: icon and label, highlighted on hover or when selected.
class _SideAction extends StatelessWidget {
  const _SideAction({required this.icon, required this.label, required this.onTap, this.selected = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = onTap == null ? Palette.muted.withValues(alpha: 0.5) : selected ? Palette.accent : Palette.text;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: selected
            ? BoxDecoration(color: Palette.accent.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(8))
            : null,
        child: Row(children: [
          Icon(icon, size: 16, color: selected ? Palette.accent : Palette.muted),
          const SizedBox(width: 10),
          Text(label, style: TextStyle(fontSize: 13, color: c)),
        ]),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow(this.label, this.value, this.color);
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(children: [
    Text(label, style: const TextStyle(fontSize: 12, color: Palette.muted)),
    const Spacer(),
    Text('$value', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
  ]);
}

// ── card create/edit dialog ───────────────────────────────────────────────────

/// The New card dialog, usable from outside the Cards tab (e.g. the Notes
/// ribbon). Returns the deck the card went into, or null if cancelled.
/// [frontCursor]: where the cursor starts in the question (default: the end).
/// [source]: shown above the fields, not saved on the card.
Future<String?> showNewCardDialog(BuildContext context, AppState state,
    {String front = '', String back = '', int? frontCursor, Widget? source, String deck = ''}) async {
  final decks = [...state.allDecks, if (deck.isNotEmpty && !state.allDecks.contains(deck)) deck];
  final r = await openCardDialog(context, state, decks: decks, deck: deck, front: front, back: back,
      frontCursor: frontCursor, source: source);
  return r?.deck;
}

typedef CardForm = ({String front, String back, String example, List<String> tags, String deck, String paper});

/// New card, edit [card], or write the answer to [toWrite]. An empty answer on a
/// new card keeps it as a question to write (never studied until answered).
Future<CardForm?> openCardDialog(BuildContext context, AppState state,
    {required List<String> decks, Flashcard? card, CardToWrite? toWrite, String deck = '', String front = '',
    String back = '', int? frontCursor, Widget? source}) async {
  final r = await showDialog<CardForm>(
    context: context,
    builder: (_) => _CardDialog(state: state, card: card, toWrite: toWrite, decks: decks,
        defaultDeck: card?.deck ?? toWrite?.deck ?? deck, initialFront: toWrite?.front ?? front,
        initialBack: back, frontCursor: frontCursor, source: source),
  );
  if (r == null) return null;
  if (card != null) {
    await state.updateFlashcard(card, r.front, r.back, r.tags, deck: r.deck, paper: r.paper, example: r.example);
  } else if (r.back.isEmpty) {
    await state.saveCardToWrite(id: toWrite?.id, front: r.front, deck: r.deck, tags: r.tags, paper: r.paper);
  } else if (toWrite != null) {
    await state.answerCardToWrite(toWrite.id, front: r.front, back: r.back, example: r.example, deck: r.deck,
        tags: r.tags, paper: r.paper);
  } else {
    await state.addFlashcard(r.front, r.back, r.tags, deck: r.deck, paper: r.paper, example: r.example);
  }
  if (r.deck.isNotEmpty) await state.createDeck(r.deck);
  return r;
}

class _CardDialog extends StatefulWidget {
  const _CardDialog({required this.state, this.card, this.toWrite, required this.decks, this.defaultDeck = '',
      this.initialFront = '', this.initialBack = '', this.frontCursor, this.source});
  final AppState state;
  final String initialBack;
  final int? frontCursor;
  final Widget? source;
  final Flashcard? card;
  final CardToWrite? toWrite;
  final List<String> decks;
  final String defaultDeck;
  final String initialFront;

  @override
  State<_CardDialog> createState() => _CardDialogState();
}

class _CardDialogState extends State<_CardDialog> {
  late final TextEditingController _frontCtrl;
  late final TextEditingController _backCtrl;
  late final TextEditingController _exampleCtrl;
  late final TextEditingController _paperCtrl;
  final _newTagCtrl = TextEditingController();
  late String _deck;
  late List<String> _tags;

  @override
  void initState() {
    super.initState();
    final c = widget.card;
    _frontCtrl = TextEditingController(text: c?.front ?? widget.initialFront);
    _backCtrl = TextEditingController(text: c?.back ?? widget.initialBack);
    _exampleCtrl = TextEditingController(text: c?.example ?? '');
    _paperCtrl = TextEditingController(text: c?.paper ?? widget.toWrite?.paper ?? '');
    _tags = [...(c?.tags ?? widget.toWrite?.tags ?? const <String>[])];
    final at = widget.frontCursor;
    if (at != null && c == null) {
      _frontCtrl.selection = TextSelection.collapsed(offset: at.clamp(0, _frontCtrl.text.length));
    }
    _deck = widget.defaultDeck;
    _backCtrl.addListener(() => setState(() {}));
    _paperCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_frontCtrl, _backCtrl, _exampleCtrl, _paperCtrl, _newTagCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _canBeQuestion => widget.card == null;

  void _submit() {
    final front = _frontCtrl.text.trim();
    final back = _backCtrl.text.trim();
    if (front.isEmpty || (back.isEmpty && !_canBeQuestion)) return;
    Navigator.pop<CardForm>(context, (front: front, back: back, example: _exampleCtrl.text.trim(), tags: _tags,
        deck: _deck, paper: _paperCtrl.text.trim()));
  }

  void _addTag() {
    final t = _newTagCtrl.text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-');
    if (t.isNotEmpty && !_tags.contains(t)) setState(() => _tags.add(t));
    _newTagCtrl.clear();
  }

  Widget _field(TextEditingController c, String label, {int maxLines = 1, bool autofocus = false}) => EnterField(
        controller: c,
        autofocus: autofocus,
        maxLines: maxLines,
        decoration: InputDecoration(labelText: label),
        onEnter: () => FocusScope.of(context).nextFocus(),
      );

  @override
  Widget build(BuildContext context) {
    final all = {...widget.state.cardTags, ..._tags}.toList();
    final paper = _paperCtrl.text.trim();
    final fromPaper = widget.state.cardsFromPaper(paper, exceptId: widget.card?.id ?? widget.toWrite?.id);
    final question = _canBeQuestion && _backCtrl.text.trim().isEmpty;
    return AlertDialog(
      title: Text(widget.card != null ? 'Edit card' : widget.toWrite != null ? 'Write the answer' : 'New card'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.source != null) ...[widget.source!, const SizedBox(height: 14)],
            _field(_frontCtrl, 'Question', autofocus: widget.toWrite == null),
            const SizedBox(height: 12),
            EnterField(
              controller: _backCtrl,
              autofocus: widget.toWrite != null,
              maxLines: 6,
              decoration: const InputDecoration(labelText: 'Answer'),
              onEnter: () => FocusScope.of(context).nextFocus(),
            ),
            const SizedBox(height: 12),
            _field(_exampleCtrl, 'Example', maxLines: 2),
            if (widget.decks.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: widget.decks.contains(_deck) ? _deck : '',
                decoration: const InputDecoration(labelText: 'Deck', isDense: true),
                items: [
                  const DropdownMenuItem(value: '', child: Text('— No deck —')),
                  for (final d in widget.decks)
                    DropdownMenuItem(value: d, child: Text(d)),
                ],
                onChanged: (v) => setState(() => _deck = v ?? ''),
              ),
            ],
            const SizedBox(height: 14),
            Text('FIELD', style: Txt.label),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final t in all)
                FilterChip(
                  label: Text(t, style: const TextStyle(fontSize: 12)),
                  selected: _tags.contains(t),
                  visualDensity: VisualDensity.compact,
                  onSelected: (on) => setState(() => on ? _tags.add(t) : _tags.remove(t)),
                ),
              SizedBox(
                width: 130,
                child: TextField(
                  controller: _newTagCtrl,
                  cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(labelText: 'New field', isDense: true),
                  onSubmitted: (_) => _addTag(),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            Autocomplete<String>(
              initialValue: TextEditingValue(text: _paperCtrl.text),
              optionsBuilder: (v) => widget.state.cardPapers
                  .where((p) => v.text.isNotEmpty && p.toLowerCase().contains(v.text.toLowerCase()) && p != v.text),
              onSelected: (p) => _paperCtrl.text = p,
              fieldViewBuilder: (context, ctrl, focus, onSubmit) {
                ctrl.addListener(() { if (_paperCtrl.text != ctrl.text) _paperCtrl.text = ctrl.text; });
                return TextField(
                  controller: ctrl,
                  focusNode: focus,
                  cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                  decoration: const InputDecoration(labelText: 'Paper'),
                  onSubmitted: (_) => onSubmit(),
                );
              },
            ),
            if (paper.isNotEmpty) ...[
              const SizedBox(height: 6),
              // Counting this one: the 6th from a paper shows in the warning colour.
              Text('${fromPaper + 1} of $cardsPerPaper from this paper',
                  style: TextStyle(fontSize: 12, color: fromPaper + 1 > cardsPerPaper ? Palette.warn : Palette.muted)),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: _submit,
            child: Text(question ? 'Save question' : widget.card == null ? 'Add' : 'Save')),
      ],
    );
  }
}

// ── reusable name dialog ──────────────────────────────────────────────────────

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.hint, this.initial = '', this.confirmLabel = 'OK'});
  final String title;
  final String hint;
  final String initial;
  final String confirmLabel;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 360,
      child: TextField(
        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: Text(widget.confirmLabel)),
    ],
  );
}

// ── activity heatmap ──────────────────────────────────────────────────────────

class _ActivityHeatmap extends StatelessWidget {
  const _ActivityHeatmap({required this.reviewLog});
  final Map<String, List<int>> reviewLog;

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);

    // Start on the Monday that is at least 51 full weeks before today
    var startDate = today.subtract(const Duration(days: 51 * 7));
    startDate = startDate.subtract(Duration(days: startDate.weekday - 1));

    int maxR = 1;
    for (final e in reviewLog.values) {
      if (e[1] > maxR) maxR = e[1];
    }

    final weeks = <List<DateTime?>>[];
    var d = startDate;
    while (!d.isAfter(today)) {
      final week = <DateTime?>[];
      for (var i = 0; i < 7; i++) {
        final day = d.add(Duration(days: i));
        week.add(day.isAfter(today) ? null : day);
      }
      weeks.add(week);
      d = d.add(const Duration(days: 7));
    }

    const dayLabels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Column(children: [
          for (final l in dayLabels)
            SizedBox(height: 12,
                child: Text(l, style: const TextStyle(fontSize: 8, color: Palette.muted))),
        ]),
        const SizedBox(width: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final week in weeks)
                Column(children: [
                  for (final day in week)
                    _HeatCell(
                      day: day,
                      reviews: day == null ? 0 : (reviewLog[_dateKey(day)]?[1] ?? 0),
                      maxReviews: maxR,
                    ),
                ]),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeatCell extends StatelessWidget {
  const _HeatCell({required this.day, required this.reviews, required this.maxReviews});
  final DateTime? day;
  final int reviews;
  final int maxReviews;

  @override
  Widget build(BuildContext context) {
    final alpha = (day == null || reviews == 0)
        ? 0.0
        : math.min(1.0, 0.15 + 0.85 * reviews / maxReviews);
    return Tooltip(
      message: day == null ? '' : '${_fmt(day!)} · $reviews reviews',
      child: Container(
        width: 11, height: 11,
        margin: const EdgeInsets.only(right: 1, bottom: 1),
        decoration: BoxDecoration(
          color: alpha == 0 ? Palette.panel : Palette.accent.withValues(alpha: alpha),
          borderRadius: BorderRadius.circular(2),
          border: Border.all(color: Palette.line, width: 0.5),
        ),
      ),
    );
  }

  static String _fmt(DateTime d) {
    const m = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${m[d.month - 1]} ${d.day}';
  }
}

class _RatingDot extends StatelessWidget {
  const _RatingDot({required this.rating});
  final int rating;

  @override
  Widget build(BuildContext context) {
    const colors = [Colors.redAccent, Colors.orange, Palette.accent, const Color(0xFF72B584)];
    return Container(
      width: 8, height: 8,
      decoration: BoxDecoration(
        color: colors[rating.clamp(0, 3)].withValues(alpha: 0.7),
        shape: BoxShape.circle,
      ),
    );
  }
}

// Renders card text with inline **bold**, *italic*, `code` markdown.
class _RichCardText extends StatelessWidget {
  const _RichCardText({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final parts = splitCodeBlocks(text);
    if (parts.length == 1 && !parts.first.code) return _inline(parts.first.text);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (final (i, p) in parts.indexed) ...[
        if (i > 0) const SizedBox(height: 12),
        p.code ? _codeBlock(p.text) : _inline(p.text),
      ],
    ]);
  }

  static Widget _codeBlock(String code) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Palette.bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Palette.line),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Text(code,
              style: const TextStyle(fontFamily: 'Menlo', fontFamilyFallback: ['monospace'],
                  fontSize: 14, height: 1.45, color: Palette.text)),
        ),
      );

  Widget _inline(String text) {
    const base = TextStyle(fontSize: 20, height: 1.5);
    final spans = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*|`(.+?)`');
    int pos = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > pos) spans.add(TextSpan(text: text.substring(pos, m.start)));
      if (m.group(1) != null) {
        spans.add(TextSpan(text: m.group(1),
            style: base.copyWith(fontWeight: FontWeight.bold)));
      } else if (m.group(2) != null) {
        spans.add(TextSpan(text: m.group(2),
            style: base.copyWith(fontStyle: FontStyle.italic)));
      } else {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: Palette.line,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(m.group(3)!,
                style: base.copyWith(fontSize: 18, fontFamily: 'monospace')),
          ),
        ));
      }
      pos = m.end;
    }
    if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
    return RichText(
      text: TextSpan(style: base.copyWith(color: Palette.text, fontFamily: Typing.fontFamily), children: spans),
      textAlign: TextAlign.center,
    );
  }
}
