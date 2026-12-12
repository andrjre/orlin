import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/flags.dart';
import '../core/notes.dart';
import 'flashcards_page.dart' show showNewCardDialog;
import 'theme.dart';

/// Drag data for a flag: an existing flag's id, or null for a new one.
class FlagDrag {
  const FlagDrag(this.id);
  final String? id;
}

Color flagColor(FlagType t) => Color(t.argb);

/// The small flag drawn on a note. Its pole foot is the flag's point.
class FlagMark extends StatelessWidget {
  const FlagMark({super.key, required this.flag, this.onTap, this.onMenu, this.active = false});
  final PlacedFlag flag;
  /// The flag being gone through: drawn with a soft ring.
  final bool active;
  final VoidCallback? onTap;
  final void Function(Offset global)? onMenu;

  static const size = 16.0;
  // Where the pole's foot sits inside the icon (Icons.flag).
  static const tipX = 4.0;
  static const tipY = 15.0;

  static Widget icon(FlagType t, {double size = size}) => Icon(Icons.flag, size: size, color: flagColor(t),
      shadows: const [Shadow(color: Colors.black87, blurRadius: 3)]);

  @override
  Widget build(BuildContext context) {
    final tip = flag.comment.isEmpty ? flag.type.label : '${flag.type.label} · ${flag.comment}';
    return Draggable<FlagDrag>(
      data: FlagDrag(flag.id),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Transform.translate(offset: const Offset(-tipX, -tipY), child: icon(flag.type)),
      childWhenDragging: Opacity(opacity: 0.25, child: icon(flag.type)),
      child: Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 250),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            onSecondaryTapDown: (d) => onMenu?.call(d.globalPosition),
            child: active
                ? DecoratedBox(
                    decoration: BoxDecoration(boxShadow: [
                      BoxShadow(color: flagColor(flag.type).withValues(alpha: 0.55), blurRadius: 10, spreadRadius: 2),
                    ], shape: BoxShape.circle),
                    child: icon(flag.type),
                  )
                : icon(flag.type),
          ),
        ),
      ),
    );
  }
}

/// The toolbar's flag: click for a flag at the cursor, or drag it onto the note.
class NewFlagButton extends StatelessWidget {
  const NewFlagButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Draggable<FlagDrag>(
        data: const FlagDrag(null),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Transform.translate(
            offset: const Offset(-FlagMark.tipX, -FlagMark.tipY), child: FlagMark.icon(FlagType.general)),
        child: HoverBuilder(
          builder: (_, hover) => Tooltip(
            message: 'Flag (⌘⇧L)',
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: GestureDetector(
                onTap: onTap,
                child: Container(
                  width: 28,
                  height: 26,
                  decoration: BoxDecoration(
                    color: hover ? Palette.panelHi : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Icon(Icons.flag_outlined, size: 15, color: hover ? Palette.text : Palette.muted),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Type and comment for a flag. Keys 1-5 pick the type, Enter saves.
/// Returns false if the flag was removed, null if cancelled.
Future<bool?> showFlagEditor(BuildContext context, AppState state, PlacedFlag f) =>
    showDialog<bool>(context: context, builder: (_) => _FlagEditor(state: state, flag: f));

class _FlagEditor extends StatefulWidget {
  const _FlagEditor({required this.state, required this.flag});
  final AppState state;
  final PlacedFlag flag;

  @override
  State<_FlagEditor> createState() => _FlagEditorState();
}

class _FlagEditorState extends State<_FlagEditor> {
  late FlagType _type = widget.flag.type;
  late final _ctrl = TextEditingController(text: widget.flag.comment);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    widget.state.updateNoteFlag(widget.flag, type: _type, comment: _ctrl.text);
    Navigator.pop(context, true);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final i = k.keyId - LogicalKeyboardKey.digit1.keyId;
    if (i >= 0 && i < FlagType.values.length) {
      setState(() => _type = FlagType.values[i]);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _save();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: _key, // digits typed in the comment box stay in the box
        child: AlertDialog(
          title: Row(children: [
            FlagMark.icon(_type, size: 18),
            const SizedBox(width: 8),
            const Text('Flag'),
          ]),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (var i = 0; i < FlagType.values.length; i++)
                  _TypeChip(
                    type: FlagType.values[i],
                    number: i + 1,
                    selected: _type == FlagType.values[i],
                    onTap: () => setState(() => _type = FlagType.values[i]),
                  ),
              ]),
              const SizedBox(height: 10),
              Text(_type.meaning, style: const TextStyle(fontSize: 12, color: Palette.muted)),
              const SizedBox(height: 14),
              Text('Comment', style: Txt.label),
              const SizedBox(height: 6),
              TextField(
                cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                controller: _ctrl,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(isDense: true),
                onSubmitted: (_) => _save(),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () {
                widget.state.removeNoteFlag(widget.flag);
                Navigator.pop(context, false);
              },
              style: TextButton.styleFrom(foregroundColor: Palette.muted),
              child: const Text('Remove'),
            ),
            TextButton(
              onPressed: () {
                widget.state.updateNoteFlag(widget.flag, type: _type, comment: _ctrl.text);
                final nav = Navigator.of(context);
                final ctx = nav.context;
                nav.pop(true);
                makeCardFromFlag(ctx, widget.state, widget.flag);
              },
              child: const Text('Make card'),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: _save, child: const Text('Save')),
          ],
        ),
      );
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({required this.type, required this.number, required this.selected, required this.onTap});
  final FlagType type;
  final int number;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = flagColor(type);
    return Tooltip(
      message: '$number · ${type.meaning}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 5, 11, 5),
          decoration: BoxDecoration(
            color: selected ? c.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? c : Palette.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.flag, size: 13, color: c),
            const SizedBox(width: 5),
            Text(type.label, style: TextStyle(fontSize: 12, color: selected ? Palette.text : Palette.muted)),
          ]),
        ),
      ),
    );
  }
}

