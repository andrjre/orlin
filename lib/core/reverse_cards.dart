/// Reverse cards: in a deck with reverse on, each card gets a twin that shows
/// the answer and asks for the question, with its own schedule. Recognising a
/// word and producing it are different memories; the twin trains the harder
/// one (see "tak", recall "yes" is the card; see "yes", recall "tak" is the twin).
///
/// Twins are ordinary cards in flashcards.json with `reverseOf` set, so the
/// phone, search and stats need nothing special. Their text, deck, tags and
/// example always follow their card ([syncReverseCards] rewrites them).
library;

import 'decks.dart';
import 'flashcard.dart';

/// Id of the reverse twin of card [id].
String reverseIdOf(String id) => '$id~r';

/// A tag on a card whose twin was deleted on purpose: no twin is made again.
const noReverseTag = 'reverse:off';

/// Answers longer than this (or with code in them) stay one-way: recalling a
/// paragraph from its question's answer isn't a useful drill.
const reverseMaxAnswer = 120;

/// Whether [c] (a forward card) can have a reverse twin at all.
bool canReverse(Flashcard c) =>
    c.reverseOf.isEmpty &&
    !c.suspended &&
    !c.tags.contains(noReverseTag) &&
    c.back.trim().isNotEmpty &&
    c.back.trim().length <= reverseMaxAnswer &&
    !c.back.contains('```');

/// The card has left the learning steps at least once: it is "learned".
bool isLearned(Flashcard c) => !c.isNew && c.learningStep == 0;

/// Brings twins in line with the deck settings, in place:
/// - a card in a reverse deck gets its twin (straight away, or once learned
///   when the deck says so); a twin set aside earlier comes back with its progress;
/// - twins whose deck turned reverse off, or whose card can't be reversed any
///   more, are set aside in [parked] (progress kept);
/// - twins of deleted cards are dropped;
/// - every twin's text, deck, tags and example follow its card.
/// Returns true when anything changed.
bool syncReverseCards(List<Flashcard> cards, List<Flashcard> parked, DeckSettings Function(String deck) settingsFor) {
  var changed = false;
  final byId = {for (final c in cards) c.id: c};
  final parkedById = {for (final c in parked) c.reverseOf: c};

  // Existing twins: follow, park or drop.
  final toRemove = <Flashcard>[];
  for (final r in cards.where((c) => c.reverseOf.isNotEmpty)) {
    final src = byId[r.reverseOf];
    if (src == null) {
      toRemove.add(r);
      continue;
    }
    if (!settingsFor(src.deck).reverse || !canReverse(src)) {
      toRemove.add(r);
      parked.removeWhere((p) => p.reverseOf == r.reverseOf);
      parked.add(r);
      continue;
    }
    if (_follow(r, src)) changed = true;
  }
  if (toRemove.isNotEmpty) {
    cards.removeWhere(toRemove.contains);
    changed = true;
  }

  // Cards that should have a twin and don't.
  final haveTwin = {for (final c in cards) if (c.reverseOf.isNotEmpty) c.reverseOf};
  final add = <Flashcard>[];
  for (final src in cards) {
    if (haveTwin.contains(src.id) || !canReverse(src)) continue;
    final s = settingsFor(src.deck);
    if (!s.reverse) continue;
    final back = parkedById[src.id];
    if (back != null) {
      parked.remove(back);
      _follow(back, src);
      add.add(back);
      continue;
    }
    if (s.reverseAfterLearned && !isLearned(src)) continue;
    final twin = Flashcard(id: reverseIdOf(src.id), front: src.back, back: src.front, reverseOf: src.id,
        source: 'reverse', deck: src.deck, tags: [...src.tags], example: src.example);
    add.add(twin);
  }
  if (add.isNotEmpty) {
    // Each twin right after its card, so lists read naturally.
    for (final t in add) {
      final i = cards.indexWhere((c) => c.id == t.reverseOf);
      cards.insert(i + 1, t);
    }
    changed = true;
  }
  // Parked twins of deleted cards are dropped too.
  final before = parked.length;
  parked.removeWhere((p) => !byId.containsKey(p.reverseOf));
  return changed || parked.length != before;
}

bool _follow(Flashcard r, Flashcard src) {
  final same = r.front == src.back && r.back == src.front && r.deck == src.deck && r.example == src.example &&
      _sameList(r.tags, src.tags);
  if (same) return false;
  r
    ..front = src.back
    ..back = src.front
    ..deck = src.deck
    ..example = src.example
    ..tags = [...src.tags];
  return true;
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
