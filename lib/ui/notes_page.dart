import '../core/natural_sort.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/checklist.dart';
import '../core/flags.dart';
import '../core/note_table.dart';
import '../core/keyword_graph.dart';
import '../core/notes.dart';
import '../core/note_history.dart';
import 'flashcards_page.dart' show showNewCardDialog;
import 'note_flags.dart';
import 'note_graph.dart';
import 'spell.dart';
import 'enter_field.dart';
import 'theme.dart';

/// The date beside a note in the list: a time today, else "12 Dec" (with the
/// year when it isn't this year).
String _shortNoteDate(DateTime d) {
  final now = DateTime.now();
  if (d.year == now.year && d.month == now.month && d.day == now.day) {
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]}${d.year == now.year ? '' : ' ${d.year % 100}'}';
}

class _TabEntry {
  _TabEntry({required this.noteId, required this.title, required this.body});
  final String noteId;
  String title;
  String body;
  bool preview = false;
  Timer? saveTimer;
}

/// Every keyword's word, so a keyword defined in one note is also highlighted
/// wherever the word appears in other notes (and unmarked in its own note).
/// Only the drawing changes: the note text is never rewritten.
class KeywordHighlight {
  static String _sig = '';
  static RegExp? _re;

  /// Lower case with single spaces: the key a keyword word is looked up by.
  static String norm(String w) => kwNorm(w);
  static Map<String, String> _words = const {};

  /// Spaces in a keyword match any run of spaces, and a word ending in a
  /// letter also matches its plural ("process control blocks").
  static String _pattern(String w) => kwPattern(w);

  /// [words] are the keywords; [aliases] maps another phrase to the keyword
  /// it stands for.
  static void update(Iterable<String> words, {Map<String, String> aliases = const {}}) {
    final byKey = <String, String>{};
    for (final w in words) {
      final k = norm(w);
      if (k.length >= 2) byKey.putIfAbsent(k, () => w.trim());
    }
    for (final e in aliases.entries) {
      final k = norm(e.key);
      if (k.length >= 2) byKey.putIfAbsent(k, () => e.value.trim());
    }
    final ws = byKey.keys.toList()..sort((a, b) => b.length.compareTo(a.length)); // longest first
    final sig = [for (final w in ws) '$w>${byKey[w]}'].join('|');
    if (sig == _sig) return;
    _sig = sig;
    _words = byKey;
    _re = ws.isEmpty
        ? null
        : RegExp('(?<![A-Za-z0-9])(?:${ws.map(_pattern).join('|')})(?![A-Za-z0-9])', caseSensitive: false);
  }

  /// The keyword (lower case, single spaces) that [matched] text stands for:
  /// "Process  control blocks" → "process control block", and an alias → its keyword.
  static String keyOf(String matched) {
    var k = norm(matched);
    if (!_words.containsKey(k)) {
      for (final cut in const ['es', 's']) {
        if (k.endsWith(cut) && _words.containsKey(k.substring(0, k.length - cut.length))) {
          k = k.substring(0, k.length - cut.length);
          break;
        }
      }
    }
    final w = _words[k];
    return w == null ? k : norm(w);
  }

  /// While true (drawing a heading), keyword words are drawn as plain text.
  static bool off = false;

  /// Words (lower case) unlinked in the open note: drawn as plain text there.
  static Set<String> skip = const {};

  /// The keyword under [offset] in plain [text] (as the keyword is named), or
  /// null. [skipped] is true when that keyword is unlinked in the open note.
  static ({String word, bool skipped})? wordAt(String text, int offset) {
    final re = _re;
    if (re == null) return null;
    final lineStart = offset <= 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
    if (RegExp(r'#{1,3} ').matchAsPrefix(text, lineStart) != null) return null; // a heading
    for (final m in re.allMatches(text)) {
      if (offset >= m.start && offset < m.end) {
        final k = keyOf(m[0]!);
        return (word: _words[k] ?? _words[norm(m[0]!)] ?? m[0]!, skipped: skip.contains(k));
      }
      if (m.start > offset) break;
    }
    return null;
  }

  /// Adds [text] to [spans], with keyword words in [kw] style and the rest in [style].
  static void add(String text, TextStyle? style, TextStyle kw, List<InlineSpan> spans) {
    final re = _re;
    if (re == null || off || text.isEmpty) {
      if (text.isNotEmpty) spans.add(TextSpan(text: text, style: style));
      return;
    }
    var at = 0;
    for (final m in re.allMatches(text)) {
      if (skip.contains(keyOf(m[0]!))) continue;
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start), style: style));
      spans.add(TextSpan(text: m[0], style: kw));
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at), style: style));
  }
}

class NotesPage extends StatefulWidget {
  const NotesPage({super.key, required this.state, this.onFullscreenChange});
  final AppState state;
  final void Function(bool)? onFullscreenChange;

  /// Set while a Notes page is mounted: Cmd+Z (redo: Cmd+Shift+Z) for the open
  /// note when focus is outside its text. False when no note is open.
  static bool Function(bool redo)? undoHook;

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  Note? _selected;
  final _titleCtrl = SpellController();
  final _bodyCtrl = _MdController();
  final _searchCtrl = TextEditingController();
  final _fieldKey = GlobalKey();
  late final FocusNode _bodyFocus;
  bool _keywordsExpanded = true;
  double _keywordsHeight = 150.0;
  bool _preview = false;
  final _bodyEditorKey = GlobalKey<_NoteBodyEditorState>();
  final _titleFocus = FocusNode();
  /// The folder you're "in": the last folder opened in the sidebar or the
  /// folder of the last note opened, whichever came later. New notes go here.
  String _hereFolder = '';
  final _activeFormats = ValueNotifier<Set<String>>({});
  String _kwSig = '';

  // ── Cmd+F find in the open note ──
  bool _findOpen = false;
  final _findCtrl = TextEditingController();
  late final FocusNode _findFocus = FocusNode(onKeyEvent: _findKey);
  List<(int, int, int)> _matches = const [];
  int _matchIdx = -1;