/// A flashcard draft from a flag: the question starts from the type, the answer
/// is the flagged line. Saving the card removes the flag. True if a card was made.
Future<bool> makeCardFromFlag(BuildContext context, AppState state, PlacedFlag f) async {
  final note = state.notes.where((n) => n.id == f.noteId).firstOrNull;
  if (note == null) return false;
  final lines = note.body.split('\n');
  final r = resolveFlagLine(f, lines);
  var line = r == null ? '' : plainLine(lines[r]);
  if (line.isEmpty && r != null) {
    // A flag on an empty line: the next line with text.
    for (var i = r + 1; i < lines.length && line.isEmpty; i++) {
      line = plainLine(lines[i]);
    }
  }
  final t = cardTemplate(f.type);
  final deck = state.defaultDeckForFolder(note.folder);
  final made = await showNewCardDialog(
    context,
    state,
    front: t.text,
    frontCursor: t.cursor,
    back: line,
    deck: deck.isNotEmpty ? deck : lastCardDeck,
    source: Align(
      alignment: Alignment.centerLeft,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: FlagMark.icon(f.type, size: 14)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(note.title.isEmpty ? '(no title)' : note.title,
                style: const TextStyle(fontSize: 12, color: Palette.muted)),
            if (f.comment.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(f.comment, style: const TextStyle(fontSize: 13, color: Palette.text)),
              ),
          ]),
        ),
      ]),
    ),
  );
  if (made == null) return false;
  lastCardDeck = made;
  await state.removeNoteFlag(f);
  return true;
}

/// The deck the last card made from a flag went to.
String lastCardDeck = '';

/// Right-click menu on a flag: types, Make card, Comment, Remove.
Future<void> showFlagMenu(BuildContext context, AppState state, PlacedFlag f, Offset global) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final choice = await showMenu<String>(
    context: context,
    color: Palette.panelHi,
    position: RelativeRect.fromRect(global & const Size(1, 1), Offset.zero & overlay.size),
    items: [
      for (final t in FlagType.values)
        PopupMenuItem(
          value: t.name,
          height: 30,
          child: Row(children: [
            Icon(Icons.flag, size: 13, color: flagColor(t)),
            const SizedBox(width: 8),
            Text(t.label, style: TextStyle(fontSize: 13, color: t == f.type ? Palette.text : Palette.muted)),
            if (t == f.type) ...[const Spacer(), const Icon(Icons.check, size: 13, color: Palette.muted)],
          ]),
        ),
      const PopupMenuDivider(height: 8),
      const PopupMenuItem(value: 'card', height: 30, child: Text('Make card…', style: TextStyle(fontSize: 13))),
      const PopupMenuItem(value: 'edit', height: 30, child: Text('Comment…', style: TextStyle(fontSize: 13))),
      const PopupMenuItem(value: 'remove', height: 30, child: Text('Remove flag', style: TextStyle(fontSize: 13))),
    ],
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'remove') return state.removeNoteFlag(f);
  if (choice == 'card') {
    await makeCardFromFlag(context, state, f);
    return;
  }
  if (choice == 'edit') {
    await showFlagEditor(context, state, f);
    return;
  }
  await state.updateNoteFlag(f, type: FlagType.parse(choice));
}

/// One row in the Flags list: a placed flag, or an old inline ⚑ flag (general).
class FlagItem {
  FlagItem({required this.note, required this.type, required this.text, this.placed, this.inlineStart});
  final Note note;
  final FlagType type;
  final String text;
  final PlacedFlag? placed;
  final int? inlineStart;
  DateTime? get created => placed?.created;
}

