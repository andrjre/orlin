import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/natural_sort.dart';
import '../core/notes.dart';
import 'theme.dart';

/// ⌘P: type part of a note's title, Enter opens it. Returns the note picked.
Future<Note?> showNoteSwitcher(BuildContext context, AppState state) =>
    showDialog<Note>(context: context, builder: (_) => _NoteSwitcher(state: state));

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

  List<Note> get _matches {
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
    return hits.take(12).toList();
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
    return KeyEventResult.ignored;
  }

  void _open() {
    final m = _matches;
    if (m.isEmpty) return;
    Navigator.pop(context, m[_sel.clamp(0, m.length - 1)]);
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
                      itemBuilder: (_, i) => InkWell(
                        onTap: () => Navigator.pop(context, m[i]),
                        child: Container(
                          color: i == _sel ? Palette.accent.withValues(alpha: 0.12) : Colors.transparent,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                          child: Row(children: [
                            Icon(Icons.description_outlined, size: 15,
                                color: i == _sel ? Palette.accent : Palette.muted),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(m[i].title.isEmpty ? '(no title)' : m[i].title,
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13, color: Palette.text)),
                            ),
                            if (m[i].folder.isNotEmpty)
                              Text(m[i].folder.split('/').last,
                                  style: const TextStyle(fontSize: 11, color: Palette.muted)),
                          ]),
                        ),
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