  void _openFind() {
    if (_selected == null) return;
    if (_preview) setState(() => _preview = false);
    final ac = _activeCtrl;
    final sel = ac.selection;
    if (sel.isValid && !sel.isCollapsed && !ac.text.substring(sel.start, sel.end).contains('\n')) {
      _findCtrl.text = ac.text.substring(sel.start, sel.end);
    }
    setState(() => _findOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _findFocus.requestFocus();
      _findCtrl.selection = TextSelection(baseOffset: 0, extentOffset: _findCtrl.text.length);
      _runFind();
    });
  }

  void _closeFind() {
    if (!_findOpen) return;
    _bodyEditorKey.currentState?.clearFinds();
    setState(() { _findOpen = false; _matches = const []; _matchIdx = -1; });
  }

  void _runFind({bool keepPlace = false}) {
    final ed = _bodyEditorKey.currentState;
    if (ed == null) return;
    final m = ed.findMatches(_findCtrl.text);
    var idx = m.isEmpty ? -1 : (keepPlace ? _matchIdx.clamp(0, m.length - 1) : 0);
    setState(() { _matches = m; _matchIdx = idx; });
    ed.showFinds(m, idx);
  }

  void _stepFind(int d) {
    if (_matches.isEmpty) { _runFind(); return; }
    _matchIdx = (_matchIdx + d) % _matches.length;
    if (_matchIdx < 0) _matchIdx += _matches.length;
    setState(() {});
    _bodyEditorKey.currentState?.showFinds(_matches, _matchIdx);
  }

  KeyEventResult _findKey(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) { _closeFind(); _bodyFocus.requestFocus(); return KeyEventResult.handled; }
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _stepFind(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.keyF && HardwareKeyboard.instance.isMetaPressed) {
      _findCtrl.selection = TextSelection(baseOffset: 0, extentOffset: _findCtrl.text.length);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _findBar() => Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Palette.line))),
        child: Row(children: [
          const Icon(Icons.search, size: 16, color: Palette.muted),
          const SizedBox(width: 8),
          SizedBox(
            width: 260,
            child: TextField(
              cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
              controller: _findCtrl,
              focusNode: _findFocus,
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Find in note'),
              onChanged: (_) => _runFind(),
            ),
          ),
          const SizedBox(width: 8),
          Text(_findCtrl.text.isEmpty ? '' : _matches.isEmpty ? 'No matches' : '${_matchIdx + 1} of ${_matches.length}',
              style: TextStyle(fontSize: 12, color: _matches.isEmpty && _findCtrl.text.isNotEmpty ? Palette.warn : Palette.muted)),
          const Spacer(),
          IconButton(tooltip: 'Previous (Shift+Enter)', visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.keyboard_arrow_up, size: 18), color: Palette.muted,
              onPressed: _matches.isEmpty ? null : () => _stepFind(-1)),
          IconButton(tooltip: 'Next (Enter)', visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.keyboard_arrow_down, size: 18), color: Palette.muted,
              onPressed: _matches.isEmpty ? null : () => _stepFind(1)),
          IconButton(tooltip: 'Close (Esc)', visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 16), color: Palette.muted, onPressed: _closeFind),
        ]),
      );

  // ── tabs ──────────────────────────────────────────────────────────────────
  final _openTabs = <_TabEntry>[];
  int _activeTabIndex = -1;

  _MdController get _activeCtrl =>
      _bodyEditorKey.currentState?.focusedCtrl ?? _bodyCtrl;

  // Recursively scan [s] (at [offset] from the block start) for inline format
  // markers that overlap [sel], adding format names to [active].
  // Boundaries are inclusive so a cursor at the edge of a span still detects it.
  static void _detectFormats(String s, int offset, TextSelection sel, Set<String> active) {
    final re = RegExp(r'\*\*(.+?)\*\*(?!\*)|\*(.+?)\*|`(.+?)`|<u>(.+?)</u>|~~(.+?)~~');
    for (final m in re.allMatches(s)) {
      final absStart = offset + m.start;
      final absEnd   = offset + m.end;
      final overlaps = sel.isCollapsed
          ? (sel.start >= absStart && sel.start <= absEnd)
          : (sel.end > absStart && sel.start < absEnd);
      if (!overlaps) continue;
      String format; String? inner; int innerOffset;
      if (m.group(1) != null) {
        format = 'bold'; inner = m.group(1)!; innerOffset = absStart + 2;
      } else if (m.group(2) != null) {
        format = 'italic'; inner = m.group(2)!; innerOffset = absStart + 1;
      } else if (m.group(3) != null) {
        format = 'code'; inner = m.group(3)!; innerOffset = absStart + 1;
      } else if (m.group(4) != null) {
        format = 'underline'; inner = m.group(4)!; innerOffset = absStart + 3;
      } else {
        format = 'strike'; inner = m.group(5)!; innerOffset = absStart + 2;
      }
      active.add(format);
      if (format != 'code') _detectFormats(inner, innerOffset, sel, active);
    }
  }

  // Find the innermost open...close pair that fully contains [sel].
  static (int, int)? _findInnermostMarkers(
      String text, TextSelection sel, String open, String close) {
    final pat = RegExp(
      '${RegExp.escape(open)}(.+?)${RegExp.escape(close)}',
      dotAll: true,
    );
    (int, int)? best;
    for (final m in pat.allMatches(text)) {
      if (m.start > sel.start) break; // past the selection; no point continuing
      if (m.end < sel.end) continue;  // doesn't cover sel.end
      // For single-char italic '*', skip matches that are really part of '**'
      if (open == '*' && close == '*') {
        final prevChar = m.start > 0 ? text[m.start - 1] : '';
        final nextChar = m.end < text.length ? text[m.end] : '';
        if (prevChar == '*' || nextChar == '*') continue;
      }
      // Keep the rightmost (innermost) containing pair.
      if (best == null || m.start >= best.$1) best = (m.start, m.end);
    }
    return best;
  }

  void _updateActiveFormats() {
    final ac = _activeCtrl;
    final sel = ac.selection;
    if (!sel.isValid) { _activeFormats.value = {}; return; }
    final text = ac.text;
    final lineStart = sel.start > 0 ? text.lastIndexOf('\n', sel.start - 1) + 1 : 0;
    final lineEndRaw = text.indexOf('\n', sel.start);
    final lineEnd = lineEndRaw < 0 ? text.length : lineEndRaw;
    final line = text.substring(lineStart, lineEnd);

    final active = <String>{};

    final hm = RegExp(r'^(#{1,3})\s').firstMatch(line);
    if (hm != null) active.add('h${hm.group(1)!.length}');

    final contentStart = hm?.end ?? 0;
    final lineContent = line.substring(contentStart);
    final gcs = lineStart + contentStart;

    _detectFormats(lineContent, gcs, sel, active);
    active.add('align-${_bodyEditorKey.currentState?.currentAlign ?? 'left'}');
    _activeFormats.value = active;
  }

  void _setAlign(String align) {
    _bodyEditorKey.currentState?.setAlign(align);
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _updateActiveFormats(); });
  }
  String _search = '';
  final _expandedFolders = <String>{};
  double _listWidth = 240.0;
  bool _fullscreen = false;
  OverlayEntry? _fmtOverlay;

  int get _wordCount {
    final t = _bodyCtrl.text.trim();
    if (t.isEmpty) return 0;
    return t.split(RegExp(r'\s+')).length;
  }

  @override
  void initState() {
    super.initState();
    _bodyFocus = FocusNode(onKeyEvent: _handleKey);
    _bodyCtrl.addListener(_onSelectionChanged);
    _bodyCtrl.addListener(_onBodyText);
    NotesPage.undoHook = _undoHook;
  }

  // ── undo / redo for the open note ──
  // One history per note (kept while the app runs), fed by every change to the
  // body: typing, pastes, pictures, tables, formats. Cmd+Z / Cmd+Shift+Z use it
  // wherever focus is on the Notes page, so it never reaches the app-wide undo.
  final _histories = <String, NoteHistory>{};
  bool _restoring = false;

  void _onBodyText() {
    final n = _selected;
    if (n == null || _restoring) return;
    (_histories[n.id] ??= NoteHistory(_bodyCtrl.text)).changed(_bodyCtrl.text);
  }

  /// Undo (or redo) in the open note. False when no note is open here.
  bool _undoHook(bool redo) {
    if (!mounted || _selected == null) return false;
    if (!redo && _flagUndoFirst()) {
      widget.state.undo().then((label) {
        if (!mounted || label == null) return;
        final m = ScaffoldMessenger.maybeOf(context);
        m?.hideCurrentSnackBar();
        m?.showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text('Undone: $label')));
      });
      return true;
    }
    final h = _histories[_selected!.id];
    final step = h == null ? null : (redo ? h.redo() : h.undo());
    if (step == null) return true;
    _restoring = true;
    _bodyCtrl.value = TextEditingValue(text: step.text, selection: TextSelection.collapsed(offset: step.at));
    _restoring = false;
    _scheduleSave();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bodyEditorKey.currentState?.revealOffset(step.at);
    });
    return true;
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final meta = HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (key == LogicalKeyboardKey.keyF && meta && !shift) {
      _openFind();
      return KeyEventResult.handled;
    }

    // Cmd+V: async check for image in clipboard, fall back to text paste
    if (key == LogicalKeyboardKey.keyV && meta && !shift) {
      _smartPaste();
      return KeyEventResult.handled;
    }

    // Cmd+C / Cmd+X: copied as plain text (no <u>, ** …) for other apps.
    if ((key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX) && meta && !shift) {
      final sel = _activeCtrl.selection;
      if (sel.isValid && !sel.isCollapsed) {
        _copySelection(cut: key == LogicalKeyboardKey.keyX);
        return KeyEventResult.handled;
      }
    }

    if (meta) {
      // Cmd+B: bold
      if (key == LogicalKeyboardKey.keyB) { _wrapSel('**', '**'); return KeyEventResult.handled; }
      // Cmd+I: italic
      if (key == LogicalKeyboardKey.keyI) { _wrapSel('*', '*'); return KeyEventResult.handled; }
      // Cmd+U: underline
      if (key == LogicalKeyboardKey.keyU) { _wrapSel('<u>', '</u>'); return KeyEventResult.handled; }
      // Cmd+Shift+S: strikethrough
      if (key == LogicalKeyboardKey.keyS && shift) { _wrapSel('~~', '~~'); return KeyEventResult.handled; }
      // Cmd+E: inline code
      if (key == LogicalKeyboardKey.keyE && !shift) { _wrapSelCode(); return KeyEventResult.handled; }
      // Cmd+1/2/3: heading level
      if (key == LogicalKeyboardKey.digit1) { _setHeading(1); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.digit2) { _setHeading(2); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.digit3) { _setHeading(3); return KeyEventResult.handled; }
      // Cmd+Shift+F: new flashcard
      if (key == LogicalKeyboardKey.keyF && shift) { _newFlashcard(); return KeyEventResult.handled; }
      // Cmd+Z / Cmd+Shift+Z: the note's own history (a flag change newer than the typing goes first)
      if (key == LogicalKeyboardKey.keyZ && _undoHook(shift)) return KeyEventResult.handled;
      // Cmd+Shift+L: flag this spot
      if (key == LogicalKeyboardKey.keyL && shift) { _addFlag(); return KeyEventResult.handled; }
      // Line alignment, like Word (Cmd+E is already inline code, so centre is Cmd+Shift+E)
      if (key == LogicalKeyboardKey.keyL && !shift) { _setAlign('left'); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.keyE && shift) { _setAlign('center'); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.keyR && !shift) { _setAlign('right'); return KeyEventResult.handled; }
      // Cmd+K: add selection to keyword inbox
      if (key == LogicalKeyboardKey.keyK) { _addKeyword(); return KeyEventResult.handled; }
      // Cmd+Enter: follow [[note link]] at cursor
      if (key == LogicalKeyboardKey.enter) { _openLinkAtCursor(); return KeyEventResult.handled; }
    }

    // Tab / Shift+Tab: indent/unindent bullets, or insert spaces
    if (key == LogicalKeyboardKey.tab) { _handleTab(shift); return KeyEventResult.handled; }

    // Enter: continue bullet on current line
    if (key == LogicalKeyboardKey.enter) {
      if (_handleEnterBullet()) return KeyEventResult.handled;
    }

    // Backspace: smart handling to prevent two common accidents:
    //  1. Cursor landed after an invisible markdown marker (e.g. the opening `
    //     of `code`) — skip over the marker rather than deleting it.
    //  2. Cursor is at the start of a bullet line — remove the bullet prefix
    //     first; the next backspace joins the line to the one above.
    if (key == LogicalKeyboardKey.backspace) {
      if (_handleSmartBackspace()) return KeyEventResult.handled;
    }

    // Arrow keys: skip over multi-char ghost markers (<kw>, </kw>, [[, ]], <u>, </u>, ~~, **)
    // so the cursor jumps the invisible sequence in one keypress.
    if (!meta) {
      if (key == LogicalKeyboardKey.arrowRight && !shift) {
        if (_skipGhostRight()) return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft && !shift) {
        if (_skipGhostLeft()) return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  /// Copies (or cuts) the selection: other apps get plain text, and pasting
  /// it back into a note brings the formatting back.
  Future<void> _copySelection({bool cut = false}) async {
    final ac = _activeCtrl;
    final sel = ac.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    await NoteClipboard.copy(ac.text.substring(sel.start, sel.end));
    if (!cut || !mounted) return;
    ac.value = TextEditingValue(
      text: ac.text.replaceRange(sel.start, sel.end, ''),
      selection: TextSelection.collapsed(offset: sel.start),
    );
    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _scheduleSave();
  }

  Future<void> _smartPaste() async {
    // Non-blocking check: does the clipboard have an image?
    try {
      final r = await Process.run('osascript', ['-e', '''
try
  set x to (the clipboard as «class TIFF»)
  return "yes"
on error
  try
    set x to (the clipboard as «class PNGf»)
    return "yes"
  on error
    return "no"
  end try
end try''']);
      if (r.stdout.toString().trim() == 'yes') {
        await _pasteImageFromClipboard();
        return;
      }
    } catch (_) {}
    // No image — paste text at cursor
    if (!mounted) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    // PDF text arrives with a line break at the end of every printed line.
    final raw = data?.text ?? '';
    final own = NoteClipboard.forPaste(raw);
    final t = own != raw ? own : unwrapPasted(raw);
    if (t.isEmpty || !mounted) return;
    final ac = _activeCtrl;
    final sel = ac.selection;
    if (!sel.isValid) return;
    final text = ac.text;
    final newText = text.replaceRange(sel.start, sel.end, t);
    ac.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: sel.start + t.length),
    );
    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _scheduleSave();
  }

  void _handleTab(bool shift) {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid) return;
    final lineStart = text.lastIndexOf('\n', sel.start > 0 ? sel.start - 1 : 0) + 1;
    final lineEndRaw = text.indexOf('\n', sel.start);
    final lineEnd = lineEndRaw < 0 ? text.length : lineEndRaw;
    final line = text.substring(lineStart, lineEnd);
    final bulletM = RegExp(r'^(\s*)([-*]) ').firstMatch(line);
    if (bulletM != null) {
      if (shift) {
        final ind = bulletM.group(1)!;
        if (ind.isEmpty) return;
        // Takes out one tab's worth (or what's left of it).
        final cut = ind.length < Typing.tabSize ? ind.length : Typing.tabSize;
        final newLine = line.substring(cut);
        ac.value = TextEditingValue(
          text: text.substring(0, lineStart) + newLine + text.substring(lineEnd),
          selection: TextSelection.collapsed(offset: (sel.start - cut).clamp(lineStart, lineStart + newLine.length)),
        );
      } else {
        final sp = Typing.tab;
        ac.value = TextEditingValue(
          text: text.substring(0, lineStart) + sp + line + text.substring(lineEnd),
          selection: TextSelection.collapsed(offset: sel.start + sp.length),
        );
      }
    } else {
      if (!shift) {
        final sp = Typing.tab;
        ac.value = TextEditingValue(
          text: text.substring(0, sel.start) + sp + text.substring(sel.end),
          selection: TextSelection.collapsed(offset: sel.start + sp.length),
        );
      }
    }
    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _scheduleSave();
  }

  bool _handleEnterBullet() {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid || !sel.isCollapsed) return false;
    final lineStart = text.lastIndexOf('\n', sel.start > 0 ? sel.start - 1 : 0) + 1;
    final lineEndRaw = text.indexOf('\n', sel.start);
    final lineEnd = lineEndRaw < 0 ? text.length : lineEndRaw;
    final line = text.substring(lineStart, lineEnd);
    final cm = _boxRe.firstMatch(line);
    if (cm != null) {
      if (line.substring(cm.end).trim().isEmpty) {
        // Enter on an empty checkbox ends the list.
        ac.value = TextEditingValue(
          text: text.replaceRange(lineStart, lineEnd, ''),
          selection: TextSelection.collapsed(offset: lineStart),
        );
      } else {
        final insert = '\n${cm.group(1)}${cm.group(2)} [ ] ';
        ac.value = TextEditingValue(
          text: text.replaceRange(sel.start, sel.start, insert),
          selection: TextSelection.collapsed(offset: sel.start + insert.length),
        );
      }
      _bodyEditorKey.currentState?.syncFromCtrl(ac);
      _scheduleSave();
      return true;
    }
    final m = RegExp(r'^(\s*)([-*]) (.*)$').firstMatch(line);
    if (m == null) return false;
    final indent = m.group(1)!;
    final marker = m.group(2)!;
    final content = m.group(3)!;
    if (content.trim().isEmpty) {
      final newText = text.substring(0, lineStart) + text.substring(lineEnd);
      ac.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: lineStart),
      );
      _bodyEditorKey.currentState?.syncFromCtrl(ac);
      _scheduleSave();
      return true;
    }
    final insert = '\n$indent$marker ';
    ac.value = TextEditingValue(
      text: text.substring(0, sel.start) + insert + text.substring(sel.start),
      selection: TextSelection.collapsed(offset: sel.start + insert.length),
    );
    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _scheduleSave();
    return true;
  }

  // Returns true if the backspace was handled (or suppressed).
  bool _handleSmartBackspace() {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid || !sel.isCollapsed || sel.start == 0) return false;

    final pos = sel.start;

    // ── Flag: backspace just after (or inside) a flag removes the whole flag ──
    for (final f in flagsIn(text)) {
      if (pos > f.start && pos <= f.end) {
        ac.value = TextEditingValue(
          text: text.replaceRange(f.start, f.end, ''),
          selection: TextSelection.collapsed(offset: f.start),
        );
        _bodyEditorKey.currentState?.syncFromCtrl(ac);
        _scheduleSave();
        return true;
      }
    }

    // ── Checkbox: backspace at the start of its text outdents, then removes the box
    final lineStart = text.lastIndexOf('\n', pos - 1) + 1;
    final box = _boxOnLine(text, lineStart);
    if (box != null && pos == box.$2) {
      final indent = box.$1 - 3 - lineStart;
      final step = indent < Typing.tabSize ? indent : Typing.tabSize;
      final cut = indent > 0 ? (lineStart, lineStart + step) : (lineStart, box.$2);
      ac.value = TextEditingValue(
        text: text.replaceRange(cut.$1, cut.$2, ''),
        selection: TextSelection.collapsed(offset: pos - (cut.$2 - cut.$1)),
      );
      _bodyEditorKey.currentState?.syncFromCtrl(ac);
      _scheduleSave();
      return true;
    }

    // ── Case 1: cursor is at the very start of a non-first line ──────────────
    if (pos == lineStart) {
      final lineEndIdx = text.indexOf('\n', pos);
      final lineEnd = lineEndIdx < 0 ? text.length : lineEndIdx;
      final line = text.substring(lineStart, lineEnd);
      final bm = RegExp(r'^(\s*[-*] )').firstMatch(line);
      if (bm != null) {
        // On a bullet line: remove the bullet prefix instead of merging.
        final newText = text.replaceRange(lineStart, lineStart + bm.group(0)!.length, '');
        ac.value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(offset: lineStart),
        );
        _bodyEditorKey.currentState?.syncFromCtrl(ac);
        _scheduleSave();
        return true;
      }
      // Any other line: the line break goes and the two lines join, as in any
      // editor. (It used to only move the cursor up, so lines split by mistake
      // could never be joined again.)
      return false;
    }

    // ── Case 2: cursor is right after an invisible opening markdown marker ───
    // The opening backtick of `code` and opening * of *italic*/**bold** are
    // rendered transparent; clicking "before the first visible letter" lands
    // the cursor AFTER the invisible marker. Skip over it instead of deleting.
    final prevChar = text[pos - 1];
    if (prevChar == '`' || prevChar == '*') {
      final lineEndIdx = text.indexOf('\n', lineStart);
      final lineEnd = lineEndIdx < 0 ? text.length : lineEndIdx;
      final line = text.substring(lineStart, lineEnd);
      final localPos = pos - lineStart; // cursor offset within the line

      bool inOpeningMarker = false;
      for (final m in RegExp(r'`[^`\n]+?`|\*\*[^*\n]+?\*\*|\*[^*\n]+?\*').allMatches(line)) {
        // Opening marker: m.start .. content start
        // Closing marker: content end .. m.end
        final content = m.group(0)!;
        final markerLen = prevChar == '`' ? 1 : (content.startsWith('**') ? 2 : 1);
        final openEnd = m.start + markerLen; // first char of content
        if (localPos > m.start && localPos <= openEnd) {
          inOpeningMarker = true;
          break;
        }
      }
      if (inOpeningMarker) {
        // Snap cursor to before the entire marker so the next tap/backspace
        // sees the character preceding the span, not the invisible marker.
        ac.selection = TextSelection.collapsed(offset: pos - 1);
        return true; // cursor moved, nothing deleted
      }
    }

    return false;
  }

  // Ghost marker sequences rendered at fontSize 0.001 — invisible but each char
  // is a cursor stop. Jump the whole sequence in one keypress.
  static const _ghostSeqs = ['<kw>', '</kw>', '[[', ']]', '<u>', '</u>', '~~', '**'];

  bool _skipGhostRight() {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid || !sel.isCollapsed || sel.start >= text.length) return false;
    final pos = sel.start;
    for (final f in flagsIn(text)) {
      if (pos >= f.start && pos < f.end) {
        ac.selection = TextSelection.collapsed(offset: f.end);
        return true;
      }
    }
    for (final seq in _ghostSeqs) {
      if (pos + seq.length <= text.length &&
          text.substring(pos, pos + seq.length) == seq) {
        ac.selection = TextSelection.collapsed(offset: pos + seq.length);
        return true;
      }
    }
    return false;
  }

  bool _skipGhostLeft() {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid || !sel.isCollapsed || sel.start == 0) return false;
    final pos = sel.start;
    // Left from the start of a checkbox's text goes to the end of the line above.
    final ls = _lineStartAt(text, pos);
    final box = _boxOnLine(text, ls);
    if (box != null && pos == box.$2) {
      if (ls > 0) ac.selection = TextSelection.collapsed(offset: ls - 1);
      return true;
    }
    for (final f in flagsIn(text)) {
      if (pos > f.start && pos <= f.end) {
        ac.selection = TextSelection.collapsed(offset: f.start);
        return true;
      }
    }
    for (final seq in _ghostSeqs) {
      if (pos >= seq.length &&
          text.substring(pos - seq.length, pos) == seq) {
        ac.selection = TextSelection.collapsed(offset: pos - seq.length);
        return true;
      }
    }
    return false;
  }

  static RenderEditable? _findRenderEditable(BuildContext ctx) {
    RenderEditable? found;
    void visit(Element el) {
      if (found != null) return;
      final ro = el.renderObject;
      if (ro is RenderEditable) { found = ro; return; }
      el.visitChildren(visit);
    }
    (ctx as Element).visitChildren(visit);
    return found;
  }

  void _onSelectionChanged() {
    _updateActiveFormats();
    final sel = _bodyCtrl.selection;
    if (sel.isValid && !sel.isCollapsed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _placeOverlay());
    } else {
      _removeOverlay();
    }
  }

  void _removeOverlay() {
    _fmtOverlay?.remove();
    _fmtOverlay = null;
  }

  void _placeOverlay() {
    if (!mounted) return;
    final ctx = _fieldKey.currentContext;
    if (ctx == null) return;
    final re = _findRenderEditable(ctx);
    if (re == null) return;
    final sel = _bodyCtrl.selection;
    if (!sel.isValid || sel.isCollapsed) { _removeOverlay(); return; }

    final boxes = re.getBoxesForSelection(
      TextSelection(baseOffset: sel.start, extentOffset: sel.end),
    );
    if (boxes.isEmpty) return;

    // Position above the start of the selection
    final firstBox = boxes.first;
    final globalPos = re.localToGlobal(Offset(firstBox.left, firstBox.top));
    final screenSize = MediaQuery.of(context).size;
    const toolbarW = 340.0;
    const toolbarH = 40.0;
    const gap = 8.0;

    var left = globalPos.dx - toolbarW / 2;
    var top = globalPos.dy - toolbarH - gap;
    left = left.clamp(8.0, screenSize.width - toolbarW - 8);
    if (top < 8) top = globalPos.dy + (boxes.first.bottom - boxes.first.top) + gap;

    _removeOverlay();
    _fmtOverlay = OverlayEntry(
      builder: (_) => Positioned(
        left: left,
        top: top,
        child: _FloatingFmtBar(
          onBold:    () { _wrapSel('**', '**'); _removeOverlay(); },
          onItalic:  () { _wrapSel('*', '*');   _removeOverlay(); },
          onUnderline: () { _wrapSel('<u>', '</u>'); _removeOverlay(); },
          onH:       (n) { _setHeading(n); },
          onCode:    () { _wrapSelCode(); _removeOverlay(); },
          onKeyword: () { _addKeyword(); _removeOverlay(); },
        ),
      ),
    );
    Overlay.of(context).insert(_fmtOverlay!);
  }

  @override
  void dispose() {
    _removeOverlay();
    _bodyCtrl.removeListener(_onSelectionChanged);
    _bodyCtrl.removeListener(_onBodyText);
    if (NotesPage.undoHook == _undoHook) NotesPage.undoHook = null;
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _bodyFocus.dispose();
    _titleFocus.dispose();
    _activeFormats.dispose();
    _searchCtrl.dispose();
    _findCtrl.dispose();
    _findFocus.dispose();
    for (final t in _openTabs) { t.saveTimer?.cancel(); }
    super.dispose();
  }

  void _saveCurrentToTab() {
    if (_activeTabIndex >= 0 && _activeTabIndex < _openTabs.length) {
      _openTabs[_activeTabIndex].title = _titleCtrl.text;
      _openTabs[_activeTabIndex].body = _bodyCtrl.text;
      _openTabs[_activeTabIndex].preview = _preview;
    }
  }

  void _loadActiveTab() {
    if (_activeTabIndex < 0 || _activeTabIndex >= _openTabs.length) {
      _selected = null;
      _titleCtrl.clear();
      _bodyCtrl.clear();
      _preview = false;
      return;
    }
    final tab = _openTabs[_activeTabIndex];
    final note = widget.state.notes.where((n) => n.id == tab.noteId).firstOrNull;
    if (note == null) {
      _openTabs.removeAt(_activeTabIndex);
      _activeTabIndex = _activeTabIndex.clamp(0, _openTabs.length - 1);
      if (_openTabs.isEmpty) _activeTabIndex = -1;
      _loadActiveTab();
      return;
    }
    _selected = note;
    _titleCtrl.text = tab.title;
    // Strip backtick-wrapped keywords left by old code: `<kw>word</kw>` → <kw>word</kw>
    _bodyCtrl.text = tab.body.replaceAllMapped(
        RegExp(r'`(<kw>.+?</kw>)`'), (m) => m.group(1)!);
    _preview = tab.preview;
  }

  void _switchToTab(int i) {
    if (i == _activeTabIndex) return;
    _flush();
    _saveCurrentToTab();
    setState(() {
      _activeTabIndex = i;
      _loadActiveTab();
    });
  }

  void _closeTab(int i) {
    final wasActive = i == _activeTabIndex;
    if (wasActive) _flush();
    _openTabs[i].saveTimer?.cancel();
    setState(() {
      _openTabs.removeAt(i);
      if (_openTabs.isEmpty) {
        _activeTabIndex = -1;
        _selected = null;
        _titleCtrl.clear();
        _bodyCtrl.clear();
        _preview = false;
      } else if (wasActive) {
        _activeTabIndex = i < _openTabs.length ? i : _openTabs.length - 1;
        _loadActiveTab();
      } else if (i < _activeTabIndex) {
        _activeTabIndex--;
      }
    });
  }

  void _select(Note n) {
    _closeFind();
    _hereFolder = n.folder;
    // If the note is already open in a tab, switch to it.
    final existingIdx = _openTabs.indexWhere((t) => t.noteId == n.id);
    if (existingIdx >= 0) {
      _switchToTab(existingIdx);
      return;
    }
    // Otherwise open in a new tab.
    _flush();
    _saveCurrentToTab();
    final tab = _TabEntry(noteId: n.id, title: n.title, body: n.body);
    setState(() {
      _openTabs.add(tab);
      _activeTabIndex = _openTabs.length - 1;
      _loadActiveTab();
    });
  }

  void _scheduleSave() {
    if (_activeTabIndex < 0 || _activeTabIndex >= _openTabs.length) return;
    final tab = _openTabs[_activeTabIndex];
    tab.saveTimer?.cancel();
    tab.saveTimer = Timer(const Duration(milliseconds: 800), _flush);
  }

  int _seenNotesRev = 0;

  // A note was edited on another device (phone, via the Pi). Open tabs with
  // no unsaved edits take the new text, so a later save here can't write the
  // old text back over it. A tab still waiting to save keeps its own text.
  void _takeExternalEdits() {
    final byId = {for (final n in widget.state.notes) n.id: n};
    var touched = false;
    for (var i = 0; i < _openTabs.length; i++) {
      final tab = _openTabs[i];
      final fresh = byId[tab.noteId];
      if (fresh == null || (tab.saveTimer?.isActive ?? false)) continue;
      if (tab.title == fresh.title && tab.body == fresh.body &&
          (i != _activeTabIndex || identical(_selected, fresh))) continue;
      tab.title = fresh.title;
      tab.body = fresh.body;
      if (i == _activeTabIndex) {
        _selected = fresh;
        if (_titleCtrl.text != fresh.title) _titleCtrl.text = fresh.title;
        if (_bodyCtrl.text != fresh.body) {
          final at = _bodyCtrl.selection.baseOffset;
          _bodyCtrl.text = fresh.body;
          if (at >= 0) {
            _bodyCtrl.selection = TextSelection.collapsed(offset: at.clamp(0, fresh.body.length));
          }
        }
      }
      touched = true;
    }
    if (touched) setState(() {});
  }

  void _flush() {
    final n = _selected;
    if (n == null) return;
    n.title = _titleCtrl.text;
    n.body = _bodyCtrl.text;
    if (_activeTabIndex >= 0 && _activeTabIndex < _openTabs.length) {
      _openTabs[_activeTabIndex].title = n.title;
      _openTabs[_activeTabIndex].body = n.body;
    }
    widget.state.saveNote(n);
    widget.state.reanchorFlagsOn(n);
  }

  // After any format change, restore focus so the selection stays highlighted.
  void _refocusAfterFormat() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bodyEditorKey.currentState?.refocusActive();
    });
  }

  // Returns the word boundaries [start, end) around [cursor] in [text].
  static (int, int) _wordBounds(String text, int cursor) {
    bool isWord(String c) {
      final code = c.codeUnitAt(0);
      return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) ||
             (code >= 48 && code <= 57) || c == '_' || c == "'";
    }
    var start = cursor;
    while (start > 0 && isWord(text[start - 1])) start--;
    var end = cursor;
    while (end < text.length && isWord(text[end])) end++;
    return (start, end);
  }

  void _wrapSel(String open, String close) {
    final ac = _activeCtrl;
    var sel = ac.selection;
    if (!sel.isValid) return;
    final text = ac.text;

    // Collapsed cursor: either toggle off (if inside a formatted span) or
    // expand to the whole word and apply.
    if (sel.isCollapsed) {
      final lineStart = sel.start > 0 ? text.lastIndexOf('\n', sel.start - 1) + 1 : 0;
      final lineEndRaw = text.indexOf('\n', sel.start);
      final lineEnd = lineEndRaw < 0 ? text.length : lineEndRaw;
      final line = text.substring(lineStart, lineEnd);
      final hm = RegExp(r'^(#{1,3})\s').firstMatch(line);
      final gcs = lineStart + (hm?.end ?? 0);
      final lineContent = line.substring(hm?.end ?? 0);
      final active = <String>{};
      _detectFormats(lineContent, gcs, sel, active);
      const names = {'**': 'bold', '*': 'italic', '`': 'code', '<u>': 'underline', '~~': 'strike'};
      if (active.contains(names[open])) {
        // Toggle off — remove the innermost enclosing markers.
        final markers = _findInnermostMarkers(text, sel, open, close);
        if (markers == null) return;
        final (mStart, mEnd) = markers;
        final stripped = text.substring(mStart + open.length, mEnd - close.length);
        final newText = text.replaceRange(mStart, mEnd, stripped);
        ac.value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(
            offset: (sel.start - open.length).clamp(0, newText.length),
          ),
        );
        _bodyEditorKey.currentState?.syncFromCtrl(ac);
        _refocusAfterFormat();
        _scheduleSave();
        return;
      }
      // Expand to word under cursor.
      final (wStart, wEnd) = _wordBounds(text, sel.start);
      if (wStart == wEnd) return; // cursor not on a word
      sel = TextSelection(baseOffset: wStart, extentOffset: wEnd);
    }

    final r = _applyFormat(text, sel.start, sel.end, open, close);
    if (r == null) return;
    final (newText, ns, ne) = r;
    ac.value = TextEditingValue(
      text: newText,
      selection: TextSelection(baseOffset: ns, extentOffset: ne),
    );

    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _refocusAfterFormat();
    _scheduleSave();
  }

  void _setHeading(int level) {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid) return;
    final lineStart = text.lastIndexOf('\n', sel.start > 0 ? sel.start - 1 : 0) + 1;
    final rest = text.substring(lineStart);
    final headingRe = RegExp(r'^(#{1,3})\s*');
    final existing = headingRe.firstMatch(rest);
    final strippedStart = lineStart + (existing?.end ?? 0);
    final existingLevel = existing?.group(1)?.length ?? 0;
    final newLevel = (level != 0 && existingLevel == level) ? 0 : level;
    final prefix = newLevel == 0 ? '' : '${'#' * newLevel} ';
    final newText = text.substring(0, lineStart) + prefix + text.substring(strippedStart);
    final delta = prefix.length - (existing?.end ?? 0);
    ac.value = TextEditingValue(
      text: newText,
      selection: TextSelection(
        baseOffset: (sel.baseOffset + delta).clamp(0, newText.length),
        extentOffset: (sel.extentOffset + delta).clamp(0, newText.length),
      ),
    );
    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _refocusAfterFormat();
    _scheduleSave();
    WidgetsBinding.instance.addPostFrameCallback((_) => _placeOverlay());
  }

  void _wrapSelCode() {
    final ac = _activeCtrl;
    final sel = ac.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    final text = ac.text;
    final inner = text.substring(sel.start, sel.end);
    final multiline = inner.contains('\n');
    final open = multiline ? '```\n' : '`';
    final close = multiline ? '\n```' : '`';
    _wrapSel(open, close);
  }

  void _toggleBullet() {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid) return;
    final lineStart = text.lastIndexOf('\n', sel.start > 0 ? sel.start - 1 : 0) + 1;
    final lineEndRaw = text.indexOf('\n', sel.start);
    final lineEnd = lineEndRaw < 0 ? text.length : lineEndRaw;
    final line = text.substring(lineStart, lineEnd);
    String newLine;
    int delta;
    if (RegExp(r'^(\s*)([-*]) ').hasMatch(line)) {
      final indentOnly = RegExp(r'^(\s*)').firstMatch(line)!.group(1)!;
      newLine = indentOnly + line.replaceFirst(RegExp(r'^(\s*)([-*]) '), '');
      delta = newLine.length - line.length;
    } else {
      newLine = '- $line';
      delta = 2;
    }
    ac.value = TextEditingValue(
      text: text.substring(0, lineStart) + newLine + text.substring(lineEnd),
      selection: TextSelection.collapsed(offset: (sel.start + delta).clamp(lineStart, lineStart + newLine.length)),
    );
    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _scheduleSave();
  }

  // Toolbar checklist button: turn the selected lines into checkboxes, or back.
  void _toggleChecklist() {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid) return;
    final a = _lineStartAt(text, sel.start);
    final e = text.indexOf('\n', sel.end);
    final b = e < 0 ? text.length : e;
    final lines = text.substring(a, b).split('\n');
    final allBoxes = lines.every((l) => _boxRe.hasMatch(l));
    final out = [
      for (final l in lines)
        if (allBoxes)
          l.replaceFirstMapped(_boxRe, (m) => m.group(1)!)
        else if (_boxRe.hasMatch(l))
          l
        else if (RegExp(r'^\s*[-*] ').hasMatch(l))
          l.replaceFirstMapped(RegExp(r'^(\s*)[-*] '), (m) => '${m.group(1)}- [ ] ')
        else
          l.replaceFirstMapped(RegExp(r'^(\s*)'), (m) => '${m.group(1)}- [ ] '),
    ].join('\n');
    final newText = text.replaceRange(a, b, out);
    ac.value = TextEditingValue(
      text: newText,
      selection: sel.isCollapsed && lines.length == 1
          ? TextSelection.collapsed(offset: (sel.start + out.length - lines.first.length).clamp(a, a + out.length))
          : TextSelection(baseOffset: a, extentOffset: a + out.length),
    );
    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _refocusAfterFormat();
    _scheduleSave();
  }

  void _toggleQuote() {
    final ac = _activeCtrl;
    final text = ac.text;
    final sel = ac.selection;
    if (!sel.isValid) return;
    final lineStart = text.lastIndexOf('\n', sel.start > 0 ? sel.start - 1 : 0) + 1;
    final lineEndRaw = text.indexOf('\n', sel.start);
    final lineEnd = lineEndRaw < 0 ? text.length : lineEndRaw;
    final line = text.substring(lineStart, lineEnd);
    String newLine;
    int delta;
    if (line.startsWith('> ')) {
      newLine = line.substring(2);
      delta = -2;
    } else {
      newLine = '> $line';
      delta = 2;
    }
    ac.value = TextEditingValue(
      text: text.substring(0, lineStart) + newLine + text.substring(lineEnd),
      selection: TextSelection.collapsed(offset: (sel.start + delta).clamp(lineStart, lineStart + newLine.length)),
    );
    _bodyEditorKey.currentState?.syncFromCtrl(ac);
    _scheduleSave();
  }

  Future<void> _pasteImageFromClipboard() async {
    final imgDir = widget.state.store.notesImagesDir;
    await imgDir.create(recursive: true);
    final ts = DateTime.now().millisecondsSinceEpoch;

    // Try TIFF first (macOS screenshots land as TIFF), then PNG
    for (final fmt in [('«class TIFF»', 'tiff'), ('«class PNGf»', 'png')]) {
      final cls = fmt.$1;
      final rawExt = fmt.$2;
      final rawOut = '${imgDir.path}/_paste_$ts.$rawExt';
      final script = '''
try
  set imgData to (the clipboard as $cls)
  set fp to (open for access POSIX file "$rawOut" with write permission)
  set eof fp to 0
  write imgData to fp
  close access fp
  return "ok"
on error msg
  try
    close access POSIX file "$rawOut"
  end try
  return "err: " & msg
end try''';
      final r = await Process.run('osascript', ['-e', script]);
      final out0 = (r.stdout as String).trim();
      if (out0 == 'ok' && File(rawOut).existsSync() && File(rawOut).lengthSync() > 0) {
        // Flutter can't decode TIFF — convert to PNG via sips (built into macOS)
        File finalFile;
        if (rawExt == 'tiff') {
          final pngOut = '${imgDir.path}/_paste_$ts.png';
          final conv = await Process.run('sips', ['-s', 'format', 'png', rawOut, '--out', pngOut]);
          if (conv.exitCode == 0 && File(pngOut).existsSync()) {
            // Strip Display P3 ICC profile — Flutter's image decoder renders P3 as black
            await Process.run('sips', ['--deleteProperty', 'profile', pngOut]);
          }
          try { File(rawOut).deleteSync(); } catch (_) {}
          if (conv.exitCode == 0 && File(pngOut).existsSync()) {
            finalFile = File(pngOut);
          } else {
            continue; // sips failed, try next clipboard format
          }
        } else {
          finalFile = File(rawOut);
        }
        try {
          await _saveImageFile(finalFile, 'png');
        } finally {
          try { finalFile.deleteSync(); } catch (_) {}
        }
        return;
      }
    }
    // Nothing in clipboard or write failed — tell the user
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No image in clipboard. Take a screenshot with ⌘⇧4 (saves to clipboard automatically), then press ⌘V here.'),
        duration: Duration(seconds: 4),
      ));
    }
  }

  Future<void> _saveImageFile(File src, String ext) async {
    final name = '${DateTime.now().millisecondsSinceEpoch}.$ext';
    final imgDir = widget.state.store.notesImagesDir;
    await imgDir.create(recursive: true);
    await src.copy('${imgDir.path}/$name');
    final img = '![{"w":300,"f":"none"}](images/$name)';
    final r = insertOwnLine(_bodyCtrl.text, _bodyEditorKey.currentState?.cursorOffset(), img);
    _bodyCtrl.value = TextEditingValue(text: r.text, selection: TextSelection.collapsed(offset: r.end));
    _scheduleSave();
    if (mounted) setState(() {});
    // The blocks were rebuilt: put the cursor back, on the line after the picture.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bodyEditorKey.currentState?.revealOffset((r.end + 1).clamp(0, r.text.length));
    });
  }

  static String _lastCardDeck = '';

  /// A new flag just right of the cursor (button click or ⌘⇧L).
  Future<void> _addFlag() async {
    final n = _selected;
    final ed = _bodyEditorKey.currentState;
    if (n == null || ed == null) return;
    final at = ed.newFlagSpot();
    await _dropFlag(null, at.x, at.y);
  }

  /// A flag dropped on the open note: moves [id], or makes a new one and asks its type.
  Future<void> _dropFlag(String? id, double x, double y) async {
    final s = widget.state;
    final n = _selected;
    if (n == null) return;
    final a = _bodyEditorKey.currentState?.anchorAt(y);
    if (id != null) {
      final f = s.noteFlags.where((f) => f.id == id).firstOrNull;
      if (f != null) await s.updateNoteFlag(f, x: x, y: y, line: a?.line, dy: a?.dy, anchor: a?.anchor);
      return;
    }
    // Put down first; click it afterwards for type and comment.
    await s.addNoteFlag(n.id, x, y, type: _lastFlagType, line: a?.line, dy: a?.dy ?? 0, anchor: a?.anchor ?? '');
  }

  static FlagType _lastFlagType = FlagType.general;
  bool _absorbQueued = false;

  /// Old inline ⚑ flags in the open note become placed flags at the same spot
  /// (General, their text as the comment), and the markers leave the text.
  void _absorbInlineFlags() {
    final n = _selected;
    final ed = _bodyEditorKey.currentState;
    if (n == null || ed == null || _preview) return;
    final body = _bodyCtrl.text;
    final fs = flagsIn(body);
    if (fs.isEmpty) return;
    final spots = [for (final f in fs) ed.spotAt(f.start)];
    if (spots.any((p) => p == null)) return; // not laid out yet
    widget.state.importNoteFlags([
      for (var i = 0; i < fs.length; i++)
        PlacedFlag(
          id: 'f${DateTime.now().microsecondsSinceEpoch}$i',
          noteId: n.id,
          x: spots[i]!.x,
          y: spots[i]!.y,
          comment: fs[i].text,
        ),
    ]);
    var next = body;
    for (final f in fs.reversed) {
      next = removeFlagAt(next, f.start);
    }
    _bodyCtrl.text = next;
    _flush();
    setState(() {});
  }
  DateTime _lastTyped = DateTime.fromMillisecondsSinceEpoch(0);

  bool _flagUndoFirst() {
    final s = widget.state;
    final t = s.lastFlagChange;
    return s.undoIsFlag && t != null && t.isAfter(_lastTyped);
  }

  Future<void> _editFlag(PlacedFlag f) async {
    await showFlagEditor(context, widget.state, f);
    _lastFlagType = f.type;
  }

  /// Current text of [n], including unsaved edits if it's the open note.
  String _liveBody(Note n) => _selected?.id == n.id ? _bodyCtrl.text : n.body;

  void _openFlag(Note n, NoteFlag f) {
    if (_selected?.id != n.id) _select(n);
    if (_preview) setState(() => _preview = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final now = flagsIn(_bodyCtrl.text).where((x) => x.text == f.text).firstOrNull;
      _bodyEditorKey.currentState?.revealOffset((now ?? f).start);
    });
  }

  Future<void> _resolveFlag(Note n, NoteFlag f) async {
    if (_selected?.id == n.id) {
      _bodyCtrl.text = removeFlagAt(_bodyCtrl.text, f.start);
      _flush();
    } else {
      n.body = removeFlagAt(n.body, f.start);
      for (final t in _openTabs) {
        if (t.noteId == n.id) t.body = n.body;
      }
      await widget.state.saveNote(n);
    }
    if (mounted) setState(() {});
  }

  bool _flagsExpanded = true;

  /// Every flag: placed flags (newest first), then old inline ⚑ flags as general.
  List<FlagItem> _flagItems() {
    final s = widget.state;
    final byId = {for (final n in s.notes) n.id: n};
    final placed = [for (final f in s.noteFlags) if (byId[f.noteId] != null) f]
      ..sort((a, b) => b.created.compareTo(a.created));
    return [
      for (final f in placed)
        FlagItem(note: byId[f.noteId]!, type: f.type, text: f.comment, placed: f),
      for (final n in s.notes)
        for (final f in flagsIn(_liveBody(n)))
          FlagItem(note: n, type: FlagType.general, text: f.text, inlineStart: f.start),
    ];
  }

  void _openFlagItem(FlagItem i) {
    final p = i.placed;
    if (p == null) {
      final f = flagsIn(_liveBody(i.note)).where((x) => x.start == i.inlineStart).firstOrNull;
      if (f != null) _openFlag(i.note, f);
      return;
    }
    if (_selected?.id != i.note.id) _select(i.note);
    if (_preview) setState(() => _preview = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _bodyEditorKey.currentState?.revealFlag(p));
    });
  }

  Future<void> _resolveFlagItem(FlagItem i) async {
    final p = i.placed;
    if (p != null) return widget.state.removeNoteFlag(p);
    final f = flagsIn(_liveBody(i.note)).where((x) => x.start == i.inlineStart).firstOrNull;
    if (f != null) await _resolveFlag(i.note, f);
  }

  int _tab = 0; // 0 = notes, 1 = flags, 2 = graph

  void _openFlagsBoard() => setState(() => _tab = 1);

  Widget _flagsScreen() => FlagsBoard(
        items: _flagItems,
        onOpen: (i) {
          setState(() => _tab = 0);
          WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _openFlagItem(i); });
        },
        onResolve: _resolveFlagItem,
        onMenu: (i, g) => showFlagMenu(context, widget.state, i.placed!, g),
        onMakeCard: (i) => makeCardFromFlag(context, widget.state, i.placed!),
        onReview: (items) => _startReview([for (final i in items) i.placed!.id]),
      );

  /// Study timer for the open note: start / pause, the time, and minutes studied.
  Widget _noteTimer(Note n) {
    final s = widget.state;
    final mine = s.timerNote == n.id;
    final busy = !mine && (s.studyTimerRunning || s.studyTimerSeconds > 0);
    final total = s.noteStudyMinutes(n.id);
    String hm(int m) => m >= 60 ? '${m ~/ 60}h ${m % 60}m' : '${m}m';
    final sec = s.studyTimerSeconds;
    final clock = '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';
    return HoverBuilder(builder: (_, hover) {
      final color = mine ? Palette.accent : (hover && !busy ? Palette.text : Palette.muted);
      return Tooltip(
        message: busy
            ? 'The timer is busy with ${s.timerNote != null ? 'another note' : s.timerHabit}'
            : mine
                ? (s.studyTimerRunning ? 'Pause' : 'Resume')
                : 'Study this note',
        child: InkWell(
          onTap: busy ? null : () => s.studyNote(n.id),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: mine ? Palette.accent.withValues(alpha: 0.5) : Colors.transparent),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(mine && s.studyTimerRunning ? Icons.pause_rounded : Icons.timer_outlined, size: 15, color: color),
              if (mine) ...[
                const SizedBox(width: 5),
                Text(clock, style: TextStyle(fontSize: 12, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Save session',
                  child: GestureDetector(
                    onTap: s.saveStudySession,
                    child: const Icon(Icons.check_rounded, size: 15, color: Palette.muted),
                  ),
                ),
              ],
              if (total > 0 && !mine) ...[
                const SizedBox(width: 5),
                Text(hm(total), style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ],
            ]),
          ),
        ),
      );
    });
  }

  // ── going through flags one by one ──
  List<String>? _review;
  int _reviewAt = 0;

  PlacedFlag? get _reviewFlag {
    final r = _review;
    if (r == null || _reviewAt >= r.length) return null;
    return widget.state.noteFlags.where((f) => f.id == r[_reviewAt]).firstOrNull;
  }

  void _startReview(List<String> ids) {
    if (ids.isEmpty) return;
    setState(() {
      _review = ids;
      _reviewAt = 0;
      _tab = 0;
    });
    _showReviewFlag();
  }

  void _showReviewFlag() {
    final f = _reviewFlag;
    if (f == null) {
      setState(() => _review = null);
      return;
    }
    final note = widget.state.notes.where((n) => n.id == f.noteId).firstOrNull;
    if (note == null) return _reviewNext();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openFlagItem(FlagItem(note: note, type: f.type, text: f.comment, placed: f));
    });
  }

  void _reviewNext() {
    final r = _review;
    if (r == null) return;
    // Skip flags removed meanwhile.
    var i = _reviewAt + 1;
    while (i < r.length && !widget.state.noteFlags.any((f) => f.id == r[i])) {
      i++;
    }
    setState(() => _reviewAt = i);
    if (i >= r.length) {
      setState(() => _review = null);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(duration: Duration(seconds: 2), content: Text('All flags gone through')));
      return;
    }
    _showReviewFlag();
  }

  Widget _reviewBar() {
    final f = _reviewFlag;
    final r = _review;
    if (f == null || r == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
      decoration: const BoxDecoration(
        color: Palette.panelHi,
        border: Border(top: BorderSide(color: Palette.line)),
      ),
      child: Row(children: [
        FlagMark.icon(f.type, size: 15),
        const SizedBox(width: 8),
        Text('${f.type.label}  ·  ${_reviewAt + 1} of ${r.length}',
            style: const TextStyle(fontSize: 12, color: Palette.muted)),
        const SizedBox(width: 14),
        Expanded(
          child: Text(f.comment, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Palette.text)),
        ),
        TextButton(
          onPressed: () async {
            if (await makeCardFromFlag(context, widget.state, f)) _reviewNext();
          },
          child: const Text('Make card'),
        ),
        TextButton(
          onPressed: () async {
            await widget.state.removeNoteFlag(f);
            _reviewNext();
          },
          child: const Text('Done'),
        ),
        FilledButton(onPressed: _reviewNext, child: const Text('Next')),
        const SizedBox(width: 4),
        IconButton(
          icon: const Icon(Icons.close, size: 16),
          tooltip: 'Stop',
          color: Palette.muted,
          onPressed: () => setState(() => _review = null),
        ),
      ]),
    );
  }

  Widget _flagsPanel() {
    final items = _flagItems();
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      InkWell(
        onTap: () => setState(() => _flagsExpanded = !_flagsExpanded),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 10, 4),
          child: Row(children: [
            const Icon(Icons.flag_outlined, size: 14, color: Palette.muted),
            const SizedBox(width: 6),
            Expanded(child: Text('FLAGS  ·  ${items.length}', style: Txt.label,
                maxLines: 1, overflow: TextOverflow.ellipsis)),
            IconButton(
              icon: const Icon(Icons.open_in_full, size: 13),
              tooltip: 'Open Flags',
              color: Palette.muted,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              onPressed: _openFlagsBoard,
            ),
            Icon(_flagsExpanded ? Icons.expand_less : Icons.expand_more, size: 14, color: Palette.muted),
          ]),
        ),
      ),
      if (_flagsExpanded)
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          // The last rows fade out, so a long list reads as "scroll for more"
          // instead of an entry cut in half.
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: [0, 0.82, 1],
            ).createShader(r),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 18), children: [
            for (final i in items)
              InkWell(
                onTap: () => _openFlagItem(i),
                onSecondaryTapDown: i.placed == null
                    ? null
                    : (d) => showFlagMenu(context, widget.state, i.placed!, d.globalPosition),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 5, 6, 5),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1, right: 6),
                      child: Icon(Icons.flag, size: 13, color: flagColor(i.type)),
                    ),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      WordText(i.text.isEmpty ? i.type.label : i.text,
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Palette.text)),
                      WordText(i.note.title.isEmpty ? '(no title)' : i.note.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10, color: Palette.muted)),
                    ])),
                    IconButton(
                      icon: const Icon(Icons.check, size: 14),
                      tooltip: 'Remove flag',
                      color: Palette.muted,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                      onPressed: () => _resolveFlagItem(i),
                    ),
                  ]),
                ),
              ),
          ]),
          ),
        ),
      const Divider(height: 1, color: Palette.line),
    ]);
  }

  Future<void> _renameFolder(String folder) async {
    final ctrl = TextEditingController(text: folder.split('/').last);
    ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename folder'),
        content: SizedBox(
          width: 360,
          child: TextField(
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name', isDense: true),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Rename')),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || !mounted) return;
    final err = await widget.state.renameFolder(folder, name);
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    // Keep it (and any open subfolders) expanded under the new name.
    final i = folder.lastIndexOf('/');
    final newPath = i < 0 ? name.trim() : '${folder.substring(0, i)}/${name.trim()}';
    setState(() {
      final moved = {
        for (final f in _expandedFolders)
          f == folder ? newPath : f.startsWith('$folder/') ? '$newPath/${f.substring(folder.length + 1)}' : f,
      };
      _expandedFolders..clear()..addAll(moved);
    });
  }

  Future<void> _linkFolderDeck(String folder) async {
    final s = widget.state;
    final decks = ({
      ...s.flashcardDecks,
      ...s.ankiCards.map((c) => c.deck).where((d) => d.isNotEmpty),
    }.toList()..sort());
    final current = s.settings.folderDecks[folder] ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _DeckLinkDialog(folder: folder.split('/').last, decks: decks, current: current),
    );
    if (result == null) return;
    await s.linkFolderDeck(folder, result);
  }

  // New flashcard without leaving the note. Selected text becomes the front.
  Future<void> _newFlashcard() async {
    final ac = _activeCtrl;
    final sel = ac.selection;
    var front = sel.isValid && !sel.isCollapsed ? sel.textInside(ac.text) : '';
    front = front
        .replaceAll(RegExp(r'\*\*|~~|`|</?u>|</?kw>|\[\[|\]\]'), '')
        .replaceAll(RegExp(r'(^|\n)\s*([-*] (\[[ xX]\] )?|#{1,3} |> )'), r'$1')
        .replaceAll('*', '')
        .trim();
    final s = widget.state;
    final folder = _selected?.folder ?? '';
    final suggested = s.defaultDeckForFolder(folder);
    final deck = await showNewCardDialog(context, s,
        front: front, deck: suggested.isNotEmpty ? suggested : _lastCardDeck);
    if (deck == null || !mounted) return;
    _lastCardDeck = deck;
    // A folder with no working link remembers the deck picked for it.
    final linked = s.deckForFolder(folder);
    if (folder.isNotEmpty && deck.isNotEmpty && (linked.isEmpty || !s.allDecks.contains(linked))) {
      await s.linkFolderDeck(folder, deck);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(deck.isEmpty ? 'Card added.' : 'Card added to $deck.'),
      duration: const Duration(seconds: 2),
    ));
    _bodyEditorKey.currentState?.refocusActive();
  }

  Future<void> _insertImage() async {
    final result = await Process.run('osascript', [
      '-e', 'POSIX path of (choose file of type {"public.image"} with prompt "Pick an image")'
    ]);
    final path = (result.stdout as String).trim();
    if (path.isEmpty) return;
    final ext = path.split('.').last.toLowerCase();
    await _saveImageFile(File(path), ext);
  }

  /// A new note in [folder] (default: the folder you're in), opened with the
  /// cursor in its title.
  Future<void> _newNote({String? folder}) async {
    _flush();
    _saveCurrentToTab();
    final f = folder ?? _hereFolder;
    final n = await widget.state.createNote(folder: f);
    final tab = _TabEntry(noteId: n.id, title: n.title, body: n.body);
    setState(() {
      if (f.isNotEmpty) {
        // Open the folder (and its parents) so the new note shows under it.
        final parts = f.split('/');
        for (var i = 1; i <= parts.length; i++) {
          _expandedFolders.add(parts.take(i).join('/'));
        }
      }
      _hereFolder = f;
      _preview = false;
      _openTabs.add(tab);
      _activeTabIndex = _openTabs.length - 1;
      _loadActiveTab();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _titleFocus.requestFocus();
    });
  }

  Future<void> _newFolder({String parentPath = ''}) async {
    var input = '';
    final title = parentPath.isEmpty ? 'New folder' : 'New subfolder in "${parentPath.split('/').last}"';
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
            title: Text(title),
            content: TextField(
              cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Folder name'),
              onChanged: (v) => input = v,
              onSubmitted: (v) {
                final n = v.trim();
                if (n.isNotEmpty) Navigator.pop(ctx, n);
              },
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              TextButton(
                onPressed: () {
                  final n = input.trim();
                  if (n.isNotEmpty) Navigator.pop(ctx, n);
                },
                child: const Text('Create'),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    if (name != null && name.isNotEmpty) {
      final fullPath = parentPath.isEmpty ? name : '$parentPath/$name';
      await widget.state.createFolder(fullPath);
      if (!mounted) return;
      setState(() {
        if (parentPath.isNotEmpty) _expandedFolders.add(parentPath);
        _expandedFolders.add(fullPath);
      });
    }
  }

  Future<void> _deleteFolder(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete folder "$name"?'),
        content: const Text('Notes inside will be moved to root.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Palette.bad)),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (ok == true) await widget.state.deleteFolder(name);
  }

  Future<void> _deleteNote(Note n) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('"${n.title}" will be permanently deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Palette.bad)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // Close any tabs showing this note.
    for (var i = _openTabs.length - 1; i >= 0; i--) {
      if (_openTabs[i].noteId == n.id) {
        if (i == _activeTabIndex) _openTabs[i].saveTimer?.cancel();
        _openTabs.removeAt(i);
        if (i <= _activeTabIndex) _activeTabIndex--;
      }
    }
    if (_openTabs.isEmpty) {
      _activeTabIndex = -1;
      setState(() { _selected = null; _titleCtrl.clear(); _bodyCtrl.clear(); _preview = false; });
    } else {
      _activeTabIndex = _activeTabIndex.clamp(0, _openTabs.length - 1);
      setState(() { _loadActiveTab(); });
    }
    await widget.state.deleteNote(n);
  }

  Future<void> _pickFolder(Note note) async {
    // Same order as the sidebar: each folder followed by its subfolders.
    final all = widget.state.noteFolders;
    String parentOf(String p) => p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';
    final folders = <String>[];
    void addUnder(String parent) {
      for (final f in all.where((f) => parentOf(f) == parent).toList()..sort(widget.state.compareFolders)) {
        folders.add(f);
        addUnder(f);
      }
    }
    addUnder('');
    final chosen = await showDialog<String>(
      context: context,
      builder: (_) => _FolderPickerDialog(
        folders: folders,
        current: note.folder,
      ),
    );
    if (chosen == null) return;
    _flush();
    await widget.state.setNoteFolder(note, chosen);
    setState(() {});
  }

  void _openLinkAtCursor() {
    final ac = _activeCtrl;
    final pos = ac.selection.baseOffset;
    final text = ac.text;
    for (final m in RegExp(r'\[\[(.+?)\]\]').allMatches(text)) {
      if (pos >= m.start && pos <= m.end) {
        final title = m.group(1)!;
        final note = widget.state.notes
            .where((n) => n.title.toLowerCase() == title.toLowerCase())
            .firstOrNull;
        if (note != null) _select(note);
        return;
      }
    }
  }

  Future<void> _addToKeyword(String phrase) => addPhraseToKeyword(context, widget.state, phrase);

  void _addKeyword() {
    final ac = _activeCtrl;
    var sel = ac.selection;
    final n = _selected;
    if (n == null || !sel.isValid) return;
    final text = ac.text;

    // Toggle: if cursor/selection overlaps an existing <kw>...</kw>, remove it.
    final checkPos = sel.isCollapsed ? sel.start : ((sel.start + sel.end) ~/ 2);
    final kwRe = RegExp(r'<kw>(.+?)</kw>');
    for (final m in kwRe.allMatches(text)) {
      if (checkPos >= m.start && checkPos <= m.end) {
        final kwWord = m.group(1)!;
        for (final k in widget.state.keywordsFor(n).where((k) => k.word == kwWord).toList()) {
          widget.state.deleteKeyword(k);
        }
        final newText = text.replaceRange(m.start, m.end, kwWord);
        ac.value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(
            offset: (sel.start - (sel.start > m.start ? '<kw>'.length : 0)).clamp(0, newText.length),
          ),
        );
        _bodyEditorKey.currentState?.syncFromCtrl(ac);
        _scheduleSave();
        return;
      }
    }

    // Collapsed cursor: expand to word under cursor.
    if (sel.isCollapsed) {
      final (wStart, wEnd) = _wordBounds(text, sel.start);
      if (wStart == wEnd) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Place cursor on a word to keyword it')));
        return;
      }
      sel = TextSelection(baseOffset: wStart, extentOffset: wEnd);
    }

    var word = text.substring(sel.start, sel.end).trim();
    if (word.isEmpty) return;

    // If the selection is inside a code span (`word`), strip the backtick markers
    // so <kw> is placed outside them (code spans render literally).
    var kwStart = sel.start;
    var kwEnd   = sel.end;
    if (kwStart > 0 && kwEnd < text.length &&
        text[kwStart - 1] == '`' && text[kwEnd] == '`') {
      kwStart--;
      kwEnd++;
    } else if (word.startsWith('`') && word.endsWith('`') && word.length > 2) {
      word = word.substring(1, word.length - 1);
      kwStart = sel.start;
      kwEnd   = sel.end;
    }

    final owner = widget.state.keywordWithAlias(word);
    if (owner != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('"$word" is part of "${owner.word}"')));
      return;
    }

    // Prevent duplicate.
    final duplicate = widget.state.keywordsFor(n)
        .any((k) => k.word.toLowerCase() == word.toLowerCase());
    if (duplicate) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('"$word" is already a keyword')));
      return;
    }

    // Add to keyword list.
    final ctxStart = (kwStart - 60).clamp(0, text.length);
    final ctxEnd   = (kwEnd   + 60).clamp(0, text.length);
    final ctxStr   = text.substring(ctxStart, ctxEnd).replaceAll('\n', ' ');
    widget.state.addKeyword(word, context: ctxStr, noteId: n.id, noteTitle: n.title);

    // For short selections wrap in <kw>...</kw>; for long ones (paragraphs/sentences)
    // just add to the keyword list without cluttering the note text.
    if (word.length <= 80) {
      final replacement = '<kw>$word</kw>';
      final newText = text.replaceRange(kwStart, kwEnd, replacement);
      ac.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: kwStart + replacement.length),
      );
      _bodyEditorKey.currentState?.syncFromCtrl(ac);
      _scheduleSave();
    }
  }

  /// Moves [folder] into another folder, or to the top level.
  Future<void> _moveFolderTo(String folder) async {
    final s = widget.state;
    final parent = folder.contains('/') ? folder.substring(0, folder.lastIndexOf('/')) : '';
    final name = folder.split('/').last;
    final targets = [
      if (parent.isNotEmpty) '',
      for (final f in s.allFolderPaths.toList()..sort(naturalCompare))
        if (f != folder && !f.startsWith('$folder/') && f != parent) f,
    ];
    final to = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Move “$name” to'),
        children: [
          SizedBox(
            width: 340,
            height: 360,
            child: ListView(children: [
              for (final f in targets)
                ListTile(
                  dense: true,
                  leading: Icon(f.isEmpty ? Icons.vertical_align_top : Icons.folder_outlined, size: 16, color: Palette.muted),
                  title: Text(f.isEmpty ? 'Top level' : f, style: const TextStyle(fontSize: 13)),
                  onTap: () => Navigator.pop(ctx, f),
                ),
            ]),
          ),
        ],
      ),
    );
    if (to == null) return;
    final dest = to.isEmpty ? name : '$to/$name';
    if (s.allFolderPaths.contains(dest)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('There is already a folder called “$name” there')));
      }
      return;
    }
    await s.moveFolder(folder, to);
  }

  void _buildFolderWidgets(
    List<Widget> out,
    Set<String> allFolders,
    List<Note> allNotes,
    String parentPath,
    int depth,
  ) {
    final prefix = parentPath.isEmpty ? '' : '$parentPath/';
    final children = allFolders
        .where((f) {
          if (!f.startsWith(prefix)) return false;
          final rest = f.substring(prefix.length);
          return rest.isNotEmpty && !rest.contains('/');
        })
        .toList()..sort(widget.state.compareFolders);
    for (final folder in children) {
      final name = folder.split('/').last;
      // The folder's own notes (drawn under it) and the count, which includes subfolders.
      final folderNotes = allNotes.where((n) => n.folder == folder).toList();
      final countAll = allNotes.where((n) => n.folder == folder || n.folder.startsWith('$folder/')).length;
      final expanded = _expandedFolders.contains(folder);
      out.add(_FolderRow(
        key: ValueKey('folder:$folder'),
        name: name,
        fullPath: folder,
        depth: depth,
        noteCount: countAll,
        dueDeck: widget.state.deckOfFolder(folder),
        due: widget.state.dueInDeck(widget.state.deckOfFolder(folder)),
        expanded: expanded,
        onToggle: () => setState(() {
          if (expanded) {
            _expandedFolders.remove(folder);
            // Closing the folder you're in: you're back in its parent.
            if (_hereFolder == folder || _hereFolder.startsWith('$folder/')) {
              _hereFolder = folder.contains('/') ? folder.substring(0, folder.lastIndexOf('/')) : '';
            }
          } else {
            _expandedFolders.add(folder);
            _hereFolder = folder;
          }
        }),
        onNewNote: () => _newNote(folder: folder),
        onDrop: (note) => widget.state.setNoteFolder(note, folder),
        onFolderDrop: (fromPath) {
          if (fromPath != folder) widget.state.moveFolder(fromPath, folder);
        },
        onFolderPlace: (fromPath, after) => widget.state.placeFolder(fromPath, folder, after: after),
        onMoveBy: (d) => widget.state.moveFolderBy(folder, d),
        onMoveTo: () => _moveFolderTo(folder),
        onDelete: () => _deleteFolder(folder),
        linkedDeck: widget.state.settings.folderDecks[folder] ?? '',
        onLinkDeck: () => _linkFolderDeck(folder),
        onRename: () => _renameFolder(folder),
      ));
      if (expanded) {
        _buildFolderWidgets(out, allFolders, allNotes, folder, depth + 1);
        for (final n in folderNotes) {
          out.add(_draggableNote(n, indent: depth + 1));
        }
        final hasSubFolders = allFolders.any((f) => f.startsWith('$folder/'));
        if (folderNotes.isEmpty && !hasSubFolders) {
          out.add(Padding(
            padding: EdgeInsets.only(left: 14.0 + (depth + 1) * 14.0, top: 6, bottom: 6),
            child: const Text('Empty — drag a note here',
                style: TextStyle(fontSize: 11, color: Palette.muted)),
          ));
        }
      }
      // No lines between folders (Andre: the list felt heavy); a little air
      // after each top-level folder instead.
      if (depth == 0) out.add(const SizedBox(height: 4));
    }
  }

  Widget _draggableNote(Note note, {required int indent, String? snippet}) {
    final s = widget.state;
    // Search results are a flat list: no reordering there.
    if (snippet != null || _search.isNotEmpty) return _noteDraggable(note, indent: indent, snippet: snippet);
    return _NoteDropTarget(
      key: ValueKey('nd:${note.id}'),
      note: note,
      onPlace: (from, after) => s.placeNote(from, note, after: after),
      builder: (edge) => _noteDraggable(note, indent: indent, dropEdge: edge),
    );
  }

  Widget _noteDraggable(Note note, {required int indent, String? snippet, int dropEdge = 0}) {
    final s = widget.state;
    return Draggable<Note>(
      data: note,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          width: 190,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Palette.panelHi,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Palette.accent.withValues(alpha: 0.5)),
          ),
          child: WordText(
            note.title.isEmpty ? 'Untitled' : note.title,
            style: const TextStyle(fontSize: 12, color: Palette.text),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.4,
        child: _NoteRow(
          note: note,
          selected: false,
          openInTab: false,
          pinned: false,
          indent: indent,
          onTap: () {},
          onDelete: () {},
          onPin: () {},
        ),
      ),
      child: _NoteRow(
        note: note,
        selected: _selected?.id == note.id,
        openInTab: _selected?.id != note.id && _openTabs.any((t) => t.noteId == note.id),
        pinned: s.isNotePinned(note),
        indent: indent,
        snippet: snippet,
        dropEdge: dropEdge,
        onTap: () => _select(note),
        onDelete: () => _deleteNote(note),
        onPin: () => s.toggleNotePin(note),
        onMove: () => _pickFolder(note),
        onMoveBy: snippet != null || _search.isNotEmpty ? null : (d) => s.moveNoteBy(note, d),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_tab == 0) return _buildNotes(context);
    // Flags (from the FLAGS header's expand icon) or the graph (NOTES header), full screen.
    if (_tab == 2) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 28, 0),
          child: Row(children: [
            TextButton.icon(
              onPressed: () => setState(() => _tab = 0),
              icon: const Icon(Icons.close_fullscreen, size: 15),
              label: const Text('Notes'),
              style: TextButton.styleFrom(foregroundColor: Palette.muted),
            ),
            const SizedBox(width: 10),
            Text('GRAPH  ·  ${widget.state.notes.length} NOTES', style: Txt.label),
          ]),
        ),
        Expanded(
          child: NoteGraphView(
            state: widget.state,
            onOpen: (n) {
              setState(() => _tab = 0);
              WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _select(n); });
            },
          ),
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 28, 0),
        child: Row(children: [
          TextButton.icon(
            onPressed: () => setState(() => _tab = 0),
            icon: const Icon(Icons.close_fullscreen, size: 15),
            label: const Text('Notes'),
            style: TextButton.styleFrom(foregroundColor: Palette.muted),
          ),
          const SizedBox(width: 10),
          Text('FLAGS  ·  ${_flagItems().length}', style: Txt.label),
        ]),
      ),
      Expanded(child: _flagsScreen()),
    ]);
  }

  Widget _buildNotes(BuildContext context) {
    final s = widget.state;
    final req = s.openNoteRequest;
    if (req != null) {
      s.openNoteRequest = null;
      final find = s.openNoteFind, at = s.openNoteFindIndex;
      s.openNoteFind = null;
      final n = s.notes.where((x) => x.id == req).firstOrNull;
      if (n != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() => _tab = 0);
          _select(n);
          if (find != null) {
            // Open the find bar on that text and show the match picked.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _findCtrl.text = find;
              _openFind();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || _matches.isEmpty) return;
                setState(() => _matchIdx = at.clamp(0, _matches.length - 1));
                _bodyEditorKey.currentState?.showFinds(_matches, _matchIdx);
              });
            });
          }
        });
      }
    }
    // Only keywords that link in this note's folder (see core/keyword_graph.dart).
    final here = _selected == null ? s.keywords : s.keywordsLinkingIn(_selected!.folder);
    KeywordHighlight.update(here.map((k) => k.word),
        aliases: {for (final k in here) for (final a in k.aliases) a: k.word});
    final skip = _selected == null ? const <String>{} : s.unlinkedWords(_selected!);
    final kwSig = '${KeywordHighlight._sig}#${(skip.toList()..sort()).join('|')}';
    KeywordHighlight.skip = skip;
    if (!_absorbQueued && !_preview && _selected != null && _bodyCtrl.text.contains('⚑<!--flag:')) {
      _absorbQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _absorbQueued = false;
          if (mounted) _absorbInlineFlags();
        });
      });
    }
    if (kwSig != _kwSig) {
      final first = _kwSig.isEmpty;
      _kwSig = kwSig;
      if (!first) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _bodyEditorKey.currentState?.redraw();
        });
      }
    }
    if (s.notesRev != _seenNotesRev) {
      _seenNotesRev = s.notesRev;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _takeExternalEdits();
      });
    }
    final folders = s.noteFolders;
    final allNotes = List.of(s.notes)..sort(s.compareNotes);

    // When searching: show flat list of all matching notes, no folder grouping
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      final results = allNotes.where((n) =>
          n.title.toLowerCase().contains(q) || n.body.toLowerCase().contains(q)).toList();

      String? _bodySnippet(Note n) {
        final body = n.body;
        final idx = body.toLowerCase().indexOf(q);
        if (idx < 0) return null;
        final start = (idx - 60).clamp(0, body.length);
        final end   = (idx + q.length + 60).clamp(0, body.length);
        final raw   = body.substring(start, end).replaceAll('\n', ' ')
            .replaceAll(RegExp(r'\*\*|~~|</?u>|</?kw>|</?(center|right)>|`'), '')
            .replaceAll('*', '');
        return '…${raw.trim()}…';
      }

      return _buildShell(
        content: results.isEmpty
            ? const Center(child: Text('No results.', style: TextStyle(color: Palette.muted, fontSize: 12)))
            : ListView.separated(
                itemCount: results.length,
                separatorBuilder: (_, __) => const Divider(height: 1, color: Palette.line),
                itemBuilder: (_, i) {
                  final n = results[i];
                  final inBody = !n.title.toLowerCase().contains(q);
                  return _draggableNote(n, indent: 0,
                      snippet: inBody ? _bodySnippet(n) : null);
                },
              ),
      );
    }

    // Tree-view: folders (expanded/collapsed) then root notes
    final rootNotes = allNotes.where((n) => n.folder.isEmpty).toList();
    final hasAnything = allNotes.isNotEmpty || folders.isNotEmpty;

    // Build tree items recursively
    final allFolders = folders.toSet();
    final items = <Widget>[];
    _buildFolderWidgets(items, allFolders, allNotes, '', 0);
    for (final n in rootNotes) {
      items.add(_draggableNote(n, indent: 0));
    }

    return _buildShell(
      content: !hasAnything
          ? const Center(
              child: Text('No notes yet.\nPress + to create one.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Palette.muted, fontSize: 12)))
          : items.isEmpty
              ? const SizedBox()
              : ListView(children: items),
    );
  }

  Widget _buildShell({required Widget content}) {
    final Widget editorBody = _selected == null
        ? const Center(
            child: Text('Select a note to edit',
                style: TextStyle(color: Palette.muted, fontSize: 13)))
        : Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                        controller: _titleCtrl,
                        focusNode: _titleFocus,
                        // Enter: on to the body.
                        onSubmitted: (_) => _bodyEditorKey.currentState?.revealOffset(0),
                        contextMenuBuilder: (ctx, es) => AdaptiveTextSelectionToolbar.buttonItems(
                          anchors: es.contextMenuAnchors,
                          buttonItems: [
                            ...Spell.menuItems(_titleCtrl, es, onLearned: _titleCtrl.respell),
                            ...es.contextMenuButtonItems,
                          ],
                        ),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w600),
                        decoration: const InputDecoration(
                          hintText: 'Title',
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                        onChanged: (_) => _scheduleSave(),
                      ),
                    ),
                    _noteTimer(_selected!),
                    const SizedBox(width: 10),
                    Text('$_wordCount w',
                        style: const TextStyle(fontSize: 11, color: Palette.muted)),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: _fullscreen ? 'Exit fullscreen' : 'Fullscreen',
                      child: IconButton(
                        icon: Icon(_fullscreen ? Icons.fullscreen_exit : Icons.fullscreen, size: 18),
                        color: _fullscreen ? Palette.accent : Palette.muted,
                        onPressed: () {
                          final next = !_fullscreen;
                          setState(() => _fullscreen = next);
                          widget.onFullscreenChange?.call(next);
                        },
                      ),
                    ),
                    Tooltip(
                      message: _preview ? 'Edit' : 'Preview',
                      child: IconButton(
                        icon: Icon(_preview ? Icons.edit_outlined : Icons.visibility_outlined, size: 18),
                        color: _preview ? Palette.accent : Palette.muted,
                        onPressed: () => setState(() => _preview = !_preview),
                      ),
                    ),
                    Tooltip(
                      message: _selected!.folder.isEmpty
                          ? 'Move to folder'
                          : 'Folder: ${_selected!.folder}',
                      child: IconButton(
                        icon: Icon(
                          _selected!.folder.isEmpty
                              ? Icons.folder_outlined
                              : Icons.folder,
                          size: 18),
                        color: _selected!.folder.isEmpty ? Palette.muted : Palette.accent,
                        onPressed: () => _pickFolder(_selected!),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Palette.line),
              if (!_preview)
                ValueListenableBuilder<Set<String>>(
                  valueListenable: _activeFormats,
                  builder: (_, active, __) => _NoteRibbon(
                    active:      active,
                    onBold:      () => _wrapSel('**', '**'),
                    onItalic:    () => _wrapSel('*', '*'),
                    onUnderline: () => _wrapSel('<u>', '</u>'),
                    onStrike:    () => _wrapSel('~~', '~~'),
                    onH: _setHeading,
                    onBullet:    _toggleBullet,
                    onQuote:     _toggleQuote,
                    onCode:      _wrapSelCode,
                    onImage:     _insertImage,
                    onPaste:     _pasteImageFromClipboard,
                    onTable:     () => _bodyEditorKey.currentState
                        ?.insertTable(NoteTable.starter().toMarkdown()),
                    onChecklist: _toggleChecklist,
                    onCard:      _newFlashcard,
                    onFlag:      _addFlag,
                    onKeyword:   _addKeyword,
                    onAlign:     _setAlign,
                  ),
                ),
              if (_findOpen && !_preview) _findBar(),
              Expanded(
                child: _preview
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                        child: _MarkdownView(
                          text: _bodyCtrl.text,
                          flags: widget.state.flagsOn(_selected!.id),
                          onFlagTap: _editFlag,
                          onFlagMenu: (f, g) => showFlagMenu(context, widget.state, f, g),
                          imagesRoot: '${widget.state.store.root}/data/notes',
                          onUpdateText: (t) {
                            _bodyCtrl.text = t;
                            _scheduleSave();
                            setState(() {});
                          },
                          notes: widget.state.notes,
                          onOpenNote: (title) {
                            final note = widget.state.notes
                                .where((n) => n.title.toLowerCase() == title.toLowerCase())
                                .firstOrNull;
                            if (note != null) _select(note);
                          },
                        ),
                      )
                    : _NoteBodyEditor(
                        key: _bodyEditorKey,
                        controller: _bodyCtrl,
                        firstFocus: _bodyFocus,
                        imagesRoot: '${widget.state.store.root}/data/notes',
                        onChanged: () { _lastTyped = DateTime.now(); _scheduleSave(); setState(() {}); },
                        onKeyEvent: _handleKey,
                        onSelectionChanged: _updateActiveFormats,
                        keywords: widget.state.keywords,
                        flags: _selected == null ? const [] : widget.state.flagsOn(_selected!.id),
                        onDropFlag: _dropFlag,
                        onFlagTap: _editFlag,
                        onFlagMenu: (f, g) => showFlagMenu(context, widget.state, f, g),
                        onAnchorFlags: (list) => widget.state.anchorNoteFlags(list),
                        activeFlag: _reviewFlag?.id,
                        onSetLinked: (word, linked) {
                          final n = _selected;
                          if (n != null) widget.state.setKeywordLinked(n, word, linked);
                        },
                        onAddAlias: _addToKeyword,
                        onCopy: (cut) => _copySelection(cut: cut),
                        onPasteText: _smartPaste,
                        notes: widget.state.notes,
                        onOpenNote: _select,
                      ),
              ),
              if (_review != null) _reviewBar(),
              _KeywordsDivider(
                onDelta: (dy) => setState(() {
                  _keywordsHeight = (_keywordsHeight - dy).clamp(60.0, 400.0);
                }),
                onToggle: () => setState(() => _keywordsExpanded = !_keywordsExpanded),
              ),
              _KeywordsSection(
                state: widget.state,
                note: _selected!,
                expanded: _keywordsExpanded,
                height: _keywordsHeight,
                onToggle: () =>
                    setState(() => _keywordsExpanded = !_keywordsExpanded),
              ),
              _BacklinksSection(
                currentNote: _selected!,
                allNotes: widget.state.notes,
                onOpen: _select,
              ),
            ],
          );

    // Cmd+F anywhere in the note view (title, list), not just in the text.
    final editor = CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _openFind},
      child: editorBody,
    );
    if (_fullscreen) return editor;

    return Row(
      children: [
        // ---- left: note list ----
        SizedBox(
          width: _listWidth,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                child: Row(
                  children: [
                    const Text('NOTES', style: Txt.label),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.hub_outlined, size: 17),
                      tooltip: 'Graph',
                      color: Palette.muted,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      onPressed: () => setState(() => _tab = 2),
                    ),
                    IconButton(
                      icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                      tooltip: 'New folder',
                      color: Palette.muted,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      onPressed: _newFolder,
                    ),
                    IconButton(
                      icon: const Icon(Icons.add, size: 20),
                      tooltip: 'New note',
                      color: Palette.accent,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      onPressed: _newNote,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: TextField(
                  cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                  controller: _searchCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Search notes…',
                    hintStyle: const TextStyle(fontSize: 12, color: Palette.muted),
                    prefixIcon: const Icon(Icons.search, size: 15, color: Palette.muted),
                    suffixIcon: _search.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 14),
                            color: Palette.muted,
                            padding: EdgeInsets.zero,
                            onPressed: () { _searchCtrl.clear(); setState(() => _search = ''); },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 7),
                    filled: true,
                    fillColor: Palette.empty,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.line)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.line)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.accent)),
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              const Divider(height: 1, color: Palette.line),
              _flagsPanel(),
              Expanded(child: content),
            ],
          ),
        ),
        // ---- sidebar resize handle ----
        _SidebarResizeHandle(
          onDelta: (dx) => setState(() {
            _listWidth = (_listWidth + dx).clamp(160.0, 480.0);
          }),
        ),
        // ---- right: tab bar + editor ----
        Expanded(
          child: Column(
            children: [
              if (_openTabs.isNotEmpty) _buildTabBar(),
              Expanded(child: editor),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTabBar() {
    return Container(
      height: 34,
      decoration: const BoxDecoration(
        color: Palette.panel,
        border: Border(bottom: BorderSide(color: Palette.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < _openTabs.length; i++) _buildTab(i),
          ],
        ),
      ),
    );
  }

  Widget _buildTab(int i) {
    final tab = _openTabs[i];
    final active = i == _activeTabIndex;
    return GestureDetector(
      onTap: () => _switchToTab(i),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: const BoxConstraints(maxWidth: 160),
          padding: const EdgeInsets.only(left: 12, right: 6, top: 0, bottom: 0),
          decoration: BoxDecoration(
            color: active ? Palette.panelHi : Colors.transparent,
            border: Border(
              bottom: BorderSide(
                color: active ? Palette.accent : Colors.transparent,
                width: 2,
              ),
              right: const BorderSide(color: Palette.line, width: 1),
            ),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: WordText(
                tab.title.isEmpty ? 'Untitled' : tab.title,
                style: TextStyle(
                  fontSize: 11,
                  color: active ? Palette.text : Palette.muted,
                  fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: () => _closeTab(i),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.close_rounded, size: 11,
                    color: active ? Palette.muted : Palette.line),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ── floating format bar (shown above selection) ───────────────────────────────

class _FloatingFmtBar extends StatelessWidget {
  const _FloatingFmtBar({
    required this.onBold, required this.onItalic, required this.onUnderline,
    required this.onH, required this.onCode, required this.onKeyword,
  });
  final VoidCallback onBold;
  final VoidCallback onItalic;
  final VoidCallback onUnderline;
  final void Function(int level) onH;
  final VoidCallback onCode;
  final VoidCallback onKeyword;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: Palette.panelHi,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Palette.line),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 16, offset: const Offset(0, 4))],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _FBtn(label: 'B', bold: true,       tip: 'Bold (⌘B)',         onTap: onBold),
          _FBtn(label: 'I', italic: true,      tip: 'Italic (⌘I)',       onTap: onItalic),
          _FBtn(label: 'U', underline: true,   tip: 'Underline (⌘U)',    onTap: onUnderline),
          _divider(),
          _FBtn(label: 'H1', tip: 'Heading 1 (⌘1)', onTap: () => onH(1)),
          _FBtn(label: 'H2', tip: 'Heading 2 (⌘2)', onTap: () => onH(2)),
          _FBtn(label: 'H3', tip: 'Heading 3 (⌘3)', onTap: () => onH(3)),
          _divider(),
          _FBtn(icon: Icons.code, label: '</>',  tip: 'Code (⌘E)',        onTap: onCode),
          _FBtn(icon: Icons.label_outline, label: 'Tag', tip: 'Keyword (⌘K)', onTap: onKeyword),
        ]),
      ),
    );
  }

  Widget _divider() => Container(
    width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 4),
    color: Palette.line,
  );
}

