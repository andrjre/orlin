/// A checklist inside a note, stored as markdown task-list lines:
///
///     - [ ] Watch lecture 4
///     - [x] Write up notes
///       - [ ] Indented item
class CheckItem {
  CheckItem(this.indent, this.checked, this.text);

  String indent; // leading spaces, 2 per level
  bool checked;
  String text;

  int get level => indent.length ~/ 2;

  String toLine() => '$indent- [${checked ? 'x' : ' '}] ${text.replaceAll('\n', ' ')}';
}

class Checklist {
  static final _line = RegExp(r'^(\s*)[-*] \[( |x|X)\] ?(.*)$');

  static bool isItem(String line) => _line.hasMatch(line);

  /// Number of consecutive checklist lines from [i] (0 if none).
  static int lengthAt(List<String> lines, int i) {
    var j = i;
    while (j < lines.length && isItem(lines[j])) {
      j++;
    }
    return j - i;
  }

  static CheckItem parseLine(String line) {
    final m = _line.firstMatch(line)!;
    return CheckItem(m.group(1)!, m.group(2) != ' ', m.group(3)!);
  }

  static List<CheckItem> parse(String raw) => [for (final l in raw.split('\n')) parseLine(l)];

  static String toMarkdown(List<CheckItem> items) => items.map((i) => i.toLine()).join('\n');

  static String starter() => '- [ ] ';
}
