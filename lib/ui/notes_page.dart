import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/notes.dart';
import 'theme.dart';

String _fmtNoteDate(DateTime d) {
  final now = DateTime.now();
  if (d.year == now.year && d.month == now.month && d.day == now.day) {
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return 'Today $h:$m';
  }
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

class _TabEntry {
  _TabEntry({required this.noteId, required this.title, required this.body, this.preview = false});
  final String noteId;
  String title;
  String body;
  bool preview;
  Timer? saveTimer;
}

class NotesPage extends StatefulWidget {
  const NotesPage({super.key, required this.state, this.onFullscreenChange});
  final AppState state;
  final void Function(bool)? onFullscreenChange;

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  Note? _selected;
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = _MdController();
  final _searchCtrl = TextEditingController();
  final _fieldKey = GlobalKey();
  late final FocusNode _bodyFocus;
  bool _keywordsExpanded = true;
  double _keywordsHeight = 150.0;
  bool _preview = false;
  final _bodyEditorKey = GlobalKey<_NoteBodyEditorState>();
  final _activeFormats = ValueNotifier<Set<String>>({});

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
    _activeFormats.value = active;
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
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final meta = HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    // Cmd+V: async check for image in clipboard, fall back to text paste
    if (key == LogicalKeyboardKey.keyV && meta && !shift) {
      _smartPaste();
      return KeyEventResult.handled;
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
      if (key == LogicalKeyboardKey.keyE) { _wrapSelCode(); return KeyEventResult.handled; }
      // Cmd+1/2/3: heading level
      if (key == LogicalKeyboardKey.digit1) { _setHeading(1); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.digit2) { _setHeading(2); return KeyEventResult.handled; }
      if (key == LogicalKeyboardKey.digit3) { _setHeading(3); return KeyEventResult.handled; }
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
    //     instead of merging with the previous line.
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
    final t = data?.text ?? '';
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
        if (ind.length < 2) return;
        final newLine = line.substring(2);
        ac.value = TextEditingValue(
          text: text.substring(0, lineStart) + newLine + text.substring(lineEnd),
          selection: TextSelection.collapsed(offset: (sel.start - 2).clamp(lineStart, lineStart + newLine.length)),
        );
      } else {
        const sp = '  ';
        ac.value = TextEditingValue(
          text: text.substring(0, lineStart) + sp + line + text.substring(lineEnd),
          selection: TextSelection.collapsed(offset: sel.start + sp.length),
        );
      }
    } else {
      if (!shift) {
        const sp = '  ';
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

    // ── Case 1: cursor is at the very start of a non-first line ──────────────
    final lineStart = text.lastIndexOf('\n', pos - 1) + 1;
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
      // Non-bullet line at col 0: move cursor to end of previous line.
      // This prevents accidentally merging lines; a second backspace from
      // that position will delete the last char of the previous line.
      final prevLineEnd = pos - 1; // pos-1 is the \n character
      ac.selection = TextSelection.collapsed(offset: prevLineEnd);
      return true;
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
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _bodyFocus.dispose();
    _activeFormats.dispose();
    _searchCtrl.dispose();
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
    final tag = '\n![{"w":300,"f":"none"}](images/$name)\n';
    final text = _bodyCtrl.text;
    // Insert at cursor if valid, otherwise append at end
    final base = _bodyCtrl.selection.baseOffset;
    final pos = base >= 0 ? base.clamp(0, text.length) : text.length;
    _bodyCtrl.value = TextEditingValue(
      text: text.substring(0, pos) + tag + text.substring(pos),
      selection: TextSelection.collapsed(offset: pos + tag.length),
    );
    _scheduleSave();
    if (mounted) setState(() {});
  }

  Future<void> _insertImage() async {
    final result = await Process.run('osascript', [
      '-e', 'POSIX path of (choose file of type {"public.image"} with prompt "Pick an image")'
    ]);
    final path = (result.stdout as String).trim();
    if (path.isEmpty) return;
    final src = File(path);
    final ext = path.split('.').last.toLowerCase();
    final name = '${DateTime.now().millisecondsSinceEpoch}.$ext';
    final imgDir = widget.state.store.notesImagesDir;
    await imgDir.create(recursive: true);
    await src.copy('${imgDir.path}/$name');
    final pos = _bodyCtrl.selection.baseOffset.clamp(0, _bodyCtrl.text.length);
    final tag = '\n![{"w":300,"f":"none"}](images/$name)\n';
    final text = _bodyCtrl.text;
    _bodyCtrl.value = TextEditingValue(
      text: text.substring(0, pos) + tag + text.substring(pos),
      selection: TextSelection.collapsed(offset: pos + tag.length),
    );
    _scheduleSave();
    if (mounted) setState(() {});
  }

  Future<void> _newNote() async {
    _flush();
    _saveCurrentToTab();
    final n = await widget.state.createNote();
    final tab = _TabEntry(noteId: n.id, title: n.title, body: n.body);
    setState(() {
      _openTabs.add(tab);
      _activeTabIndex = _openTabs.length - 1;
      _loadActiveTab();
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
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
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
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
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
    final folders = widget.state.noteFolders;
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
        .toList()..sort();
    for (final folder in children) {
      final name = folder.split('/').last;
      final folderNotes = allNotes.where((n) => n.folder == folder).toList();
      final expanded = _expandedFolders.contains(folder);
      out.add(_FolderRow(
        key: ValueKey('folder:$folder'),
        name: name,
        fullPath: folder,
        depth: depth,
        noteCount: folderNotes.length,
        expanded: expanded,
        onToggle: () => setState(() {
          if (expanded) _expandedFolders.remove(folder);
          else _expandedFolders.add(folder);
        }),
        onDrop: (note) => widget.state.setNoteFolder(note, folder),
        onFolderDrop: (fromPath) {
          if (fromPath != folder) widget.state.moveFolder(fromPath, folder);
        },
        onDelete: () => _deleteFolder(folder),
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
      out.add(const Divider(height: 1, color: Palette.line));
    }
  }

  Widget _draggableNote(Note note, {required int indent, String? snippet}) {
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
          child: Text(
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
        onTap: () => _select(note),
        onDelete: () => _deleteNote(note),
        onPin: () => s.toggleNotePin(note),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final folders = s.noteFolders;
    final allNotes = List.of(s.notes)
      ..sort((a, b) {
        final pa = s.isNotePinned(a) ? 0 : 1;
        final pb = s.isNotePinned(b) ? 0 : 1;
        if (pa != pb) return pa - pb;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });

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
            .replaceAll(RegExp(r'\*\*|~~|</?u>|</?kw>|`'), '')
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
      items.add(const Divider(height: 1, color: Palette.line));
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
    final editor = _selected == null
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
                        controller: _titleCtrl,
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
                    Tooltip(
                      message: 'Add selected text as keyword',
                      child: IconButton(
                        icon: const Icon(Icons.label_outline, size: 18),
                        color: Palette.muted,
                        onPressed: _addKeyword,
                      ),
                    ),
                    Tooltip(
                      message: 'Insert image',
                      child: IconButton(
                        icon: const Icon(Icons.image_outlined, size: 18),
                        color: Palette.muted,
                        onPressed: _insertImage,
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
                  ),
                ),
              Expanded(
                child: _preview
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                        child: _MarkdownView(
                          text: _bodyCtrl.text,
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
                        onChanged: () { _scheduleSave(); setState(() {}); },
                        onKeyEvent: _handleKey,
                        onSelectionChanged: _updateActiveFormats,
                        keywords: _selected != null ? widget.state.keywordsFor(_selected!) : const [],
                        notes: widget.state.notes,
                        onOpenNote: _select,
                      ),
              ),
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
                    const Text('Notes',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Palette.muted)),
                    const Spacer(),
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
              child: Text(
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
    required this.onPaste, required this.active,
  });
  final VoidCallback onBold, onItalic, onUnderline, onStrike;
  final void Function(int) onH;
  final VoidCallback onBullet, onQuote, onCode, onImage, onPaste;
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
        _RBtn(icon: Icons.format_quote,         tip: 'Blockquote',        onTap: onQuote),
        _RBtn(icon: Icons.code,                 tip: 'Code (⌘E)',          onTap: onCode,    active: active.contains('code')),
        _divider(),
        _RBtn(icon: Icons.image_outlined,       tip: 'Insert image from file',              onTap: onImage),
        _RBtn(icon: Icons.content_paste,        tip: 'Paste image from clipboard (⌘V)',     onTap: onPaste),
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
        for (final f in widget.folders)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.folder_outlined, size: 18),
            title: Text(f, style: const TextStyle(fontSize: 13)),
            selected: widget.current == f,
            onTap: () => Navigator.pop(context, f),
          ),
        const Divider(),
        if (_creating)
          Row(children: [
            Expanded(
              child: TextField(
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
    required this.onDelete,
  });
  final String name;
  final String fullPath;
  final int depth;
  final int noteCount;
  final bool expanded;
  final VoidCallback onToggle;
  final void Function(Note) onDrop;
  final void Function(String fromPath) onFolderDrop;
  final VoidCallback onDelete;

  @override
  State<_FolderRow> createState() => _FolderRowState();
}

class _FolderRowState extends State<_FolderRow> {
  bool _hoveringNote = false;
  bool _hoveringFolder = false;

  bool get _hovering => _hoveringNote || _hoveringFolder;

  @override
  Widget build(BuildContext context) {
    final indent = 12.0 + widget.depth * 14.0;

    final row = Container(
      color: _hovering ? Palette.accent.withValues(alpha: 0.08) : Colors.transparent,
      padding: EdgeInsets.fromLTRB(indent, 8, 8, 8),
      child: Row(
        children: [
          Icon(
            widget.expanded ? Icons.folder_open : Icons.folder_outlined,
            size: 15,
            color: _hovering ? Palette.accent : Palette.muted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              widget.name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: _hovering ? Palette.accent : Palette.text,
                fontWeight: FontWeight.w500,
              ),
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
                child: Text(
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
        setState(() => _hoveringFolder = true);
        return true;
      },
      onLeave: (_) => setState(() => _hoveringFolder = false),
      onAcceptWithDetails: (d) {
        setState(() => _hoveringFolder = false);
        widget.onFolderDrop(d.data);
      },
      builder: (_, __, ___) => withNoteTarget,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onToggle,
        onSecondaryTap: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Delete "${widget.name}"?'),
              content: const Text('Notes inside will be moved to root.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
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
    this.indent = 0,
    this.openInTab = false,
    this.snippet,
  });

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
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          color: selected
              ? Palette.accent.withValues(alpha: 0.08)
              : openInTab
                  ? Palette.accent.withValues(alpha: 0.03)
                  : Colors.transparent,
          padding: EdgeInsets.fromLTRB(14.0 + indent * 14.0, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      note.title.isEmpty ? '(no title)' : note.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        fontStyle: note.title.isEmpty ? FontStyle.italic : FontStyle.normal,
                        color: note.title.isEmpty ? Palette.muted : (selected ? Palette.accent : Palette.text),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _fmtNoteDate(note.created.toLocal()),
                      style: const TextStyle(fontSize: 10, color: Palette.muted),
                    ),
                    if (snippet != null) ...[
                      const SizedBox(height: 1),
                      Text(snippet!, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Palette.muted, fontStyle: FontStyle.italic)),
                    ] else if (note.body.trim().isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        note.body.trim().split('\n').first
                            .replaceAll(RegExp(r'^#+\s*'), '')
                            .replaceAll(RegExp(r'\*\*|~~|</?u>|</?kw>|`'), '')
                            .replaceAll('*', ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: Palette.muted),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined, size: 14),
                color: pinned ? Palette.accent : Palette.muted,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: pinned ? 'Unpin' : 'Pin to top',
                onPressed: onPin,
              ),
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
          ),
        ),
      ),
    );
  }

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

  @override
  void dispose() {
    _defCtrl.dispose();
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
                  'Keywords${kws.isEmpty ? '' : ' (${kws.length})'}',
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Palette.muted,
                      letterSpacing: 0.5),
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
                deckValue: _editingId == kws[i].id ? _editingDeck : kws[i].deck,
                decks: widget.state.flashcardDecks,
                onEdit: () {
                  _defCtrl.text = kws[i].definition ?? '';
                  setState(() { _editingId = kws[i].id; _editingDeck = kws[i].deck; });
                },
                onDeckChanged: (d) => setState(() => _editingDeck = d),
                onSave: () {
                  widget.state.setDefinition(kws[i], _defCtrl.text, deck: _editingDeck);
                  setState(() => _editingId = null);
                },
                onCancel: () => setState(() => _editingId = null),
                onDelete: () => widget.state.deleteKeyword(kws[i]),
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
    required this.deckValue,
    required this.decks,
    required this.onEdit,
    required this.onDeckChanged,
    required this.onSave,
    required this.onCancel,
    required this.onDelete,
  });

  final Keyword keyword;
  final bool editing;
  final TextEditingController defCtrl;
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
                if (!editing) ...[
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
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: defCtrl,
                          autofocus: true,
                          style: const TextStyle(fontSize: 11),
                          decoration: const InputDecoration(
                            hintText: 'Definition (makes it a flashcard)',
                            isDense: true,
                            contentPadding:
                                EdgeInsets.symmetric(vertical: 4),
                            border: InputBorder.none,
                          ),
                          onSubmitted: (_) => onSave(),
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
              'Linked from (${backlinks.length})',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                  color: Palette.muted, letterSpacing: 0.5),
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
                Expanded(child: Text(n.title,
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

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onExt);
    _rebuild(widget.controller.text);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onExt);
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
    final kw = widget.keywords.where((k) => k.word == word).firstOrNull;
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

  void _hideKwTooltip() {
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

    // Build a TextPainter matching the TextField layout (zero contentPadding).
    final span = _ctrls[ci].buildTextSpan(
      context: context,
      style: const TextStyle(fontSize: 13, height: 1.6, color: Palette.text),
      withComposing: false,
    );
    final painter = TextPainter(text: span, textDirection: TextDirection.ltr, maxLines: null);
    painter.layout(maxWidth: box.size.width);

    final pos = painter.getPositionForOffset(localPos);
    final globalPos = box.localToGlobal(localPos);

    final linkTitle = _linkTitleAt(_ctrls[ci].text, pos.offset);
    if (linkTitle != null) { _showLinkTooltip(linkTitle, globalPos); return; }

    final word = _kwWordAt(_ctrls[ci].text, pos.offset);
    if (word == null) { _hideKwTooltip(); return; }
    _showKwTooltip(word, globalPos);
  }

  void _onExt() {
    if (!_updating && widget.controller.text != _lastText) {
      _rebuild(widget.controller.text);
    }
  }

  void _rebuild(String body) {
    _lastText = body;
    _clear();
    _lastFocusedCtrl = null;
    _blocks = _parseEdBlocks(body);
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
      c.addListener(() => widget.onSelectionChanged?.call());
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
        if (b is _EdText) (idx++ == ci ? _EdText(v) : b) else b,
    ];
    final newBody = _edBlocksToBody(_blocks);
    _lastText = newBody;
    _updating = true;
    widget.controller.value = widget.controller.value.copyWith(text: newBody);
    _updating = false;
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    var ci = 0;
    final children = <Widget>[];
    for (final b in _blocks) {
      if (b is _EdText)  children.add(_buildTxt(ci++, b));
      if (b is _EdImage) children.add(_buildImg(b));
    }
    // Spacer at the bottom so clicking below the last image focuses the last text block
    children.add(const SizedBox(height: 120));
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (d) => _tapPos = d.globalPosition,
      onTap: _focusNearest,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }

  Widget _buildTxt(int ci, _EdText b) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 32),
    child: MouseRegion(
      onHover: (e) => _onBlockHover(ci, e.localPosition),
      onExit:  (_) => _hideKwTooltip(),
      child: TextField(
        key: _textKeys[ci],
        controller: _ctrls[ci],
        focusNode:  _foci[ci],
        maxLines: null,
        minLines: 1,
        spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
        style: const TextStyle(fontSize: 13, height: 1.6, color: Palette.text),
        decoration: const InputDecoration(
          hintText: '', border: InputBorder.none,
          isDense: true, contentPadding: EdgeInsets.zero,
        ),
        onChanged: (v) => _onBlockTextChanged(ci, v),
      ),
    ),
  );

  Widget _buildImg(_EdImage img) {
    final file = File('${widget.imagesRoot}/images/${img.fname}');
    if (!file.existsSync()) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text('⚠ ${img.fname}',
            style: const TextStyle(fontSize: 11, color: Palette.muted)),
      );
    }
    double w = 500;
    try {
      final m = RegExp(r'^\!\[(.*?)\]').firstMatch(img.tag);
      if (m != null) {
        final meta = jsonDecode(m.group(1)!) as Map;
        w = ((meta['w'] as num?)?.toDouble()) ?? 500;
      }
    } catch (_) {}
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: _ResizableImage(
        file: file,
        initialWidth: w,
        onWidthChanged: (nw) => _updateImageWidth(img, nw),
        onDelete: () => _deleteImage(img),
        onCopy:   () => _copyImage(file),
        onSave:   () => _saveImageToDownloads(file),
      ),
    );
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

  void _updateImageWidth(_EdImage img, double newWidth) {
    Map<String, dynamic> meta = {};
    try {
      final m = RegExp(r'^\!\[(.*?)\]').firstMatch(img.tag);
      if (m != null) meta = Map<String, dynamic>.from(jsonDecode(m.group(1)!) as Map);
    } catch (_) {}
    meta['w'] = newWidth.round();
    final urlMatch = RegExp(r'\]\((.+)\)$').firstMatch(img.tag);
    final path = urlMatch?.group(1) ?? 'images/${img.fname}';
    final newTag = '![${jsonEncode(meta)}]($path)';
    _blocks = [
      for (final b in _blocks)
        if (b is _EdImage && b.tag == img.tag)
          _EdImage(tag: newTag, fname: img.fname)
        else b,
    ];
    final newBody = _edBlocksToBody(_blocks);
    _lastText = newBody;
    _updating = true;
    widget.controller.value = widget.controller.value.copyWith(text: newBody);
    _updating = false;
    widget.onChanged();
    setState(() {});
  }
}