class _FBtn extends StatefulWidget {
  const _FBtn({required this.label, required this.tip, required this.onTap,
      this.icon, this.bold = false, this.italic = false, this.underline = false});
  final String label;
  final String tip;
  final VoidCallback onTap;
  final IconData? icon;
  final bool bold, italic, underline;

  @override
  State<_FBtn> createState() => _FBtnState();
}

class _FBtnState extends State<_FBtn> {
  bool _hov = false;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.tip,
    waitDuration: const Duration(milliseconds: 400),
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hov = true),
      onExit: (_) => setState(() => _hov = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          margin: const EdgeInsets.symmetric(horizontal: 1),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            color: _hov ? Palette.accent.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: widget.icon != null
              ? Icon(widget.icon, size: 14, color: _hov ? Palette.accent : Palette.muted)
              : Text(widget.label, style: TextStyle(
                  fontSize: 12,
                  fontWeight: widget.bold ? FontWeight.w800 : FontWeight.w600,
                  fontStyle: widget.italic ? FontStyle.italic : FontStyle.normal,
                  decoration: widget.underline ? TextDecoration.underline : null,
                  decorationColor: _hov ? Palette.accent : Palette.muted,
                  color: _hov ? Palette.accent : Palette.muted,
                )),
        ),
      ),
    ),
  );
}

