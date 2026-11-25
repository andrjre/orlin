import 'dart:math' as math;

/// A markdown pipe table inside a note:
///
///     | Lecture | Date | Done |
///     | --- | --- | --- |
///     | Intro | 29 Sep | [x] |
///
/// Cells that are exactly `[ ]` or `[x]` are ticks. A column whose body cells
/// are all ticks is shown as a tick column.
class NoteTable {
  NoteTable(this.header, this.aligns, this.rows);

  List<String> header;
  List<String> aligns; // separator cells, e.g. '---', ':---:'
  List<List<String>> rows;

  int get cols => header.length;

  static const ticked = '[x]';
  static const unticked = '[ ]';

  static final _sepCell = RegExp(r'^:?-+:?$');
  static final _pipe = RegExp(r'(?<!\\)\|');

  /// Blank 3 x 3 table for the ribbon button.
  factory NoteTable.starter() => NoteTable(
        ['', '', ''],
        ['---', '---', '---'],
        [for (var i = 0; i < 3; i++) ['', '', '']],
      );

  static bool isRow(String line) => line.trimLeft().startsWith('|');

  static bool isSeparator(String line) {
    if (!isRow(line)) return false;
    final cells = splitRow(line);
    return cells.isNotEmpty && cells.every(_sepCell.hasMatch);
  }

  /// True when [lines] starting at [i] begin a table (header + separator).
  static bool startsAt(List<String> lines, int i) =>
      i + 1 < lines.length && isRow(lines[i]) && isSeparator(lines[i + 1]);

  /// Number of lines from [i] that belong to the table starting there.
  static int lengthAt(List<String> lines, int i) {
    var j = i + 2;
    while (j < lines.length && isRow(lines[j])) {
      j++;
    }
    return j - i;
  }

  static List<String> splitRow(String line) {
    var s = line.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|') && !s.endsWith(r'\|')) s = s.substring(0, s.length - 1);
    return [for (final c in s.split(_pipe)) c.trim().replaceAll(r'\|', '|')];
  }

  static NoteTable parse(String raw) {
    final lines = raw.split('\n');
    final header = splitRow(lines.first);
    final aligns = lines.length > 1 ? splitRow(lines[1]) : <String>[];
    final rows = [for (final l in lines.skip(2)) splitRow(l)];
    // Never drop a cell: widen to the longest row.
    final n = [header.length, ...rows.map((r) => r.length)].reduce(math.max);
    List<String> pad(List<String> r, String fill) => [...r, for (var i = r.length; i < n; i++) fill];
    return NoteTable(
      pad(header, ''),
      pad([for (final a in aligns) _sepCell.hasMatch(a) ? a : '---'], '---'),
      [for (final r in rows) pad(r, '')],
    );
  }

  static String _esc(String c) => c.replaceAll('\n', ' ').replaceAll('|', r'\|');

  static String _line(List<String> cells) => '| ${cells.map(_esc).join(' | ')} |';

  String toMarkdown() => [
        _line(header),
        '| ${aligns.join(' | ')} |',
        for (final r in rows) _line(r),
      ].join('\n');

  static bool isTick(String c) => c == unticked || c == ticked || c == '[X]';
  static bool isTicked(String c) => c == ticked || c == '[X]';

  bool isTickColumn(int c) => rows.isNotEmpty && rows.every((r) => isTick(r[c]));

  int tickedCount(int c) => rows.where((r) => isTicked(r[c])).length;

  void insertRow(int at) {
    rows.insert(at, [for (var c = 0; c < cols; c++) isTickColumn(c) ? unticked : '']);
  }

  void removeRow(int r) => rows.removeAt(r);

  void insertCol(int at) {
    final w = hasWidths ? (widths.reduce((a, b) => a + b) / cols).round() : 3;
    header.insert(at, '');
    aligns.insert(at, '-' * math.max(3, w));
    for (final r in rows) {
      r.insert(at, '');
    }
  }

  void removeCol(int c) {
    header.removeAt(c);
    aligns.removeAt(c);
    for (final r in rows) {
      r.removeAt(c);
    }
  }

  /// Cells in column [c] that hold text which a tick conversion would replace.
  int textCellsIn(int c) => rows.where((r) => r[c].isNotEmpty && !isTick(r[c])).length;

  /// Empty cells become unticked, text becomes ticked.
  void makeTickColumn(int c) {
    for (final r in rows) {
      if (!isTick(r[c])) r[c] = r[c].isEmpty ? unticked : ticked;
    }
  }

  void makeTextColumn(int c) {
    for (final r in rows) {
      if (isTick(r[c])) r[c] = isTicked(r[c]) ? 'x' : '';
    }
  }

  // Column widths live in the separator row as dash counts, so the file stays
  // a plain markdown table. A dash is 1% of the note's width; all '---' means
  // the default (table fills the width).

  List<int> get widths => [for (final a in aligns) '-'.allMatches(a).length];

  bool get hasWidths => widths.any((w) => w != 3);

  static String _withDashes(String align, int n) =>
      '${align.startsWith(':') ? ':' : ''}${'-' * n}${align.length > 1 && align.endsWith(':') ? ':' : ''}';

  /// Stores pixel widths [px] as percentages of [available].
  void setWidths(List<double> px, double available) {
    if (available <= 0) return;
    for (var c = 0; c < cols && c < px.length; c++) {
      aligns[c] = _withDashes(aligns[c], math.max(3, (px[c] / available * 100).round()));
    }
  }

  /// Pixel widths for [available] space, or null for the default layout.
  /// Scaled down if they would not fit.
  List<double>? pxWidths(double available) {
    if (!hasWidths) return null;
    final px = [for (final w in widths) w / 100 * available];
    final sum = px.fold<double>(0, (a, b) => a + b);
    return sum > available ? [for (final x in px) x * available / sum] : px;
  }

  void resetWidths() {
    for (var c = 0; c < cols; c++) {
      aligns[c] = _withDashes(aligns[c], 3);
    }
  }

  /// Column alignment from the separator colons: 'left', 'center', 'right',
  /// or '' when none is set (shown left-aligned).
  String alignOf(int c) {
    final a = aligns[c];
    final l = a.startsWith(':'), r = a.length > 1 && a.endsWith(':');
    if (l && r) return 'center';
    if (r) return 'right';
    if (l) return 'left';
    return '';
  }

  void setAlign(int c, String align) {
    final dashes = '-' * math.max(3, widths[c]);
    aligns[c] = switch (align) {
      'left' => ':$dashes',
      'center' => ':$dashes:',
      'right' => '$dashes:',
      _ => dashes,
    };
  }

  void toggle(int r, int c) => rows[r][c] = isTicked(rows[r][c]) ? unticked : ticked;
}
