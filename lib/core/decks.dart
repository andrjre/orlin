/// Nested flashcard decks. A subdeck is named like Anki's: "Parent::Child".
/// Cards store the full name in `deck`, so no card format changes; this file
/// turns flat names into a tree and renames whole branches.

const deckSep = '::';

/// The last part of a deck name: "Bio::Cells" -> "Cells".
String deckLeaf(String deck) => deck.split(deckSep).last;

/// The parent's full name, '' for a top-level deck.
String deckParent(String deck) {
  final i = deck.lastIndexOf(deckSep);
  return i < 0 ? '' : deck.substring(0, i);
}

/// 0 for a top-level deck, 1 for its subdecks, and so on.
int deckDepth(String deck) => deckSep.allMatches(deck).length;

/// True when [cardDeck] is [deck] or one of its subdecks.
bool inDeck(String cardDeck, String deck) => cardDeck == deck || cardDeck.startsWith('$deck$deckSep');

/// [deck] and every parent above it, top first: "A::B::C" -> A, A::B, A::B::C.
List<String> deckLineage(String deck) {
  final parts = deck.split(deckSep);
  return [for (var i = 1; i <= parts.length; i++) parts.take(i).join(deckSep)];
}

/// Tidies a typed name: trims each part and drops empty ones (" A :: ::B" -> "A::B").
String cleanDeckName(String name) =>
    name.split(deckSep).map((p) => p.trim()).where((p) => p.isNotEmpty).join(deckSep);

/// [name] after the branch [from] is renamed to [to]; other names unchanged.
String renameInBranch(String name, String from, String to) {
  if (name == from) return to;
  if (name.startsWith('$from$deckSep')) return to + name.substring(from.length);
  return name;
}

/// Where [deck] lands when deleted: its own cards go to the parent, its
/// subdecks move up one level ("A::B::C" -> "A::C").
String afterDelete(String name, String deleted) {
  if (name == deleted) return deckParent(deleted);
  if (!name.startsWith('$deleted$deckSep')) return name;
  final parent = deckParent(deleted);
  final rest = name.substring(deleted.length + deckSep.length);
  return parent.isEmpty ? rest : '$parent$deckSep$rest';
}

/// Every deck in tree order (each parent straight before its subdecks).
/// [names] may leave out parents ("A::B" alone): they are added. [order] is
/// the arranged order; siblings follow it, names not in it come after, A-Z.
List<String> deckTreeOrder(Iterable<String> names, List<String> order) {
  final all = <String>{for (final n in names) if (n.isNotEmpty) ...deckLineage(n)};
  final rank = <String, int>{};
  for (final d in order) {
    rank.putIfAbsent(d, () => rank.length);
  }
  final kids = <String, List<String>>{};
  for (final d in all) {
    (kids[deckParent(d)] ??= []).add(d);
  }
  int cmp(String a, String b) {
    final ra = rank[a], rb = rank[b];
    if (ra != null && rb != null) return ra.compareTo(rb);
    if (ra != null) return -1;
    if (rb != null) return 1;
    return a.toLowerCase().compareTo(b.toLowerCase());
  }
  final out = <String>[];
  void walk(String parent) {
    final list = kids[parent];
    if (list == null) return;
    list.sort(cmp);
    for (final d in list) {
      out.add(d);
      walk(d);
    }
  }
  walk('');
  return out;
}

/// True when [deck] has subdecks in [all].
bool hasSubdecks(String deck, Iterable<String> all) => all.any((d) => d.startsWith('$deck$deckSep'));

/// Decks [deck] can be moved into: not itself, not its own subdecks, not its
/// current parent. '' (top level) is included when it isn't top level already.
List<String> moveTargets(String deck, List<String> all) => [
      if (deckParent(deck).isNotEmpty) '',
      for (final d in all)
        if (!inDeck(d, deck) && d != deckParent(deck)) d,
    ];

/// Per-deck settings (Cards › right-click a deck › Settings…). A deck without
/// its own settings uses its nearest parent's, so one switch on "Language"
/// covers Polish and every other language under it.
class DeckSettings {
  const DeckSettings({this.reverse = false, this.reverseAfterLearned = true});

  /// Each card also gets a reverse twin: the answer is shown, the question is recalled.
  final bool reverse;

  /// A reverse twin is added only once its card has graduated from learning,
  /// so a new word isn't drilled from both sides on its first day.
  final bool reverseAfterLearned;

  static const defaults = DeckSettings();

  DeckSettings copyWith({bool? reverse, bool? reverseAfterLearned}) => DeckSettings(
      reverse: reverse ?? this.reverse, reverseAfterLearned: reverseAfterLearned ?? this.reverseAfterLearned);

  Map<String, dynamic> toJson() => {'reverse': reverse, 'reverseAfterLearned': reverseAfterLearned};

  factory DeckSettings.fromJson(Map<String, dynamic> j) => DeckSettings(
      reverse: j['reverse'] as bool? ?? false, reverseAfterLearned: j['reverseAfterLearned'] as bool? ?? true);

  @override
  bool operator ==(Object o) =>
      o is DeckSettings && o.reverse == reverse && o.reverseAfterLearned == reverseAfterLearned;
  @override
  int get hashCode => Object.hash(reverse, reverseAfterLearned);
}

/// The deck whose settings [deck] uses: itself or its nearest parent with its
/// own settings. '' when none has any (the defaults apply).
String deckSettingsSource(String deck, Map<String, DeckSettings> all) {
  if (deck.isEmpty) return '';
  for (final d in deckLineage(deck).reversed) {
    if (all.containsKey(d)) return d;
  }
  return '';
}

/// The settings that apply to cards in [deck].
DeckSettings deckSettingsFor(String deck, Map<String, DeckSettings> all) =>
    all[deckSettingsSource(deck, all)] ?? DeckSettings.defaults;