/// Every flag, full screen: filter by type, open, remove.
class FlagsBoard extends StatefulWidget {
  const FlagsBoard({super.key, required this.items, required this.onOpen, required this.onResolve, this.filter,
      this.onMenu, this.onMakeCard, this.onReview});
  final void Function(FlagItem)? onMakeCard;
  /// Go through these flags one by one.
  final void Function(List<FlagItem>)? onReview;
  final List<FlagItem> Function() items;
  /// Right-click on a placed flag's row.
  final void Function(FlagItem, Offset global)? onMenu;
  final void Function(FlagItem) onOpen;
  final Future<void> Function(FlagItem) onResolve;
  final FlagType? filter;

  @override
  State<FlagsBoard> createState() => _FlagsBoardState();
}

class _FlagsBoardState extends State<FlagsBoard> {
  late FlagType? _filter = widget.filter;

  @override
  Widget build(BuildContext context) {
    final all = widget.items();
    final shown = [for (final i in all) if (_filter == null || i.type == _filter) i];
    Widget chip(String label, int n, bool on, VoidCallback tap, [Color? c, String tip = '']) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Tooltip(message: tip, child: InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 5, 11, 5),
              decoration: BoxDecoration(
                color: on ? (c ?? Palette.accent).withValues(alpha: 0.14) : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: on ? (c ?? Palette.accent) : Palette.line),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (c != null) ...[Icon(Icons.flag, size: 12, color: c), const SizedBox(width: 5)],
                Text('$label  $n', style: TextStyle(fontSize: 12, color: on ? Palette.text : Palette.muted)),
              ]),
            ),
          )),
        );
    String when(DateTime? d) {
      if (d == null) return '';
      final l = d.toLocal();
      const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return '${l.day} ${m[l.month - 1]}';
    }

    return Padding(
        padding: const EdgeInsets.fromLTRB(28, 14, 28, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            // Wraps onto a second line in a narrow window rather than running under the button.
            Expanded(
              child: Wrap(runSpacing: 6, children: [
                chip('All', all.length, _filter == null, () => setState(() => _filter = null)),
                for (final t in FlagType.values)
                  chip(t.label, all.where((i) => i.type == t).length, _filter == t,
                      () => setState(() => _filter = _filter == t ? null : t), flagColor(t), t.meaning),
              ]),
            ),
            if (widget.onReview != null && shown.any((i) => i.placed != null)) ...[
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => widget.onReview!([for (final i in shown) if (i.placed != null) i]),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Go through'),
              ),
            ],
          ]),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Row(children: [
              SizedBox(width: 100, child: Text('TYPE', style: Txt.label)),
              Expanded(flex: 5, child: Text('COMMENT', style: Txt.label)),
              Expanded(flex: 3, child: Text('NOTE', style: Txt.label)),
              SizedBox(width: 70, child: Text('ADDED', style: Txt.label)),
              const SizedBox(width: 64),
            ]),
          ),
          const Divider(height: 1, color: Palette.line),
          Expanded(
            child: shown.isEmpty
                ? const Center(child: Text('No flags', style: TextStyle(fontSize: 13, color: Palette.muted)))
                : ListView.separated(
                    itemCount: shown.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: Palette.line),
                    itemBuilder: (_, k) {
                      final i = shown[k];
                      return HoverBuilder(
                        builder: (_, hover) => InkWell(
                          onTap: () => widget.onOpen(i),
                          onSecondaryTapDown: i.placed == null || widget.onMenu == null
                              ? null
                              : (d) => widget.onMenu!(i, d.globalPosition),
                          child: Container(
                            color: hover ? Palette.panelHi : Colors.transparent,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            child: Row(children: [
                              SizedBox(
                                width: 100,
                                child: Row(children: [
                                  Icon(Icons.flag, size: 13, color: flagColor(i.type)),
                                  const SizedBox(width: 6),
                                  Text(i.type.label, style: const TextStyle(fontSize: 12, color: Palette.muted)),
                                ]),
                              ),
                              Expanded(
                                flex: 5,
                                child: Text(i.text.isEmpty ? '—' : i.text,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, color: i.text.isEmpty ? Palette.muted : Palette.text)),
                              ),
                              Expanded(
                                flex: 3,
                                child: Text(i.note.title.isEmpty ? '(no title)' : i.note.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12, color: Palette.muted)),
                              ),
                              SizedBox(
                                width: 70,
                                child: Text(when(i.created), style: const TextStyle(fontSize: 12, color: Palette.muted)),
                              ),
                              SizedBox(
                                width: 32,
                                child: i.placed == null || widget.onMakeCard == null || !hover
                                    ? null
                                    : IconButton(
                                        icon: const Icon(Icons.style_outlined, size: 15),
                                        tooltip: 'Make card',
                                        color: Palette.muted,
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                        onPressed: () => widget.onMakeCard!(i),
                                      ),
                              ),
                              SizedBox(
                                width: 32,
                                child: IconButton(
                                  icon: const Icon(Icons.check, size: 15),
                                  tooltip: 'Remove flag',
                                  color: Palette.muted,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                  onPressed: () async {
                                    await widget.onResolve(i);
                                    if (mounted) setState(() {});
                                  },
                                ),
                              ),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ]),
    );
  }
}
