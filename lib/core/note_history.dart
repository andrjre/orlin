/// Undo / redo for one note's body, as whole-text snapshots.
///
/// Every change goes through [changed]. Typing (small edits less than
/// [pause] apart) joins one step; anything bigger (a paste, a picture,
/// a table, a format) is a step of its own.
class NoteHistory {
  NoteHistory(this._text);

  static const pause = Duration(milliseconds: 1500);
  static const limit = 200;

  String _text;
  DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);
  bool _typing = false;
  final _undo = <({String text, int at})>[];
  final _redo = <({String text, int at})>[];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// The body is now [text].
  void changed(String text, {DateTime? now}) {
    if (text == _text) return;
    final t = now ?? DateTime.now();
    final small = (text.length - _text.length).abs() <= 2;
    final join = _typing && small && _undo.isNotEmpty && t.difference(_at) < pause;
    if (!join) {
      _undo.add((text: _text, at: firstDiff(_text, text)));
      if (_undo.length > limit) _undo.removeAt(0);
    }
    _redo.clear();
    _typing = small;
    _text = text;
    _at = t;
  }

  /// The text to go back to and where the change was; null if none.
  ({String text, int at})? undo() {
    if (_undo.isEmpty) return null;
    final s = _undo.removeLast();
    _redo.add((text: _text, at: s.at));
    _text = s.text;
    _typing = false;
    return s;
  }

  ({String text, int at})? redo() {
    if (_redo.isEmpty) return null;
    final s = _redo.removeLast();
    _undo.add((text: _text, at: s.at));
    _text = s.text;
    _typing = false;
    return s;
  }

  static int firstDiff(String a, String b) {
    final n = a.length < b.length ? a.length : b.length;
    var i = 0;
    while (i < n && a.codeUnitAt(i) == b.codeUnitAt(i)) i++;
    return i;
  }
}

/// [line] put on a line of its own under the line holding [at] (an empty line
/// takes it), so it never splits a line or a table row. [at] null = the end.
({String text, int end}) insertOwnLine(String text, int? at, String line) {
  var pos = text.length;
  if (at != null && at >= 0 && at <= text.length) {
    final nl = text.indexOf('\n', at);
    pos = nl < 0 ? text.length : nl;
  }
  final lineStart = pos == 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;
  final add = lineStart == pos ? line : '\n$line';
  return (text: text.substring(0, pos) + add + text.substring(pos), end: pos + add.length);
}