// ── ribbon toolbar (always visible above editor) ─────────────────────────────

class _NoteRibbon extends StatelessWidget {
  const _NoteRibbon({
    required this.onBold, required this.onItalic, required this.onUnderline,
    required this.onStrike, required this.onH, required this.onBullet,
    required this.onQuote, required this.onCode, required this.onImage,
    required this.onPaste, required this.onTable, required this.onChecklist,
    required this.onCard, required this.onFlag, required this.active,
    required this.onAlign, required this.onKeyword,
  });
  final void Function(String) onAlign;
  final VoidCallback onKeyword;
  final VoidCallback onBold, onItalic, onUnderline, onStrike;
  final void Function(int) onH;
  final VoidCallback onBullet, onQuote, onCode, onImage, onPaste, onTable, onChecklist, onCard, onFlag;
  final Set<String> active;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      decoration: const BoxDecoration(
        color: Palette.panel,
        border: Border(bottom: BorderSide(color: Palette.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(children: [
        _RBtn(icon: Icons.format_bold,          tip: 'Bold (⌘B)',              onTap: onBold,      active: active.contains('bold')),
        _RBtn(icon: Icons.format_italic,        tip: 'Italic (⌘I)',            onTap: onItalic,    active: active.contains('italic')),
        _RBtn(icon: Icons.format_underline,     tip: 'Underline (⌘U)',         onTap: onUnderline, active: active.contains('underline')),
        _RBtn(icon: Icons.format_strikethrough, tip: 'Strikethrough (⌘⇧S)',    onTap: onStrike,    active: active.contains('strike')),
        _divider(),
        _RBtn(label: 'H1', tip: 'Heading 1 (⌘1)', onTap: () => onH(1), active: active.contains('h1')),
        _RBtn(label: 'H2', tip: 'Heading 2 (⌘2)', onTap: () => onH(2), active: active.contains('h2')),
        _RBtn(label: 'H3', tip: 'Heading 3 (⌘3)', onTap: () => onH(3), active: active.contains('h3')),
        _divider(),
        _RBtn(icon: Icons.format_list_bulleted, tip: 'Bullet list',       onTap: onBullet),
        _RBtn(icon: Icons.checklist,            tip: 'Checklist',         onTap: onChecklist),
        _RBtn(icon: Icons.format_quote,         tip: 'Blockquote',        onTap: onQuote),
        _RBtn(icon: Icons.code,                 tip: 'Code (⌘E)',          onTap: onCode,    active: active.contains('code')),
        _divider(),
        _RBtn(icon: Icons.format_align_left,   tip: 'Align left (⌘L)',     onTap: () => onAlign('left'),
            active: active.contains('align-left')),
        _RBtn(icon: Icons.format_align_center, tip: 'Centre (⌘⇧E)',        onTap: () => onAlign('center'),
            active: active.contains('align-center')),
        _RBtn(icon: Icons.format_align_right,  tip: 'Align right (⌘R)',    onTap: () => onAlign('right'),
            active: active.contains('align-right')),
        _divider(),
        _RBtn(icon: Icons.image_outlined,       tip: 'Insert image from file',              onTap: onImage),
        _RBtn(icon: Icons.content_paste,        tip: 'Paste image from clipboard (⌘V)',     onTap: onPaste),
        _divider(),
        _RBtn(icon: Icons.table_chart_outlined, tip: 'Insert table',                        onTap: onTable),
        _divider(),
        _RBtn(icon: Icons.label_outline,        tip: 'Keyword from selection (⌘K)',         onTap: onKeyword),
        _RBtn(icon: Icons.style_outlined,       tip: 'New flashcard (⌘⇧F)',                 onTap: onCard),
        NewFlagButton(onTap: onFlag),
      ]),
    );
  }

  static Widget _divider() => Container(
    width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 6),
    color: Palette.line,
  );
}

class _RBtn extends StatefulWidget {
  const _RBtn({required this.tip, required this.onTap, this.icon, this.label, this.active = false});
  final String tip;
  final VoidCallback onTap;
  final IconData? icon;
  final String? label;
  final bool active;

  @override
  State<_RBtn> createState() => _RBtnState();
}

class _RBtnState extends State<_RBtn> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.active ? Palette.accent : (_hover ? Palette.text : Palette.muted);
    return Tooltip(
      message: widget.tip,
      preferBelow: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit:  (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: widget.label != null ? null : 28,
            height: 26,
            padding: EdgeInsets.symmetric(horizontal: widget.label != null ? 6 : 2),
            decoration: BoxDecoration(
              color: widget.active
                  ? Palette.accent.withValues(alpha: 0.15)
                  : _hover ? Palette.panelHi : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Center(
              child: widget.icon != null
                ? Icon(widget.icon!, size: 15, color: color)
                : Text(widget.label!, style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w700, color: color,
                  )),
            ),
          ),
        ),
      ),
    );
  }
}

// ── folder picker dialog ──────────────────────────────────────────────────────

class _FolderPickerDialog extends StatefulWidget {
  const _FolderPickerDialog({required this.folders, required this.current});
  final List<String> folders;
  final String current;

  @override
  State<_FolderPickerDialog> createState() => _FolderPickerDialogState();
}

class _FolderPickerDialogState extends State<_FolderPickerDialog> {
  final _newCtrl = TextEditingController();
  bool _creating = false;

  @override
  void dispose() { _newCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Move to folder'),
    content: SizedBox(
      width: 300,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.folder_off_outlined, size: 18),
          title: const Text('No folder', style: TextStyle(fontSize: 13)),
          selected: widget.current.isEmpty,
          onTap: () => Navigator.pop(context, ''),
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView(shrinkWrap: true, children: [
              for (final f in widget.folders)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.only(left: 14.0 * ('/'.allMatches(f).length)),
                  leading: const Icon(Icons.folder_outlined, size: 18),
                  // Subfolders indented under their parent, by their own name.
                  title: Text(f.split('/').last, style: const TextStyle(fontSize: 13)),
                  selected: widget.current == f,
                  onTap: () => Navigator.pop(context, f),
                ),
            ]),
          ),
        ),
        const Divider(),
        if (_creating)
          Row(children: [
            Expanded(
              child: TextField(
                cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                controller: _newCtrl,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'New folder name', isDense: true),
                onSubmitted: (v) {
                  final name = v.trim();
                  if (name.isNotEmpty) Navigator.pop(context, name);
                },
              ),
            ),
            TextButton(
              onPressed: () {
                final name = _newCtrl.text.trim();
                if (name.isNotEmpty) Navigator.pop(context, name);
              },
              child: const Text('Create'),
            ),
          ])
        else
          TextButton.icon(
            onPressed: () => setState(() => _creating = true),
            icon: const Icon(Icons.add, size: 15),
            label: const Text('New folder', style: TextStyle(fontSize: 12)),
          ),
      ]),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
    ],
  );
}

// ── folder row in the list ────────────────────────────────────────────────────

class _FolderRow extends StatefulWidget {
  const _FolderRow({
    super.key,
    required this.name,
    required this.fullPath,
    required this.depth,
    required this.noteCount,
    required this.expanded,
    required this.onToggle,
    required this.onDrop,
    required this.onFolderDrop,
    required this.onFolderPlace,
    this.onMoveBy,
    this.onMoveTo,
    required this.onDelete,
    this.linkedDeck = '',
    this.onLinkDeck,
    this.onRename,
    this.onNewNote,
    this.due = 0,
    this.dueDeck = '',
  });
  final VoidCallback? onNewNote;
  /// Flashcards due in the folder's deck.
  final int due;
  final String dueDeck;
  final String linkedDeck;
  final VoidCallback? onLinkDeck;
  final VoidCallback? onRename;
  final String name;
  final String fullPath;
  final int depth;
  final int noteCount;
  final bool expanded;
  final VoidCallback onToggle;
  final void Function(Note) onDrop;
  final void Function(String fromPath) onFolderDrop;
  /// A folder dropped on this row's top or bottom edge: put it above/below.
  final void Function(String fromPath, bool after) onFolderPlace;
  /// Right-click Move up (-1) / Move down (1), and Move to… another folder.
  final void Function(int delta)? onMoveBy;
  final VoidCallback? onMoveTo;
  final VoidCallback onDelete;

  @override
  State<_FolderRow> createState() => _FolderRowState();
}

class _FolderRowState extends State<_FolderRow> {
  bool _hoveringNote = false;
  bool _hoveringFolder = false;
  /// Where a dragged folder would go: -1 above this one, 1 below, 0 inside.
  int _zone = 0;

  bool get _hovering => _hoveringNote || (_hoveringFolder && _zone == 0);

  int _zoneAt(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return 0;
    final y = box.globalToLocal(global).dy / box.size.height;
    return y < 0.3 ? -1 : y > 0.7 ? 1 : 0;
  }

  @override
  Widget build(BuildContext context) {
    final indent = 12.0 + widget.depth * 14.0;

    const edge = BorderSide(color: Palette.accent, width: 2);
    final placing = _hoveringFolder && _zone != 0;
    final row = Container(
      decoration: BoxDecoration(
        color: _hovering ? Palette.accent.withValues(alpha: 0.08) : Colors.transparent,
        border: Border(
          top: placing && _zone < 0 ? edge : BorderSide.none,
          bottom: placing && _zone > 0 ? edge : BorderSide.none,
        ),
      ),
      padding: EdgeInsets.fromLTRB(indent, placing && _zone < 0 ? 3 : 5, 8, placing && _zone > 0 ? 3 : 5),
      child: Row(
        children: [
          Icon(
            widget.expanded ? Icons.folder_open : Icons.folder_outlined,
            size: 15,
            color: _hovering ? Palette.accent : Palette.muted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: WordText(
              widget.name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: _hovering ? Palette.accent : Palette.text,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (widget.linkedDeck.isNotEmpty)
            Tooltip(
              message: 'Flashcards go to "${widget.linkedDeck}"',
              child: const Padding(
                padding: EdgeInsets.only(right: 6),
                child: Icon(Icons.style_outlined, size: 12, color: Palette.muted),
              ),
            ),
          if (widget.due > 0)
            Tooltip(
              message: '${widget.due} ${widget.due == 1 ? 'card' : 'cards'} due in ${widget.dueDeck}',
              child: Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: Palette.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('${widget.due} due', style: const TextStyle(fontSize: 10, color: Palette.accent)),
              ),
            ),
          if (widget.noteCount > 0)
            Text(
              '${widget.noteCount}',
              style: const TextStyle(fontSize: 10, color: Palette.muted),
            ),
          const SizedBox(width: 4),
          Icon(
            widget.expanded ? Icons.expand_less : Icons.expand_more,
            size: 14,
            color: Palette.muted,
          ),
        ],
      ),
    );

    // Draggable as a folder (string path).
    final asDraggable = Draggable<String>(
      data: widget.fullPath,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 160),
          padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
          decoration: BoxDecoration(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Palette.accent.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.folder, size: 13, color: Palette.accent),
              const SizedBox(width: 5),
              Flexible(
                child: WordText(
                  widget.name,
                  style: const TextStyle(fontSize: 11, color: Palette.text),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: row),
      child: row,
    );

    // Accept Note drops — wraps the draggable.
    final withNoteTarget = DragTarget<Note>(
      onWillAcceptWithDetails: (_) { setState(() => _hoveringNote = true); return true; },
      onLeave: (_) => setState(() => _hoveringNote = false),
      onAcceptWithDetails: (d) { setState(() => _hoveringNote = false); widget.onDrop(d.data); },
      builder: (_, __, ___) => asDraggable,
    );

    // Accept Folder drops (String path) — wraps Note target.
    final withFolderTarget = DragTarget<String>(
      onWillAcceptWithDetails: (d) {
        final from = d.data;
        if (from == widget.fullPath || widget.fullPath.startsWith('$from/')) return false;
        setState(() { _hoveringFolder = true; _zone = _zoneAt(d.offset); });
        return true;
      },
      onMove: (d) {
        final z = _zoneAt(d.offset);
        if (z != _zone) setState(() => _zone = z);
      },
      onLeave: (_) => setState(() => _hoveringFolder = false),
      onAcceptWithDetails: (d) {
        final z = _zoneAt(d.offset);
        setState(() { _hoveringFolder = false; _zone = 0; });
        if (z == 0) {
          widget.onFolderDrop(d.data);
        } else {
          widget.onFolderPlace(d.data, z > 0);
        }
      },
      builder: (_, __, ___) => withNoteTarget,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onToggle,
        onSecondaryTapDown: (d) async {
          final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
          final choice = await showMenu<String>(
            context: context,
            color: Palette.panelHi,
            position: RelativeRect.fromRect(d.globalPosition & const Size(1, 1), Offset.zero & overlay.size),
            items: [
              const PopupMenuItem(value: 'new', height: 32,
                  child: Text('New note here', style: TextStyle(fontSize: 13))),
              const PopupMenuDivider(height: 8),
              const PopupMenuItem(value: 'up', height: 32,
                  child: Text('Move up', style: TextStyle(fontSize: 13))),
              const PopupMenuItem(value: 'down', height: 32,
                  child: Text('Move down', style: TextStyle(fontSize: 13))),
              const PopupMenuItem(value: 'moveto', height: 32,
                  child: Text('Move to…', style: TextStyle(fontSize: 13))),
              const PopupMenuDivider(height: 8),
              const PopupMenuItem(value: 'rename', height: 32,
                  child: Text('Rename folder…', style: TextStyle(fontSize: 13))),
              PopupMenuItem(value: 'deck', height: 32, child: Text(
                widget.linkedDeck.isEmpty ? 'Link to flashcard deck…' : 'Deck: ${widget.linkedDeck}…',
                style: const TextStyle(fontSize: 13))),
              const PopupMenuItem(value: 'delete', height: 32,
                  child: Text('Delete folder', style: TextStyle(fontSize: 13))),
            ],
          );
          if (!mounted) return;
          if (choice == 'new') { widget.onNewNote?.call(); return; }
          if (choice == 'up') { widget.onMoveBy?.call(-1); return; }
          if (choice == 'down') { widget.onMoveBy?.call(1); return; }
          if (choice == 'moveto') { widget.onMoveTo?.call(); return; }
          if (choice == 'deck') { widget.onLinkDeck?.call(); return; }
          if (choice == 'rename') { widget.onRename?.call(); return; }
          if (choice != 'delete') return;
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Delete "${widget.name}"?'),
              content: const Text('Notes inside will be moved to root.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete', style: TextStyle(color: Palette.bad)),
                ),
              ],
            ),
          );
          if (ok == true && mounted) widget.onDelete();
        },
        child: withFolderTarget,
      ),
    );
  }
}

// ── note row in the list ──────────────────────────────────────────────────────

class _NoteRow extends StatelessWidget {
  const _NoteRow({
    required this.note,
    required this.selected,
    required this.pinned,
    required this.onTap,
    required this.onDelete,
    required this.onPin,
    this.onMove,
    this.onMoveBy,
    this.indent = 0,
    this.openInTab = false,
    this.snippet,
    this.dropEdge = 0,
  });
  /// Right-click > Move to folder…
  final VoidCallback? onMove;
  /// Right-click > Move up (-1) / Move down (1).
  final void Function(int)? onMoveBy;
  /// A note being dragged will land above (-1) or below (1) this one.
  final int dropEdge;

  final Note note;
  final bool selected;
  final bool openInTab; // open in a background tab but not the active one
  final bool pinned;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onPin;
  final int indent;
  final String? snippet; // body excerpt shown in search results

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(builder: (context, hover) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        onSecondaryTapDown: (d) => _menu(context, d.globalPosition),
        child: Container(
          decoration: BoxDecoration(
            color: selected
                ? Palette.accent.withValues(alpha: 0.08)
                : openInTab
                    ? Palette.accent.withValues(alpha: 0.03)
                    : Colors.transparent,
            border: Border(
              top: dropEdge < 0 ? const BorderSide(color: Palette.accent, width: 2) : BorderSide.none,
              bottom: dropEdge > 0 ? const BorderSide(color: Palette.accent, width: 2) : BorderSide.none,
            ),
          ),
          // One quiet line: title, and the date at the right (search hits add their snippet).
          padding: EdgeInsets.fromLTRB(14.0 + indent * 14.0, dropEdge < 0 ? 3 : 5, 8, dropEdge > 0 ? 3 : 5),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WordText(
                      note.title.isEmpty ? '(no title)' : note.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        fontStyle: note.title.isEmpty ? FontStyle.italic : FontStyle.normal,
                        color: note.title.isEmpty ? Palette.muted : (selected ? Palette.accent : Palette.text),
                      ),
                    ),
                    if (snippet != null) ...[
                      const SizedBox(height: 1),
                      WordText(snippet!, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Palette.muted, fontStyle: FontStyle.italic)),
                    ],
                  ],
                ),
              ),
              if (!hover)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(_shortNoteDate(note.created.toLocal()),
                      style: const TextStyle(fontSize: 10, color: Palette.muted)),
                ),
              // Actions show on hover; a pinned note keeps its pin visible.
              if (hover || pinned)
                IconButton(
                  icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined, size: 14),
                  color: pinned ? Palette.accent : Palette.muted,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: pinned ? 'Unpin' : 'Pin to top',
                  onPressed: onPin,
                ),
              if (hover) ...[
                const SizedBox(width: 2),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 15),
                  color: Palette.muted,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Delete',
                  onPressed: onDelete,
                ),
              ],
            ],
          ),
        ),
      ),
    ));
  }

  Future<void> _menu(BuildContext context, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    PopupMenuItem<String> item(String v, String label) =>
        PopupMenuItem(value: v, height: 32, child: Text(label, style: const TextStyle(fontSize: 13)));
    final choice = await showMenu<String>(
      context: context,
      color: Palette.panelHi,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        item('open', 'Open'),
        if (onMoveBy != null) ...[item('up', 'Move up'), item('down', 'Move down')],
        if (onMove != null) item('move', 'Move to folder…'),
        item('pin', pinned ? 'Unpin' : 'Pin to top'),
        const PopupMenuDivider(height: 8),
        item('delete', 'Delete'),
      ],
    );
    switch (choice) {
      case 'open': onTap();
      case 'up': onMoveBy?.call(-1);
      case 'down': onMoveBy?.call(1);
      case 'move': onMove?.call();
      case 'pin': onPin();
      case 'delete': onDelete();
    }
  }
}

/// Drop a dragged note on the top or bottom half of another note to put it
/// above or below (moving it into that folder if it was elsewhere).
class _NoteDropTarget extends StatefulWidget {
  const _NoteDropTarget({super.key, required this.note, required this.onPlace, required this.builder});
  final Note note;
  final void Function(Note from, bool after) onPlace;
  final Widget Function(int edge) builder;
  @override
  State<_NoteDropTarget> createState() => _NoteDropTargetState();
}

class _NoteDropTargetState extends State<_NoteDropTarget> {
  int _edge = 0;

  int _edgeAt(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return -1;
    // The drag feedback's top-left is reported; its middle is ~12 px lower.
    final y = box.globalToLocal(global).dy + 12;
    return y < box.size.height / 2 ? -1 : 1;
  }

  @override
  Widget build(BuildContext context) => DragTarget<Note>(
        onWillAcceptWithDetails: (d) {
          if (d.data.id == widget.note.id) return false;
          setState(() => _edge = _edgeAt(d.offset));
          return true;
        },
        onMove: (d) {
          if (d.data.id == widget.note.id) return;
          final e = _edgeAt(d.offset);
          if (e != _edge) setState(() => _edge = e);
        },
        onLeave: (_) => setState(() => _edge = 0),
        onAcceptWithDetails: (d) {
          final after = _edgeAt(d.offset) > 0;
          setState(() => _edge = 0);
          widget.onPlace(d.data, after);
        },
        builder: (_, __, ___) => widget.builder(_edge),
      );
}

// Draggable divider line above the keywords panel.
// Drag up to grow the keywords area; drag down to shrink it.
// Shows a vertical-resize cursor on hover.
// Sidebar resize handle — Listener-based so cursor stays correct as layout shifts.
class _SidebarResizeHandle extends StatefulWidget {
  const _SidebarResizeHandle({required this.onDelta});
  final void Function(double dx) onDelta;
  @override
  State<_SidebarResizeHandle> createState() => _SidebarResizeHandleState();
}

class _SidebarResizeHandleState extends State<_SidebarResizeHandle> {
  bool _hovered = false;
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      onEnter: (_) => setState(() => _hovered = true),
      onExit:  (_) => setState(() => _hovered = false),
      child: Listener(
        onPointerMove: (e) => widget.onDelta(e.delta.dx),
        child: Container(
          width: 5,
          color: _hovered ? Palette.accent.withValues(alpha: 0.3) : Palette.line,
        ),
      ),
    );
  }
}

// Draggable divider line above the keywords panel.
class _KeywordsDivider extends StatefulWidget {
  const _KeywordsDivider({required this.onDelta, required this.onToggle});
  final void Function(double dy) onDelta;
  final VoidCallback onToggle;
  @override
  State<_KeywordsDivider> createState() => _KeywordsDividerState();
}

class _KeywordsDividerState extends State<_KeywordsDivider> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      onEnter: (_) => setState(() => _hovered = true),
      onExit:  (_) => setState(() => _hovered = false),
      child: Listener(
        onPointerMove: (e) => widget.onDelta(e.delta.dy),
        child: Container(
          height: 6,
          color: _hovered ? Palette.panelHi : Palette.line,
          child: const Center(
            child: SizedBox(
              width: 32, height: 2,
              child: DecoratedBox(decoration: BoxDecoration(
                color: Palette.muted,
                borderRadius: BorderRadius.all(Radius.circular(1)),
              )),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeywordsSection extends StatefulWidget {
  const _KeywordsSection({
    required this.state,
    required this.note,
    required this.expanded,
    required this.height,
    required this.onToggle,
  });

  final AppState state;
  final Note note;
  final bool expanded;
  final double height;
  final VoidCallback onToggle;

  @override
  State<_KeywordsSection> createState() => _KeywordsSectionState();
}

class _KeywordsSectionState extends State<_KeywordsSection> {
  String? _editingId;
  String _editingDeck = '';
  final _defCtrl = TextEditingController();
  final _frontCtrl = TextEditingController();

  @override
  void dispose() {
    _defCtrl.dispose();
    _frontCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kws = widget.state.keywordsFor(widget.note);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: widget.onToggle,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
            child: Row(
              children: [
                Text(
                  'KEYWORDS${kws.isEmpty ? '' : '  ·  ${kws.length}'}',
                  style: Txt.label,
                ),
                const Spacer(),
                Icon(
                  widget.expanded
                      ? Icons.expand_more
                      : Icons.chevron_right,
                  size: 16,
                  color: Palette.muted,
                ),
              ],
            ),
          ),
        ),
        if (widget.expanded && kws.isNotEmpty)
          SizedBox(
            height: widget.height,
            child: ListView.builder(
              itemCount: kws.length,
              itemBuilder: (_, i) => _KeywordRow(
                keyword: kws[i],
                editing: _editingId == kws[i].id,
                defCtrl: _defCtrl,
                frontCtrl: _frontCtrl,
                deckValue: _editingId == kws[i].id ? _editingDeck : kws[i].deck,
                decks: widget.state.flashcardDecks,
                onEdit: () {
                  _defCtrl.text = kws[i].definition ?? '';
                  _frontCtrl.text = kws[i].front ?? '';
                  setState(() {
                    _editingId = kws[i].id;
                    _editingDeck = kws[i].deck.isNotEmpty
                        ? kws[i].deck
                        : widget.state.defaultDeckForFolder(widget.note.folder);
                  });
                },
                onDeckChanged: (d) => setState(() => _editingDeck = d),
                onSave: () {
                  widget.state.setDefinition(kws[i], _defCtrl.text,
                      deck: _editingDeck, front: _frontCtrl.text);
                  setState(() => _editingId = null);
                },
                onCancel: () => setState(() => _editingId = null),
                onDelete: () => widget.state.deleteKeyword(kws[i]),
                onRemoveAlias: (a) => widget.state.removeKeywordAlias(kws[i], a),
                onMerge: () => addPhraseToKeyword(context, widget.state, kws[i].word),
                home: widget.state.keywordHome(kws[i]),
                onGlobal: () => widget.state.setKeywordGlobal(kws[i], !kws[i].global),
              ),
            ),
          ),

        if (widget.expanded && kws.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(
              'Select text in the note and press the label icon to add keywords.',
              style: TextStyle(fontSize: 11, color: Palette.muted),
            ),
          ),
      ],
    );
  }
}

class _KeywordRow extends StatelessWidget {
  const _KeywordRow({
    required this.keyword,
    required this.editing,
    required this.defCtrl,
    required this.frontCtrl,
    required this.deckValue,
    required this.decks,
    required this.onEdit,
    required this.onDeckChanged,
    required this.onSave,
    required this.onCancel,
    required this.onDelete,
    required this.onRemoveAlias,
    required this.onMerge,
    required this.home,
    required this.onGlobal,
  });

  final Keyword keyword;
  /// The folder it links in when not global ('' = everywhere anyway).
  final String home;
  final VoidCallback onGlobal;
  final ValueChanged<String> onRemoveAlias;
  final VoidCallback onMerge;
  final bool editing;
  final TextEditingController defCtrl;
  final TextEditingController frontCtrl;
  final String deckValue;
  final List<String> decks;
  final VoidCallback onEdit;
  final ValueChanged<String> onDeckChanged;
  final VoidCallback onSave;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (keyword.isFlashcard)
            const Padding(
              padding: EdgeInsets.only(top: 1, right: 6),
              child: Icon(Icons.style_outlined, size: 13, color: Palette.accent),
            )
          else
            const SizedBox(width: 19),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(keyword.word,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600)),
                if (keyword.aliases.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 2),
                    child: Wrap(spacing: 4, runSpacing: 4, children: [
                      for (final a in keyword.aliases)
                        Container(
                          padding: const EdgeInsets.fromLTRB(6, 1, 2, 1),
                          decoration: BoxDecoration(
                            color: Palette.accent.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(a, style: const TextStyle(fontSize: 10, color: Palette.accent)),
                            Tooltip(
                              message: 'Remove',
                              child: InkWell(
                                onTap: () => onRemoveAlias(a),
                                child: const Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Icon(Icons.close, size: 10, color: Palette.muted),
                                ),
                              ),
                            ),
                          ]),
                        ),
                    ]),
                  ),
                if (!editing) ...[
                  if (keyword.front != null)
                    Text('Q: ${keyword.front}',
                        style: const TextStyle(fontSize: 11, color: Palette.accent)),
                  if (keyword.definition != null)
                    Text(keyword.definition!,
                        style: const TextStyle(fontSize: 11, color: Palette.muted)),
                  if (keyword.noteTitle != null || keyword.deck.isNotEmpty)
                    Text(
                      [
                        if (keyword.deck.isNotEmpty) keyword.deck,
                        if (keyword.noteTitle != null) '← ${keyword.noteTitle}',
                      ].join('  '),
                      style: const TextStyle(fontSize: 10, color: Palette.muted),
                    ),
                ],
                if (editing) ...[
                  EnterField(
                    controller: frontCtrl,
                    autofocus: true,
                    style: const TextStyle(fontSize: 11),
                    decoration: InputDecoration(
                      hintText: 'Question',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      border: InputBorder.none,
                    ),
                    // Enter moves on to the answer, Shift+Enter is a new line.
                    onEnter: () => FocusScope.of(context).nextFocus(),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: EnterField(
                          controller: defCtrl,
                          style: const TextStyle(fontSize: 11),
                          decoration: const InputDecoration(
                            hintText: 'Answer',
                            isDense: true,
                            contentPadding:
                                EdgeInsets.symmetric(vertical: 4),
                            border: InputBorder.none,
                          ),
                          onEnter: onSave,
                        ),
                      ),
                      TextButton(
                          onPressed: onSave,
                          child: const Text('Save',
                              style: TextStyle(fontSize: 11))),
                      TextButton(
                          onPressed: onCancel,
                          child: const Text('Cancel',
                              style: TextStyle(
                                  fontSize: 11, color: Palette.muted))),
                    ],
                  ),
                  if (decks.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: DropdownButton<String>(
                        value: decks.contains(deckValue) ? deckValue : null,
                        hint: const Text('No deck', style: TextStyle(fontSize: 11)),
                        style: const TextStyle(fontSize: 11, color: Palette.text),
                        isDense: true,
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('No deck')),
                          for (final d in decks)
                            DropdownMenuItem(value: d, child: Text(d)),
                        ],
                        onChanged: (v) => onDeckChanged(v ?? ''),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (!editing) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 13),
              color: Palette.muted,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: keyword.isFlashcard ? 'Edit definition' : 'Add definition',
              onPressed: onEdit,
            ),
            const SizedBox(width: 4),
            if (home.isNotEmpty) ...[
              IconButton(
                icon: Icon(keyword.global ? Icons.public : Icons.public_off_outlined, size: 13),
                color: keyword.global ? Palette.accent : Palette.muted,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: keyword.global
                    ? 'Links in all notes (click: only in ${home.split('/').last})'
                    : 'Links only in ${home.split('/').last} (click: all notes)',
                onPressed: onGlobal,
              ),
              const SizedBox(width: 4),
            ],
            IconButton(
              icon: const Icon(Icons.call_merge, size: 13),
              color: Palette.muted,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: 'Add to another keyword',
              onPressed: onMerge,
            ),
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.close, size: 13),
              color: Palette.muted,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: 'Remove keyword',
              onPressed: onDelete,
            ),
          ],
        ],
      ),
    );
  }
}

