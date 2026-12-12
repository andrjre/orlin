import 'package:flutter/services.dart';

/// Note stored as a .md file with YAML frontmatter.
/// Keyword/flashcard entries extracted from highlighted words in notes.
class Note {
  Note({
    required this.id,
    required this.title,
    this.body = '',
    this.folder = '',
    DateTime? created,
    DateTime? modified,
  })  : created = created ?? DateTime.now().toUtc(),
        modified = modified ?? DateTime.now().toUtc();

  final String id; // used as filename: <id>.md
  String title;
  String body; // raw markdown
  String folder; // '' = root, otherwise a folder name (single level, no nesting)
  DateTime created;
  DateTime modified;

  static Note fromFile(String id, String content) {
    final lines = content.split('\n');
    String title = id;
    String folder = '';
    DateTime? created, modified;
    int bodyStart = 0;

    if (lines.isNotEmpty && lines[0].trim() == '---') {
      final end = lines.indexWhere((l) => l.trim() == '---', 1);
      if (end > 0) {
        for (var i = 1; i < end; i++) {
          final colon = lines[i].indexOf(':');
          if (colon < 0) continue;
          final k = lines[i].substring(0, colon).trim();
          final v = lines[i].substring(colon + 1).trim();
          if (k == 'title') title = v;
          if (k == 'folder') folder = v;
          if (k == 'created') created = DateTime.tryParse(v);
          if (k == 'modified') modified = DateTime.tryParse(v);
        }
        bodyStart = end + 1;
        if (bodyStart < lines.length && lines[bodyStart].trim().isEmpty) bodyStart++;
      }
    }

    return Note(
      id: id,
      title: title,
      body: lines.sublist(bodyStart).join('\n').trimRight(),
      folder: folder,
      created: created,
      modified: modified,
    );
  }

  String toFileContent() {
    final buf = StringBuffer()
      ..writeln('---')
      ..writeln('id: $id')
      ..writeln('title: ${title.replaceAll('\n', ' ')}')
      ..writeln('created: ${created.toIso8601String()}')
      ..writeln('modified: ${modified.toIso8601String()}');
    if (folder.isNotEmpty) buf.writeln('folder: $folder');
    buf.writeln('---');
    if (body.isNotEmpty) {
      buf
        ..writeln()
        ..write(body);
    }
    return buf.toString();
  }
}

/// A word highlighted in a note. When [definition] is set it also acts as a flashcard.
class Keyword {
  Keyword({
    required this.id,
    required this.word,
    this.context,
    this.noteId,
    this.noteTitle,
    this.definition,
    this.deck = '',
    this.front,
    List<String>? aliases,
    this.global = false,
    DateTime? created,
  })  : aliases = aliases ?? [],
        created = created ?? DateTime.now().toUtc();

  final String id;
  String word;
  String? context; // surrounding sentence when highlighted
  String? noteId;
  String? noteTitle; // display label for the source note
  String? definition; // when set, becomes a flashcard entry
  String deck;        // which flashcard deck this card belongs to
  String? front;      // flashcard question; null = the word itself. Never changes the note.
  /// Other phrases that stand for this keyword ("process identification" for
  /// "process identifier"): linked to it wherever they're written.
  final List<String> aliases;
  /// Links in every note. Otherwise only in notes in the folder (subject) of
  /// the note it was made in, so "apply" from Formal Reasoning stays there.
  bool global;
  final DateTime created;

  String get cardFront => (front == null || front!.trim().isEmpty) ? word : front!;

  bool get isFlashcard => definition != null && definition!.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'word': word,
        if (context != null) 'context': context,
        if (noteId != null) 'noteId': noteId,
        if (noteTitle != null) 'noteTitle': noteTitle,
        if (definition != null) 'definition': definition,
        if (deck.isNotEmpty) 'deck': deck,
        if (front != null) 'front': front,
        if (aliases.isNotEmpty) 'aliases': aliases,
        if (global) 'global': true,
        'created': created.toIso8601String(),
      };

  factory Keyword.fromJson(Map<String, dynamic> j) => Keyword(
        id: j['id'] as String,
        word: j['word'] as String,
        context: j['context'] as String?,
        noteId: j['noteId'] as String?,
        noteTitle: j['noteTitle'] as String?,
        definition: j['definition'] as String?,
        deck: (j['deck'] as String?) ?? '',
        front: j['front'] as String?,
        aliases: [for (final a in (j['aliases'] as List? ?? const [])) a as String],
        global: j['global'] == true,
        created: DateTime.parse(j['created'] as String),
      );
}

