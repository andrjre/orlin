// Where keywords link, and the graph of notes they and [[links]] make.
//
// A keyword links (is drawn as a keyword wherever its word appears) only in
// notes in the folder of the note it was made in, and that folder's
// subfolders, unless it is set to link in all notes. Marks made by hand
// (<kw>word</kw>) and [[note links]] always count, anywhere.

import 'notes.dart';

/// Lower case with single spaces: the key a keyword word is looked up by.
String kwNorm(String w) => w.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Regex source for keyword [w] (normalised): spaces match any run of spaces,
/// and a word ending in a letter also matches its plural.
String kwPattern(String w) {
  final body = w.split(' ').map(RegExp.escape).join(r'[ \t ]+');
  return RegExp(r'[A-Za-z]$').hasMatch(w) ? '$body(?:e?s)?' : body;
}

/// Whether a keyword whose home folder is [home] links in a note in [folder].
/// No home (made in a note with no folder) = everywhere, like [global].
bool keywordLinksIn({required bool global, required String home, required String folder}) =>
    global || home.isEmpty || folder == home || folder.startsWith('$home/');

/// Finds keyword words in plain text, longest first, whole words only.
class KeywordMatcher {
  /// [words]: normalised word or phrase -> the keyword's own word.
  KeywordMatcher(Map<String, String> words) : _words = words {
    final ws = words.keys.where((w) => w.length >= 2).toList()..sort((a, b) => b.length.compareTo(a.length));
    re = ws.isEmpty
        ? null
        : RegExp('(?<![A-Za-z0-9])(?:${ws.map(kwPattern).join('|')})(?![A-Za-z0-9])', caseSensitive: false);
  }

  final Map<String, String> _words;
  RegExp? re;

  /// The keyword (normalised) that [matched] text stands for.
  String keyOf(String matched) {
    var k = kwNorm(matched);
    if (!_words.containsKey(k)) {
      for (final cut in const ['es', 's']) {
        if (k.endsWith(cut) && _words.containsKey(k.substring(0, k.length - cut.length))) {
          k = k.substring(0, k.length - cut.length);
          break;
        }
      }
    }
    final w = _words[k];
    return w == null ? k : kwNorm(w);
  }

  /// Keywords (normalised) found in [md], leaving out headings and <kw> marks.
  Set<String> keysIn(String md) {
    final r = re;
    if (r == null) return const {};
    final out = <String>{};
    for (final line in md.split('\n')) {
      if (RegExp(r'^#{1,3} ').hasMatch(line)) continue;
      for (final m in r.allMatches(line.replaceAll(RegExp(r'<kw>.*?</kw>'), ' '))) {
        out.add(keyOf(m[0]!));
      }
    }
    return out;
  }
}

/// The keywords (normalised word -> keyword word, aliases included) that link
/// in a note in [folder]. [homeOf] gives a keyword's home folder.
Map<String, String> keywordsFor(String folder, Iterable<Keyword> keywords, String Function(Keyword) homeOf) {
  final out = <String, String>{};
  for (final k in keywords) {
    if (!keywordLinksIn(global: k.global, home: homeOf(k), folder: folder)) continue;
    out.putIfAbsent(kwNorm(k.word), () => k.word.trim());
    for (final a in k.aliases) {
      out.putIfAbsent(kwNorm(a), () => k.word.trim());
    }
  }
  return out;
}

class GraphEdge {
  GraphEdge(this.a, this.b);
  final String a, b; // note ids, a < b
  /// Keywords joining them (made in one, used in the other).
  final Set<String> keywords = {};
  /// A [[link]] between them.
  bool linked = false;
  int get weight => keywords.length + (linked ? 2 : 0);
}

/// Notes joined by [[links]] and by keywords: a keyword made in note A and
/// used (linked) in note B joins A and B. [unlinked]: "noteId|word" pairs
/// unlinked in a note (settings.kwUnlinked).
List<GraphEdge> buildNoteGraph(List<Note> notes, List<Keyword> keywords, {Set<String> unlinked = const {}}) {
  final byId = {for (final n in notes) n.id: n};
  final byTitle = {for (final n in notes) n.title.trim().toLowerCase(): n};
  String homeOf(Keyword k) => byId[k.noteId]?.folder ?? '';
  // Keyword (normalised word, and its phrases) -> the notes it was made in.
  final owners = <String, Set<String>>{};
  for (final k in keywords) {
    if (k.noteId == null || !byId.containsKey(k.noteId)) continue;
    owners.putIfAbsent(kwNorm(k.word), () => {}).add(k.noteId!);
  }
  final edges = <String, GraphEdge>{};
  GraphEdge edge(String x, String y) {
    final (a, b) = x.compareTo(y) < 0 ? (x, y) : (y, x);
    return edges.putIfAbsent('$a|$b', () => GraphEdge(a, b));
  }

  final matchers = <String, KeywordMatcher>{};
  final aliasOf = <String, String>{
    for (final k in keywords)
      for (final a in k.aliases) kwNorm(a): kwNorm(k.word),
  };
  for (final n in notes) {
    final used = <String>{};
    // Marked by hand: always counts.
    for (final m in RegExp(r'<kw>(.+?)</kw>').allMatches(n.body)) {
      final k = kwNorm(m.group(1)!);
      used.add(aliasOf[k] ?? k);
    }
    // Found in the text where the keyword links.
    final matcher = matchers.putIfAbsent(n.folder, () => KeywordMatcher(keywordsFor(n.folder, keywords, homeOf)));
    for (final k in matcher.keysIn(n.body)) {
      if (!unlinked.contains('${n.id}|$k')) used.add(k);
    }
    for (final k in used) {
      for (final owner in owners[k] ?? const <String>{}) {
        if (owner != n.id) edge(owner, n.id).keywords.add(k);
      }
    }
    for (final m in RegExp(r'\[\[(.+?)\]\]').allMatches(n.body)) {
      final to = byTitle[m.group(1)!.trim().toLowerCase()];
      if (to != null && to.id != n.id) edge(n.id, to.id).linked = true;
    }
  }
  return edges.values.toList();
}