class _ResizableImage extends StatefulWidget {
  const _ResizableImage({
    super.key,
    required this.file,
    required this.initialWidth,
    required this.onWidthChanged,
    required this.onDelete,
    required this.onCopy,
    required this.onSave,
  });
  final File file;
  final double initialWidth;
  final void Function(double) onWidthChanged;
  final VoidCallback onDelete;
  final VoidCallback onCopy;
  final VoidCallback onSave;

  Widget _btn(IconData icon, String tip, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(left: 4),
    child: Tooltip(
      message: tip,
      child: Material(
        color: Palette.panel.withValues(alpha: 0.9),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, size: 14, color: Palette.text),
          ),
        ),
      ),
    ),
  );
  @override
  State<_ResizableImage> createState() => _ResizableImageState();
}

class _ResizableImageState extends State<_ResizableImage> {
  late double _w;
  bool _dragging = false;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _w = widget.initialWidth;
  }

  @override
  void didUpdateWidget(_ResizableImage old) {
    super.didUpdateWidget(old);
    if (!_dragging) _w = widget.initialWidth;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit:  (_) => setState(() => _hover = false),
          child: Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: _w.clamp(50, 1200)),
                  child: Image.file(widget.file, fit: BoxFit.contain),
                ),
              ),
              if (_hover)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    widget._btn(Icons.copy_outlined,     'Copy image',        widget.onCopy),
                    widget._btn(Icons.download_outlined, 'Save to Downloads', widget.onSave),
                    widget._btn(Icons.close,             'Remove image',      widget.onDelete),
                  ]),
                ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            onPanStart: (_) => setState(() => _dragging = true),
            onPanUpdate: (d) => setState(() {
              _w = (_w + d.delta.dx).clamp(50, 1200);
            }),
            onPanEnd: (_) {
              setState(() => _dragging = false);
              widget.onWidthChanged(_w);
            },
            child: Container(
              width: 8,
              height: 40,
              margin: const EdgeInsets.only(top: 16),
              decoration: BoxDecoration(
                color: _dragging
                    ? Palette.accent
                    : Palette.muted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

sealed class _EdBlock { const _EdBlock(); }
class _EdText  extends _EdBlock { final String text; const _EdText(this.text); }
class _EdImage extends _EdBlock {
  final String tag; final String fname;
  const _EdImage({required this.tag, required this.fname});
}

List<_EdBlock> _parseEdBlocks(String body) {
  final blocks = <_EdBlock>[];
  final buf = <String>[];
  for (final line in body.split('\n')) {
    if (line.startsWith('![') && line.contains('](') && line.endsWith(')')) {
      blocks.add(_EdText(buf.join('\n'))); buf.clear();
      final pi = line.lastIndexOf('](');
      final path = line.substring(pi + 2, line.length - 1);
      final fname = path.contains('/') ? path.substring(path.lastIndexOf('/') + 1) : path;
      blocks.add(_EdImage(tag: line, fname: fname));
    } else {
      buf.add(line);
    }
  }
  blocks.add(_EdText(buf.join('\n')));
  return blocks;
}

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
    final prefix = RegExp(r'^(#{1,3} |\s*[-*] |> )').firstMatch(line)?.end ?? 0;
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
    blocks.map((b) => b is _EdText ? b.text : (b as _EdImage).tag).join('\n');

//   **bold** → bold text
//   *italic* → italic text
//   `code` → monospace with accent tint
//   - bullet → coloured dot, indent levels respected
//   > quote → italic muted with accent bar marker
//   ``` block → monospace with panel bg

class _MdController extends TextEditingController {
  static const _accent = Palette.accent;
  static const _muted  = Palette.muted;
  static const _text   = Palette.text;
  static const _panel  = Palette.panel;
  // Fully transparent — hidden markers take cursor space but are invisible
  // regardless of whatever background is behind the editor.
  static const _hide   = Color(0x00000000);

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final base = (style ?? const TextStyle()).copyWith(color: _text, fontSize: 13, height: 1.6);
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
      _inline(hm.group(2)!, base.copyWith(fontSize: sizes[lvl - 1], fontWeight: weights[lvl - 1]), spans);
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
    final re = RegExp(r'\*\*(.+?)\*\*(?!\*)|\*(.+?)\*|`(.+?)`|<u>(.+?)</u>|~~(.+?)~~|<kw>(.+?)</kw>|\[\[(.+?)\]\]');
    // fontSize 0.001 makes markers take essentially zero layout width.
    final ghost = base.copyWith(color: _hide, fontSize: 0.001);
    var last = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > last) spans.add(TextSpan(text: s.substring(last, m.start), style: base));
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
    if (last < s.length) spans.add(TextSpan(text: s.substring(last), style: base));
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
  });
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
    for (var si = 0; si < segs.length; si++) {
      final seg = segs[si];
      if (seg is _TextSeg) {
        widgets.addAll(_renderText(seg.text));
      } else if (seg is _ImgSeg) {
        // Look ahead: if next segment is text and float is left/right, do inline wrap
        final nextText = (si + 1 < segs.length && segs[si + 1] is _TextSeg)
            ? (segs[si + 1] as _TextSeg).text
            : null;
        if ((seg.float == 'left' || seg.float == 'right') && nextText != null) {
          final img = _buildImage(seg, context);
          final txt = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _renderText(nextText),
          );
          widgets.add(Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: seg.float == 'left'
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    img, const SizedBox(width: 12), Expanded(child: txt),
                  ])
                : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: txt), const SizedBox(width: 12), img,
                  ]),
          ));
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

  List<Widget> _renderText(String text) {
    final lines = text.split('\n');
    final widgets = <Widget>[];
    for (final line in lines) {
      if (line.startsWith('### ')) {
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
    return widgets;
  }

  Widget _mdText(String s, double size, FontWeight w, {double bottom = 2}) =>
      Padding(padding: EdgeInsets.only(bottom: bottom),
          child: _inlineText(s, size, Palette.text, weight: w));

  Widget _inlineText(String s, double size, Color color, {FontWeight weight = FontWeight.w400}) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*(?!\*)|\*(.+?)\*|`(.+?)`|<u>(.+?)</u>|~~(.+?)~~|<kw>(.+?)</kw>|\[\[(.+?)\]\]');
    var last = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > last) spans.add(TextSpan(text: s.substring(last, m.start)));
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
    if (last < s.length) spans.add(TextSpan(text: s.substring(last)));
    return RichText(text: TextSpan(
      style: TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1.6),
      children: spans,
    ));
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