// ── backlinks panel ───────────────────────────────────────────────────────────

class _BacklinksSection extends StatefulWidget {
  const _BacklinksSection({
    required this.currentNote,
    required this.allNotes,
    required this.onOpen,
  });
  final Note currentNote;
  final List<Note> allNotes;
  final void Function(Note) onOpen;

  @override
  State<_BacklinksSection> createState() => _BacklinksSectionState();
}

class _BacklinksSectionState extends State<_BacklinksSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final target = widget.currentNote.title.toLowerCase();
    final backlinks = widget.allNotes.where((n) =>
        n.id != widget.currentNote.id &&
        n.body.toLowerCase().contains('[[${target}]]')).toList();

    if (backlinks.isEmpty) return const SizedBox.shrink();

    return Column(mainAxisSize: MainAxisSize.min, children: [
      const Divider(height: 1, color: Palette.line),
      InkWell(
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
          child: Row(children: [
            Text(
              'LINKED FROM  ·  ${backlinks.length}',
              style: Txt.label,
            ),
            const Spacer(),
            Icon(_expanded ? Icons.expand_more : Icons.chevron_right,
                size: 16, color: Palette.muted),
          ]),
        ),
      ),
      if (_expanded)
        for (final n in backlinks)
          InkWell(
            onTap: () => widget.onOpen(n),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 3, 12, 3),
              child: Row(children: [
                const Icon(Icons.arrow_back_ios, size: 10, color: Palette.muted),
                const SizedBox(width: 6),
                Expanded(child: WordText(n.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Palette.accent))),
              ]),
            ),
          ),
    ]);
  }
}

// ── styled markdown text controller ──────────────────────────────────────────
//
// Renders formatting visually in the editor itself:
//   # Heading → larger bold text (marker muted)
// ── Segmented body editor: text blocks with inline images ────────────────────

class _NoteBodyEditor extends StatefulWidget {
  const _NoteBodyEditor({
    super.key,
    required this.controller,
    required this.firstFocus,
    required this.imagesRoot,
    required this.onChanged,
    required this.onKeyEvent,
    this.onSelectionChanged,
    this.keywords = const [],
    this.notes = const [],
    this.onOpenNote,
    this.onSetLinked,
    this.flags = const [],
    this.onDropFlag,
    this.onFlagTap,
    this.onFlagMenu,
    this.onAnchorFlags,
    this.activeFlag,
    this.onAddAlias,
    this.onCopy,
    this.onPasteText,
  });

  final _MdController controller;
  final FocusNode firstFocus;
  final String imagesRoot;
  final VoidCallback onChanged;
  final KeyEventResult Function(FocusNode, KeyEvent) onKeyEvent;
  final VoidCallback? onSelectionChanged;
  final List<Keyword> keywords;
  final List<Note> notes;
  final void Function(Note)? onOpenNote;
  /// Unlinks (false) or relinks (true) a keyword word in this note.
  final void Function(String word, bool linked)? onSetLinked;
  /// Makes the selected phrase stand for an existing keyword.
  final void Function(String phrase)? onAddAlias;
  /// Copy / Cut / Paste from the right-click menu (plain text for other apps).
  final void Function(bool cut)? onCopy;
  final VoidCallback? onPasteText;
  /// Flags placed on this note, drawn on a layer above the text.
  final List<PlacedFlag> flags;
  /// A flag dropped at ([x] as a fraction of the width, [y] px); id null = new.
  final void Function(String? id, double x, double y)? onDropFlag;
  final void Function(PlacedFlag)? onFlagTap;
  final void Function(PlacedFlag, Offset global)? onFlagMenu;
  /// Old flags (no line yet) with the line each belongs to.
  final void Function(List<(PlacedFlag, ({int line, double dy, String anchor}))>)? onAnchorFlags;
  final String? activeFlag;

  @override
  State<_NoteBodyEditor> createState() => _NoteBodyEditorState();
}

class _NoteBodyEditorState extends State<_NoteBodyEditor> {
  final _ctrls    = <_MdController>[];
  final _foci     = <FocusNode>[];
  final _textKeys = <GlobalKey>[];
  List<_EdBlock> _blocks = const [];
  String _lastText = '';
  bool _updating = false;
  Offset? _tapPos;
  _MdController? _lastFocusedCtrl;
  OverlayEntry? _kwOverlay;
  final _scroll = ScrollController();
  final _layerKey = GlobalKey();
  double _layerW = 1;
  int _gen = 0; // bumped on every rebuild so table editors reload

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onExt);
    _rebuild(widget.controller.text);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onExt);
    _scroll.dispose();
    _kwOverlay?.remove();
    _kwOverlay = null;
    _clear();
    super.dispose();
  }

  String? _lastKwWord;

  void _showKwTooltip(String word, Offset globalPos) {
    // Don't flicker: only rebuild the overlay when the keyword word changes.
    if (_lastKwWord == word && _kwOverlay != null) return;
    _lastKwWord = word;
    _kwOverlay?.remove();
    final kw = widget.keywords.where((k) => k.word.toLowerCase() == word.toLowerCase())
        .where((k) => k.isFlashcard).firstOrNull
        ?? widget.keywords.where((k) => k.word.toLowerCase() == word.toLowerCase()).firstOrNull
        // A <kw> mark for a phrase that was folded into another keyword.
        ?? widget.keywords.where((k) => k.aliases.any((a) => a.toLowerCase() == word.toLowerCase())).firstOrNull;
    // Keep tooltip on screen; clamp top so it doesn't go above the window.
    final screenH = WidgetsBinding.instance.renderViews.firstOrNull?.size.height ?? 1000;
    final rawTop = globalPos.dy - 44;
    final top = rawTop.clamp(8.0, screenH - 80.0);
    _kwOverlay = OverlayEntry(builder: (_) => Positioned(
      left: globalPos.dx + 12,
      top: top,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Palette.line),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(word, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Palette.accent)),
              if (kw?.definition != null && kw!.definition!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: Text(kw.definition!, style: const TextStyle(fontSize: 11, color: Palette.muted)),
                  ),
                ),
            ],
          ),
        ),
      ),
    ));
    Overlay.of(context).insert(_kwOverlay!);
  }

  String? _lastFlagText;

  void _showFlagTooltip(String text, Offset globalPos) {
    if (_lastFlagText == text && _kwOverlay != null) return;
    _lastFlagText = text;
    _kwOverlay?.remove();
    final screenH = WidgetsBinding.instance.renderViews.firstOrNull?.size.height ?? 1000;
    final top = (globalPos.dy - 44).clamp(8.0, screenH - 80.0);
    _kwOverlay = OverlayEntry(builder: (_) => Positioned(
      left: globalPos.dx + 12,
      top: top,
      child: Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 280),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF9AA0A6).withValues(alpha: 0.5)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.only(top: 1, right: 6),
              child: Icon(Icons.flag, size: 13, color: const Color(0xFF9AA0A6)),
            ),
            Flexible(child: Text(text.isEmpty ? 'Flagged' : text,
                style: const TextStyle(fontSize: 12, color: Palette.text))),
          ]),
        ),
      ),
    ));
    Overlay.of(context).insert(_kwOverlay!);
  }

  /// The cursor's offset in the note body (last text block that had focus), or null.
  int? cursorOffset() {
    final ctrl = focusedCtrl;
    if (ctrl == null || !ctrl.selection.isValid) return null;
    var start = 0, ci = 0;
    for (final b in _blocks) {
      final len = _edBlocksToBody([b]).length;
      if (b is _EdText) {
        if (ci < _ctrls.length && _ctrls[ci] == ctrl) {
          return start + ctrl.selection.extentOffset.clamp(0, len);
        }
        ci++;
      }
      start += len + 1;
    }
    return null;
  }

  /// Puts the cursor at [offset] in the note body (used to jump to a flag).
  void revealOffset(int offset) {
    var start = 0, ci = 0;
    for (final b in _blocks) {
      final len = _edBlocksToBody([b]).length;
      if (b is _EdText) {
        if (offset >= start && offset <= start + len) {
          _foci[ci].requestFocus();
          _ctrls[ci].selection = TextSelection.collapsed(offset: offset - start);
          return;
        }
        ci++;
      }
      start += len + 1;
    }
  }

  void _hideKwTooltip() {
    _lastFlagText = null;
    _kwOverlay?.remove();
    _kwOverlay = null;
    _lastKwWord = null;
    _lastLinkTitle = null;
  }

  static String? _kwWordAt(String text, int offset) {
    for (final m in RegExp(r'<kw>(.+?)</kw>').allMatches(text)) {
      if (offset >= m.start && offset < m.end) return m.group(1);
    }
    return null;
  }

  static String? _linkTitleAt(String text, int offset) {
    for (final m in RegExp(r'\[\[(.+?)\]\]').allMatches(text)) {
      if (offset >= m.start && offset < m.end) return m.group(1);
    }
    return null;
  }

  String? _lastLinkTitle;

  void _showLinkTooltip(String title, Offset globalPos) {
    if (_lastLinkTitle == title && _kwOverlay != null) return;
    _lastLinkTitle = title;
    _kwOverlay?.remove();
    final target = widget.notes.where(
        (n) => n.title.toLowerCase() == title.toLowerCase()).firstOrNull;
    final screenH = WidgetsBinding.instance.renderViews.firstOrNull?.size.height ?? 1000;
    final top = (globalPos.dy - 44).clamp(8.0, screenH - 80.0);
    _kwOverlay = OverlayEntry(builder: (_) => Positioned(
      left: globalPos.dx + 12,
      top: top,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Palette.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Palette.accent)),
            if (target != null) ...[
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () { _hideKwTooltip(); widget.onOpenNote?.call(target); },
                child: const Text('Open →',
                    style: TextStyle(fontSize: 11, color: Palette.accent,
                        decoration: TextDecoration.underline)),
              ),
            ] else
              const Text(' (not found)', style: TextStyle(fontSize: 11, color: Palette.muted)),
          ]),
        ),
      ),
    ));
    Overlay.of(context).insert(_kwOverlay!);
  }

  void _onBlockHover(int ci, Offset localPos) {
    final key = _textKeys[ci];
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;

    final re = _NotesPageState._findRenderEditable(key.currentContext!);
    if (re == null || !re.attached) return;
    final globalPos = box.localToGlobal(localPos);
    final pos = re.getPositionForPoint(globalPos);

    final linkTitle = _linkTitleAt(_ctrls[ci].text, pos.offset);
    if (linkTitle != null) { _showLinkTooltip(linkTitle, globalPos); return; }

    final flag = flagsIn(_ctrls[ci].text)
        .where((f) => pos.offset >= f.start && pos.offset <= f.start + 1)
        .firstOrNull;
    if (flag != null) { _showFlagTooltip(flag.text, globalPos); return; }

    final word = _kwWordAt(_ctrls[ci].text, pos.offset);
    if (word != null) { _showKwTooltip(word, globalPos); return; }
    final auto = KeywordHighlight.wordAt(_ctrls[ci].text, pos.offset);
    if (auto == null || auto.skipped) { _hideKwTooltip(); return; }
    _showKwTooltip(auto.word, globalPos);
  }

  void redraw() {
    for (final c in _ctrls) {
      c.redraw();
    }
  }

  void _onExt() {
    if (!_updating && widget.controller.text != _lastText) {
      _rebuild(widget.controller.text);
    }
  }

  // ── line alignment ──
  _EdText _txtBlock(int ci) => _blocks.whereType<_EdText>().elementAt(ci);

  int _focusedIndex() {
    for (var i = 0; i < _foci.length; i++) {
      if (_foci[i].hasFocus) return i;
    }
    final last = _lastFocusedCtrl;
    return last == null ? -1 : _ctrls.indexOf(last);
  }

  /// The alignment of the line the cursor is on.
  String get currentAlign {
    final ci = _focusedIndex();
    return ci < 0 ? 'left' : _txtBlock(ci).align;
  }

  /// Aligns the line(s) under the cursor / selection: 'left', 'center' or 'right'.
  void setAlign(String align) {
    final ci = _focusedIndex();
    if (ci < 0) return;
    final c = _ctrls[ci];
    final text = c.text;
    var sel = c.selection;
    if (!sel.isValid) sel = const TextSelection.collapsed(offset: 0);
    // First body line of this block.
    var line0 = 0, k = 0;
    for (final b in _blocks) {
      if (b is _EdText) {
        if (k == ci) break;
        k++;
      }
      line0 += '\n'.allMatches(_edBlocksToBody([b])).length + 1;
    }
    final a = sel.start.clamp(0, text.length), z = sel.end.clamp(0, text.length);
    final l1 = '\n'.allMatches(text.substring(0, a)).length;
    final l2 = '\n'.allMatches(text.substring(0, z)).length;
    final ext = sel.extentOffset.clamp(0, text.length);
    final extLine = '\n'.allMatches(text.substring(0, ext)).length;
    final col = ext - (ext == 0 ? 0 : text.lastIndexOf('\n', ext - 1) + 1);
    final lines = _edBlocksToBody(_blocks).split('\n');
    for (var i = line0 + l1; i <= line0 + l2 && i < lines.length; i++) {
      lines[i] = _setLineAlign(lines[i], align);
    }
    _setBody(lines.join('\n'), reparse: true);
    _focusBodyLine(line0 + extLine, col);
  }

  /// After a rebuild: puts the cursor on body line [line], column [col].
  void _focusBodyLine(int line, int col) {
    var l = 0, ci = 0;
    for (final b in _blocks) {
      final n = '\n'.allMatches(_edBlocksToBody([b])).length + 1;
      if (b is _EdText) {
        if (line < l + n) {
          final lines = b.text.split('\n');
          var off = 0;
          for (var i = 0; i < line - l; i++) { off += lines[i].length + 1; }
          off += col.clamp(0, lines[line - l].length);
          final idx = ci;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (idx >= _ctrls.length) return;
            _foci[idx].requestFocus();
            _ctrls[idx].selection = TextSelection.collapsed(offset: off);
          });
          return;
        }
        ci++;
      }
      l += n;
    }
  }

  // ── Cmd+F ──
  /// Every case-insensitive match of [q] across the text blocks: (block, start, end).
  List<(int, int, int)> findMatches(String q) {
    final out = <(int, int, int)>[];
    if (q.isEmpty) return out;
    final needle = q.toLowerCase();
    for (var ci = 0; ci < _ctrls.length; ci++) {
      final hay = _ctrls[ci].text.toLowerCase();
      var i = hay.indexOf(needle);
      while (i >= 0) {
        out.add((ci, i, i + needle.length));
        i = hay.indexOf(needle, i + needle.length);
      }
    }
    return out;
  }

  /// Highlights [matches] and scrolls match [current] into view.
  void showFinds(List<(int, int, int)> matches, int current) {
    for (var ci = 0; ci < _ctrls.length; ci++) {
      _ctrls[ci].setFinds([
        for (var k = 0; k < matches.length; k++)
          if (matches[k].$1 == ci) (matches[k].$2, matches[k].$3, k == current),
      ]);
    }
    if (current < 0 || current >= matches.length) return;
    final (ci, start, _) = matches[current];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ro = _textKeys[ci].currentContext?.findRenderObject();
      RenderEditable? ed;
      void visit(RenderObject o) {
        if (ed != null) return;
        if (o is RenderEditable) { ed = o; return; }
        o.visitChildren(visit);
      }
      if (ro != null) visit(ro);
      final e = ed;
      if (e == null) return;
      final r = e.getLocalRectForCaret(TextPosition(offset: start));
      e.showOnScreen(rect: r.inflate(80), duration: const Duration(milliseconds: 180));
    });
  }

  void clearFinds() {
    for (final c in _ctrls) {
      c.setFinds(const []);
    }
  }

  void _rebuild(String body) {
    _lastText = body;
    _rebuildBlocks(_parseEdBlocks(body));
  }

  void _rebuildBlocks(List<_EdBlock> blocks) {
    _clear();
    _lastFocusedCtrl = null;
    _blocks = blocks;
    _gen++;
    var first = true;
    for (final b in _blocks) {
      if (b is _EdText) {
        final c = _MdController()..text = b.text;
        final f = first ? widget.firstFocus : FocusNode(onKeyEvent: widget.onKeyEvent);
        _ctrls.add(c);
        _foci.add(f);
        _textKeys.add(GlobalKey());
        first = false;
      }
    }
    // Notify parent when selection changes so toolbar can show active formats.
    for (final c in _ctrls) {
      c.addListener(() => _snapOutOfBox(c));
      c.addListener(() => widget.onSelectionChanged?.call());
      c.addListener(c.spellSoon);
      c.spellSoon(Duration.zero);
    }
    // Up/Down on the first/last line moves into the neighbouring text block.
    for (final f in _foci) {
      f.onKeyEvent = (n, e) =>
          _selectAllKeys(n, e) ?? _arrowNav(n, e) ?? widget.onKeyEvent(n, e);
    }
    // Track last focused block so toolbar can format even after losing focus.
    for (var i = 0; i < _foci.length; i++) {
      final idx = i;
      _foci[idx].addListener(() {
        if (_foci[idx].hasFocus) _lastFocusedCtrl = _ctrls[idx];
      });
    }
    if (mounted) setState(() {});
  }

  // ── select all across blocks ────────────────────────────────────────────
  // Cmd+A (or Ctrl+A) highlights every text block. While the whole note is
  // selected: copy/cut take the whole note, Delete clears it, typing replaces
  // it, and any other key or click drops back to a normal caret.
  bool _allSelected = false;

  void _selectWholeNote() {
    _allSelected = true;
    for (final c in _ctrls) {
      c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
      c.setHighlightAll(true);
    }
  }

  void _dropWholeSelection({FocusNode? keep}) {
    if (!_allSelected) return;
    _allSelected = false;
    for (var i = 0; i < _ctrls.length; i++) {
      _ctrls[i].setHighlightAll(false);
      if (_foci[i] == keep) continue;
      _ctrls[i].selection = const TextSelection.collapsed(offset: 0);
    }
  }

  void _replaceWholeNote(String text) {
    _allSelected = false;
    _setBody(text, reparse: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) revealOffset(text.length);
    });
  }

  KeyEventResult? _selectAllKeys(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return null;
    final hw = HardwareKeyboard.instance;
    final cmd = hw.isMetaPressed || hw.isControlPressed;
    final k = e.logicalKey;
    if (cmd && k == LogicalKeyboardKey.keyA) {
      _selectWholeNote();
      return KeyEventResult.handled;
    }
    if (!_allSelected) return null;
    if (<LogicalKeyboardKey>{
      LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight,
      LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight,
      LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlRight,
      LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight,
    }.contains(k)) return null;
    final body = _edBlocksToBody(_blocks);
    if (cmd && k == LogicalKeyboardKey.keyC) {
      NoteClipboard.copy(body);
      return KeyEventResult.handled;
    }
    if (cmd && k == LogicalKeyboardKey.keyX) {
      NoteClipboard.copy(body);
      _replaceWholeNote('');
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete) {
      _replaceWholeNote('');
      return KeyEventResult.handled;
    }
    final ch = e.character;
    if (!cmd && ch != null && ch.isNotEmpty && ch.codeUnitAt(0) >= 32) {
      _replaceWholeNote(ch);
      return KeyEventResult.handled;
    }
    _dropWholeSelection(keep: node);
    return null;
  }

  // The note is several text fields (split by images and tables). Arrow keys
  // at the top or bottom line of one carry on into the next, keeping the
  // caret's horizontal position.
  KeyEventResult? _arrowNav(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return null;
    final up = e.logicalKey == LogicalKeyboardKey.arrowUp;
    final down = e.logicalKey == LogicalKeyboardKey.arrowDown;
    if (!up && !down) return null;
    final hw = HardwareKeyboard.instance;
    if (hw.isShiftPressed || hw.isMetaPressed || hw.isAltPressed || hw.isControlPressed) return null;
    final ci = _foci.indexOf(node);
    final to = up ? ci - 1 : ci + 1;
    if (ci < 0 || to < 0 || to >= _ctrls.length) return null;
    final sel = _ctrls[ci].selection;
    if (!sel.isValid || !sel.isCollapsed) return null;
    final ctx = _textKeys[ci].currentContext, toCtx = _textKeys[to].currentContext;
    if (ctx == null || toCtx == null) return null;
    final re = _NotesPageState._findRenderEditable(ctx);
    final re2 = _NotesPageState._findRenderEditable(toCtx);
    if (re == null || re2 == null || !re.hasSize || !re2.hasSize) return null;
    final caret = re.getLocalRectForCaret(sel.extent);
    final edge = re.getLocalRectForCaret(
        TextPosition(offset: up ? 0 : _ctrls[ci].text.length));
    final onEdge = up ? caret.top <= edge.top + 1 : caret.top >= edge.top - 1;
    if (!onEdge) return null;
    final gx = re.localToGlobal(caret.center).dx;
    final lx = re2.globalToLocal(Offset(gx, 0)).dx.clamp(0.0, re2.size.width);
    final ly = up ? re2.size.height - 4 : 4.0;
    final pos = re2.getPositionForPoint(re2.localToGlobal(Offset(lx, ly)));
    _foci[to].requestFocus();
    _ctrls[to].selection = TextSelection.collapsed(offset: pos.offset);
    return KeyEventResult.handled;
  }

  // The hidden "- [ ] " prefix is not a place to type: keep the caret after it.
  static void _snapOutOfBox(_MdController c) {
    final sel = c.selection;
    if (!sel.isValid || !sel.isCollapsed) return;
    final t = c.text;
    final p = sel.start.clamp(0, t.length);
    final box = _boxOnLine(t, _lineStartAt(t, p));
    if (box != null && p < box.$2) c.selection = TextSelection.collapsed(offset: box.$2);
  }

  int? _boxDown; // checkbox char under the pointer at mouse-down

  // Index of the checkbox char under [global] in block [ci], if any.
  int? _boxHit(int ci, Offset global) {
    final ctx = _textKeys[ci].currentContext;
    if (ctx == null) return null;
    final re = _NotesPageState._findRenderEditable(ctx);
    if (re == null || !re.attached) return null;
    final t = _ctrls[ci].text;
    final p = re.getPositionForPoint(global).offset.clamp(0, t.length);
    final box = _boxOnLine(t, _lineStartAt(t, p));
    if (box == null) return null;
    final local = re.globalToLocal(global);
    final rects = re.getBoxesForSelection(
        TextSelection(baseOffset: box.$1, extentOffset: box.$1 + 1));
    for (final r in rects) {
      if (r.toRect().inflate(3).contains(local)) return box.$1;
    }
    return null;
  }

  void _toggleBox(int ci, int at) {
    final c = _ctrls[ci];
    final t = c.text;
    if (at >= t.length) return;
    final nt = t.replaceRange(at, at + 1, t[at] == ' ' ? 'x' : ' ');
    c.value = c.value.copyWith(text: nt);
    _onBlockTextChanged(ci, nt);
  }

  void _clear() {
    for (var i = 0; i < _ctrls.length; i++) {
      _ctrls[i].dispose();
      if (_foci[i] != widget.firstFocus) _foci[i].dispose();
    }
    _ctrls.clear();
    _foci.clear();
    _textKeys.clear();
  }

  void _focusNearest() {
    final tap = _tapPos;
    if (tap == null || _textKeys.isEmpty) {
      if (_foci.isNotEmpty) _foci.last.requestFocus();
      return;
    }
    int bestIdx = _foci.length - 1;
    double bestDist = double.infinity;
    for (var i = 0; i < _textKeys.length; i++) {
      final ctx = _textKeys[i].currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final tfGlobal = box.localToGlobal(Offset.zero);
      final tfRect = tfGlobal & box.size;
      if (tfRect.contains(tap)) return; // tap hit a text field — it handles its own focus
      final nearest = Offset(
        tap.dx.clamp(tfRect.left, tfRect.right),
        tap.dy.clamp(tfRect.top, tfRect.bottom),
      );
      final dist = (tap - nearest).distance;
      if (dist < bestDist) { bestDist = dist; bestIdx = i; }
    }
    _foci[bestIdx].requestFocus();
  }

  _MdController? get focusedCtrl {
    for (var i = 0; i < _foci.length; i++) {
      if (_foci[i].hasFocus) return _ctrls[i];
    }
    // Fall back to the last block that had focus — selection survives on desktop
    // even after the toolbar button click steals focus.
    return _lastFocusedCtrl;
  }

  // Re-request focus on the last active block so the selection highlight stays
  // visible after a formatting operation rebuilds the widget tree.
  void refocusActive() {
    for (var i = 0; i < _ctrls.length; i++) {
      if (_ctrls[i] == _lastFocusedCtrl) {
        _foci[i].requestFocus();
        return;
      }
    }
  }

  // Called by parent after modifying a block controller directly (Tab/Enter/paste)
  void syncFromCtrl(_MdController ctrl) {
    for (var i = 0; i < _ctrls.length; i++) {
      if (_ctrls[i] == ctrl) { _onBlockTextChanged(i, ctrl.text); return; }
    }
  }

  void _onBlockTextChanged(int ci, String v) {
    var idx = 0;
    _blocks = [
      for (final b in _blocks)
        if (b is _EdText) (idx++ == ci ? _EdText(v, b.align) : b) else b,
    ];
    final newBody = _edBlocksToBody(_blocks);
    _lastText = newBody;
    _updating = true;
    widget.controller.value = widget.controller.value.copyWith(text: newBody);
    _updating = false;
    widget.onChanged();
    _scheduleReflow();
  }

  // ── text wrapping around floated images ─────────────────────────────────
  // Text after a floated image is held in two blocks: the lines that start
  // beside the image, and the rest, full width below it. Moving lines between
  // them never changes the note body (blocks are joined by '\n'), so this is
  // purely layout. It is re-checked after every edit, resize and image load.
  bool _reflowQueued = false;

  void _scheduleReflow() {
    if (_reflowQueued) return;
    _reflowQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reflowQueued = false;
      if (mounted) _reflowFloats();
    });
  }

  void _reflowFloats() {
    var ci = 0;
    for (var bi = 0; bi < _blocks.length; bi++) {
      final b = _blocks[bi];
      if (b is _EdText) { ci++; continue; }
      if (b is! _EdImage || !_isFloatTag(b.tag)) continue;
      if (bi + 1 >= _blocks.length || _blocks[bi + 1] is! _EdText) continue;
      final beside = _blocks[bi + 1] as _EdText;
      final below = bi + 2 < _blocks.length && _blocks[bi + 2] is _EdText
          ? _blocks[bi + 2] as _EdText : null;
      final imgBox = _floatImgKeys[bi]?.currentContext?.findRenderObject() as RenderBox?;
      final txtCtx = _textKeys[ci].currentContext;
      if (imgBox == null || !imgBox.hasSize || txtCtx == null) continue;
      final imgH = imgBox.size.height;
      if (imgH < 30) continue; // image not loaded yet
      final re = _NotesPageState._findRenderEditable(txtCtx);
      if (re == null || !re.hasSize) continue;

      final lines = beside.text.split('\n');
      // A heading, or text after two blank lines, always starts below the
      // image, whatever the width (so the layout doesn't change with the window).
      int? clear;
      for (var i = 1; i < lines.length; i++) {
        if (_clearsFloat(lines, i)) { clear = i; break; }
      }
      // First line (after the first) that starts at or below the image's bottom.
      var off = lines.first.length + 1;
      int? k;
      for (var i = 1; i < (clear ?? lines.length); i++) {
        final y = re.getLocalRectForCaret(TextPosition(offset: off)).top;
        if (y >= imgH) { k = i; break; }
        off += lines[i].length + 1;
      }
      k ??= clear;
      List<_EdBlock>? next;
      if (k != null) {
        final moved = lines.sublist(k).join('\n');
        next = [
          ..._blocks.sublist(0, bi + 1),
          _EdText(lines.sublist(0, k).join('\n')),
          _EdText(below == null ? moved : '$moved\n${below.text}'),
          ..._blocks.sublist(below == null ? bi + 2 : bi + 3),
        ];
      } else if (below != null && re.size.height < imgH
          && !_clearsFloat([...lines, below.text.split('\n').first], lines.length)) {
        // Room left beside the image: pull the next line up.
        final bl = below.text.split('\n');
        next = [
          ..._blocks.sublist(0, bi + 1),
          _EdText('${beside.text}\n${bl.first}'),
          if (bl.length > 1) _EdText(bl.sublist(1).join('\n')),
          ..._blocks.sublist(bi + 3),
        ];
      }
      if (next != null) {
        _applyLayoutBlocks(next);
        return; // the next frame checks again
      }
    }
  }

  /// Whether line [i] of the text beside a floated image starts below it:
  /// a heading, or text after two blank lines.
  static bool _clearsFloat(List<String> lines, int i) {
    if (i < 1 || lines[i].trim().isEmpty) return false;
    if (RegExp(r'^#{1,6}\s').hasMatch(lines[i])) return true;
    return i >= 2 && lines[i - 1].trim().isEmpty && lines[i - 2].trim().isEmpty;
  }

  // Swap in a new block split with the same body, keeping the caret.
  void _applyLayoutBlocks(List<_EdBlock> next) {
    int? caret;
    var start = 0, ci = 0;
    for (final b in _blocks) {
      if (b is _EdText) {
        if (_foci[ci].hasFocus && _ctrls[ci].selection.isValid) {
          caret = start + _ctrls[ci].selection.baseOffset;
        }
        ci++;
      }
      start += _edBlocksToBody([b]).length + 1;
    }
    _rebuildBlocks(next);
    if (caret != null) {
      final at = caret;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) revealOffset(at);
      });
    }
    _scheduleReflow();
  }

  final _floatImgKeys = <int, GlobalKey>{};

  @override
  Widget build(BuildContext context) {
    // Line in the note body where each block starts (blocks are joined by '\n').
    final starts = <int>[];
    var line = 0;
    for (final b in _blocks) {
      starts.add(line);
      line += '\n'.allMatches(_edBlocksToBody([b])).length + 1;
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (d) => _tapPos = d.globalPosition,
      onTap: _focusNearest,
      child: LayoutBuilder(builder: (context, box) {
        final double maxW = (box.maxWidth.isFinite ? box.maxWidth : 900.0) - 40;
        var ci = 0, ti = 0;
        final children = <Widget>[];
        for (var bi = 0; bi < _blocks.length; bi++) {
          final b = _blocks[bi];
          if (b is _EdImage) {
            final f = _imgMeta(b).f;
            final next = bi + 1 < _blocks.length ? _blocks[bi + 1] : null;
            if ((f == 'left' || f == 'right') && next is _EdText) {
              // Floated: the lines that start beside the image sit next to it;
              // _reflowFloats moves the rest into the block below.
              final img = NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) { _scheduleReflow(); return false; },
                child: SizeChangedLayoutNotifier(
                  child: KeyedSubtree(
                    key: _floatImgKeys.putIfAbsent(bi, GlobalKey.new),
                    child: _buildImg(b, starts[bi], maxW * 0.6),
                  ),
                ),
              );
              final txt = Expanded(child: _buildTxt(ci++, next, starts[bi + 1]));
              children.add(Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: f == 'left'
                      ? [img, const SizedBox(width: 14), txt]
                      : [txt, const SizedBox(width: 14), img],
                ),
              ));
              bi++;
              continue;
            }
            children.add(_buildImg(b, starts[bi], maxW));
          } else if (b is _EdText) {
            children.add(_buildTxt(ci++, b, starts[bi]));
          } else if (b is _EdTable) {
            children.add(_buildTable(ti++, b));
          }
        }
        // Spacer at the bottom so clicking below the last image focuses the last text block
        children.add(const SizedBox(height: 120));
        _scheduleReflow();
        _scheduleMeasure();
        _layerW = maxW;
        final bodyLines = _edBlocksToBody(_blocks).split('\n');
        return SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: DragTarget<FlagDrag>(
            onAcceptWithDetails: _acceptFlag,
            builder: (_, __, ___) => SizedBox(
              width: maxW,
              child: Stack(key: _layerKey, clipBehavior: Clip.none, children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: children,
                ),
                // Flags sit above the text and may cover it.
                for (final f in widget.flags)
                  Positioned(
                    left: f.x * maxW - FlagMark.tipX,
                    top: _flagY(f, bodyLines) - FlagMark.tipY,
                    child: FlagMark(
                      flag: f,
                      active: f.id == widget.activeFlag,
                      onTap: () => widget.onFlagTap?.call(f),
                      onMenu: (g) => widget.onFlagMenu?.call(f, g),
                    ),
                  ),
              ]),
            ),
          ),
        );
      }),
    );
  }

  // ── placed flags ──
  // Each body line's top in the flag layer (null for image/table lines),
  // measured after layout. Flags hang off their line (PlacedFlag.line + dy).
  List<double?> _lineTops = const [];
  bool _measureQueued = false;

  void _scheduleMeasure() {
    if (_measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureQueued = false;
      if (mounted) _measureLines();
    });
  }

  void _measureLines() {
    final layer = _layerKey.currentContext?.findRenderObject() as RenderBox?;
    if (layer == null || !layer.attached) return;
    final tops = <double?>[];
    var ci = 0;
    for (final b in _blocks) {
      final n = '\n'.allMatches(_edBlocksToBody([b])).length + 1;
      if (b is _EdText && ci < _textKeys.length) {
        final ctx = _textKeys[ci].currentContext;
        final re = ctx == null ? null : _NotesPageState._findRenderEditable(ctx);
        final ls = _ctrls[ci].text.split('\n');
        var off = 0;
        for (var k = 0; k < n; k++) {
          double? top;
          if (re != null && re.attached && k < ls.length) {
            final caret = re.getLocalRectForCaret(TextPosition(offset: off));
            top = layer.globalToLocal(re.localToGlobal(caret.topLeft)).dy;
          }
          tops.add(top);
          if (k < ls.length) off += ls[k].length + 1;
        }
        ci++;
      } else {
        for (var k = 0; k < n; k++) {
          tops.add(null);
        }
      }
    }
    var same = tops.length == _lineTops.length;
    for (var i = 0; same && i < tops.length; i++) {
      final a = tops[i], b = _lineTops[i];
      same = (a == null && b == null) || (a != null && b != null && (a - b).abs() < 0.5);
    }
    if (!same) setState(() => _lineTops = tops);
    // Flags from before lines were used get a line now.
    final old = [for (final f in widget.flags) if (f.line == null) f];
    if (old.isNotEmpty) {
      final out = <(PlacedFlag, ({int line, double dy, String anchor}))>[];
      for (final f in old) {
        final a = anchorAt(f.y);
        if (a != null) out.add((f, a));
      }
      if (out.isNotEmpty) widget.onAnchorFlags?.call(out);
    }
  }

  double? _topOf(int line) {
    for (var i = line.clamp(0, _lineTops.length - 1); i >= 0; i--) {
      final t = i < _lineTops.length ? _lineTops[i] : null;
      if (t != null) return t;
    }
    return null;
  }

  double _flagY(PlacedFlag f, List<String> lines) {
    final r = resolveFlagLine(f, lines);
    if (r == null || _lineTops.isEmpty) return f.y;
    final top = _topOf(r);
    return top == null ? f.y : top + f.dy;
  }

  /// The line a flag dropped at layer [y] belongs to: the last text line whose
  /// top is at or above it.
  ({int line, double dy, String anchor})? anchorAt(double y) {
    if (_lineTops.isEmpty) return null;
    final lines = _edBlocksToBody(_blocks).split('\n');
    int? best;
    for (var i = 0; i < _lineTops.length && i < lines.length; i++) {
      final t = _lineTops[i];
      if (t == null) continue;
      if (t <= y || best == null) best = i;
      if (t > y) break;
    }
    if (best == null) return null;
    return (line: best, dy: y - _lineTops[best]!, anchor: lines[best].trim());
  }

  /// Scrolls so [f] is in view.
  void revealFlag(PlacedFlag f) => revealY(_flagY(f, _edBlocksToBody(_blocks).split('\n')));

  void _acceptFlag(DragTargetDetails<FlagDrag> d) {
    final box = _layerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final p = box.globalToLocal(d.offset);
    widget.onDropFlag?.call(d.data.id, (p.dx / _layerW).clamp(0.0, 1.0), p.dy < 0 ? 0 : p.dy);
  }

  /// Where a new flag goes when made with the button or ⌘⇧L: just right of the
  /// cursor, else the top of what's in view.
  ({double x, double y}) newFlagSpot() {
    final layer = _layerKey.currentContext?.findRenderObject() as RenderBox?;
    final ci = _focusedIndex();
    if (layer != null && ci >= 0) {
      final ctx = _textKeys[ci].currentContext;
      final re = ctx == null ? null : _NotesPageState._findRenderEditable(ctx);
      final sel = _ctrls[ci].selection;
      if (re != null && re.attached && sel.isValid) {
        final caret = re.getLocalRectForCaret(TextPosition(offset: sel.end.clamp(0, _ctrls[ci].text.length)));
        final p = layer.globalToLocal(re.localToGlobal(caret.topRight));
        return (x: ((p.dx + 2) / _layerW).clamp(0.0, 1.0), y: p.dy + FlagMark.tipY - 2);
      }
    }
    return (x: 0.95, y: (_scroll.hasClients ? _scroll.offset : 0) + 20);
  }

  /// The layer position of body offset [offset] (the left edge of that character).
  ({double x, double y})? spotAt(int offset) {
    final layer = _layerKey.currentContext?.findRenderObject() as RenderBox?;
    if (layer == null) return null;
    var start = 0, ci = 0;
    for (final b in _blocks) {
      final len = _edBlocksToBody([b]).length;
      if (b is _EdText) {
        if (offset >= start && offset <= start + len) {
          final ctx = _textKeys[ci].currentContext;
          final re = ctx == null ? null : _NotesPageState._findRenderEditable(ctx);
          if (re == null || !re.attached) return null;
          final o = (offset - start).clamp(0, _ctrls[ci].text.length);
          final caret = re.getLocalRectForCaret(TextPosition(offset: o));
          final p = layer.globalToLocal(re.localToGlobal(Offset(caret.left, caret.bottom)));
          return (x: ((p.dx + FlagMark.tipX) / _layerW).clamp(0.0, 1.0), y: p.dy - 2);
        }
        ci++;
      }
      start += len + 1;
    }
    return null;
  }

  /// Scrolls so the flag at [y] is in view.
  void revealY(double y) {
    if (!_scroll.hasClients) return;
    final target = (y - 120).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  // ── moving images by drag and drop ──────────────────────────────────────
  ({Object owner, double y, int line})? _drop; // where a dragged image would land

  void _setDrop(({Object owner, double y, int line})? d) {
    if (d?.owner == _drop?.owner && d?.y == _drop?.y && d?.line == _drop?.line) return;
    setState(() => _drop = d);
  }

  // Drop point inside text block [ci]: the line boundary nearest [global].
  ({Object owner, double y, int line})? _dropInText(int ci, Offset global, int startLine) {
    final ctx = _textKeys[ci].currentContext;
    if (ctx == null) return null;
    final field = ctx.findRenderObject() as RenderBox?;
    final re = _NotesPageState._findRenderEditable(ctx);
    if (field == null || re == null || !re.attached) return null;
    final t = _ctrls[ci].text;
    final pos = re.getPositionForPoint(global).offset.clamp(0, t.length);
    final caret = re.getLocalRectForCaret(TextPosition(offset: pos));
    final after = re.globalToLocal(global).dy > caret.center.dy;
    final y = field.globalToLocal(re.localToGlobal(Offset(0, after ? caret.bottom : caret.top))).dy;
    final lineInBlock = '\n'.allMatches(t.substring(0, pos)).length;
    return (owner: ci, y: y, line: startLine + lineInBlock + (after ? 1 : 0));
  }

  void _moveImage(_ImgDrag d, int target) {
    final lines = _edBlocksToBody(_blocks).split('\n');
    final src = d.line;
    if (src < 0 || src >= lines.length || lines[src] != d.tag) return;
    if (target == src || target == src + 1) return;
    final tag = lines.removeAt(src);
    final at = (target > src ? target - 1 : target).clamp(0, lines.length);
    lines.insert(at, tag);
    _setBody(lines.join('\n'), reparse: true);
  }

  Widget _dropLine(double y) => Positioned(
        left: 0, right: 0, top: y - 1,
        child: IgnorePointer(
          child: Container(height: 2, decoration: BoxDecoration(
            color: Palette.accent, borderRadius: BorderRadius.circular(1))),
        ),
      );

  ({double w, String f}) _imgMeta(_EdImage img) {
    try {
      final m = RegExp(r'^\!\[(.*?)\]').firstMatch(img.tag);
      if (m != null) {
        final meta = jsonDecode(m.group(1)!) as Map;
        return (w: ((meta['w'] as num?)?.toDouble()) ?? 500, f: meta['f'] as String? ?? 'none');
      }
    } catch (_) {}
    return (w: 500, f: 'none');
  }

  Widget _buildTxt(int ci, _EdText b, int startLine) => DragTarget<_ImgDrag>(
    onMove: (d) => _setDrop(_dropInText(ci, d.offset, startLine)),
    onLeave: (_) => _setDrop(null),
    onAcceptWithDetails: (d) {
      final t = _dropInText(ci, d.offset, startLine);
      _setDrop(null);
      if (t != null) _moveImage(d.data, t.line);
    },
    builder: (context, _, __) => Stack(clipBehavior: Clip.none, children: [
      _buildTxtField(ci),
      if (_drop != null && _drop!.owner == ci) _dropLine(_drop!.y),
    ]),
  );

  Widget _buildTxtField(int ci) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 32),
    child: MouseRegion(
      onHover: (e) => _onBlockHover(ci, e.localPosition),
      onExit:  (_) => _hideKwTooltip(),
      child: Listener(
      onPointerDown: (e) {
        if (e.buttons == kSecondaryMouseButton) _hideKwTooltip();
        _dropWholeSelection();
        _boxDown = _boxHit(ci, e.position);
      },
      onPointerUp: (e) {
        final hit = _boxHit(ci, e.position);
        if (hit != null && hit == _boxDown) _toggleBox(ci, hit);
        _boxDown = null;
      },
      child: TextField(
        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
        key: _textKeys[ci],
        controller: _ctrls[ci],
        focusNode:  _foci[ci],
        maxLines: null,
        minLines: 1,
        textAlign: switch (_txtBlock(ci).align) {
          'center' => TextAlign.center,
          'right' => TextAlign.right,
          _ => TextAlign.start,
        },
        spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
        contextMenuBuilder: (ctx, es) => _contextMenu(ci, ctx, es),
        style: const TextStyle(fontSize: 13, height: 1.6, color: Palette.text),
        decoration: const InputDecoration(
          hintText: '', border: InputBorder.none,
          isDense: true, contentPadding: EdgeInsets.zero,
        ),
        onChanged: (v) => _onBlockTextChanged(ci, v),
      ),
      ),
    ),
  );

  /// The usual text menu, plus Unlink / Link for a keyword word found by
  /// KeywordHighlight (not a <kw> mark: those are the keyword's own place).
  Widget _contextMenu(int ci, BuildContext ctx, EditableTextState es) {
    final items = [
      for (final it in es.contextMenuButtonItems)
        switch (it.type) {
          ContextMenuButtonType.copy when widget.onCopy != null =>
            it.copyWith(onPressed: () { ContextMenuController.removeAny(); widget.onCopy!(false); }),
          ContextMenuButtonType.cut when widget.onCopy != null =>
            it.copyWith(onPressed: () { ContextMenuController.removeAny(); widget.onCopy!(true); }),
          ContextMenuButtonType.paste when widget.onPasteText != null =>
            it.copyWith(onPressed: () { ContextMenuController.removeAny(); widget.onPasteText!(); }),
          _ => it,
        },
    ];
    final sel = es.textEditingValue.selection;
    final text = es.textEditingValue.text;
    final spellItems = Spell.menuItems(_ctrls[ci], es, onLearned: () {
      for (final c in _ctrls) { c.respell(); }
    });
    final hit = sel.isValid && widget.onSetLinked != null && _kwWordAt(text, sel.start) == null
        ? KeywordHighlight.wordAt(text, sel.start)
        : null;
    if (hit != null) {
      items.insert(0, ContextMenuButtonItem(
        label: hit.skipped ? 'Link “${hit.word}” as keyword' : 'Unlink “${hit.word}” in this note',
        onPressed: () {
          ContextMenuController.removeAny();
          _hideKwTooltip();
          widget.onSetLinked!(hit.word, hit.skipped);
        },
      ));
    }
    // The selection, or the <kw> mark the cursor is in.
    final phrase = (sel.isValid && !sel.isCollapsed
            ? text.substring(sel.start, sel.end)
            : sel.isValid ? (_kwWordAt(text, sel.start) ?? '') : '')
        .replaceAll(RegExp(r'</?kw>'), '')
        .trim();
    if (widget.onAddAlias != null && phrase.isNotEmpty && phrase.length <= 80 &&
        !phrase.contains('\n') && widget.keywords.length > 1) {
      items.insert(0, ContextMenuButtonItem(
        label: sel.isCollapsed ? 'Add “$phrase” to another keyword…' : 'Add to keyword…',
        onPressed: () {
          ContextMenuController.removeAny();
          widget.onAddAlias!(phrase);
        },
      ));
    }
    items.insertAll(0, spellItems);
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: es.contextMenuAnchors,
      buttonItems: items,
    );
  }

  Widget _buildImg(_EdImage img, int line, double maxW) {
    final file = File('${widget.imagesRoot}/images/${img.fname}');
    if (!file.existsSync()) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text('⚠ ${img.fname}',
            style: const TextStyle(fontSize: 11, color: Palette.muted)),
      );
    }
    final meta = _imgMeta(img);
    final owner = 'img$line';
    final key = _imgBoxes.putIfAbsent(line, GlobalKey.new);
    final image = _ResizableImage(
      file: file,
      initialWidth: meta.w,
      maxWidth: maxW,
      float: meta.f,
      drag: _ImgDrag(line, img.tag),
      onWidthChanged: (nw) => _updateImageMeta(img, w: nw),
      onFloat: (f) => _updateImageMeta(img, f: f),
      onDelete: () => _deleteImage(img),
      onCopy:   () => _copyImage(file),
      onSave:   () => _saveImageToDownloads(file),
    );
    // Dropping another image on this one puts it above or below.
    return DragTarget<_ImgDrag>(
      onWillAcceptWithDetails: (d) => d.data.line != line,
      onMove: (d) {
        final r = key.currentContext?.findRenderObject() as RenderBox?;
        if (r == null) return;
        final below = r.globalToLocal(d.offset).dy > r.size.height / 2;
        _setDrop((owner: owner, y: below ? r.size.height - 4 : 4, line: below ? line + 1 : line));
      },
      onLeave: (_) => _setDrop(null),
      onAcceptWithDetails: (d) {
        final t = _drop;
        _setDrop(null);
        if (t != null && t.owner == owner) _moveImage(d.data, t.line);
      },
      builder: (context, _, __) => Padding(
        key: key,
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Stack(clipBehavior: Clip.none, children: [
          meta.f == 'none' ? Center(child: image) : image,
          if (_drop != null && _drop!.owner == owner) _dropLine(_drop!.y - 8),
        ]),
      ),
    );
  }

  final _imgBoxes = <int, GlobalKey>{};

  Widget _buildTable(int ti, _EdTable t) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: _TableEditor(
      key: ValueKey('table-$_gen-$ti'),
      raw: t.raw,
      onChanged: (raw) => _onTableChanged(ti, raw),
      onDelete: () => _deleteTable(ti),
    ),
  );

  void _setBody(String body, {bool reparse = false}) {
    if (reparse) _rebuild(body); else _lastText = body;
    _updating = true;
    widget.controller.value = widget.controller.value.copyWith(text: body);
    _updating = false;
    widget.onChanged();
  }

  void _onTableChanged(int ti, String raw) {
    var idx = 0;
    _blocks = [
      for (final b in _blocks)
        if (b is _EdTable) (idx++ == ti ? _EdTable(raw) : b) else b,
    ];
    _setBody(_edBlocksToBody(_blocks));
  }

  Future<void> _deleteTable(int ti) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete table?'),
        content: const Text('The table and everything in it will be removed from this note.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true),  child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    var idx = 0;
    final i = _blocks.indexWhere((b) => b is _EdTable && idx++ == ti);
    if (i < 0) return;
    _blocks = [..._blocks]..removeAt(i);
    _setBody(_edBlocksToBody(_blocks), reparse: true);
  }

  int _blockIndexOf<T extends _EdBlock>(int n) {
    var idx = 0;
    return _blocks.indexWhere((b) => b is T && idx++ == n);
  }

  void insertTable(String md) => _insertBlock(md);

  /// Inserts [md] on the line after the cursor in the active text block.
  void _insertBlock(String md) {
    if (_ctrls.isEmpty) return;
    var ci = _foci.indexWhere((f) => f.hasFocus);
    if (ci < 0 && _lastFocusedCtrl != null) ci = _ctrls.indexOf(_lastFocusedCtrl!);
    if (ci < 0) ci = _ctrls.length - 1;
    final text = _ctrls[ci].text;
    final sel = _ctrls[ci].selection;
    final off = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    final eol = text.indexOf('\n', off);
    final pos = eol < 0 ? text.length : eol;
    final before = text.substring(0, pos), after = text.substring(pos);
    final newText = '${before.isEmpty ? '' : '$before\n'}$md$after';
    final at = _blockIndexOf<_EdText>(ci);
    _blocks = [..._blocks]..[at] = _EdText(newText);
    _setBody(_edBlocksToBody(_blocks), reparse: true);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // Puts the image on the macOS clipboard so it can be pasted anywhere.
  Future<void> _copyImage(File file) async {
    final ext = file.path.split('.').last.toLowerCase();
    var src = file;
    String cls;
    if (ext == 'png') {
      cls = '«class PNGf»';
    } else if (ext == 'jpg' || ext == 'jpeg') {
      cls = 'JPEG picture';
    } else {
      // Other formats: convert a temporary copy to PNG first.
      final tmp = '${Directory.systemTemp.path}/orlin_copy_${DateTime.now().millisecondsSinceEpoch}.png';
      final conv = await Process.run('sips', ['-s', 'format', 'png', file.path, '--out', tmp]);
      if (conv.exitCode != 0) { _toast('Could not copy image.'); return; }
      src = File(tmp);
      cls = '«class PNGf»';
    }
    final r = await Process.run('osascript', [
      '-e', 'on run argv',
      '-e', 'set the clipboard to (read (POSIX file (item 1 of argv)) as $cls)',
      '-e', 'end run',
      src.path,
    ]);
    if (src.path != file.path) { try { src.deleteSync(); } catch (_) {} }
    _toast(r.exitCode == 0 ? 'Image copied.' : 'Could not copy image.');
  }

  // Copies the image into ~/Downloads (never overwriting) and reveals it.
  Future<void> _saveImageToDownloads(File file) async {
    final home = Platform.environment['HOME'];
    if (home == null) { _toast('Could not find Downloads.'); return; }
    final name = file.uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext  = dot > 0 ? name.substring(dot) : '';
    var dest = File('$home/Downloads/$name');
    for (var n = 2; dest.existsSync(); n++) {
      dest = File('$home/Downloads/$base ($n)$ext');
    }
    try {
      await file.copy(dest.path);
    } catch (_) {
      _toast('Could not save image.');
      return;
    }
    await Process.run('open', ['-R', dest.path]);
    _toast('Saved to Downloads.');
  }

  // Removes the image from the note. The file in data/notes/images is kept,
  // so nothing is lost if it was removed by mistake or used by another note.
  Future<void> _deleteImage(_EdImage img) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove image?'),
        content: const Text('The image will be removed from this note.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true),  child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final i = _blocks.indexWhere((b) => b is _EdImage && b.tag == img.tag);
    if (i < 0) return;
    _blocks = [..._blocks]..removeAt(i);
    _rebuild(_edBlocksToBody(_blocks));
    _updating = true;
    widget.controller.value = widget.controller.value.copyWith(text: _lastText);
    _updating = false;
    widget.onChanged();
  }

  void _updateImageMeta(_EdImage img, {double? w, String? f}) {
    Map<String, dynamic> meta = {};
    try {
      final m = RegExp(r'^\!\[(.*?)\]').firstMatch(img.tag);
      if (m != null) meta = Map<String, dynamic>.from(jsonDecode(m.group(1)!) as Map);
    } catch (_) {}
    if (w != null) meta['w'] = w.round();
    if (f != null) meta['f'] = f;
    final urlMatch = RegExp(r'\]\((.+)\)$').firstMatch(img.tag);
    final path = urlMatch?.group(1) ?? 'images/${img.fname}';
    final newTag = '![${jsonEncode(meta)}]($path)';
    // This exact block; if it was already replaced (several resize steps in
    // one frame), the block showing the same file.
    var at = _blocks.indexWhere((b) => identical(b, img));
    if (at < 0) at = _blocks.indexWhere((b) => b is _EdImage && b.fname == img.fname);
    if (at < 0) return;
    _blocks = [..._blocks]..[at] = _EdImage(tag: newTag, fname: img.fname);
    final newBody = _edBlocksToBody(_blocks);
    _lastText = newBody;
    _updating = true;
    widget.controller.value = widget.controller.value.copyWith(text: newBody);
    _updating = false;
    widget.onChanged();
    setState(() {});
  }
}

