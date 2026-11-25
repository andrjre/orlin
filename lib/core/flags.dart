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
