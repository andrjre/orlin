/// Flags: "come back to this" markers inside a note's text.
///
/// Stored inline as `⚑<!--flag: what I don't get-->`. In plain markdown the
/// flag shows and the comment hides; in Orlin the comment is invisible and
/// shown on hover. Deleting the ⚑ removes the flag, so there is nothing to
/// keep in sync elsewhere.
class NoteFlag {
  NoteFlag(this.start, this.end, this.text);

  final int start; // offset of ⚑ in the note body
  final int end;   // offset just after the closing -->
  final String text;
}

final flagRe = RegExp(r'⚑<!--flag:(.*?)-->');

String flagMarker(String text) {
  final clean = text
      .replaceAll(RegExp(r'[\r\n]+'), ' ')
      .replaceAll('-->', '->')
      .trim();
  return '⚑<!--flag: $clean-->';
}

List<NoteFlag> flagsIn(String body) => [
      for (final m in flagRe.allMatches(body)) NoteFlag(m.start, m.end, m.group(1)!.trim()),
    ];

/// Body with the flag at [start] removed.
String removeFlagAt(String body, int start) {
  final m = flagRe.matchAsPrefix(body, start);
  return m == null ? body : body.replaceRange(m.start, m.end, '');
}

// ── Placed flags ─────────────────────────────────────────────────────────────
//
// A placed flag is a small flag dropped anywhere on a note, on a layer above the
// text (it may cover words). Kept in data/note_flags.json, not in the note file,
// so saving the note on the phone or the Mac can never drop them.
//
// Position: x is a fraction of the note's width. Vertically a flag is tied to a
// line of the note body ([line], whose text was [anchor]) and sits [dy] px below
// that line's top, so it moves with its line when text above changes. [y] (px from
// the top) is only the fallback for flags made before lines were used.

enum FlagType {
  general('General', 0xFF9AA0A6, 'Come back to this.'),
  why('Why', 0xFFFFB020, 'A reason, cause or mechanism: why something happens.'),
  vs('Vs', 0xFFB07CFF, 'Two things that are easy to mix up: what tells them apart.'),
  eg('Example', 0xFF3DDC97, 'An example or worked case of an idea.'),
  key('Key', 0xFFFF5C7A, 'Important, or likely to come up in the exam.');

  const FlagType(this.label, this.argb, this.meaning);
  final String label;
  final int argb;
  final String meaning;

  /// Unknown or missing codes are general.
  static FlagType parse(Object? code) =>
      FlagType.values.where((t) => t.name == code).firstOrNull ?? FlagType.general;
}

class PlacedFlag {
  PlacedFlag({
    required this.id,
    required this.noteId,
    required this.x,
    required this.y,
    this.type = FlagType.general,
    this.comment = '',
    this.line,
    this.dy = 0,
    this.anchor = '',
    DateTime? created,
  }) : created = created ?? DateTime.now().toUtc();

  final String id;
  final String noteId;
  double x; // 0..1 of the note's width
  double y; // pixels from the top of the note body
  FlagType type;
  String comment;
  int? line;      // body line the flag belongs to; null = old flag, use y
  double dy;      // px below that line's top
  String anchor;  // that line's text (trimmed), to find it again when lines move
  final DateTime created;

  Map<String, dynamic> toJson() => {
        'id': id,
        'note': noteId,
        'x': double.parse(x.toStringAsFixed(4)),
        'y': double.parse(y.toStringAsFixed(1)),
        'type': type.name,
        if (comment.isNotEmpty) 'comment': comment,
        if (line != null) 'line': line,
        if (line != null) 'dy': double.parse(dy.toStringAsFixed(1)),
        if (line != null) 'anchor': anchor,
        'created': created.toIso8601String(),
      };

  factory PlacedFlag.fromJson(Map<String, dynamic> j) => PlacedFlag(
        id: j['id'] as String,
        noteId: j['note'] as String,
        x: ((j['x'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0),
        y: ((j['y'] as num?)?.toDouble() ?? 0).clamp(0.0, double.infinity),
        type: FlagType.parse(j['type']),
        comment: (j['comment'] as String?) ?? '',
        line: (j['line'] as num?)?.toInt(),
        dy: (j['dy'] as num?)?.toDouble() ?? 0,
        anchor: (j['anchor'] as String?) ?? '',
        created: DateTime.tryParse(j['created'] as String? ?? '') ?? DateTime.now().toUtc(),
      );
}

/// The body line a flag belongs to now: its own line if that still has the
/// anchor text, else the nearest line with that text, else the same number.
/// Null for old flags with no line.
int? resolveFlagLine(PlacedFlag f, List<String> lines) {
  final l = f.line;
  if (l == null || lines.isEmpty) return null;
  if (l < lines.length && lines[l].trim() == f.anchor) return l;
  if (f.anchor.isNotEmpty) {
    int? best;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trim() == f.anchor && (best == null || (i - l).abs() < (best - l).abs())) best = i;
    }
    if (best != null) return best;
  }
  return l.clamp(0, lines.length - 1);
}

/// After the note text changed: points each flag at its line again and updates
/// the anchor text (a line edited in place keeps its flags). True if any changed.
bool reanchorFlags(Iterable<PlacedFlag> flags, List<String> lines) {
  var changed = false;
  for (final f in flags) {
    final r = resolveFlagLine(f, lines);
    if (r == null) continue;
    final a = lines[r].trim();
    if (r != f.line || a != f.anchor) {
      f.line = r;
      f.anchor = a;
      changed = true;
    }
  }
  return changed;
}

/// The question a card made from a flag starts with, and where the cursor goes.
/// The rest is for you to write.
({String text, int cursor}) cardTemplate(FlagType t) => switch (t) {
      FlagType.why => (text: 'Why ?', cursor: 4),
      FlagType.vs => (text: "What's the difference between  and ?", cursor: 30),
      FlagType.eg => (text: 'Which idea does this show: ?', cursor: 27),
      _ => (text: '', cursor: 0),
    };

/// A note line as plain text (markdown marks and list markers removed).
String plainLine(String line) => line
    .replaceAll(RegExp(r'</?(kw|u|center|right)>|\*\*|~~|`|\[\[|\]\]'), '')
    .replaceAll(RegExp(r'⚑<!--flag:.*?-->'), '')
    .replaceAll(RegExp(r'^\s*([-*] (\[[ xX]\] )?|#{1,6} |> |\d+\. )'), '')
    .replaceAll('*', '')
    .trim();