/// Text pasted from a PDF comes with a hard line break at the end of every
/// printed line. If [t] looks like that (several lines broken mid-sentence),
/// joins them back into paragraphs and turns PDF bullet glyphs ("o ", "•")
/// into "- " bullets. Anything else (code, lists, short notes) is returned as is.
String unwrapPasted(String t) {
  if (t.contains('```')) return t;
  final bullet = RegExp(r'^\s*(?:o|•|●|▪|◦|‣|–|·)\s+');
  final marker = RegExp(r'^\s*(?:[-*+] |\d+[.)] |#|>|\||- \[)');
  final lines = t.replaceAll('\r\n', '\n').split('\n')
      .map((l) => l.replaceFirst(bullet, '- ').trimRight()).toList();
  final nonEmpty = lines.where((l) => l.trim().isNotEmpty).toList();
  if (nonEmpty.length < 3) return t;
  if (nonEmpty.where((l) => l.startsWith('    ') || l.startsWith('\t')).length > nonEmpty.length ~/ 3) return t;
  // Hard-wrapped text: at least two lines continue a sentence onto a line
  // that starts in lower case.
  var wraps = 0;
  for (var i = 0; i + 1 < lines.length; i++) {
    final a = lines[i].trim(), b = lines[i + 1].trim();
    if (a.isNotEmpty && b.isNotEmpty && !marker.hasMatch(b) &&
        !RegExp(r'[.!?:]$').hasMatch(a) && RegExp(r'^[a-z(]').hasMatch(b)) {
      wraps++;
    }
  }
  if (wraps < 2) return t;
  final longest = nonEmpty.map((l) => l.length).reduce((a, b) => a > b ? a : b);
  final out = <String>[];
  for (final line in lines) {
    final b = line.trim();
    if (out.isNotEmpty && out.last.trim().isNotEmpty && b.isNotEmpty && !marker.hasMatch(b)) {
      final a = out.last.trimRight();
      final endsSentence = RegExp(r'[.!?:]$').hasMatch(a);
      // A full-length line ending a sentence was still wrapped by the PDF.
      if (!endsSentence || (a.length >= longest * 0.75 && !a.endsWith(':'))) {
        out[out.length - 1] = '$a $b';
        continue;
      }
    }
    out.add(line);
  }
  return out.join('\n');
}

/// Note text as it reads, for copying out of Orlin: no <u>, <kw> or alignment
/// tags, no **, *, ~~, ` or [[ ]] marks, no hidden flags or heading #s, picture
/// tags dropped, ticks shown as ☐ / ☑. Bullets, numbers and tables stay.
String plainNoteText(String md) {
  final out = <String>[];
  for (var line in md.split('\n')) {
    if (RegExp(r'^\s*!\[.*\]\(.*\)\s*$').hasMatch(line)) continue; // a picture
    line = line
        .replaceAll(RegExp(r'⚑<!--flag:.*?-->'), '')
        .replaceAll(RegExp(r'</?(kw|u|center|right|left)>'), '')
        .replaceAllMapped(RegExp(r'^(\s*)[-*] \[( |x|X)\] ?'), (m) => '${m[1]}${m[2] == ' ' ? '☐' : '☑'} ')
        .replaceFirst(RegExp(r'^#{1,6} '), '')
        .replaceFirst(RegExp(r'^> '), '')
        .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m[1]!)
        .replaceAllMapped(RegExp(r'~~(.+?)~~'), (m) => m[1]!)
        .replaceAllMapped(RegExp(r'\[\[(.+?)\]\]'), (m) => m[1]!)
        .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m[1]!)
        // *italic*, but not a "* " bullet or a lone star.
        .replaceAllMapped(RegExp(r'(?<![\w*])\*(?=\S)(.+?)(?<=\S)\*(?![\w*])'), (m) => m[1]!);
    out.add(line);
  }
  return out.join('\n');
}

/// What Orlin last put on the clipboard: pasting that same text back into a
/// note brings back its formatting.
class NoteClipboard {
  static String? _raw, _plain;

  static Future<void> copy(String raw) async {
    final plain = plainNoteText(raw);
    _raw = raw;
    _plain = plain;
    await Clipboard.setData(ClipboardData(text: plain));
  }

  /// [pasted] as note text: the original markdown if it is Orlin's own copy.
  static String forPaste(String pasted) => (_raw != null && pasted == _plain) ? _raw! : pasted;
}
