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
    this.paper = '',
    this.example = '',
    this.reverseOf = '',
    DateTime? created,
    this.due,
    this.interval = 0,
    this.easeFactor = 2.5,
    this.lapses = 0,
    this.reviews = 0,
    this.learningStep = 0,
    this.firstSeen,
    this.suspended = false,
    this.buriedUntil,
    this.reviewHistory = const [],
  }) : created = created ?? DateTime.now().toUtc();

  final String id;
  String front;
  String back;
  List<String> tags;
  String source; // 'anki' | 'keyword'
  String deck;   // '' = no deck (root)
  /// Where the idea came from (a paper, an article), for concept cards.
  String paper;
  /// One example in your own words, shown under the answer.
  String example;
  /// Set on a reverse twin: the id of the card it is the other way round of
  /// (core/reverse_cards.dart). '' on ordinary cards.
  final String reverseOf;
  bool get isReverse => reverseOf.isNotEmpty;
  final DateTime created;

  // SM-2 spaced repetition state
  DateTime? due;        // null = new card, not yet reviewed
  int interval;         // days until next review
  double easeFactor;
  int lapses;
  int reviews;
  int learningStep;     // 0 = graduated/review, 1 = step 1 (short), 2 = step 2 (long)
  DateTime? firstSeen;  // date card was first reviewed (for daily new-card limit)
  bool suspended;       // manually or auto-suspended (leech)
  DateTime? buriedUntil; // today = buried until tomorrow
  List<Map<String, dynamic>> reviewHistory; // [{d:'YYYY-MM-DD',r:int}] last 10

  static const int leechThreshold = 8;

  bool get isNew => due == null && learningStep == 0;
  bool get isLearning => learningStep > 0;

  bool get isDue {
    if (suspended) return false;
    if (buriedUntil != null && !buriedUntil!.isBefore(_todayUtc())) return false;
    if (isNew) return true;
    if (learningStep > 0) return true; // learning cards are always due now
    final t = _todayUtc();
    return !due!.isAfter(t);
  }

  static DateTime todayUtc() => _todayUtc();

  // ── SM-2 with learning steps ───────────────────────────────────────────────
  // Steps: [short, long] within a session.  Graduating = entering review queue.
  // rating: 0=Again  1=Hard  2=Good  3=Easy
  void review(int rating) {
    reviews++;
    final today = _todayUtc();

    if (due == null && learningStep == 0) {
      // ── New card, first view ──────────────────────────────────────────────
      firstSeen ??= today;
      if (rating == 3) {        // Easy → graduate immediately
        learningStep = 0;
        interval = 4;
        easeFactor = math.min(3.0, easeFactor + 0.15);
        due = today.add(Duration(days: _fuzz(interval)));
      } else if (rating == 2) { // Good → step 2
        learningStep = 2;
        due = today;
      } else {                  // Again / Hard → step 1
        learningStep = 1;
        due = today;
      }
    } else if (learningStep > 0) {
      // ── In learning or relearning ─────────────────────────────────────────
      if (rating == 0) {        // Again → back to step 1
        learningStep = 1;
        due = today;
      } else if (rating == 1) { // Hard → stay at current step
        due = today;
      } else if (rating == 2) { // Good
        if (learningStep == 1) {
          learningStep = 2;     // advance to step 2
          due = today;
        } else {
          _graduate(today);     // step 2 → graduate
        }
      } else {                  // Easy → graduate now
        learningStep = 0;
        if (interval == 0) interval = 4;
        else interval = math.max(4, interval);
        easeFactor = math.min(3.0, easeFactor + 0.15);
        due = today.add(Duration(days: _fuzz(interval)));
      }
    } else {
      // ── Review card ───────────────────────────────────────────────────────
      if (rating == 0) {        // Again → lapse → relearning
        lapses++;
        interval = math.max(1, (interval * 0.5).round());
        easeFactor = math.max(1.3, easeFactor - 0.2);
        learningStep = 1;
        due = today;
      } else {
        final mult = rating == 1 ? 1.2 : rating == 2 ? easeFactor : easeFactor * 1.3;
        final raw = rating == 1
            ? math.max(interval + 1, (interval * mult).round())
            : math.max(1, (interval * mult).round());
        interval = _fuzz(raw);
        if (rating == 3) easeFactor = math.min(3.0, easeFactor + 0.15);
        if (rating == 1) easeFactor = math.max(1.3, easeFactor - 0.15);
        due = today.add(Duration(days: interval));
      }
    }
    _appendHistory(today, rating);
  }

  void _appendHistory(DateTime today, int rating) {
    final entry = {'d': _isoDate(today), 'r': rating};
    reviewHistory = [...reviewHistory, entry];
    if (reviewHistory.length > 10) {
      reviewHistory = reviewHistory.sublist(reviewHistory.length - 10);
    }
    if (lapses >= leechThreshold && !suspended) suspended = true;
  }

  void _graduate(DateTime today) {
    learningStep = 0;
    if (interval == 0) interval = 1; // was a new card
    // relapsed review card: interval already set to lapse penalty, keep it
    due = today.add(Duration(days: _fuzz(math.max(1, interval))));
  }

  // ── Preview (button labels) ────────────────────────────────────────────────
  int previewInterval(int rating) {
    if (due == null && learningStep == 0) {
      // new card
      if (rating == 0 || rating == 1) return 0; // stays in session
      if (rating == 2) return 0;                // step 2 in session
      return _fuzz(4);                          // Easy graduates to 4d
    }
    if (learningStep > 0) {
      if (rating == 0 || rating == 1) return 0;
      if (rating == 2 && learningStep == 1) return 0;
      // graduating
      final base = learningStep == 2 && rating == 2
          ? (interval == 0 ? 1 : math.max(1, interval))
          : (interval == 0 ? 4 : math.max(4, interval));
      return _fuzz(base);
    }
    // review card
    if (rating == 0) return math.max(1, (interval * 0.5).round());
    final mult = rating == 1 ? 1.2 : rating == 2 ? easeFactor : easeFactor * 1.3;
    final raw = rating == 1
        ? math.max(interval + 1, (interval * mult).round())
        : math.max(1, (interval * mult).round());
    return _fuzz(raw);
  }

  static DateTime _todayUtc() {
    final n = DateTime.now().toUtc();
    return DateTime.utc(n.year, n.month, n.day);
  }

  static String _isoDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static int _fuzz(int d) {
    if (d < 2) return d;
    final delta = math.max(1, (d * 0.05).round());
    return d + (math.Random().nextInt(delta * 2 + 1) - delta);
  }

  /// Takes every changeable field from [o] (the same card, saved elsewhere),
  /// keeping this object so open study sessions keep working.
  void updateFrom(Flashcard o) {
    front = o.front;
    back = o.back;
    tags = o.tags;
    source = o.source;
    deck = o.deck;
    paper = o.paper;
    example = o.example;
    due = o.due;
    interval = o.interval;
    easeFactor = o.easeFactor;
    lapses = o.lapses;
    reviews = o.reviews;
    learningStep = o.learningStep;
    firstSeen = o.firstSeen;
    suspended = o.suspended;
    buriedUntil = o.buriedUntil;
    reviewHistory = o.reviewHistory;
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
        if (paper.isNotEmpty) 'paper': paper,
        if (example.isNotEmpty) 'example': example,
        if (reverseOf.isNotEmpty) 'reverseOf': reverseOf,
        'created': created.toIso8601String(),
        if (due != null) 'due': due!.toIso8601String(),
        'interval': interval,
        'easeFactor': easeFactor,
        'lapses': lapses,
        'reviews': reviews,
        if (learningStep != 0) 'learningStep': learningStep,
        if (firstSeen != null) 'firstSeen': firstSeen!.toIso8601String(),
        if (suspended) 'suspended': true,
        if (buriedUntil != null) 'buriedUntil': buriedUntil!.toIso8601String(),
        if (reviewHistory.isNotEmpty) 'reviewHistory': reviewHistory,
      };

  factory Flashcard.fromJson(Map<String, dynamic> j) => Flashcard(
        id: j['id'] as String,
        front: j['front'] as String,
        back: j['back'] as String,
        tags: List<String>.from(j['tags'] as List? ?? []),
        source: j['source'] as String? ?? 'anki',
        deck: j['deck'] as String? ?? '',
        paper: j['paper'] as String? ?? '',
        example: j['example'] as String? ?? '',
        reverseOf: j['reverseOf'] as String? ?? '',
        created: DateTime.parse(j['created'] as String),
        due: j['due'] != null ? DateTime.parse(j['due'] as String) : null,
        interval: (j['interval'] as num?)?.toInt() ?? 0,
        easeFactor: (j['easeFactor'] as num?)?.toDouble() ?? 2.5,
        lapses: (j['lapses'] as num?)?.toInt() ?? 0,
        reviews: (j['reviews'] as num?)?.toInt() ?? 0,
        learningStep: (j['learningStep'] as num?)?.toInt() ?? 0,
        firstSeen: j['firstSeen'] != null ? DateTime.parse(j['firstSeen'] as String) : null,
        suspended: (j['suspended'] as bool?) ?? false,
        buriedUntil: j['buriedUntil'] != null ? DateTime.parse(j['buriedUntil'] as String) : null,
        reviewHistory: (j['reviewHistory'] as List?)
                ?.map((e) => Map<String, dynamic>.from(e as Map))
                .toList() ??
            [],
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

/// Splits card text into plain parts and ``` fenced code blocks. A fence is a
/// line starting with ``` (a language word after it is dropped); an unclosed
/// block runs to the end. Code keeps its spaces; plain parts lose the line
/// breaks that touched a fence.
List<({String text, bool code})> splitCodeBlocks(String text) {
  final out = <({String text, bool code})>[];
  final buf = <String>[];
  var inCode = false;
  void flush() {
    if (buf.isEmpty) return;
    final t = buf.join('\n');
    if (inCode || t.trim().isNotEmpty) out.add((text: t, code: inCode));
    buf.clear();
  }
  for (final line in text.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      flush();
      inCode = !inCode;
    } else {
      buf.add(line);
    }
  }
  flush();
  return out;
}

/// A question saved while reading, before you've written its answer. Not a card
/// yet, so it is never studied; writing the answer makes it one
/// (data/cards_to_write.json).
class CardToWrite {
  CardToWrite({required this.id, required this.front, this.deck = '', this.tags = const [], this.paper = '', DateTime? created})
      : created = created ?? DateTime.now().toUtc();
  final String id;
  String front;
  String deck;
  List<String> tags;
  String paper;
  final DateTime created;

  Map<String, dynamic> toJson() => {
        'id': id,
        'front': front,
        if (deck.isNotEmpty) 'deck': deck,
        if (tags.isNotEmpty) 'tags': tags,
        if (paper.isNotEmpty) 'paper': paper,
        'created': created.toIso8601String(),
      };

  factory CardToWrite.fromJson(Map<String, dynamic> j) => CardToWrite(
        id: j['id'] as String,
        front: j['front'] as String? ?? '',
        deck: j['deck'] as String? ?? '',
        tags: List<String>.from(j['tags'] as List? ?? []),
        paper: j['paper'] as String? ?? '',
        created: DateTime.tryParse(j['created'] as String? ?? ''),
      );
}

/// New cards from one paper: the advice is about five, so the reading stays the work.
const cardsPerPaper = 5;
