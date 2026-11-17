import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

class Flashcard {
  Flashcard({
    required this.id,
    required this.front,
    required this.back,
    this.tags = const [],
    this.source = 'anki',
    this.deck = '',
    DateTime? created,
    this.due,
    this.interval = 0,
    this.easeFactor = 2.5,
    this.lapses = 0,
    this.reviews = 0,
  }) : created = created ?? DateTime.now().toUtc();

  final String id;
  String front;
  String back;
  List<String> tags;
  String source; // 'anki' | 'keyword'
  String deck;   // '' = no deck (root)
  final DateTime created;

  // SM-2 spaced repetition state
  DateTime? due;      // null = new card, not yet reviewed
  int interval;       // days until next review
  double easeFactor;
  int lapses;
  int reviews;

  bool get isNew => due == null;
  bool get isDue {
    if (due == null) return true;
    final today = DateTime.now().toUtc();
    return !due!.isAfter(DateTime.utc(today.year, today.month, today.day));
  }

  /// SM-2 review. rating: 0=Again 1=Hard 2=Good 3=Easy
  void review(int rating) {
    reviews++;
    final today = DateTime.utc(
        DateTime.now().toUtc().year,
        DateTime.now().toUtc().month,
        DateTime.now().toUtc().day);
    if (rating == 0) {
      lapses++;
      interval = 1;
      easeFactor = math.max(1.3, easeFactor - 0.2);
    } else if (interval == 0) {
      // First review of a new card: skip the full multiplier, use fixed steps.
      if (rating == 3) {
        interval = 4;
        easeFactor = math.min(3.0, easeFactor + 0.15);
      } else {
        interval = 1; // Hard or Good both give 1 day on a new card
        if (rating == 1) easeFactor = math.max(1.3, easeFactor - 0.15);
      }
    } else {
      final mult = rating == 1 ? 1.0 : rating == 2 ? easeFactor : easeFactor * 1.3;
      interval = math.max(1, (interval * mult).round());
      if (rating == 3) easeFactor = math.min(3.0, easeFactor + 0.15);
      if (rating == 1) easeFactor = math.max(1.3, easeFactor - 0.15);
    }
    due = today.add(Duration(days: interval));
  }

  /// Returns the interval (in days) this card would receive for [rating]
  /// without modifying the card. Used to label rating buttons.
  int previewInterval(int rating) {
    if (rating == 0) return 1;
    if (interval == 0) return rating == 3 ? 4 : 1;
    final mult = rating == 1 ? 1.0 : rating == 2 ? easeFactor : easeFactor * 1.3;
    return math.max(1, (interval * mult).round());
  }

  /// Key used for duplicate detection: normalised front text.
  String get dupKey => front.trim().toLowerCase();

  Map<String, dynamic> toJson() => {
        'id': id,
        'front': front,
        'back': back,
        if (tags.isNotEmpty) 'tags': tags,
        'source': source,
        if (deck.isNotEmpty) 'deck': deck,
        'created': created.toIso8601String(),
        if (due != null) 'due': due!.toIso8601String(),
        'interval': interval,
        'easeFactor': easeFactor,
        'lapses': lapses,
        'reviews': reviews,
      };

  factory Flashcard.fromJson(Map<String, dynamic> j) => Flashcard(
        id: j['id'] as String,
        front: j['front'] as String,
        back: j['back'] as String,
        tags: List<String>.from(j['tags'] as List? ?? []),
        source: j['source'] as String? ?? 'anki',
        deck: j['deck'] as String? ?? '',
        created: DateTime.parse(j['created'] as String),
        due: j['due'] != null ? DateTime.parse(j['due'] as String) : null,
        interval: (j['interval'] as num?)?.toInt() ?? 0,
        easeFactor: (j['easeFactor'] as num?)?.toDouble() ?? 2.5,
        lapses: (j['lapses'] as num?)?.toInt() ?? 0,
        reviews: (j['reviews'] as num?)?.toInt() ?? 0,
      );
}

/// Parse Anki "Notes in Plain Text (.txt)" export (tab-separated).
/// Skips lines starting with '#' (comments/headers) and blank lines.
/// Duplicates (by normalised front text) against [existingKeys] are skipped.
/// Returns the new cards to add and a count of how many were skipped.
({List<Flashcard> cards, int duplicates}) parseAnkiTxt(
    String content, Set<String> existingKeys) {
  final cards = <Flashcard>[];
  final seen = <String>{};
  int duplicates = 0;
  final rng = math.Random();
  var seq = DateTime.now().millisecondsSinceEpoch;

  for (final raw in content.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;

    final parts = line.split('\t');
    if (parts.length < 2) continue;

    final front = parts[0].trim();
    final back = parts[1].trim();
    if (front.isEmpty) continue;

    final tags = parts.length > 2
        ? parts[2].trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList()
        : <String>[];

    final id = '${(seq++).toRadixString(16)}${rng.nextInt(0xfffff).toRadixString(16).padLeft(5, '0')}';
    final card = Flashcard(id: id, front: front, back: back, tags: tags);

    if (existingKeys.contains(card.dupKey) || seen.contains(card.dupKey)) {
      duplicates++;
    } else {
      seen.add(card.dupKey);
      cards.add(card);
    }
  }

  return (cards: cards, duplicates: duplicates);
}

