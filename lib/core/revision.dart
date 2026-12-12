import 'exams.dart';

// "Revise today": for each exam in the next 21 days, the notes to go over today.
// The notes are the ones in the exam's folder (the folder linked to its deck,
// or named like the exam). Notes studied least recently come first, then those
// with weak cards (keyword cards with lapses, low ease or "again" last time) and
// open flags. The picks spread the notes over the days before the review days,
// so each comes up before the exam. They are worked out from what was done
// before today, so the list stays the same all day; notes studied today are ticked.
//
// Keep in step with <revision-core> in web/index.html (test/revision_test.dart).

/// Days before an exam its revision list shows.
const revisionWindow = 21;

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// The deck a notes folder stands for (same rule as AppState.deckOfFolder).
String deckForFolder(String folder, Map<String, String> folderDecks, List<String> decks) {
  final own = folderDecks[folder];
  if (own != null && own.isNotEmpty) return own;
  final name = _norm(folder.split('/').last);
  for (final d in decks) {
    if (_norm(d.split('::').last) == name) return d;
  }
  return '';
}

/// Whether a note in [folder] is revision for the exam ([deck], [name]).
bool folderIsFor(String folder, String deck, String name, Map<String, String> folderDecks, List<String> decks) {
  var f = folder;
  while (f.isNotEmpty) {
    if (deck.isNotEmpty && deckForFolder(f, folderDecks, decks) == deck) return true;
    if (_norm(f.split('/').last) == _norm(name)) return true;
    final i = f.lastIndexOf('/');
    f = i < 0 ? '' : f.substring(0, i);
  }
  return false;
}

class RevisionPick {
  const RevisionPick(this.noteId, this.title, this.reason, this.done);
  final String noteId, title, reason;
  /// Studied today (a timer session started from the note).
  final bool done;
}

class RevisionPlan {
  const RevisionPlan(this.examId, this.examName, this.daysLeft, this.notes, this.untouched, this.picks);
  final String examId, examName;
  final int daysLeft;
  /// Notes for the exam, and how many were never studied.
  final int notes, untouched;
  final List<RevisionPick> picks;
}

int _days(String a, String b) =>
    DateTime.parse('${b}T00:00:00Z').difference(DateTime.parse('${a}T00:00:00Z')).inDays;

String _addDays(String k, int n) {
  final d = DateTime.parse('${k}T00:00:00Z').add(Duration(days: n));
  return d.toIso8601String().substring(0, 10);
}

/// Inputs are plain maps, as stored (so the phone's copy can match it exactly):
/// exam {id,name,date,deck}; notes {id,title,folder}; sessions {note,start,minutes};
/// cards {id,lapses,easeFactor,reviewHistory,suspended}; keywords {id,noteId}; flags {note}.
RevisionPlan? revisionPlan({
  required Map<String, dynamic> exam,
  required List<Map<String, dynamic>> notes,
  required Map<String, String> folderDecks,
  required List<String> decks,
  required List<Map<String, dynamic>> sessions,
  required List<Map<String, dynamic>> cards,
  required List<Map<String, dynamic>> keywords,
  required List<Map<String, dynamic>> flags,
  required String today,
}) {
  final date = exam['date'] as String;
  final daysLeft = _days(today, date);
  if (daysLeft < 0 || daysLeft > revisionWindow) return null;
  final deck = (exam['deck'] as String?) ?? '';
  final name = (exam['name'] as String?) ?? '';
  final mine = [
    for (final n in notes)
      if (folderIsFor((n['folder'] as String?) ?? '', deck, name, folderDecks, decks)) n,
  ];
  if (mine.isEmpty) return RevisionPlan(exam['id'] as String, name, daysLeft, 0, 0, const []);

  final from14 = _addDays(today, -14);
  final last = <String, String>{}, min14 = <String, int>{}, doneToday = <String>{};
  for (final s in sessions) {
    final id = s['note'] as String?;
    if (id == null) continue;
    final day = (s['start'] as String).substring(0, 10);
    if (day.compareTo(today) >= 0) {
      if (day == today) doneToday.add(id);
      continue;
    }
    if (last[id] == null || day.compareTo(last[id]!) > 0) last[id] = day;
    if (day.compareTo(from14) >= 0) min14[id] = (min14[id] ?? 0) + (s['minutes'] as num).toInt();
  }
  final cardById = {for (final c in cards) c['id'] as String: c};
  final weak = <String, int>{};
  for (final k in keywords) {
    final note = k['noteId'] as String?;
    final c = cardById['kw_${k['id']}'];
    if (note == null || c == null || c['suspended'] == true) continue;
    final hist = (c['reviewHistory'] as List?) ?? const [];
    final again = hist.isNotEmpty && ((hist.last as Map)['r'] as num?) == 1;
    if (((c['lapses'] as num?) ?? 0) >= 2 || ((c['easeFactor'] as num?) ?? 2.5) < 2.2 || again) {
      weak[note] = (weak[note] ?? 0) + 1;
    }
  }
  final flagCount = <String, int>{};
  for (final f in flags) {
    final n = f['note'] as String?;
    if (n != null) flagCount[n] = (flagCount[n] ?? 0) + 1;
  }

  double score(String id) {
    final l = last[id];
    final age = l == null ? 60 : (_days(l, today) > 30 ? 30 : _days(l, today)) * 2;
    final m = min14[id] ?? 0;
    return age + (weak[id] ?? 0) * 6 + (flagCount[id] ?? 0) * 3 - (m > 300 ? 300 : m) / 15;
  }

  final ranked = [...mine]..sort((a, b) {
      final c = score(b['id'] as String).compareTo(score(a['id'] as String));
      return c != 0 ? c : (a['title'] as String).toLowerCase().compareTo((b['title'] as String).toLowerCase());
    });
  final learnDays = daysLeft - examReviewDays;
  final per = learnDays <= 0 ? 4 : (mine.length / learnDays).ceil().clamp(1, 4);
  String reason(String id) {
    final l = last[id];
    final parts = [
      l == null ? 'not studied yet' : (_days(l, today) == 1 ? 'studied yesterday' : 'studied ${_days(l, today)} days ago'),
      if ((weak[id] ?? 0) > 0) '${weak[id]} weak ${weak[id] == 1 ? 'card' : 'cards'}',
      if ((flagCount[id] ?? 0) > 0) '${flagCount[id]} ${flagCount[id] == 1 ? 'flag' : 'flags'}',
    ];
    return parts.join(' · ');
  }

  return RevisionPlan(
    exam['id'] as String,
    name,
    daysLeft,
    mine.length,
    mine.where((n) => last[n['id']] == null).length,
    [
      for (final n in ranked.take(per))
        RevisionPick(n['id'] as String, n['title'] as String, reason(n['id'] as String), doneToday.contains(n['id'])),
    ],
  );
}
