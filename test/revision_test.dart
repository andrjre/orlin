import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/revision.dart';

void main() {
  const today = '2026-12-11';
  final notes = [
    {'id': 'a', 'title': 'Processes', 'folder': 'University/Operating Systems'},
    {'id': 'b', 'title': 'Threads', 'folder': 'University/Operating Systems'},
    {'id': 'c', 'title': 'Scheduling', 'folder': 'University/Operating Systems/Week 3'},
    {'id': 'd', 'title': 'Memory', 'folder': 'University/Operating Systems'},
    {'id': 'e', 'title': 'Deadlock', 'folder': 'University/Operating Systems'},
    {'id': 'f', 'title': 'Limits', 'folder': 'Mathematics'},
  ];
  final sessions = [
    {'note': 'a', 'start': '2026-12-10T18:00:00.000Z', 'minutes': 40},
    {'note': 'b', 'start': '2026-12-01T18:00:00.000Z', 'minutes': 25},
    {'note': 'd', 'start': '2026-11-20T18:00:00.000Z', 'minutes': 60},
    {'note': 'd', 'start': '2026-12-11T09:00:00.000Z', 'minutes': 30}, // today: ticked, not counted
    {'note': 'f', 'start': '2026-12-01T18:00:00.000Z', 'minutes': 25},
  ];
  final cards = [
    {'id': 'kw_k1', 'lapses': 3, 'easeFactor': 2.5, 'reviewHistory': []},
    {'id': 'kw_k2', 'lapses': 0, 'easeFactor': 2.5, 'reviewHistory': [{'d': '2026-12-09', 'r': 1}]},
    {'id': 'kw_k3', 'lapses': 0, 'easeFactor': 2.6, 'reviewHistory': [{'d': '2026-12-09', 'r': 3}]},
    {'id': 'kw_k4', 'lapses': 5, 'easeFactor': 1.3, 'suspended': true},
  ];
  final keywords = [
    {'id': 'k1', 'noteId': 'a'}, {'id': 'k2', 'noteId': 'a'}, {'id': 'k3', 'noteId': 'b'}, {'id': 'k4', 'noteId': 'b'},
  ];
  final flags = [{'note': 'b'}, {'note': 'b'}, {'note': 'e'}];
  final exams = [
    {'id': 'x1', 'name': 'OS final', 'date': '2026-12-20', 'deck': 'Operating Systems'},
    {'id': 'x2', 'name': 'Mathematics', 'date': '2026-12-12'},
    {'id': 'x3', 'name': 'Later', 'date': '2027-03-01'},
  ];
  Map<String, dynamic> args(Map<String, dynamic> exam) => {
        'exam': exam, 'notes': notes, 'folderDecks': <String, String>{}, 'decks': ['Operating Systems', 'Mathematics'],
        'sessions': sessions, 'cards': cards, 'keywords': keywords, 'flags': flags, 'today': today,
      };
  RevisionPlan? plan(Map<String, dynamic> exam) {
    final a = args(exam);
    return revisionPlan(
      exam: exam, notes: notes, folderDecks: const {}, decks: a['decks'] as List<String>, sessions: sessions,
      cards: cards, keywords: keywords, flags: flags, today: today);
  }

  test('picks the notes studied least recently, with weak cards and flags', () {
    final p = plan(exams[0])!;
    expect((p.daysLeft, p.notes, p.untouched), (9, 5, 2));
    // 5 notes over 6 learning days: 1 a day. Untouched c and e score 60; e has a flag.
    expect([for (final x in p.picks) x.title], ['Deadlock']);
    expect(p.picks.first.reason, 'not studied yet · 1 flag');
    expect(plan(exams[2]), isNull); // more than 21 days away
    // In the review days (1 day left): up to 4, by folder name when there's no deck.
    final m = plan(exams[1])!;
    expect([for (final x in m.picks) x.title], ['Limits']);
    expect(m.picks.first.reason, 'studied 10 days ago');
  });

  test('the phone picks the same notes', () async {
    final node = ['/opt/homebrew/bin/node', '/usr/local/bin/node'].where((p) => File(p).existsSync()).firstOrNull;
    if (node == null) return markTestSkipped('node not installed');
    final tmp = Directory.systemTemp.createTempSync('rev_core');
    addTearDown(() => tmp.deleteSync(recursive: true));
    // A bigger daily share too: a tighter exam date.
    final all = [...exams, {'id': 'x4', 'name': 'OS resit', 'date': '2026-12-15', 'deck': 'Operating Systems'}];
    final f = File('${tmp.path}/f.json')..writeAsStringSync(jsonEncode({'calls': [for (final e in all) [args(e)]]}));
    final r = await Process.run(node, ['tool/web_core.mjs', 'revision-core', 'revisionPlan', f.path]);
    expect(r.exitCode, 0, reason: r.stderr as String);
    final js = jsonDecode(r.stdout as String) as List;
    for (var i = 0; i < all.length; i++) {
      final d = plan(all[i]);
      final j = js[i] as Map?;
      if (d == null) { expect(j, isNull); continue; }
      expect((j!['daysLeft'], j['notes'], j['untouched']), (d.daysLeft, d.notes, d.untouched), reason: all[i]['name'] as String);
      expect([for (final p in j['picks'] as List) [p['noteId'], p['reason'], p['done']]],
          [for (final p in d.picks) [p.noteId, p.reason, p.done]], reason: all[i]['name'] as String);
    }
    expect(plan(all[3])!.picks.length, greaterThan(1));
  });
}
