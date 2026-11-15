import 'dart:math' as math;

class Flashcard {
  Flashcard({
    required this.id,
    required this.front,
    required this.back,
    this.tags = const [],
    this.source = 'anki',
    DateTime? created,
  }) : created = created ?? DateTime.now().toUtc();

  final String id;
  String front;
  String back;
  List<String> tags;
  String source; // 'anki' | 'keyword'
  final DateTime created;

  /// Key used for duplicate detection: normalised front text.
  String get dupKey => front.trim().toLowerCase();

  Map<String, dynamic> toJson() => {
        'id': id,
        'front': front,
        'back': back,
        if (tags.isNotEmpty) 'tags': tags,
        'source': source,
        'created': created.toIso8601String(),
      };

  factory Flashcard.fromJson(Map<String, dynamic> j) => Flashcard(
        id: j['id'] as String,
        front: j['front'] as String,
        back: j['back'] as String,
        tags: List<String>.from(j['tags'] as List? ?? []),
        source: j['source'] as String? ?? 'anki',
        created: DateTime.parse(j['created'] as String),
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
