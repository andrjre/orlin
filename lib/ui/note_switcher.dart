import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/flags.dart' show plainLine;
import '../core/natural_sort.dart';
import '../core/notes.dart';
import 'theme.dart';

/// What ⌘P picked: a note, and for a match inside a note, the text searched
/// and which match (0-based, in order through the note) to show.
typedef NotePick = ({Note note, String? find, int index});

/// ⌘P: notes whose title matches first, then lines inside notes that contain
/// the text. Enter opens the note (at the match).
Future<NotePick?> showNoteSwitcher(BuildContext context, AppState state) =>
    showDialog<NotePick>(context: context, builder: (_) => _NoteSwitcher(state: state));

class _Hit {
  _Hit(this.note, [this.line, this.index = 0, this.at = 0]);
  final Note note;
  final String? line; // plain text of the matching line (content hits)
  final int index;    // which match in the note
  final int at;       // where the match starts in [line]
}

class _NoteSwitcher extends StatefulWidget {
  const _NoteSwitcher({required this.state});
  final AppState state;

  @override
  State<_NoteSwitcher> createState() => _NoteSwitcherState();
}

class _NoteSwitcherState extends State<_NoteSwitcher> {
  final _ctrl = TextEditingController();
  int _sel = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<_Hit> get _matches {
    final q = _ctrl.text.trim().toLowerCase();
    final titles = [for (final n in _titleMatches) _Hit(n)];
    if (q.length < 2) return titles;
    final hits = <_Hit>[];
    for (final n in widget.state.notes) {
      var index = 0, perNote = 0;
      for (final raw in n.body.split('\n')) {
        final low = raw.toLowerCase();
        var i = low.indexOf(q);
        if (i >= 0 && perNote < 3) {
          // One row per line, opening at its first match.
          final line = plainLine(raw);
          hits.add(_Hit(n, line, index, line.toLowerCase().indexOf(q)));
          perNote++;
        }
        while (i >= 0) {
          index++;
          i = low.indexOf(q, i + q.length);
        }
      }
      if (hits.length >= 40) break;
    }
    return [...titles, ...hits];
  }

  List<Note> get _titleMatches {
    final q = _ctrl.text.trim().toLowerCase();
    final notes = widget.state.notes;
    if (q.isEmpty) {
      return (List.of(notes)..sort((a, b) => b.modified.compareTo(a.modified))).take(12).toList();
    }
    final words = q.split(RegExp(r'\s+'));
    final hits = [
      for (final n in notes)
        if (words.every((w) => '${n.title} ${n.folder}'.toLowerCase().contains(w))) n,
    ];
    int rank(Note n) {
      final t = n.title.toLowerCase();
      if (t.startsWith(q)) return 0;
      if (t.contains(q)) return 1;
      return 2;
    }
    hits.sort((a, b) {
      final r = rank(a) - rank(b);
      return r != 0 ? r : naturalCompare(a.title, b.title);
    });
    return hits.take(8).toList();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final n = _matches.length;
    if (e.logicalKey == LogicalKeyboardKey.arrowDown && n > 0) {
      setState(() => _sel = (_sel + 1) % n);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowUp && n > 0) {
      setState(() => _sel = (_sel - 1 + n) % n);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _open();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _done = false;
  void _pick(_Hit h) {
    if (_done) return;
    _done = true;
    Navigator.pop<NotePick>(context, (note: h.note, find: h.line == null ? null : _ctrl.text.trim(), index: h.index));
  }

  void _open() {
    final m = _matches;
    if (m.isEmpty) return;
    _pick(m[_sel.clamp(0, m.length - 1)]);
  }

  Widget _snippet(_Hit h, bool sel) {
    final line = h.line!;
    final q = _ctrl.text.trim();
    var a = h.at < 0 ? 0 : h.at;
    final from = a > 40 ? a - 40 : 0;
    final pre = (from > 0 ? '…' : '') + line.substring(from, a.clamp(0, line.length));
    final end = (a + q.length).clamp(0, line.length);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: pre),
        TextSpan(text: line.substring(a.clamp(0, line.length), end),
            style: const TextStyle(color: Palette.text, fontWeight: FontWeight.w600)),
        TextSpan(text: line.substring(end)),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12, color: Palette.muted),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _matches;
    return Dialog(
      alignment: const Alignment(0, -0.5),
      child: SizedBox(
        width: 520,
        child: Focus(
          onKeyEvent: _key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: TextField(
                cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                controller: _ctrl,
                autofocus: true,
                style: const TextStyle(fontSize: 15),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, size: 18),
                  isDense: true,
                ),
                onChanged: (_) => setState(() => _sel = 0),
                onSubmitted: (_) => _open(),
              ),
            ),
            const Divider(height: 1, color: Palette.line),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: m.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(18),
                      child: Text('No notes', style: TextStyle(fontSize: 13, color: Palette.muted)),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: m.length,
                      itemBuilder: (_, i) {
                        final h = m[i], n = h.note;
                        final firstContent = h.line != null && (i == 0 || m[i - 1].line == null);
                        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (firstContent)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                              child: Text('IN NOTES', style: Txt.label),
                            ),
                          InkWell(
                            onTap: () => _pick(h),
                            child: Container(
                              color: i == _sel ? Palette.accent.withValues(alpha: 0.12) : Colors.transparent,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                              child: Row(children: [
                                Icon(h.line == null ? Icons.description_outlined : Icons.subject, size: 15,
                                    color: i == _sel ? Palette.accent : Palette.muted),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: h.line == null
                                      ? Text(n.title.isEmpty ? '(no title)' : n.title,
                                          maxLines: 1, overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 13, color: Palette.text))
                                      : _snippet(h, i == _sel),
                                ),
                                const SizedBox(width: 10),
                                Text(h.line == null ? n.folder.split('/').last : n.title,
                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: Palette.muted)),
                              ]),
                            ),
                          ),
                        ]);
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