/// What is carried while an image is dragged: its line in the body and its tag.
class _ImgDrag {
  const _ImgDrag(this.line, this.tag);
  final int line;
  final String tag;
}

class _ResizableImage extends StatefulWidget {
  const _ResizableImage({
    required this.file,
    required this.initialWidth,
    required this.maxWidth,
    required this.float,
    required this.drag,
    required this.onWidthChanged,
    required this.onFloat,
    required this.onDelete,
    required this.onCopy,
    required this.onSave,
  });
  final File file;
  final double initialWidth;
  final double maxWidth;
  final String float; // left | none | right
  final _ImgDrag drag;
  final void Function(double) onWidthChanged;
  final void Function(String) onFloat;
  final VoidCallback onDelete;
  final VoidCallback onCopy;
  final VoidCallback onSave;

  @override
  State<_ResizableImage> createState() => _ResizableImageState();
}

class _ResizableImageState extends State<_ResizableImage> {
  late double _w;
  bool _resizing = false;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _w = widget.initialWidth;
  }

  @override
  void didUpdateWidget(_ResizableImage old) {
    super.didUpdateWidget(old);
    if (!_resizing) _w = widget.initialWidth;
  }

  double get _max => math.max(60.0, widget.maxWidth);
  double get _shown => _w.clamp(60.0, _max);

  Widget _btn(IconData icon, String tip, VoidCallback onTap, {bool on = false}) => Padding(
    padding: const EdgeInsets.only(left: 4),
    child: Tooltip(
      message: tip,
      child: Material(
        color: on ? Palette.accent.withValues(alpha: 0.9) : Palette.panel.withValues(alpha: 0.9),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, size: 14, color: on ? Palette.bg : Palette.text),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final w = _shown;
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.file(widget.file, width: w, fit: BoxFit.contain),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit:  (_) => setState(() => _hover = false),
      child: SizedBox(
        width: w,
        child: Stack(clipBehavior: Clip.none, children: [
          // The picture itself is the handle for moving it.
          MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: Draggable<_ImgDrag>(
              data: widget.drag,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: Transform.translate(
                offset: const Offset(-24, -24),
                child: Opacity(
                  opacity: 0.75,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.file(widget.file, width: math.min(w, 180), fit: BoxFit.contain),
                  ),
                ),
              ),
              childWhenDragging: Opacity(opacity: 0.3, child: picture),
              child: picture,
            ),
          ),
          if (_hover || _resizing) ...[
            Positioned(
              top: 6, right: 6,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _btn(Icons.format_align_left,   'Image left, text beside',  () => widget.onFloat('left'),  on: widget.float == 'left'),
                _btn(Icons.format_align_center, 'Image on its own line',    () => widget.onFloat('none'),  on: widget.float == 'none'),
                _btn(Icons.format_align_right,  'Image right, text beside', () => widget.onFloat('right'), on: widget.float == 'right'),
                const SizedBox(width: 6),
                _btn(Icons.copy_outlined,     'Copy image',        widget.onCopy),
                _btn(Icons.download_outlined, 'Save to Downloads', widget.onSave),
                _btn(Icons.close,             'Remove image',      widget.onDelete),
              ]),
            ),
            // Corner handle: drag to resize; height follows the aspect ratio.
            Positioned(
              right: widget.float == 'right' ? null : -5,
              left: widget.float == 'right' ? -5 : null,
              bottom: -5,
              child: MouseRegion(
                cursor: widget.float == 'right'
                    ? SystemMouseCursors.resizeUpRightDownLeft
                    : SystemMouseCursors.resizeUpLeftDownRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => setState(() { _resizing = true; _w = _shown; }),
                  onPanUpdate: (d) => setState(() {
                    final dx = widget.float == 'right' ? -d.delta.dx : d.delta.dx;
                    _w = (_w + dx).clamp(60.0, _max);
                  }),
                  onPanEnd: (_) {
                    setState(() => _resizing = false);
                    widget.onWidthChanged(_w);
                  },
                  child: Container(
                    width: 14, height: 14,
                    decoration: BoxDecoration(
                      color: _resizing ? Palette.accent : Palette.panel,
                      border: Border.all(color: Palette.accent, width: 1.5),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

sealed class _EdBlock { const _EdBlock(); }
/// Text lines. [align] is 'left', 'center' or 'right': aligned lines are
/// stored as <center>…</center> / <right>…</right>, one wrapper per line, and
/// [text] holds them without the wrappers.
class _EdText  extends _EdBlock {
  final String text; final String align;
  const _EdText(this.text, [this.align = 'left']);
}

final _alignRe = RegExp(r'^<(center|right)>(.*)</(center|right)>$');

/// Removes any alignment wrapper from [line], then applies [align].
String _setLineAlign(String line, String align) {
  final m = _alignRe.firstMatch(line);
  final inner = m != null && m.group(1) == m.group(3) ? m.group(2)! : line;
  return align == 'left' ? inner : '<$align>$inner</$align>';
}
class _EdImage extends _EdBlock {
  final String tag; final String fname;
  const _EdImage({required this.tag, required this.fname});
}
class _EdTable extends _EdBlock { final String raw; const _EdTable(this.raw); }

// ── checkbox lines ("  - [ ] text") live inline in the text, like bullets ────

final _boxRe = RegExp(r'^(\s*)([-*]) \[( |x|X)\]( ?)');

int _lineStartAt(String text, int pos) =>
    pos <= 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;

String _lineAt(String text, int lineStart) {
  final e = text.indexOf('\n', lineStart);
  return text.substring(lineStart, e < 0 ? text.length : e);
}

/// Checkbox on the line starting at [lineStart]: (index of the ' '/'x' char,
/// end of the "- [ ] " prefix), or null if the line is not a checkbox.
(int, int)? _boxOnLine(String text, int lineStart) {
  final m = _boxRe.firstMatch(_lineAt(text, lineStart));
  if (m == null) return null;
  return (lineStart + m.group(1)!.length + 3, lineStart + m.end);
}

List<_EdBlock> _parseEdBlocks(String body) {
  final blocks = <_EdBlock>[];
  final buf = <String>[];
  final lines = body.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (NoteTable.startsAt(lines, i)) {
      blocks.add(_EdText(buf.join('\n'))); buf.clear();
      final n = NoteTable.lengthAt(lines, i);
      blocks.add(_EdTable(lines.sublist(i, i + n).join('\n')));
      i += n - 1;
    } else if (line.startsWith('![') && line.contains('](') && line.endsWith(')')) {
      blocks.add(_EdText(buf.join('\n'))); buf.clear();
      final pi = line.lastIndexOf('](');
      final path = line.substring(pi + 2, line.length - 1);
      final fname = path.contains('/') ? path.substring(path.lastIndexOf('/') + 1) : path;
      blocks.add(_EdImage(tag: line, fname: fname));
    } else if (_alignRe.firstMatch(line) case final m? when m.group(1) == m.group(3)) {
      final align = m.group(1)!;
      if (blocks.isNotEmpty && buf.isEmpty && blocks.last is _EdText && (blocks.last as _EdText).align == align) {
        final prev = blocks.removeLast() as _EdText;
        blocks.add(_EdText('${prev.text}\n${m.group(2)}', align));
      } else {
        if (buf.isNotEmpty) { blocks.add(_EdText(buf.join('\n'))); buf.clear(); }
        blocks.add(_EdText(m.group(2)!, align));
      }
    } else {
      buf.add(line);
    }
  }
  // Ending on an aligned line needs no empty block after it.
  if (buf.isNotEmpty || blocks.isEmpty || (blocks.last is! _EdText) ||
      (blocks.last as _EdText).align == 'left') {
    blocks.add(_EdText(buf.join('\n')));
  }
  return blocks;
}

bool _isFloatTag(String tag) =>
    tag.contains('"f":"left"') || tag.contains('"f":"right"');


// ── inline formatting: apply/remove a marker pair without overlapping tags ──

final _spanRe = RegExp(r'\*\*(.+?)\*\*(?!\*)|\*(.+?)\*|`(.+?)`|<u>(.+?)</u>|~~(.+?)~~|<kw>(.+?)</kw>|\[\[(.+?)\]\]');
const _openOf = ['**', '*', '`', '<u>', '~~', '<kw>', '[['];
const _closeOf = ['**', '*', '`', '</u>', '~~', '</kw>', ']]'];

// Removes every [open]..[close] span inside [s], keeping other formatting.
String _stripFormat(String s, String open) {
  final buf = StringBuffer();
  var last = 0;
  for (final m in _spanRe.allMatches(s)) {
    buf.write(s.substring(last, m.start));
    final g = [for (var i = 1; i <= 7; i++) m.group(i)].indexWhere((x) => x != null);
    final inner = m.group(g + 1)!;
    if (_openOf[g] == open) {
      buf.write(g == 2 ? inner : _stripFormat(inner, open));
    } else if (g == 2) {
      buf.write(m.group(0));
    } else {
      buf.write('${_openOf[g]}${_stripFormat(inner, open)}${_closeOf[g]}');
    }
    last = m.end;
  }
  buf.write(s.substring(last));
  return buf.toString();
}

// Every formatted span in [line], nested ones included, as
// (start, end, open length, close length) relative to [base].
List<(int, int, int, int)> _allSpans(String s, int base) {
  final out = <(int, int, int, int)>[];
  for (final m in _spanRe.allMatches(s)) {
    final g = [for (var i = 1; i <= 7; i++) m.group(i)].indexWhere((x) => x != null);
    final o = _openOf[g].length, c = _closeOf[g].length;
    out.add((base + m.start, base + m.end, o, c));
    if (g != 2) out.addAll(_allSpans(m.group(g + 1)!, base + m.start + o));
  }
  return out;
}

// Applies or removes [open]/[close] on [start,end) of [text].
// Returns the new text and the new selection.
(String, int, int)? _applyFormat(String text, int start, int end, String open, String close) {
  // Toggle off when the selection sits inside one span of this format.
  final pat = RegExp('${RegExp.escape(open)}(.+?)${RegExp.escape(close)}${open == '**' ? r'(?!\*)' : ''}');
  for (final m in pat.allMatches(text)) {
    if (open == '*') {
      final p = m.start > 0 ? text[m.start - 1] : '';
      final n = m.end < text.length ? text[m.end] : '';
      if (p == '*' || n == '*') continue;
    }
    if (m.start <= start && end <= m.end) {
      final inner = m.group(1)!;
      final newText = text.replaceRange(m.start, m.end, inner);
      return (newText, m.start, m.start + inner.length);
    }
  }

  // Work line by line (spans never cross a line break).
  final pieces = <(int, int)>[];
  var lineStart = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
  while (true) {
    final le0 = text.indexOf('\n', lineStart);
    final lineEnd = le0 < 0 ? text.length : le0;
    final line = text.substring(lineStart, lineEnd);
    final prefix = RegExp(r'^(#{1,3} |\s*[-*] \[[ xX]\] ?|\s*[-*] |> )').firstMatch(line)?.end ?? 0;
    var a = (start > lineStart ? start : lineStart).clamp(lineStart + prefix, lineEnd);
    var b = (end < lineEnd ? end : lineEnd).clamp(a, lineEnd);
    while (a < b && text[a] == ' ') a++;
    while (b > a && text[b - 1] == ' ') b--;
    if (a < b) {
      final spans = _allSpans(line, lineStart);
      var changed = true;
      while (changed) {
        changed = false;
        for (final (s, e, o, c) in spans) {
          if (e <= a || s >= b) continue;        // no overlap
          if (s >= a && e <= b) continue;        // fully inside the selection
          if (s <= a && e >= b) {                // encloses it: stay inside the markers
            final na = a < s + o ? s + o : a, nb = b > e - c ? e - c : b;
            if (na != a || nb != b) { a = na; b = nb < na ? na : nb; changed = true; }
            continue;
          }
          if (s < a) a = s; else b = e;          // straddles one edge: take it whole
          changed = true;
        }
      }
      if (a < b) pieces.add((a, b));
    }
    if (le0 < 0 || le0 >= end) break;
    lineStart = le0 + 1;
  }
  if (pieces.isEmpty) return null;

  // If every piece is already exactly one span of this format, remove it.
  final whole = RegExp('^${RegExp.escape(open)}(.+)${RegExp.escape(close)}\$');
  final allOn = pieces.every((p) {
    final seg = text.substring(p.$1, p.$2);
    final m = whole.firstMatch(seg);
    return m != null && _stripFormat(seg, open) == m.group(1);
  });

  var out = text;
  var shift = 0;
  for (final (a, b) in pieces.reversed) {
    final seg = out.substring(a, b);
    final rep = allOn ? _stripFormat(seg, open) : '$open${_stripFormat(seg, open)}$close';
    out = out.replaceRange(a, b, rep);
    shift += rep.length - (b - a);
  }
  return (out, pieces.first.$1, pieces.last.$2 + shift);
}

String _edBlocksToBody(List<_EdBlock> blocks) =>
    blocks.map((b) => switch (b) {
          _EdText t  => t.align == 'left'
              ? t.text
              : t.text.split('\n').map((l) => '<${t.align}>$l</${t.align}>').join('\n'),
          _EdImage i => i.tag,
          _EdTable t => t.raw,
        }).join('\n');

//   **bold** → bold text
//   *italic* → italic text
//   `code` → monospace with accent tint
//   - bullet → coloured dot, indent levels respected
//   > quote → italic muted with accent bar marker
//   ``` block → monospace with panel bg

class _MdController extends TextEditingController with SpellMarks {
  /// Redraws the text (keyword words changed) without changing it.
  void redraw() => notifyListeners();

  static const _accent = Palette.accent;
  static const _muted  = Palette.muted;
  static const _text   = Palette.text;
  static const _panel  = Palette.panel;
  // Fully transparent — hidden markers take cursor space but are invisible
  // regardless of whatever background is behind the editor.
  static const _hide   = Color(0x00000000);

  /// Set while the whole note is selected (Cmd+A): unfocused fields don't
  /// draw their selection, so the highlight is drawn here instead.
  bool highlightAll = false;
  void setHighlightAll(bool v) {
    if (v == highlightAll) return;
    highlightAll = v;
    notifyListeners();
  }

  /// Cmd+F matches in this block: (start, end, isCurrent).
  List<(int, int, bool)> finds = const [];
  void setFinds(List<(int, int, bool)> f) {
    if (f.isEmpty && finds.isEmpty) return;
    finds = f;
    notifyListeners();
  }

  static final _findBg = Palette.warn.withValues(alpha: 0.28);
  static final _findCurBg = Palette.warn.withValues(alpha: 0.75);

  // Adds styles to ranges of the text (found matches, misspelled words). Hidden
  // markdown markers still take their characters, so offsets in the span tree
  // match offsets in the text.
  TextSpan _withMarks(TextSpan root, List<(int, int, TextStyle)> marks) {
    var off = 0;
    InlineSpan walk(InlineSpan sp) {
      if (sp is! TextSpan) { off += 1; return sp; }
      final out = <InlineSpan>[];
      final t = sp.text;
      if (t != null && t.isNotEmpty) {
        final a = off, b = off + t.length;
        var pos = a;
        for (final (fs, fe, st) in marks) {
          final s0 = fs < a ? a : fs, e0 = fe > b ? b : fe;
          if (s0 >= e0 || s0 < pos) continue;
          if (s0 > pos) out.add(TextSpan(text: t.substring(pos - a, s0 - a)));
          out.add(TextSpan(text: t.substring(s0 - a, e0 - a), style: st));
          pos = e0;
        }
        if (pos < b) out.add(TextSpan(text: t.substring(pos - a)));
        off = b;
      }
      for (final c in sp.children ?? const <InlineSpan>[]) {
        out.add(walk(c));
      }
      return TextSpan(style: sp.style, recognizer: sp.recognizer, mouseCursor: sp.mouseCursor, children: out);
    }
    return walk(root) as TextSpan;
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final root = _buildSpan(style);
    final marks = <(int, int, TextStyle)>[
      for (final (fs, fe, cur) in finds)
        (fs, fe, TextStyle(backgroundColor: cur ? _findCurBg : _findBg)),
    ];
    for (final m in spellMarks()) {
      if (marks.any((k) => m.start < k.$2 && m.end > k.$1)) continue;
      marks.add((m.start, m.end, Spell.style));
    }
    if (marks.isEmpty) return root;
    marks.sort((x, y) => x.$1.compareTo(y.$1));
    return _withMarks(root, marks);
  }

  TextSpan _buildSpan(TextStyle? style) {
    var base = (style ?? const TextStyle()).copyWith(color: _text, fontSize: 13, height: 1.6);
    if (highlightAll) base = base.copyWith(backgroundColor: Palette.accent.withValues(alpha: 0.35));
    final spans = <InlineSpan>[];
    final lines = text.split('\n');
    bool inCode = false;

    for (var i = 0; i < lines.length; i++) {
      if (i > 0) spans.add(TextSpan(text: '\n', style: base));
      final line = lines[i];
      try {
        _processLine(line, base, spans, inCode, (v) => inCode = v);
      } catch (_) {
        spans.add(TextSpan(text: line, style: base));
      }
    }
    return TextSpan(style: base, children: spans);
  }

  void _processLine(String line, TextStyle base, List<InlineSpan> spans,
      bool inCode, void Function(bool) setInCode) {
    // Fenced code block toggle
    if (line.trim() == '```' || line.trim() == '~~~') {
      setInCode(!inCode);
      spans.add(TextSpan(text: line, style: base.copyWith(color: _hide, fontSize: 0.001)));
      return;
    }
    if (inCode) {
      spans.add(TextSpan(text: line, style: base.copyWith(
        fontFamily: 'Courier', fontSize: 12, color: _accent,
        backgroundColor: _panel,
      )));
      return;
    }

    // Heading
    final hm = RegExp(r'^(#{1,3}) (.*)').firstMatch(line);
    if (hm != null) {
      final lvl = hm.group(1)!.length;
      final sizes  = [22.0, 17.0, 14.0];
      final weights = [FontWeight.w800, FontWeight.w700, FontWeight.w600];
      spans.add(TextSpan(text: '${hm.group(1)} ', style: base.copyWith(color: _hide, fontSize: 0.001)));
      // Keyword words in a heading aren't linked.
      KeywordHighlight.off = true;
      try {
        _inline(hm.group(2)!, base.copyWith(fontSize: sizes[lvl - 1], fontWeight: weights[lvl - 1]), spans);
      } finally {
        KeywordHighlight.off = false;
      }
      return;
    }

    // Blockquote
    if (line.startsWith('> ')) {
      spans.add(TextSpan(text: '> ', style: base.copyWith(color: _hide, fontSize: 0.001)));
      _inline(line.substring(2), base.copyWith(color: _muted, fontStyle: FontStyle.italic), spans);
      return;
    }

    // Image tag — show filename chip, hide everything else
    if (line.startsWith('![') && line.contains('](') && line.endsWith(')')) {
      final parenIdx = line.lastIndexOf('](');
      final path = line.substring(parenIdx + 2, line.length - 1);
      final fname = path.contains('/') ? path.substring(path.lastIndexOf('/') + 1) : path;
      if (fname.isNotEmpty) {
        final fnameIdx = line.lastIndexOf(fname);
        spans.add(TextSpan(text: line.substring(0, fnameIdx), style: base.copyWith(color: _hide)));
        spans.add(TextSpan(text: fname, style: base.copyWith(
          color: _accent, backgroundColor: _panel, fontSize: 11, fontFamily: 'Courier')));
        spans.add(TextSpan(text: line.substring(fnameIdx + fname.length), style: base.copyWith(color: _hide)));
      } else {
        spans.add(TextSpan(text: line, style: base.copyWith(color: _hide)));
      }
      return;
    }

    // Checkbox: "- [" and "] " hidden, the ' '/'x' drawn as a box (one placeholder
    // char, so text offsets still line up with the string).
    final cm = _boxRe.firstMatch(line);
    if (cm != null) {
      final checked = cm.group(3) != ' ';
      final ghost = base.copyWith(color: _hide, fontSize: 0.001);
      spans.add(TextSpan(text: cm.group(1)!, style: base.copyWith(letterSpacing: 4)));
      spans.add(TextSpan(text: '${cm.group(2)} [', style: ghost));
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Icon(checked ? Icons.check_box : Icons.check_box_outline_blank,
                size: 17, color: checked ? _accent : _muted),
          ),
        ),
      ));
      spans.add(TextSpan(text: ']${cm.group(4)}', style: ghost));
      _inline(line.substring(cm.end), checked ? base.copyWith(color: _muted) : base, spans);
      return;
    }

    // Bullet
    final bm = RegExp(r'^(\s*)([-*]) (.*)').firstMatch(line);
    if (bm != null) {
      spans.add(TextSpan(text: bm.group(1)!, style: base));
      spans.add(TextSpan(text: '${bm.group(2)!} ', style: base.copyWith(color: _accent)));
      _inline(bm.group(3)!, base, spans);
      return;
    }

    _inline(line, base, spans);
  }

  static void _inline(String s, TextStyle base, List<InlineSpan> spans) {
    // Flags first: show the ⚑, hide the comment holding the flag's note.
    if (s.contains('⚑<!--flag:')) {
      var at = 0;
      for (final m in flagRe.allMatches(s)) {
        if (m.start > at) _inlineCore(s.substring(at, m.start), base, spans);
        spans.add(TextSpan(text: '⚑', style: base.copyWith(
          color: const Color(0xFF9AA0A6), fontWeight: FontWeight.w700,
          backgroundColor: const Color(0xFF9AA0A6).withValues(alpha: 0.15),
        )));
        spans.add(TextSpan(text: s.substring(m.start + 1, m.end),
            style: base.copyWith(color: _hide, fontSize: 0.001)));
        at = m.end;
      }
      if (at < s.length) _inlineCore(s.substring(at), base, spans);
      return;
    }
    _inlineCore(s, base, spans);
  }

  static void _inlineCore(String s, TextStyle base, List<InlineSpan> spans) {
    final re = RegExp(r'\*\*(.+?)\*\*(?!\*)|\*(.+?)\*|`(.+?)`|<u>(.+?)</u>|~~(.+?)~~|<kw>(.+?)</kw>|\[\[(.+?)\]\]');
    // fontSize 0.001 makes markers take essentially zero layout width.
    final ghost = base.copyWith(color: _hide, fontSize: 0.001);
    var last = 0;
    // Keyword words anywhere in plain text get the keyword look (no markers added).
    final kwLook = base.copyWith(
      color: _accent,
      decoration: TextDecoration.underline,
      decorationColor: _accent.withValues(alpha: 0.6),
      decorationStyle: TextDecorationStyle.dotted,
    );
    for (final m in re.allMatches(s)) {
      if (m.start > last) KeywordHighlight.add(s.substring(last, m.start), base, kwLook, spans);
      if (m.group(1) != null) {
        // Recurse so nested markers (e.g. <u> inside **) are also processed.
        final inner = base.copyWith(fontWeight: FontWeight.bold);
        spans.add(TextSpan(text: '**', style: ghost));
        _inline(m.group(1)!, inner, spans);
        spans.add(TextSpan(text: '**', style: ghost));
      } else if (m.group(2) != null) {
        final inner = base.copyWith(fontStyle: FontStyle.italic);
        spans.add(TextSpan(text: '*', style: ghost));
        _inline(m.group(2)!, inner, spans);
        spans.add(TextSpan(text: '*', style: ghost));
      } else if (m.group(3) != null) {
        // Code is a leaf — don't recurse (backtick content is literal).
        // Exception: if someone keyworded a code word the backticks wrap the
        // <kw> tag; detect and render as keyword, dropping the backticks.
        final codeContent = m.group(3)!;
        final kwInCode = RegExp(r'^<kw>(.+?)</kw>$').firstMatch(codeContent);
        if (kwInCode != null) {
          // All marker characters must still appear in the span tree so the
          // TextPainter character count matches the actual string — otherwise
          // click-to-cursor mapping breaks.  Render them as ghost.
          final kwStyle = base.copyWith(
            color: _accent,
            decoration: TextDecoration.underline,
            decorationColor: _accent.withValues(alpha: 0.5),
          );
          spans.add(TextSpan(text: '`', style: ghost));
          spans.add(TextSpan(text: '<kw>', style: ghost));
          spans.add(TextSpan(text: kwInCode.group(1)!, style: kwStyle));
          spans.add(TextSpan(text: '</kw>', style: ghost));
          spans.add(TextSpan(text: '`', style: ghost));
        } else {
          spans.add(TextSpan(text: '`', style: ghost));
          spans.add(TextSpan(text: codeContent, style: base.copyWith(
            fontFamily: 'Courier', fontSize: (base.fontSize ?? 13) - 1,
            color: _accent, backgroundColor: _panel,
          )));
          spans.add(TextSpan(text: '`', style: ghost));
        }
      } else if (m.group(4) != null) {
        final inner = base.copyWith(
          decoration: TextDecoration.combine([
            if (base.decoration != null) base.decoration!,
            TextDecoration.underline,
          ]),
          decorationColor: _text,
        );
        spans.add(TextSpan(text: '<u>', style: ghost));
        _inline(m.group(4)!, inner, spans);
        spans.add(TextSpan(text: '</u>', style: ghost));
      } else if (m.group(5) != null) {
        final inner = base.copyWith(
          decoration: TextDecoration.combine([
            if (base.decoration != null) base.decoration!,
            TextDecoration.lineThrough,
          ]),
          color: _muted,
        );
        spans.add(TextSpan(text: '~~', style: ghost));
        _inline(m.group(5)!, inner, spans);
        spans.add(TextSpan(text: '~~', style: ghost));
      } else if (m.group(6) != null) {
        // Keyword: accent-coloured dotted underline
        final inner = base.copyWith(
          color: _accent,
          decoration: TextDecoration.combine([
            if (base.decoration != null) base.decoration!,
            TextDecoration.underline,
          ]),
          decorationColor: _accent,
          decorationStyle: TextDecorationStyle.dotted,
        );
        spans.add(TextSpan(text: '<kw>', style: ghost));
        _inline(m.group(6)!, inner, spans);
        spans.add(TextSpan(text: '</kw>', style: ghost));
      } else if (m.group(7) != null) {
        // Note link: [[title]] — accent colour, brackets hidden
        final inner = base.copyWith(color: _accent, fontWeight: FontWeight.w500);
        spans.add(TextSpan(text: '[[', style: ghost));
        _inline(m.group(7)!, inner, spans);
        spans.add(TextSpan(text: ']]', style: ghost));
      }
      last = m.end;
    }
    if (last < s.length) KeywordHighlight.add(s.substring(last), base, kwLook, spans);
  }
}

// ── markdown + image renderer ─────────────────────────────────────────────────
//
// Image tags: ![{"w":300,"f":"left"}](images/name.jpg)
//   f: "left" | "right" | "none" (centered block)
//   w: pixel width
//
// In preview, images are interactive: resize via corner drag, float via buttons.

class _MarkdownView extends StatefulWidget {
  const _MarkdownView({
    required this.text,
    required this.imagesRoot,
    this.onUpdateText,
    this.notes = const [],
    this.onOpenNote,
    this.flags = const [],
    this.onFlagTap,
    this.onFlagMenu,
  });
  /// Flags on this note, shown beside their lines.
  final List<PlacedFlag> flags;
  final void Function(PlacedFlag)? onFlagTap;
  final void Function(PlacedFlag, Offset global)? onFlagMenu;
  final String text;
  final String imagesRoot;
  final void Function(String newText)? onUpdateText;
  final List<Note> notes;
  final void Function(String title)? onOpenNote;

  @override
  State<_MarkdownView> createState() => _MarkdownViewState();
}

class _MarkdownViewState extends State<_MarkdownView> {
  static final _imgRe = RegExp(r'(!\[(\{.*?\})\]\((images/[^\)]+)\))');

  // Split text into alternating text/image segments
  List<_Seg> _segments(String text) {
    final segs = <_Seg>[];
    var last = 0;
    for (final m in _imgRe.allMatches(text)) {
      if (m.start > last) segs.add(_TextSeg(text.substring(last, m.start)));
      Map<String, dynamic> meta = {};
      try { meta = jsonDecode(m.group(2)!); } catch (_) {}
      segs.add(_ImgSeg(
        raw: m.group(1)!,
        path: m.group(3)!,
        width: (meta['w'] as num?)?.toDouble() ?? 300,
        float: meta['f'] as String? ?? 'none',
      ));
      last = m.end;
    }
    if (last < text.length) segs.add(_TextSeg(text.substring(last)));
    return segs;
  }

  void _updateImg(_ImgSeg img, {double? w, String? f}) {
    if (widget.onUpdateText == null) return;
    final nw = w ?? img.width;
    final nf = f ?? img.float;
    final newTag = '![{"w":${nw.round()},"f":"$nf"}](${img.path})';
    widget.onUpdateText!(widget.text.replaceFirst(img.raw, newTag));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.trim().isEmpty) {
      return const Text('Nothing to preview.', style: TextStyle(color: Palette.muted, fontSize: 13));
    }
    final segs = _segments(widget.text);
    final widgets = <Widget>[];
    // Flags by body line (flags without a line aren't shown in preview).
    final bodyLines = widget.text.split('\n');
    _flagsAt = {};
    for (final f in widget.flags) {
      final r = resolveFlagLine(f, bodyLines);
      if (r != null) (_flagsAt[r] ??= []).add(f);
    }
    var base = 0; // body line where the current segment starts
    for (var si = 0; si < segs.length; si++) {
      final seg = segs[si];
      final segBase = base;
      base += '\n'.allMatches(seg is _TextSeg ? seg.text : (seg as _ImgSeg).raw).length;
      if (seg is _TextSeg) {
        widgets.addAll(_renderText(seg.text, segBase));
      } else if (seg is _ImgSeg) {
        // Look ahead: if next segment is text and float is left/right, do inline wrap
        final nextText = (si + 1 < segs.length && segs[si + 1] is _TextSeg)
            ? (segs[si + 1] as _TextSeg).text
            : null;
        if ((seg.float == 'left' || seg.float == 'right') && nextText != null) {
          widgets.add(Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _FloatFlow(
              right: seg.float == 'right',
              children: [
                _buildImage(seg, context),
                ..._renderText(nextText.replaceFirst(RegExp(r'^\n'), ''),
                    base + (nextText.startsWith('\n') ? 1 : 0)),
              ],
            ),
          ));
          base += '\n'.allMatches(nextText).length;
          si++; // skip next text segment, already consumed
        } else {
          widgets.add(Center(child: _buildImage(seg, context)));
          widgets.add(const SizedBox(height: 8));
        }
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: widgets);
  }

  Widget _buildImage(_ImgSeg seg, BuildContext ctx) {
    final file = File('${widget.imagesRoot}/${seg.path}');
    return _NoteImageWidget(
      seg: seg,
      file: file,
      interactive: widget.onUpdateText != null,
      onFloat: (f) => _updateImg(seg, f: f),
      onResize: (w) => _updateImg(seg, w: w),
    );
  }

  Map<int, List<PlacedFlag>> _flagsAt = {};

  /// Puts the flags of body lines [from]..[to] on the widgets added since [mark].
  void _flagRange(List<Widget> widgets, int mark, int from, int to) {
    if (_flagsAt.isEmpty || mark >= widgets.length) return;
    final fs = [for (var l = from; l <= to; l++) ...?_flagsAt[l]];
    if (fs.isEmpty) return;
    final part = widgets.sublist(mark);
    widgets.removeRange(mark, widgets.length);
    widgets.add(LayoutBuilder(builder: (_, c) {
      final w = c.hasBoundedWidth ? c.maxWidth : 600.0;
      return Stack(clipBehavior: Clip.none, children: [
        SizedBox(
          width: w,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: part),
        ),
        for (final f in fs)
          Positioned(
            left: f.x * w - FlagMark.tipX,
            top: f.dy.clamp(-6.0, 40.0) - FlagMark.tipY,
            child: FlagMark(
              flag: f,
              onTap: () => widget.onFlagTap?.call(f),
              onMenu: (g) => widget.onFlagMenu?.call(f, g),
            ),
          ),
      ]);
    }));
  }

  List<Widget> _renderText(String text, [int base = -100000]) {
    final lines = text.split('\n');
    final widgets = <Widget>[];
    var mark = 0, markLine = 0;
    for (var i = 0; i < lines.length; i++) {
      // Flags of the line(s) handled in the last pass.
      if (i > 0) _flagRange(widgets, mark, base + markLine, base + i - 1);
      mark = widgets.length;
      markLine = i;
      final line = lines[i];
      final am = _alignRe.firstMatch(line);
      if (am != null && am.group(1) == am.group(3)) {
        // <center>…</center> / <right>…</right>: render the inner line, aligned.
        final right = am.group(1) == 'right';
        widgets.add(SizedBox(
          width: double.infinity,
          child: DefaultTextStyle.merge(
            textAlign: right ? TextAlign.right : TextAlign.center,
            child: Align(
              alignment: right ? Alignment.centerRight : Alignment.center,
              child: Column(
                crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: _renderText(am.group(2)!),
              ),
            ),
          ),
        ));
        continue;
      }
      if (NoteTable.startsAt(lines, i)) {
        final n = NoteTable.lengthAt(lines, i);
        widgets.add(_tablePreview(NoteTable.parse(lines.sublist(i, i + n).join('\n'))));
        i += n - 1;
      } else if (Checklist.isItem(line)) {
        final item = Checklist.parseLine(line);
        widgets.add(Padding(
          padding: EdgeInsets.only(bottom: 2, left: 2.0 + item.level * 20),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 8),
              child: Icon(item.checked ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 17, color: item.checked ? Palette.accent : Palette.muted),
            ),
            Expanded(child: Opacity(
              opacity: item.checked ? 0.55 : 1,
              child: _inlineText(item.text, 13, Palette.text),
            )),
          ]),
        ));
      } else if (line.startsWith('### ')) {
        widgets.add(_mdText(line.substring(4), 14, FontWeight.w600, bottom: 4));
      } else if (line.startsWith('## ')) {
        widgets.add(_mdText(line.substring(3), 16, FontWeight.w700, bottom: 6));
      } else if (line.startsWith('# ')) {
        widgets.add(_mdText(line.substring(2), 20, FontWeight.w800, bottom: 8));
      } else if (line.startsWith('> ')) {
        widgets.add(Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: Palette.accent, width: 3)),
          ),
          child: _inlineText(line.substring(2), 13, Palette.muted),
        ));
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 2, left: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('• ', style: TextStyle(fontSize: 13, color: Palette.muted)),
            Expanded(child: _inlineText(line.substring(2), 13, Palette.text)),
          ]),
        ));
      } else if (line.trim().isEmpty) {
        widgets.add(const SizedBox(height: 8));
      } else {
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: _inlineText(line, 13, Palette.text),
        ));
      }
    }
    _flagRange(widgets, mark, base + markLine, base + lines.length - 1);
    return widgets;
  }

  Widget _tablePreview(NoteTable t) {
    Widget cell(int c, String s, {bool head = false, bool tick = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: tick
          ? Align(
              alignment: _cellAlignment(t.alignOf(c), box: true),
              child: Icon(NoteTable.isTicked(s) ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 16, color: NoteTable.isTicked(s) ? Palette.accent : Palette.muted),
            )
          : SizedBox(
              width: double.infinity,
              child: _inlineText(s, 13, Palette.text,
                  weight: head ? FontWeight.w600 : FontWeight.w400,
                  align: _cellTextAlign(t.alignOf(c))),
            ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(builder: (context, cons) {
        final px = cons.hasBoundedWidth
            ? _tableColumnPx(t, cons.maxWidth - 56, _tableMinWidths(t))
            : null;
        Widget wrap(Widget table) => px == null
            ? table
            : SingleChildScrollView(scrollDirection: Axis.horizontal, child: table);
        return wrap(Table(
        border: TableBorder.all(color: Palette.line, borderRadius: BorderRadius.circular(6)),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {
          for (var c = 0; c < t.cols; c++)
            c: px != null
                ? FixedColumnWidth(px[c])
                : t.isTickColumn(c) ? const FixedColumnWidth(110) : const FlexColumnWidth(),
        },
        children: [
          TableRow(
            decoration: const BoxDecoration(color: Palette.panelHi),
            children: [
              for (var c = 0; c < t.cols; c++)
                cell(c, t.isTickColumn(c) ? '${t.header[c]}  ${t.tickedCount(c)}/${t.rows.length}' : t.header[c],
                    head: true),
            ],
          ),
          for (final r in t.rows)
            TableRow(children: [
              for (var c = 0; c < t.cols; c++) cell(c, r[c], tick: NoteTable.isTick(r[c])),
            ]),
        ],
      ));
      }),
    );
  }

  /// A heading: keyword words in it aren't linked.
  Widget _mdText(String s, double size, FontWeight w, {double bottom = 2}) {
    KeywordHighlight.off = true;
    try {
      return Padding(padding: EdgeInsets.only(bottom: bottom),
          child: _inlineText(s, size, Palette.text, weight: w));
    } finally {
      KeywordHighlight.off = false;
    }
  }

  Widget _inlineText(String s, double size, Color color,
      {FontWeight weight = FontWeight.w400, TextAlign align = TextAlign.start}) {
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in flagRe.allMatches(s)) {
      if (m.start > at) spans.addAll(_inlineSpans(s.substring(at, m.start), size));
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Tooltip(
          message: m.group(1)!.trim(),
          child: Icon(Icons.flag, size: size + 1, color: const Color(0xFF9AA0A6)),
        ),
      ));
      at = m.end;
    }
    if (at < s.length) spans.addAll(_inlineSpans(s.substring(at), size));
    return RichText(textAlign: align, text: TextSpan(
      style: TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1.6, fontFamily: Typing.fontFamily),
      children: spans,
    ));
  }

  List<InlineSpan> _inlineSpans(String s, double size) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*(?!\*)|\*(.+?)\*|`(.+?)`|<u>(.+?)</u>|~~(.+?)~~|<kw>(.+?)</kw>|\[\[(.+?)\]\]');
    final kwLook = TextStyle(
      color: Palette.accent,
      decoration: TextDecoration.underline,
      decorationColor: Palette.accent.withValues(alpha: 0.6),
      decorationStyle: TextDecorationStyle.dotted,
      fontSize: size,
    );
    var last = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > last) KeywordHighlight.add(s.substring(last, m.start), null, kwLook, spans);
      if (m.group(1) != null) {
        spans.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
      } else if (m.group(2) != null) {
        spans.add(TextSpan(text: m.group(2), style: const TextStyle(fontStyle: FontStyle.italic)));
      } else if (m.group(3) != null) {
        final kwInCode = RegExp(r'^<kw>(.+?)</kw>$').firstMatch(m.group(3)!);
        if (kwInCode != null) {
          spans.add(TextSpan(text: kwInCode.group(1),
              style: TextStyle(color: Palette.accent,
                  decoration: TextDecoration.underline,
                  decorationColor: Palette.accent.withValues(alpha: 0.5))));
        } else {
          spans.add(TextSpan(text: m.group(3),
              style: TextStyle(fontFamily: 'monospace', fontSize: size - 1,
                  color: Palette.accent, backgroundColor: Palette.panel)));
        }
      } else if (m.group(4) != null) {
        spans.add(TextSpan(text: m.group(4),
            style: const TextStyle(decoration: TextDecoration.underline)));
      } else if (m.group(5) != null) {
        spans.add(TextSpan(text: m.group(5),
            style: const TextStyle(decoration: TextDecoration.lineThrough, color: Palette.muted)));
      } else if (m.group(6) != null) {
        spans.add(TextSpan(text: m.group(6), style: TextStyle(
          color: Palette.accent,
          decoration: TextDecoration.underline,
          decorationColor: Palette.accent,
          decorationStyle: TextDecorationStyle.dotted,
          fontSize: size,
        )));
      } else if (m.group(7) != null) {
        final title = m.group(7)!;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => widget.onOpenNote?.call(title),
              child: Text(title, style: TextStyle(
                fontSize: size,
                color: Palette.accent,
                fontWeight: FontWeight.w500,
                height: 1.6,
              )),
            ),
          ),
        ));
      }
      last = m.end;
    }
    if (last < s.length) KeywordHighlight.add(s.substring(last), null, kwLook, spans);
    return spans;
  }
}

