// AppState against a throwaway data folder: habits, undo, flags, exams, and
// phone patches arriving in data/inbox. Nothing here touches ~/Documents.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/calendar.dart';
import 'package:orlin/core/exams.dart';
import 'package:orlin/core/flags.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/local_event.dart';
import 'package:orlin/core/models.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/core/tasks.dart';
import 'package:orlin/core/tracker.dart';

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

  test('undo only undoes changes made on the page you are on', () async {
    final s = await start();
    s.page = 0; // Today
    await s.addTask('Post an item');
    await Future.delayed(const Duration(milliseconds: 450));
    final t = s.tasks.firstWhere((t) => t.title == 'Post an item');
    await s.toggleTask(t);
    expect(s.tasks.firstWhere((t) => t.title == 'Post an item').done, isTrue);
    // Cmd+Z on Cards: nothing from Cards, so the tick stays.
    expect(await s.undo(page: 5), isNull);
    expect(s.tasks.firstWhere((t) => t.title == 'Post an item').done, isTrue);
    // Back on Today it undoes the tick.
    expect(await s.undo(page: 0), isNotNull);
    expect(s.tasks.firstWhere((t) => t.title == 'Post an item').done, isFalse);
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

  test('a study session counts on the day it started, on the card and the habit', () async {
    final s = await start();
    // Started yesterday at 11:39 (paused overnight, saved today, like 12 -> 13 Dec).
    final y = DateTime.now().subtract(const Duration(days: 1));
    final started = DateTime(y.year, y.month, y.day, 11, 39);
    await s.addStudySession(started, 16);
    final yKey = ymd(started);
    expect(s.habits['Study']!.entries[yKey]!.value, 16);
    expect(s.habits['Study']!.entries[s.todayKey], isNull);
    expect(s.timedMinutes('Study', yKey), 16);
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

  test('folders keep the order they are dragged into', () async {
    final s = await start();
    for (final f in ['A', 'B', 'C', 'B/x', 'B/y']) {
      await s.createFolder(f);
    }
    List<String> top() => (s.allFolderPaths.where((f) => !f.contains('/')).toList()..sort(s.compareFolders));
    expect(top(), ['A', 'B', 'C']);
    await s.placeFolder('C', 'A', after: false);
    expect(top(), ['C', 'A', 'B']);
    await s.placeFolder('A', 'B', after: true);
    expect(top(), ['C', 'B', 'A']);
    // From inside another folder: moved out, then placed.
    await s.placeFolder('B/y', 'C', after: true);
    expect(top(), ['C', 'y', 'B', 'A']);
    expect(s.allFolderPaths.contains('B/y'), isFalse);
    // Renaming keeps the place.
    await s.renameFolder('y', 'z');
    expect(top(), ['C', 'z', 'B', 'A']);
    s.dispose();
  });

  test('a phrase added to a keyword belongs to that keyword only', () async {
    final s = await start();
    final a = await s.addKeyword('process identifier'), b = await s.addKeyword('PID');
    await s.addKeywordAlias(a, 'process  identification');
    expect(a.aliases, ['process identification']);
    await s.addKeywordAlias(b, 'Process identification');
    expect(a.aliases, isEmpty);
    expect(b.aliases, ['Process identification']);
    await Future<void>.delayed(const Duration(milliseconds: 450)); // a separate undo step
    await s.removeKeywordAlias(b, 'Process identification');
    expect(b.aliases, isEmpty);
    expect(await s.undo(), 'Remove from keyword');
    expect(s.keywords.firstWhere((k) => k.word == 'PID').aliases, ['Process identification']);
    s.dispose();
  });

  test('a keyword added to another keyword is folded into it', () async {
    final s = await start();
    final pcb = await s.addKeyword('process control block');
    await s.setDefinition(pcb, 'Where the kernel keeps a process');
    final short = await s.addKeyword('PCB');
    await s.setDefinition(short, 'Process control block');
    await s.addKeywordAlias(short, 'P.C.B.');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await s.addKeywordAlias(pcb, 'PCB');
    expect(s.keywords.map((k) => k.word), ['process control block']);
    expect(pcb.aliases, ['PCB', 'P.C.B.']);
    expect(pcb.definition, 'Where the kernel keeps a process'); // its own definition stays
    expect(s.ankiCards.any((c) => c.id == 'kw_${short.id}'), isFalse);
    expect(s.keywordWithAlias('pcb')?.word, 'process control block');
    expect(await s.undo(), 'Add to keyword');
    expect(s.keywords.map((k) => k.word), containsAll(['process control block', 'PCB']));
    expect(s.ankiCards.any((c) => c.id == 'kw_${short.id}'), isTrue);
    s.dispose();
  });

  test('a folded keyword lends its definition when the other has none', () async {
    final s = await start();
    final full = await s.addKeyword('process identifier');
    final pid = await s.addKeyword('PID');
    await s.setDefinition(pid, 'Unique number for a process');
    await s.addKeywordAlias(full, 'pid');
    expect(full.definition, 'Unique number for a process');
    expect(s.ankiCards.where((c) => c.id == 'kw_${full.id}').single.back, 'Unique number for a process');
    s.dispose();
  });

  test('ticking a relist marks the item on the spreadsheet', () async {
    final s = await start();
    final row = TrackerRow.app(name: 'Navy Jacket', bought: 5, putUp: s.today.subtract(const Duration(days: 25)));
    await s.updateResellingEntry(row);
    final t = Task(id: 'r1', title: 'Relist Navy Jacket: 15% off (min £8.00)', created: s.todayKey);
    s.tasks.add(t);
    await s.toggleTask(t);
    expect(s.appEntries.single.relisted, {21: s.todayKey});
    await s.toggleTask(t);
    expect(s.appEntries.single.relisted, isEmpty);
    // Ticked on the phone: picked up when tasks change.
    t.doneOn = s.todayKey;
    await s.syncRelists();
    expect(s.appEntries.single.relisted[21], s.todayKey);
    // Kept in reselling.json.
    final saved = jsonDecode(File('${tmp.path}/data/reselling.json').readAsStringSync()) as List;
    expect((saved.single as Map)['relisted'], {'21': s.todayKey});
    expect(s.relistsDone().single.id, 'r1');
    s.dispose();
  });

  test('every deadline is a task with its own calendar entry', () async {
    final data = Directory('${tmp.path}/data')..createSync(recursive: true);
    final dl = DateTime(2026, 12, 20);
    // From before: a deadline on the calendar with no task, a task deadline with no entry, and an exam.
    File('${data.path}/events.json').writeAsStringSync(jsonEncode([
      LocalEvent(id: 'e1', title: 'DMS', start: dl, isDeadline: true).toJson(),
      LocalEvent(id: 'ex_1', title: 'Exam: OS', start: dl, isDeadline: true).toJson(),
    ]));
    File('${data.path}/tasks.json').writeAsStringSync(jsonEncode([
      {'id': 't1', 'title': 'Essay', 'created': '2026-12-01', 'deadline': dl.toIso8601String()},
    ]));
    final s = await start();
    final dms = s.tasks.singleWhere((t) => t.title == 'DMS');
    expect((dms.deadline, dms.deadlineEventId), (dl, 'e1'));
    final essay = s.tasks.singleWhere((t) => t.title == 'Essay');
    expect(s.localEvents.any((e) => e.id == essay.deadlineEventId && e.isDeadline), isTrue);
    expect(s.tasks.any((t) => t.title.contains('Exam')), isFalse);
    expect(s.deadlineTasks.map((t) => t.title), containsAll(['DMS', 'Essay']));

    // A new task with a deadline goes on the calendar.
    await s.addTask('Report', deadline: DateTime(2026, 12, 22));
    final report = s.tasks.singleWhere((t) => t.title == 'Report');
    final ev = s.localEvents.singleWhere((e) => e.id == report.deadlineEventId);
    expect((ev.title, ev.start, ev.isDeadline), ('Report', DateTime(2026, 12, 22), true));

    // Changed on the calendar: colour, name and date; the task follows, and the colour stays.
    await s.editDeadline(ev, title: 'Final report', start: DateTime(2026, 12, 23), color: 0xFF4FC3F7);
    expect((report.title, report.deadline), ('Final report', DateTime(2026, 12, 23)));
    await s.setTaskDeadline(report, DateTime(2026, 12, 24));
    expect(s.localEvents.singleWhere((e) => e.id == report.deadlineEventId).color, 0xFF4FC3F7);

    // Removing the deadline on the calendar keeps the task, without a deadline.
    await s.deleteLocalEvent(report.deadlineEventId!);
    expect((report.deadline, report.deadlineEventId), (null, null));
    expect(s.tasks.contains(report), isTrue);
    s.dispose();
  });

  test('decks keep the order they are arranged in', () async {
    final s = await start();
    for (final d in ['Polish', 'Operating Systems', 'Formal Reasoning']) {
      await s.createDeck(d);
    }
    expect(s.allDecks, ['Polish', 'Operating Systems', 'Formal Reasoning']); // as made, not A–Z
    await s.placeDeck('Formal Reasoning', 'Polish', after: false);
    expect(s.allDecks, ['Formal Reasoning', 'Polish', 'Operating Systems']);
    await s.moveDeckBy('Formal Reasoning', 1);
    expect(s.allDecks, ['Polish', 'Formal Reasoning', 'Operating Systems']);
    await s.renameDeck('Formal Reasoning', 'FR');
    expect(s.allDecks, ['Polish', 'FR', 'Operating Systems']);
    await s.deleteDeck('Polish');
    expect(s.allDecks, ['FR', 'Operating Systems']);
    s.dispose();
  });

  test('folders move up and down one place', () async {
    final s = await start();
    for (final f in ['A', 'B', 'C']) {
      await s.createFolder(f);
    }
    List<String> top() => (s.allFolderPaths.toList()..sort(s.compareFolders));
    await s.moveFolderBy('C', -1);
    expect(top(), ['A', 'C', 'B']);
    await s.moveFolderBy('A', 1);
    expect(top(), ['C', 'A', 'B']);
    await s.moveFolderBy('C', -1); // already first
    expect(top(), ['C', 'A', 'B']);
    s.dispose();
  });

  test('a task added to an event is planned for it, not due by it', () async {
    final data = Directory('${tmp.path}/data')..createSync(recursive: true);
    final now = DateTime.now();
    final tomorrow9 = DateTime(now.year, now.month, now.day + 1, 9);
    // Made before: "due by" the library tomorrow.
    File('${data.path}/tasks.json').writeAsStringSync(jsonEncode([
      {'id': 't1', 'title': 'OS Lecture 5', 'created': '2026-12-01', 'event': 'lib1',
        'eventTitle': 'Library', 'eventStart': tomorrow9.toIso8601String(), 'deadline': tomorrow9.toIso8601String()},
    ]));
    final s = await start();
    final old = s.tasks.single;
    expect(old.deadline, isNull); // no longer a deadline
    expect(s.deadlineTasks, isEmpty);
    expect(s.todayTasks, isEmpty); // waits for tomorrow
    expect(s.plannedTasks.single.id, 't1');

    final lib = CalendarEvent(uid: 'lib2', title: 'Library', start: tomorrow9,
        end: tomorrow9.add(const Duration(hours: 8)), calendarId: 'local', calendarName: '');
    final t = await s.addTaskForEvent(lib, 'OS Lecture 6');
    expect(t!.deadline, isNull);
    expect(s.plannedTasks.map((x) => x.title), ['OS Lecture 5', 'OS Lecture 6']);
    expect(s.todayTasks, isEmpty);

    // An event today: the task shows in today's list.
    final today9 = DateTime(now.year, now.month, now.day, 9);
    await s.addTaskForEvent(CalendarEvent(uid: 'lib3', title: 'Library', start: today9, calendarId: 'local', calendarName: ''), 'Today one');
    expect(s.todayTasks.map((x) => x.title), ['Today one']);
    s.dispose();
  });

  test('a task on every occurrence of a repeating event, skipped with it', () async {
    final s = await start();
    final now = DateTime.now();
    final weigh = LocalEvent(id: 'w', title: 'Weigh In', start: DateTime(now.year, now.month, now.day - 3, 21),
        repeat: Repeat.daily);
    await s.createLocalEvent(weigh);
    final todayUid = 'w@${s.todayKey}';
    List<Task> weighs() => s.tasks.where((t) => t.title == 'Weigh').toList();
    await s.setRepeatTask(weigh, 'Weigh', true);
    expect(weighs().single.eventUid, todayUid);
    expect(s.todayTasks.map((t) => t.title), contains('Weigh'));
    // Skipping today's weigh-in skips its task too.
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await s.skipOccurrence(todayUid);
    expect(weighs(), isEmpty);
    expect(await s.undo(), 'Skip event');
    expect(weighs().single.eventUid, todayUid);
    // Ticked stays ticked; stopping the repeat keeps today's.
    await s.toggleTask(weighs().single);
    await s.setRepeatTask(s.localEvents.firstWhere((e) => e.id == 'w'), 'Weigh', false);
    expect(weighs().single.done, isTrue);
    s.dispose();
  });

  test('saved sessions can be corrected, added and deleted; the habit follows and undo restores both', () async {
    final s = await start();
    final day = s.todayKey;
    final d = parseYmd(day);
    final at = DateTime(d.year, d.month, d.day, 10);
    final h = s.habits['Study']!;

    await s.logStudySession('Study', start: at, minutes: 87);
    expect(h.entries[day]!.value, 87);
    final x = s.studySessions.single;
    expect(x.habit, isNull);

    await Future<void>.delayed(const Duration(milliseconds: 450)); // its own undo step
    await s.editStudySession(x, start: at, minutes: 60);
    expect(s.studySessions.single.minutes, 60);
    expect(h.entries[day]!.value, 60);

    // Typed-in minutes on the habit stay: only the difference moves.
    h.entries[day] = const HabitEntry(75);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await s.deleteStudySession(s.studySessions.single);
    expect(s.studySessions, isEmpty);
    expect(h.entries[day]!.value, 15);

    expect(await s.undo(), 'Delete session');
    expect(s.studySessions.single.minutes, 60);
    expect(h.entries[day]!.value, 75);
    expect(await s.undo(), 'Edit session');
    expect(s.studySessions.single.minutes, 87);
    expect(h.entries[day]!.value, 87);
    s.dispose();
  });
}