/// Parse an Anki .apkg file.
/// Returns cards, duplicate count, and the best-guess deck name from the database.
/// Throws if unzip or sqlite3 are unavailable or the file is unreadable.
Future<({List<Flashcard> cards, int duplicates, String deckName})> parseApkg(
    String apkgPath, Set<String> existingKeys) async {
  final tmp = await Directory.systemTemp.createTemp('orlin_anki_');
  try {
    // ── 1. Extract ────────────────────────────────────────────────────────────
    final unzip = await Process.run('unzip', ['-o', '-q', apkgPath, '-d', tmp.path]);
    if (unzip.exitCode != 0) throw 'unzip failed: ${unzip.stderr}';

    // Newer Anki (2.1.50+) exports both collection.anki21b (real data, zstd-compressed)
    // and collection.anki2 (stub with a "please update" notice only).
    // Always prefer anki21b when present.
    String db;
    final anki21b = File('${tmp.path}/collection.anki21b');
    if (anki21b.existsSync()) {
      final zstd = _findExecutable('zstd');
      if (zstd == null) {
        throw 'zstd is required to import newer Anki decks.\nInstall with: brew install zstd';
      }
      final decompressed = '${tmp.path}/collection.sqlite';
      final r = await Process.run(zstd, ['-d', anki21b.path, '-o', decompressed]);
      if (r.exitCode != 0) throw 'Failed to decompress anki21b: ${r.stderr}';
      db = decompressed;
    } else if (File('${tmp.path}/collection.anki21').existsSync()) {
      db = '${tmp.path}/collection.anki21';
    } else if (File('${tmp.path}/collection.anki2').existsSync()) {
      db = '${tmp.path}/collection.anki2';
    } else {
      throw 'No Anki database found in package';
    }

    // ── 2. Deck name ──────────────────────────────────────────────────────────
    String deckName = '';
    // Try newer schema first: separate decks table (Anki 2.1.50+)
    final deckTableResult = await Process.run('sqlite3', [
      '-json', db, "SELECT name FROM decks WHERE name != 'Default' LIMIT 1;"]);
    if (deckTableResult.exitCode == 0) {
      try {
        final rows = jsonDecode((deckTableResult.stdout as String).trim()) as List;
        if (rows.isNotEmpty) deckName = (rows.first as Map)['name'] as String? ?? '';
      } catch (_) {}
    }
    // Fall back to old schema: col.decks JSON
    if (deckName.isEmpty) {
      final colResult = await Process.run('sqlite3', ['-json', db, 'SELECT decks FROM col LIMIT 1;']);
      if (colResult.exitCode == 0) {
        try {
          final rows = jsonDecode((colResult.stdout as String).trim()) as List;
          if (rows.isNotEmpty) {
            final decksJson = jsonDecode((rows.first as Map)['decks'] as String) as Map<String, dynamic>;
            for (final v in decksJson.values) {
              final name = (v as Map<String, dynamic>)['name'] as String? ?? '';
              if (name.isNotEmpty && name.toLowerCase() != 'default') {
                deckName = name;
                break;
              }
            }
          }
        } catch (_) {}
      }
    }

    // ── 3. Notes ──────────────────────────────────────────────────────────────
    final notesResult = await Process.run(
        'sqlite3', ['-json', db, 'SELECT flds, tags FROM notes;']);
    if (notesResult.exitCode != 0) throw 'sqlite3 failed: ${notesResult.stderr}';

    final rows = jsonDecode((notesResult.stdout as String).trim()) as List;
    final cards = <Flashcard>[];
    final seen = <String>{};
    int duplicates = 0;
    final rng = math.Random();
    var seq = DateTime.now().millisecondsSinceEpoch;

    for (final row in rows) {
      final flds = (row as Map<String, dynamic>)['flds'] as String? ?? '';
      final tagStr = row['tags'] as String? ?? '';
      final parts = flds.split('\u001f'); // \x1f field separator
      if (parts.length < 2) continue;

      final front = _stripHtml(parts[0]);
      final back = _stripHtml(parts[1]);
      if (front.isEmpty || back.isEmpty) continue;
      // Skip Anki stub cards (migration notice)
      if (front.startsWith('Please update')) continue;

      final tags = tagStr.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
      final id = '${(seq++).toRadixString(16)}${rng.nextInt(0xfffff).toRadixString(16).padLeft(5, '0')}';
      final card = Flashcard(id: id, front: front, back: back, tags: tags);

      if (existingKeys.contains(card.dupKey) || seen.contains(card.dupKey)) {
        duplicates++;
      } else {
        seen.add(card.dupKey);
        cards.add(card);
      }
    }

    return (cards: cards, duplicates: duplicates, deckName: deckName);
  } finally {
    await tmp.delete(recursive: true);
  }
}

String? _findExecutable(String name) {
  for (final dir in [
    '/usr/bin', '/usr/local/bin',
    '/opt/homebrew/bin',
    '/opt/anaconda3/bin',
  ]) {
    final f = File('$dir/$name');
    if (f.existsSync()) return f.path;
  }
  return null;
}

String _stripHtml(String html) {
  return html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .trim();
}
