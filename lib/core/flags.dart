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
// so saving the note on the phone or the Mac can never drop them. The position
// is on the page: x as a fraction of the note's width, y in pixels from the top.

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
    DateTime? created,
  }) : created = created ?? DateTime.now().toUtc();

  final String id;
  final String noteId;
  double x; // 0..1 of the note's width
  double y; // pixels from the top of the note body
  FlagType type;
  String comment;
  final DateTime created;

  Map<String, dynamic> toJson() => {
        'id': id,
        'note': noteId,
        'x': double.parse(x.toStringAsFixed(4)),
        'y': double.parse(y.toStringAsFixed(1)),
        'type': type.name,
        if (comment.isNotEmpty) 'comment': comment,
        'created': created.toIso8601String(),
      };

  factory PlacedFlag.fromJson(Map<String, dynamic> j) => PlacedFlag(
        id: j['id'] as String,
        noteId: j['note'] as String,
        x: ((j['x'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0),
        y: ((j['y'] as num?)?.toDouble() ?? 0).clamp(0.0, double.infinity),
        type: FlagType.parse(j['type']),
        comment: (j['comment'] as String?) ?? '',
        created: DateTime.tryParse(j['created'] as String? ?? '') ?? DateTime.now().toUtc(),
      );
}