// ── data types for segment parsing ───────────────────────────────────────────

sealed class _Seg {}
class _TextSeg extends _Seg { _TextSeg(this.text); final String text; }
class _ImgSeg extends _Seg {
  _ImgSeg({required this.raw, required this.path, required this.width, required this.float});
  final String raw;
  final String path;
  final double width;
  final String float;
}

// ── note image widget (interactive in preview) ────────────────────────────────

class _NoteImageWidget extends StatefulWidget {
  const _NoteImageWidget({
    required this.seg, required this.file, required this.interactive,
    required this.onFloat, required this.onResize,
  });
  final _ImgSeg seg;
  final File file;
  final bool interactive;
  final void Function(String float) onFloat;
  final void Function(double width) onResize;

  @override
  State<_NoteImageWidget> createState() => _NoteImageWidgetState();
}

class _NoteImageWidgetState extends State<_NoteImageWidget> {
  bool _hovering = false;
  double _dragStartX = 0;
  double _startWidth = 0;
  double? _liveWidth; // local width while dragging; null = committed width

  @override
  Widget build(BuildContext context) {
    if (!widget.file.existsSync()) {
      return Container(
        width: widget.seg.width, height: 60,
        decoration: BoxDecoration(color: Palette.panel, borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Palette.line)),
        child: const Center(child: Icon(Icons.broken_image_outlined, color: Palette.muted)),
      );
    }

