// AppState against a throwaway data folder: habits, undo, flags, exams, and
// phone patches arriving in data/inbox. Nothing here touches ~/Documents.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/exams.dart';
import 'package:orlin/core/flags.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/models.dart';
import 'package:orlin/core/store.dart';

late Directory tmp;

Future<AppState> start({List<Map<String, dynamic>>? habits, List<Map<String, dynamic>>? cards}) async {
  final data = Directory('${tmp.path}/data')..createSync(recursive: true);
  File('${data.path}/habits.json').writeAsStringSync(jsonEncode(habits ??
      [
        {'name': 'Study', 'unit': 'min', 'goal': 120, 'entries': {}},
        {'name': 'Journal', 'entries': {}},
      ]));
  if (cards != null) File('${data.path}/flashcards.json').writeAsStringSync(jsonEncode(cards));
  final s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
  await s.init();
  return s;
}

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('orlin_test'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('ticking a part-done minutes habit and unticking keeps the minutes', () async {
    final s = await start();
    final study = s.habits['Study']!;
    final day = s.todayKey;
    await s.setOn(study, 49, day);
    await s.toggleOn(study, day);
    expect(study.entries[day]!.value, 120);
    await s.toggleOn(study, day);
    expect(study.entries[day]!.value, 49);
    // A check habit still just ticks and clears.
    final j = s.habits['Journal']!;
    await s.toggleOn(j, day);
    expect(j.entries[day]!.value, 1);
    await s.toggleOn(j, day);
    expect(j.entries[day], isNull);
    s.dispose();
  });

  test('a deleted note comes back with undo, with its flags', () async {
    final s = await start();
    final n = await s.createNote();
    n.title = 'Kept';
    n.body = 'line one\nline two';
    await s.saveNote(n);
    await s.addNoteFlag(n.id, 0.5, 20, type: FlagType.why, line: 1, anchor: 'line two');
    await Future<void>.delayed(const Duration(milliseconds: 450)); // a separate undo step
    await s.deleteNote(n);
    expect(s.notes.any((x) => x.id == n.id), isFalse);
    expect(s.flagsOn(n.id), isEmpty);
    expect(await s.undo(), 'Delete note');
    expect(s.notes.firstWhere((x) => x.id == n.id).title, 'Kept');
    expect(File('${tmp.path}/data/notes/${n.id}.md').existsSync(), isTrue);
    expect(s.flagsOn(n.id).single.type, FlagType.why);
    s.dispose();
  });

  test('flags: add, change, remove and undo each step', () async {
    final s = await start();
    final f = await s.addNoteFlag('n1', 0.2, 40);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await s.updateNoteFlag(f, type: FlagType.key, comment: 'exam');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await s.removeNoteFlag(f);
    expect(s.noteFlags, isEmpty);
    await s.undo();
    expect(s.noteFlags.single.type, FlagType.key);
    await s.undo();
    expect(s.noteFlags.single.type, FlagType.general);
    await s.undo();
    expect(s.noteFlags, isEmpty);
    // Saved to its own file.
    final saved = jsonDecode(File('${tmp.path}/data/note_flags.json').readAsStringSync()) as List;
    expect(saved, isEmpty);
    s.dispose();
  });

  test('an exam puts a deadline on the calendar and plans its deck', () async {
    final cards = [
      for (var i = 0; i < 20; i++)
        {'id': 'c$i', 'front': 'q$i', 'back': 'a$i', 'deck': 'OS', 'source': 'manual',
          'created': '2026-12-01T00:00:00Z', 'interval': 0, 'easeFactor': 2.5, 'lapses': 0, 'reviews': 0},
    ];
    final s = await start(cards: cards);
    final date = ymd(s.today.add(const Duration(days: 13)));
    final e = Exam(id: 'e1', name: 'OS', date: date, deck: 'OS');
    await s.saveExam(e);
    expect(s.localEvents.any((x) => x.id == 'ex_e1' && x.isDeadline), isTrue);
    final p = s.planFor(e);
    expect((p.daysLeft, p.cards, p.newLeft, p.newPerDay, p.behind), (13, 20, 20, 2, false));
    await s.deleteExam(e);
    expect(s.localEvents.any((x) => x.id == 'ex_e1'), isFalse);
    s.dispose();
  });

  test('phone patches in data/inbox merge with changes made here', () async {
    final s = await start();
    final day = s.todayKey;
    await s.toggleOn(s.habits['Journal']!, day); // made on the Mac
    final inbox = Directory('${tmp.path}/data/inbox')..createSync(recursive: true);
    File('${inbox.path}/1-1-1.json').writeAsStringSync(jsonEncode({
      'file': 'habits.json',
      'ops': [
        [
          [['@', 'name', 'Study'], 'entries', day],
          {'v': 30}
        ]
      ],
    }));
    s.dispose();
    final s2 = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
    await s2.init();
    expect(s2.habits['Study']!.entries[day]!.value, 30);
    expect(s2.habits['Journal']!.entries[day]!.value, 1);
    expect(inbox.listSync().whereType<File>().where((f) => f.path.endsWith('.json')), isEmpty);
    // The same patch again is ignored (already applied).
    File('${inbox.path}/1-1-1.json').writeAsStringSync(jsonEncode({
      'file': 'habits.json',
      'ops': [
        [
          [['@', 'name', 'Study'], 'entries', day],
          {'v': 5}
        ]
      ],
    }));
    s2.dispose();
    final s3 = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
    await s3.init();
    expect(s3.habits['Study']!.entries[day]!.value, 30);
    s3.dispose();
  });

  test('keyword words can be unlinked in one note only', () async {
    final s = await start();
    final a = await s.createNote(), b = await s.createNote();
    await s.setKeywordLinked(a, 'Kernel', false);
    expect(s.unlinkedWords(a), {'kernel'});
    expect(s.unlinkedWords(b), isEmpty);
    await s.setKeywordLinked(a, 'kernel', true);
    expect(s.unlinkedWords(a), isEmpty);
    s.dispose();
  });
}