    final displayWidth = _liveWidth ?? widget.seg.width;
    Widget img = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.file(widget.file, width: displayWidth, fit: BoxFit.contain),
    );

    if (!widget.interactive) return img;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Stack(
        children: [
          img,
          // float controls (top bar on hover)
          if (_hovering)
            Positioned(
              top: 4, left: 4,
              child: Container(
                decoration: BoxDecoration(
                  color: Palette.panel.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Palette.line),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _FloatBtn(Icons.format_align_left, 'Float left', widget.seg.float == 'left',
                      () => widget.onFloat('left')),
                  _FloatBtn(Icons.format_align_center, 'Centre', widget.seg.float == 'none',
                      () => widget.onFloat('none')),
                  _FloatBtn(Icons.format_align_right, 'Float right', widget.seg.float == 'right',
                      () => widget.onFloat('right')),
                ]),
              ),
            ),
          // resize handle (bottom-right)
          Positioned(
            right: 0, bottom: 0,
            child: GestureDetector(
              onPanStart: (d) {
                _dragStartX = d.globalPosition.dx;
                _startWidth = _liveWidth ?? widget.seg.width;
              },
              onPanUpdate: (d) {
                final newW = (_startWidth + (d.globalPosition.dx - _dragStartX)).clamp(80.0, 900.0);
                setState(() => _liveWidth = newW);
              },
              onPanEnd: (_) {
                if (_liveWidth != null) widget.onResize(_liveWidth!);
                // keep _liveWidth so image doesn't jump while parent rebuilds
              },
              child: Container(
                width: 16, height: 16,
                decoration: BoxDecoration(
                  color: Palette.panel.withValues(alpha: 0.85),
                  border: const Border(top: BorderSide(color: Palette.line), left: BorderSide(color: Palette.line)),
                  borderRadius: const BorderRadius.only(topLeft: Radius.circular(3)),
                ),
                child: const Icon(Icons.open_in_full, size: 10, color: Palette.muted),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatBtn extends StatelessWidget {
  const _FloatBtn(this.icon, this.tip, this.active, this.onTap);
  final IconData icon;
  final String tip;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Icon(icon, size: 14, color: active ? Palette.accent : Palette.muted),
      ),
    ),
  );
}

// ── table column layout (editor and preview) ──

// Narrowest each column may be: its longest word, so text wraps between
// words and never letter by letter. Capped so one long URL can't force a
// huge column.
List<double> _tableMinWidths(NoteTable t) {
  double measure(String s, TextStyle st) => (TextPainter(
        text: TextSpan(text: s, style: st), textDirection: TextDirection.ltr, maxLines: 1,
      )..layout()).width;
  final head = TextStyle(fontSize: 13, height: 1.4, fontWeight: FontWeight.w600, fontFamily: Typing.fontFamily);
  final body = TextStyle(fontSize: 13, height: 1.4, fontFamily: Typing.fontFamily);
  final space = RegExp(r'\s+');
  return [
    for (var c = 0; c < t.cols; c++)
      () {
        var m = 17.0; // checkbox
        for (final w in t.header[c].split(space)) { m = math.max(m, measure(w, head)); }
        if (t.header.every((h) => h.isEmpty)) m = math.max(m, measure('Column ${c + 1}', body));
        if (t.isTickColumn(c)) {
          m = math.max(m, measure('${t.rows.length}/${t.rows.length}', const TextStyle(fontSize: 11)));
        }
        for (final r in t.rows) {
          if (NoteTable.isTick(r[c])) continue;
          for (final w in r[c].split(space)) { m = math.max(m, measure(w, body)); }
        }
        return math.min(m, 220.0) + 24; // cell padding + border + caret room
      }(),
  ];
}

/// Column widths in px for [avail], never below [mins]. [live] overrides
/// the stored widths while a border is being dragged.
List<double> _tableColumnPx(NoteTable t, double avail, List<double> mins, {List<double>? live}) {
  var px = live ?? t.pxWidths(avail);
  if (px == null) {
    // Default: checkbox columns 110, text columns share the rest.
    final tick = [for (var c = 0; c < t.cols; c++) t.isTickColumn(c)];
    final nText = tick.where((x) => !x).length;
    final rest = avail - 110.0 * (t.cols - nText);
    px = [for (final x in tick) x ? 110.0 : (nText == 0 ? 0.0 : rest / nText)];
  }
  return [for (var c = 0; c < t.cols; c++) math.max(px[c], mins[c])];
}

// Checkboxes sit in the centre unless the column says otherwise.
Alignment _cellAlignment(String a, {bool box = false}) => switch (a) {
  'center' => Alignment.center,
  'right' => Alignment.centerRight,
  'left' => Alignment.centerLeft,
  _ => box ? Alignment.center : Alignment.centerLeft,
};

TextAlign _cellTextAlign(String a) => switch (a) {
  'center' => TextAlign.center,
  'right' => TextAlign.right,
  _ => TextAlign.left,
};

// ── editable table block ──────────────────────────────────────────────────────
//
// Stored in the note as a markdown pipe table. Tab / Shift+Tab move between
// cells, Enter moves down (adding a row at the bottom). Any cell holding
// [ ] / [x] is a checkbox. Right-click a cell for row, column and checkbox
// options.

class _TableEditor extends StatefulWidget {
  const _TableEditor({super.key, required this.raw, required this.onChanged, required this.onDelete});
  final String raw;
  final ValueChanged<String> onChanged;
  final VoidCallback onDelete;

  @override
  State<_TableEditor> createState() => _TableEditorState();
}

class _TableEditorState extends State<_TableEditor> {
  late NoteTable _t;
  String _emitted = '';
  // Row -1 is the header.
  final _ctrls = <int, List<TextEditingController>>{};
  final _foci = <int, List<FocusNode>>{};
  bool _hover = false;
  List<double>? _live; // column widths in px while dragging a border
  double _avail = 0;   // width available to the table, from the last layout
  int? _activeCol;     // column of the last focused cell, for the align buttons

  @override
  void initState() {
    super.initState();
    _load(widget.raw);
  }

  String? _minsFor;
  List<double> _minsCache = const [];

  List<double> get _mins {
    if (_minsFor != _emitted || _minsCache.length != _t.cols) {
      _minsCache = _tableMinWidths(_t);
      _minsFor = _emitted;
    }
    return _minsCache;
  }

  /// Pixel widths to lay out, or null when the width is unknown (unbounded).
  List<double>? get _px => _avail > 0 ? _tableColumnPx(_t, _avail, _mins, live: _live) : null;

  Map<int, TableColumnWidth> get _columnWidths {
    final px = _px;
    if (px != null) return {for (var c = 0; c < _t.cols; c++) c: FixedColumnWidth(px[c])};
    return {
      for (var c = 0; c < _t.cols; c++)
        c: _t.isTickColumn(c) ? const FixedColumnWidth(110) : const FlexColumnWidth(),
    };
  }

  void _dragStart() {
    final px = _px;
    if (px == null) return;
    setState(() => _live = [...px]);
  }

  // Resizes column [c] only; the table grows or shrinks with it. A column
  // can't go narrower than its longest word.
  void _dragUpdate(int c, double dx) {
    final w = _live;
    if (w == null) return;
    final min = _mins[c];
    final others = w.fold<double>(0, (a, b) => a + b) - w[c];
    final max = math.max(min, _avail - others);
    setState(() => w[c] = (w[c] + dx).clamp(min, max));
  }

  void _dragEnd() {
    final w = _live;
    if (w == null) return;
    setState(() { _t.setWidths(w, _avail); _live = null; });
    _emit();
  }

  void _setAlign(String al) {
    final c = _activeCol;
    if (c == null || c >= _t.cols) return;
    setState(() => _t.setAlign(c, al));
    _emit();
  }

  // Sits inside the cell's right edge so the last column's handle is
  // grabbable too (nothing outside the table receives clicks).
  Widget _resizeHandle(int c) => Positioned(
    right: 0, top: 0, bottom: 0, width: 8,
    child: MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _dragStart(),
        onHorizontalDragUpdate: (d) => _dragUpdate(c, d.delta.dx),
        onHorizontalDragEnd: (_) => _dragEnd(),
        onHorizontalDragCancel: () => setState(() => _live = null),
        onDoubleTap: () {
          if (!_t.hasWidths) return;
          setState(_t.resetWidths);
          _emit();
        },
        child: Center(
          child: Container(
            width: 2,
            color: _live != null
                ? Palette.accent.withValues(alpha: 0.6)
                : Palette.muted.withValues(alpha: _hover ? 0.25 : 0),
          ),
        ),
      ),
    ),
  );

  @override
  void didUpdateWidget(_TableEditor old) {
    super.didUpdateWidget(old);
    if (widget.raw != _emitted) _load(widget.raw);
  }

  @override
  void dispose() {
    _disposeCells();
    super.dispose();
  }

  void _load(String raw) {
    _t = NoteTable.parse(raw);
    _emitted = raw;
    _makeCells();
  }

  void _disposeCells() {
    for (final l in _ctrls.values) { for (final c in l) c.dispose(); }
    for (final l in _foci.values) { for (final f in l) f.dispose(); }
    _ctrls.clear();
    _foci.clear();
  }

  void _makeCells() {
    _disposeCells();
    for (var r = -1; r < _t.rows.length; r++) {
      final cells = r < 0 ? _t.header : _t.rows[r];
      _ctrls[r] = [for (final v in cells) TextEditingController(text: v)];
      _foci[r] = [
        for (var c = 0; c < cells.length; c++)
          FocusNode(onKeyEvent: (_, e) => _onKey(r, c, e))
            ..addListener(() {
              if (_foci[r]?[c].hasFocus == true && _activeCol != c && mounted) {
                setState(() => _activeCol = c);
              }
            }),
      ];
    }
  }

  void _emit() {
    final md = _t.toMarkdown();
    _emitted = md;
    widget.onChanged(md);
  }

  bool _isBox(int r, int c) => r >= 0 && NoteTable.isTick(_t.rows[r][c]);

  void _setCell(int r, int c, String v) {
    if (r < 0) { _t.header[c] = v; } else { _t.rows[r][c] = v; }
    _emit();
    // Typing [ ] or [x] turns the cell into a checkbox.
    if (_isBox(r, c)) setState(() {});
  }

  /// Structural change: rebuild every cell, then optionally focus one.
  void _change(void Function() f, {(int, int)? focus}) {
    setState(() { f(); _makeCells(); });
    _emit();
    if (focus != null) _focusCell(focus.$1, focus.$2);
  }

  void _focusCell(int r, int c) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = _foci[r]?[c];
      if (node == null || !mounted || _isBox(r, c)) return;
      node.requestFocus();
      final ctrl = _ctrls[r]![c];
      ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    });
  }

  // Text cells in reading order, for Tab navigation.
  List<(int, int)> get _order => [
        for (var r = -1; r < _t.rows.length; r++)
          for (var c = 0; c < _t.cols; c++)
            if (!_isBox(r, c)) (r, c),
      ];

  KeyEventResult _onKey(int r, int c, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final kb = HardwareKeyboard.instance;
    // Cmd+Z / Cmd+Shift+Z: the whole note's history, not just this cell.
    if (k == LogicalKeyboardKey.keyZ && kb.isMetaPressed &&
        (NotesPage.undoHook?.call(kb.isShiftPressed) ?? false)) return KeyEventResult.handled;
    if (k == LogicalKeyboardKey.tab) {
      final order = _order;
      final i = order.indexOf((r, c));
      final back = HardwareKeyboard.instance.isShiftPressed;
      final j = back ? i - 1 : i + 1;
      if (j >= 0 && j < order.length) {
        _focusCell(order[j].$1, order[j].$2);
      } else if (!back) {
        _addRow(_t.rows.length);
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (r + 1 < _t.rows.length) {
        _focusCell(r + 1, c);
      } else {
        _change(() => _t.insertRow(_t.rows.length), focus: (r + 1, c));
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown && r + 1 < _t.rows.length) {
      _focusCell(r + 1, c);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp && r > -1) {
      _focusCell(r - 1, c);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _addRow(int at) {
    _change(() => _t.insertRow(at));
    for (var c = 0; c < _t.cols; c++) {
      if (!_isBox(at, c)) { _focusCell(at, c); break; }
    }
  }

  Future<bool> _confirmReplace(int n) async {
    if (n == 0) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace text with a checkbox?'),
        content: Text(n == 1
            ? 'This cell has text. It becomes a checked box and the text is removed.'
            : '$n cells have text. They become checked boxes and the text is removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true),  child: const Text('Replace')),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<void> _cellToBox(int r, int c) async {
    final v = _t.rows[r][c];
    if (!await _confirmReplace(v.isEmpty ? 0 : 1)) return;
    _change(() => _t.rows[r][c] = v.isEmpty ? NoteTable.unticked : NoteTable.ticked);
  }

  Future<void> _colToBoxes(int c) async {
    if (!await _confirmReplace(_t.textCellsIn(c))) return;
    _change(() {
      if (_t.rows.isEmpty) _t.insertRow(0);
      _t.makeTickColumn(c);
    });
  }

  void _insertBoxCol(int at) => _change(() {
    _t.insertCol(at);
    if (_t.rows.isEmpty) _t.insertRow(0);
    _t.makeTickColumn(at);
  }, focus: (-1, at));

  PopupMenuEntry<String> _item(String v, String label, IconData icon) => PopupMenuItem(
    value: v,
    height: 32,
    child: Row(children: [
      Icon(icon, size: 15, color: Palette.muted),
      const SizedBox(width: 10),
      Text(label, style: const TextStyle(fontSize: 13)),
    ]),
  );

  Future<void> _cellMenu(int r, int c, Offset pos) async {
    final box = _isBox(r, c);
    final colBoxes = _t.isTickColumn(c);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final a = await showMenu<String>(
      context: context,
      color: Palette.panelHi,
      position: RelativeRect.fromRect(pos & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        if (r >= 0)
          box ? _item('text', 'Make text cell', Icons.short_text)
              : _item('box', 'Make checkbox', Icons.check_box_outlined),
        if (r >= 0) const PopupMenuDivider(),
        if (r >= 0) _item('above', 'Insert row above', Icons.north),
        _item('below', 'Insert row below', Icons.south),
        if (r >= 0) _item('delrow', 'Delete row', Icons.delete_outline),
        const PopupMenuDivider(),
        _item('left', 'Insert column left', Icons.west),
        _item('right', 'Insert column right', Icons.east),
        _item('boxcol', 'Insert checkbox column right', Icons.check_box_outlined),
        const PopupMenuDivider(),
        _alignItem('left',   'Align left',   Icons.format_align_left,   c, box),
        _alignItem('center', 'Align centre', Icons.format_align_center, c, box),
        _alignItem('right',  'Align right',  Icons.format_align_right,  c, box),
        const PopupMenuDivider(),
        colBoxes ? _item('textcol', 'Make column text', Icons.short_text)
                 : _item('colbox', 'Make column checkboxes', Icons.checklist),
        if (_t.cols > 1) _item('delcol', 'Delete column', Icons.delete_outline),
      ],
    );
    if (a == null || !mounted) return;
    switch (a) {
      case 'box':     await _cellToBox(r, c);
      case 'text':    _change(() => _t.rows[r][c] = NoteTable.isTicked(_t.rows[r][c]) ? 'x' : '', focus: (r, c));
      case 'above':   _addRow(r);
      case 'below':   _addRow(r + 1);
      case 'delrow':  _change(() => _t.removeRow(r));
      case 'left':    _change(() => _t.insertCol(c),     focus: (-1, c));
      case 'right':   _change(() => _t.insertCol(c + 1), focus: (-1, c + 1));
      case 'boxcol':  _insertBoxCol(c + 1);
      case 'colbox':  await _colToBoxes(c);
      case 'textcol': _change(() => _t.makeTextColumn(c));
      case 'delcol':  _change(() => _t.removeCol(c));
      case 'align-left' || 'align-center' || 'align-right':
        final al = a.substring(6);
        setState(() => _t.setAlign(c, al));
        _emit();
    }
  }

  PopupMenuEntry<String> _alignItem(String al, String label, IconData icon, int c, bool box) {
    final cur = _t.alignOf(c).isEmpty ? (box ? 'center' : 'left') : _t.alignOf(c);
    final on = cur == al;
    return PopupMenuItem(
      value: 'align-$al',
      height: 32,
      child: Row(children: [
        Icon(icon, size: 15, color: on ? Palette.accent : Palette.muted),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(fontSize: 13, color: on ? Palette.accent : null)),
      ]),
    );
  }

  static const _cellStyle = TextStyle(fontSize: 13, height: 1.4, color: Palette.text);

  Widget _cell(int r, int c) {
    final Widget inner;
    if (_isBox(r, c)) {
      final on = NoteTable.isTicked(_t.rows[r][c]);
      inner = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () { setState(() => _t.toggle(r, c)); _emit(); },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Align(
              alignment: _cellAlignment(_t.alignOf(c), box: true),
              child: Icon(on ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 17, color: on ? Palette.accent : Palette.muted),
            ),
          ),
        ),
      );
    } else {
      final count = r < 0 && _t.isTickColumn(c) ? '${_t.tickedCount(c)}/${_t.rows.length}' : null;
      inner = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Column(
          crossAxisAlignment: switch (_t.alignOf(c)) {
            'center' => CrossAxisAlignment.center,
            'right' => CrossAxisAlignment.end,
            _ => CrossAxisAlignment.start,
          },
          mainAxisSize: MainAxisSize.min,
          children: [
          SizedBox(
            width: double.infinity,
            child: TextField(
              cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
              controller: _ctrls[r]![c],
              focusNode: _foci[r]![c],
              maxLines: null,
              contextMenuBuilder: null, // right-click opens the table menu instead
              textAlign: _cellTextAlign(_t.alignOf(c)),
              inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'[\r\n]'))],
              spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
              style: r < 0 ? _cellStyle.copyWith(fontWeight: FontWeight.w600) : _cellStyle,
              decoration: InputDecoration.collapsed(
                // Hints only on a brand-new table; once any header has text, blanks stay blank.
                hintText: r < 0 && _t.header.every((h) => h.isEmpty) ? 'Column ${c + 1}' : '',
                hintStyle: _cellStyle.copyWith(color: Palette.muted.withValues(alpha: 0.6)),
              ),
              onChanged: (v) => _setCell(r, c, v),
            ),
          ),
          if (count != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(count, style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ),
        ]),
      );
    }
    final cell = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (e.kind == PointerDeviceKind.mouse && e.buttons & kSecondaryMouseButton != 0) {
          setState(() => _activeCol = c);
          _cellMenu(r, c, e.position);
        }
      },
      child: inner,
    );
    if (r >= 0) return cell;
    return Stack(clipBehavior: Clip.none, children: [cell, _resizeHandle(c)]);
  }

  Widget _hoverButton(String tip, IconData icon, VoidCallback onTap) => Tooltip(
    message: tip,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Icon(icon, size: 15, color: Palette.muted.withValues(alpha: _hover ? 1 : 0)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const side = 56.0; // room for the add-column / delete buttons
    return LayoutBuilder(builder: (context, cons) {
      // Unbounded width (e.g. offstage) falls back to the default layout.
      _avail = cons.hasBoundedWidth ? (cons.maxWidth - side).clamp(0.0, double.infinity) : 0;
      final fixed = _px != null;
      final table = Table(
        border: TableBorder.all(color: Palette.line, borderRadius: BorderRadius.circular(6)),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: _columnWidths,
        children: [
          TableRow(
            decoration: const BoxDecoration(color: Palette.panelHi),
            children: [for (var c = 0; c < _t.cols; c++) _cell(-1, c)],
          ),
          for (var r = 0; r < _t.rows.length; r++)
            TableRow(children: [for (var c = 0; c < _t.cols; c++) _cell(r, c)]),
        ],
      );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit:  (_) => setState(() => _hover = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (fixed)
              Flexible(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: table))
            else
              Expanded(child: table),
            const SizedBox(width: 4),
            Column(mainAxisSize: MainAxisSize.min, children: [
              PopupMenuButton<String>(
                tooltip: 'Add column',
                padding: EdgeInsets.zero,
                iconSize: 15,
                constraints: const BoxConstraints(minWidth: 170),
                color: Palette.panelHi,
                icon: Icon(Icons.add, color: Palette.muted.withValues(alpha: _hover ? 1 : 0)),
                onSelected: (a) => a == 'check'
                    ? _insertBoxCol(_t.cols)
                    : _change(() => _t.insertCol(_t.cols), focus: (-1, _t.cols)),
                itemBuilder: (_) => [
                  _item('text',  'Text column',     Icons.short_text),
                  _item('check', 'Checkbox column', Icons.check_box_outlined),
                ],
              ),
              _hoverButton('Delete table', Icons.delete_outline, widget.onDelete),
            ]),
          ]),
          Row(children: [
            _hoverButton('Add row', Icons.add, () => _addRow(_t.rows.length)),
            if (_hover && _activeCol != null && _activeCol! < _t.cols) ...[
              const SizedBox(width: 6),
              for (final (al, icon, tip) in [
                ('left',   Icons.format_align_left,   'Align column left'),
                ('center', Icons.format_align_center, 'Align column centre'),
                ('right',  Icons.format_align_right,  'Align column right'),
              ])
                Tooltip(
                  message: tip,
                  child: InkWell(
                    onTap: () => _setAlign(al),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(icon, size: 15,
                          color: (_t.alignOf(_activeCol!).isEmpty ? 'left' : _t.alignOf(_activeCol!)) == al
                              ? Palette.accent : Palette.muted),
                    ),
                  ),
                ),
              const SizedBox(width: 6),
            ],
            AnimatedOpacity(
              opacity: _hover ? 1 : 0,
              duration: const Duration(milliseconds: 120),
              child: const Text('Right-click a cell for more, or type [ ] for a checkbox',
                  style: TextStyle(fontSize: 11, color: Palette.muted)),
            ),
          ]),
        ],
      ),
    );
    });
  }
}

// ── checklist block ───────────────────────────────────────────────────────────
//
// Stored as markdown task-list lines (- [ ] / - [x]). Enter adds an item,
// Enter on an empty item leaves the list, Backspace at the start of an item
// merges it into the one above, Tab / Shift+Tab indent.

// ── link a note folder to a flashcard deck ────────────────────────────────────

class _DeckLinkDialog extends StatefulWidget {
  const _DeckLinkDialog({required this.folder, required this.decks, required this.current});
  final String folder;
  final List<String> decks;
  final String current;

  @override
  State<_DeckLinkDialog> createState() => _DeckLinkDialogState();
}

class _DeckLinkDialogState extends State<_DeckLinkDialog> {
  late String _deck = widget.current;
  final _newCtrl = TextEditingController();

  @override
  void dispose() {
    _newCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Deck for "${widget.folder}"'),
    content: SizedBox(
      width: 380,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('New flashcards and keywords from notes in this folder (and its subfolders) go to this deck.',
            style: TextStyle(fontSize: 12, color: Palette.muted)),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: widget.decks.contains(_deck) ? _deck : '',
          decoration: const InputDecoration(labelText: 'Deck', isDense: true),
          items: [
            const DropdownMenuItem(value: '', child: Text('— Not linked —')),
            for (final d in widget.decks) DropdownMenuItem(value: d, child: Text(d)),
          ],
          onChanged: (v) => setState(() { _deck = v ?? ''; _newCtrl.clear(); }),
        ),
        const SizedBox(height: 12),
        TextField(
          cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
          controller: _newCtrl,
          decoration: const InputDecoration(labelText: 'Or a new deck', isDense: true),
          onSubmitted: (_) => _save(),
        ),
      ]),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(onPressed: _save, child: const Text('Save')),
    ],
  );

  void _save() {
    final typed = _newCtrl.text.trim();
    Navigator.pop(context, typed.isNotEmpty ? typed : _deck);
  }
}

// ── float layout for preview: lines beside the image until its bottom ───────

/// First child is the image; the rest are lines of text. Lines that start
/// above the image's bottom edge are laid out beside it, the rest full width.
class _FloatFlow extends MultiChildRenderObjectWidget {
  const _FloatFlow({required super.children, this.right = false});
  final bool right;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFloatFlow(right);

  @override
  void updateRenderObject(BuildContext context, _RenderFloatFlow r) => r.right = right;
}

class _FloatParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderFloatFlow extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _FloatParentData>,
         RenderBoxContainerDefaultsMixin<RenderBox, _FloatParentData> {
  _RenderFloatFlow(this._right);
  static const gap = 14.0;
  bool _right;
  set right(bool v) { if (v != _right) { _right = v; markNeedsLayout(); } }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FloatParentData) child.parentData = _FloatParentData();
  }

  @override
  void performLayout() {
    final w = constraints.maxWidth;
    final img = firstChild;
    if (img == null) { size = constraints.smallest; return; }
    img.layout(BoxConstraints(maxWidth: w * 0.6), parentUsesSize: true);
    final iw = img.size.width, ih = img.size.height;
    (img.parentData as _FloatParentData).offset = Offset(_right ? w - iw : 0, 0);
    var y = 0.0;
    var c = (img.parentData as _FloatParentData).nextSibling;
    while (c != null) {
      final beside = y < ih;
      final cw = beside ? math.max(0.0, w - iw - gap) : w;
      c.layout(BoxConstraints.tightFor(width: cw), parentUsesSize: true);
      (c.parentData as _FloatParentData).offset =
          Offset(beside && !_right ? iw + gap : 0, y);
      y += c.size.height;
      c = (c.parentData as _FloatParentData).nextSibling;
    }
    size = constraints.constrain(Size(w, math.max(y, ih)));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// Picks the keyword [phrase] should stand for ("PCB" for "process control
/// block"). A phrase that is a keyword itself is folded into the one picked.
Future<void> addPhraseToKeyword(BuildContext context, AppState state, String phrase) async {
  final k = await showDialog<Keyword>(
    context: context,
    builder: (_) => _KeywordPicker(phrase: phrase, keywords: state.keywords),
  );
  if (k != null) await state.addKeywordAlias(k, phrase);
}

/// Choose a keyword for a phrase to stand for: type to filter, click to pick.
class _KeywordPicker extends StatefulWidget {
  const _KeywordPicker({required this.phrase, required this.keywords});
  final String phrase;
  final List<Keyword> keywords;

  @override
  State<_KeywordPicker> createState() => _KeywordPickerState();
}

class _KeywordPickerState extends State<_KeywordPicker> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// Keywords sharing a word with the phrase first, then by name.
  List<Keyword> get _list {
    final q = _q.text.trim().toLowerCase();
    final words = widget.phrase.toLowerCase().split(RegExp(r'\W+')).where((w) => w.length > 2).toSet();
    int shared(Keyword k) => k.word.toLowerCase().split(RegExp(r'\W+')).where(words.contains).length;
    final seen = <String>{};
    final out = [
      for (final k in widget.keywords)
        if ((q.isEmpty || k.word.toLowerCase().contains(q)) &&
            KeywordHighlight.norm(k.word) != KeywordHighlight.norm(widget.phrase) &&
            seen.add(k.word.toLowerCase())) k
    ];
    return out..sort((a, b) {
      final c = shared(b).compareTo(shared(a));
      return c != 0 ? c : a.word.toLowerCase().compareTo(b.word.toLowerCase());
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return AlertDialog(
      title: Text('Add “${widget.phrase}” to'),
      content: SizedBox(
        width: 360,
        height: 320,
        child: Column(children: [
          TextField(
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
            controller: _q,
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 16), isDense: true),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (list.isNotEmpty) Navigator.pop(context, list.first);
            },
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final k in list)
                ListTile(
                  dense: true,
                  title: Text(k.word, style: const TextStyle(fontSize: 13)),
                  subtitle: k.noteTitle == null
                      ? null
                      : Text(k.noteTitle!, style: const TextStyle(fontSize: 11, color: Palette.muted)),
                  onTap: () => Navigator.pop(context, k),
                ),
            ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}
