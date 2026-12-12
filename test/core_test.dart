import 'package:orlin/core/natural_sort.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/calories.dart';
import 'dart:convert';
import 'package:orlin/core/exams.dart';
import 'package:orlin/core/patch.dart';
import 'package:orlin/core/flags.dart';
import 'package:orlin/core/gym.dart';
import 'package:orlin/core/habit_import.dart';
import 'package:orlin/core/habit_stats.dart';
import 'package:orlin/core/models.dart';
import 'package:orlin/core/local_event.dart';
import 'package:orlin/core/notes.dart';
import 'package:orlin/core/rota.dart';
import 'package:orlin/core/tasks.dart';
import 'package:orlin/core/tracker.dart';

List<String> days(LocalEvent e, DateTime a, DateTime b) =>
    e.occurrences(a, b).map((x) => x.uid.split('@')[1]).toList();

void main() {
  group('repeating events', () {
    test('weekly keeps time and length', () {
      final e = LocalEvent(id: '1', title: 'w', start: DateTime(2026, 11, 25, 8),
          end: DateTime(2026, 11, 25, 8, 15), repeat: Repeat.weekly);
      final o = e.occurrences(DateTime(2026, 11, 20), DateTime(2026, 12, 10));
      expect(o.map((x) => x.uid), ['1@2026-11-25', '1@2026-12-02', '1@2026-12-09']);
      expect(o[1].start, DateTime(2026, 12, 2, 8));
      expect(o[1].end, DateTime(2026, 12, 2, 8, 15));
    });

    test('monthly on the 31st falls back to the last day', () {
      final e = LocalEvent(id: '2', title: 'm', start: DateTime(2026, 1, 31), repeat: Repeat.monthly);
      expect(days(e, DateTime(2026, 1, 1), DateTime(2026, 4, 30)),
          ['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30']);
    });

    test('weekdays skip the weekend', () {
      final e = LocalEvent(id: '3', title: 'x', start: DateTime(2026, 11, 26), repeat: Repeat.weekdays);
      expect(days(e, DateTime(2026, 11, 25), DateTime(2026, 12, 2)),
          ['2026-11-26', '2026-11-27', '2026-11-30', '2026-12-01', '2026-12-02']);
    });

    test('custom every 2 weeks on Mon and Thu', () {
      final e = LocalEvent(id: '4', title: 'c', start: DateTime(2026, 11, 25), repeat: Repeat.custom,
          every: 2, unit: RepeatUnit.week, weekdays: {DateTime.monday, DateTime.thursday});
      expect(days(e, DateTime(2026, 11, 20), DateTime(2026, 12, 20)),
          ['2026-11-26', '2026-12-07', '2026-12-10']);
      expect(e.rule.describe(e.start), 'Every 2 weeks on Mon, Thu');
    });

    test('custom every 3 days ignores the clock change', () {
      final e = LocalEvent(id: '5', title: 'd', start: DateTime(2026, 11, 25), repeat: Repeat.custom,
          every: 3, unit: RepeatUnit.day);
      expect(days(e, DateTime(2027, 3, 20), DateTime(2027, 4, 2)),
          ['2027-03-22', '2027-03-25', '2027-03-28', '2027-03-31']);
    });

    test('skipped and done days survive a save', () {
      final e = LocalEvent(id: '6', title: 's', start: DateTime(2026, 11, 25), repeat: Repeat.daily)
        ..skipDates.add('2026-11-26')
        ..doneDates.add('2026-11-25');
      final back = LocalEvent.fromJson(e.toJson());
      expect(days(back, DateTime(2026, 11, 25), DateTime(2026, 11, 27)), ['2026-11-25', '2026-11-27']);
      expect(back.doneDates, {'2026-11-25'});
    });

    test('events saved before repeats existed still load', () {
      final e = LocalEvent.fromJson({'id': 'a', 'title': 't', 'start': '2026-11-25T09:00:00.000'});
      expect(e.repeat, Repeat.none);
      expect(e.occurrences(DateTime(2026, 1, 1), DateTime(2027, 1, 1)).length, 1);
    });
  });

  group('rota', () {
    test('JSON round trip keeps every field', () {
      final back = [for (final s in defaultRota) RotaSession.fromJson(s.toJson())];
      expect([for (final s in back) s.toJson()], [for (final s in defaultRota) s.toJson()]);
    });

    test('day index skips Sundays and wraps by cycle length', () {
      final start = DateTime.utc(2026, 11, 25); // Wednesday, Day 1
      expect(rotaIndex(start, DateTime.utc(2026, 11, 25), 4), 0);
      expect(rotaIndex(start, DateTime.utc(2026, 11, 29), 4), null); // Sunday
      expect(rotaIndex(start, DateTime.utc(2026, 11, 30), 4), 0); // 4 training days on
      expect(rotaIndex(start, DateTime.utc(2026, 12, 1), 4), 1);
    });

    test('old log names count as history for the plan names', () {
      final hist = [
        GymSession(id: 'g1', date: '2026-11-20', exercises: [
          ExerciseLog(name: 'Bicep curl', weight: 25, unit: 'lbs', sets: 3, reps: 10),
        ]),
      ];
      const day = RotaSession('t', true, [RotaBlock('Arms', [RotaExercise('Dumbbell bicep curl')])]);
      final item = rotaItems(day, hist).single;
      expect(item.last?.name, 'Bicep curl');
      // 3 x 10 is inside 8-12 but not the top, so the weight holds until 3 x 12.
      expect(item.target, 25);
      expect(item.progressed, isFalse);
      final hit = rotaItems(day, [
        GymSession(id: 'g2', date: '2026-11-22', exercises: [
          ExerciseLog(name: 'Dumbbell bicep curl', weight: 25, unit: 'lbs', sets: 3, reps: 12),
        ]),
      ]).single;
      expect(hit.target, 30);
      expect(hit.progressed, isTrue);
    });
  });

  test('each gym workout carries its home version', () {
    expect(defaultRota.map((s) => s.title), ['Upper A', 'Lower A', 'Upper B', 'Lower B']);
    // Each home version is that workout done at home: same name, same muscle groups.
    for (final s in defaultRota) {
      expect(s.home?.title, s.title);
      expect(s.home!.blocks.map((b) => b.muscle), s.blocks.map((b) => b.muscle));
    }
    final back = RotaSession.fromJson(defaultRota.first.toJson());
    expect(back.home?.title, 'Upper A');
    expect(back.home?.exercises.length, defaultRota.first.home!.exercises.length);
  });

  group('reselling rows', () {
    test('rows with the same name keep separate ids', () {
      final a = TrackerRow.app(name: 'True Religion Black Zip-up');
      final b = TrackerRow.app(name: 'True Religion Black Zip-up');
      expect(a.id, isNot(b.id));
      expect(TrackerRow.fromJson(a.toJson()).id, a.id);
      expect(a.copyWith(status: 'Shipped').id, a.id);
    });
  });

  test('barcode forms tried for a lookup', () {
    expect(barcodeCandidates('05029266000055'), ['05029266000055', '5029266000055']);
    expect(barcodeCandidates(' 5029266000055 '), ['5029266000055']);
    expect(barcodeCandidates('012345678905'), ['012345678905', '0012345678905']);
    expect(barcodeCandidates('abc'), isEmpty);
  });

  test('pasted PDF text is joined back into paragraphs', () {
    const pdf = 'Read and try to understand how the current software is working, and add code\n'
        'comments. You may wish to begin to convert the comments to javadocs. Use any UML\n'
        'diagram of your choice to visualize and communicate how the code currently works.\n'
        'Think about what code smells you can see in the software, what refactoring techniques\n'
        'you think might be suitable.\n'
        '\n'
        'You may want to consider possible changes relating (but not limited) to:\n'
        'o Eliminate code smells using the refactoring techniques. The following code\n'
        'smells may exist in the code base:\n'
        'o long method(s), magic numbers, large/god class, dead code,\n'
        'complicated switch statement to list a few';
    final out = unwrapPasted(pdf).split('\n');
    expect(out[0], startsWith('Read and try'));
    expect(out[0], endsWith('you think might be suitable.'));
    expect(out[1], '');
    expect(out[2], endsWith('relating (but not limited) to:'));
    expect(out[3], '- Eliminate code smells using the refactoring techniques. The following code smells may exist in the code base:');
    expect(out[4], '- long method(s), magic numbers, large/god class, dead code, complicated switch statement to list a few');
    expect(out.length, 5);
  });

  test('normal pastes are left alone', () {
    expect(unwrapPasted('one line'), 'one line');
    const list = '- milk\n- eggs\n- bread';
    expect(unwrapPasted(list), list);
    const shortLines = 'Hello\nThis is fine.\nAnother line.';
    expect(unwrapPasted(shortLines), shortLines);
  });

  test('a task keeps its event link through save and load', () {
    final t = Task(id: 't1', title: 'Revise trees', created: '2026-12-01',
        eventUid: 'abc@google.com', eventTitle: 'Algorithms exam', eventStart: DateTime.utc(2026, 12, 9, 9));
    final back = Task.fromJson(t.toJson());
    expect(back.eventUid, 'abc@google.com');
    expect(back.eventTitle, 'Algorithms exam');
    expect(back.eventStart, DateTime.utc(2026, 12, 9, 9));
    expect(Task.fromJson({'id': 'x', 'title': 'y', 'created': '2026-12-01'}).eventUid, isNull);
  });

  test('changing a habit goal keeps old days judged by the old goal', () {
    final h = Habit(name: 'Read', goal: 5);
    h.entries['2026-11-25'] = const HabitEntry(10);
    h.entries['2026-11-26'] = const HabitEntry(4);
    h.changeGoal(from: '2026-12-02', unit: 'min', goal: 15);
    h.entries['2026-12-02'] = const HabitEntry(10);

    expect(h.unit, 'min');
    expect(h.kind, HabitKind.time);
    expect(h.asOf('2026-11-25').goal, 5);
    expect(h.asOf('2026-11-25').unit, '');
    expect(identical(h.asOf('2026-12-02'), h), isTrue);
    expect(goalHit(h.asOf('2026-11-25'), h.entries['2026-11-25']), isTrue); // 10 pages >= 5
    expect(goalHit(h.asOf('2026-11-26'), h.entries['2026-11-26']), isFalse); // 4 < 5
    expect(goalHit(h, h.entries['2026-12-02']), isFalse); // 10 min < 15
    expect(dayIntensityOn(h, '2026-11-25'), 1);
    // Entries are untouched.
    expect(h.entries['2026-11-25']!.value, 10);

    // A second change the same day replaces the first; reverting drops it.
    h.changeGoal(from: '2026-12-02', unit: 'min', goal: 20);
    expect(h.history.length, 1);
    h.changeGoal(from: '2026-12-02', unit: '', goal: 5);
    expect(h.history, isEmpty);
    h.changeGoal(from: '2026-12-02', unit: 'min', goal: 15);

    // Survives save/load.
    final back = Habit.fromJson(h.toJson());
    expect(back.history.single.until, '2026-12-02');
    expect(back.asOf('2026-11-01').goal, 5);
    expect(back.goal, 15);
    expect(Habit.fromJson(Habit(name: 'x').toJson()).history, isEmpty);
    expect(Habit(name: 'x').toJson().containsKey('history'), isFalse);

    // The Habit app's goal and unit don't undo the change.
    applyMeta(back, {'goal': 5, 'appUnit': 'count'});
    expect(back.goal, 15);
  });

  test('notes sort by number, not character by character', () {
    final t = ['21. File Systems 2', 'OS&C Overview', '3. Introduction 3', '1. Introduction 1', '2. Introduction 2'];
    t.sort(naturalCompare);
    expect(t, ['1. Introduction 1', '2. Introduction 2', '3. Introduction 3', '21. File Systems 2', 'OS&C Overview']);
  });

  test('flag types: unknown or missing is general', () {
    expect(FlagType.parse('why'), FlagType.why);
    expect(FlagType.parse('eg'), FlagType.eg);
    expect(FlagType.parse(null), FlagType.general);
    expect(FlagType.parse('nonsense'), FlagType.general);
  });

  test('placed flags round-trip; old fields missing load as general', () {
    final f = PlacedFlag(id: 'f1', noteId: 'n1', x: 0.25, y: 140, type: FlagType.vs, comment: 'which is which');
    final back = PlacedFlag.fromJson(f.toJson());
    expect((back.id, back.noteId, back.x, back.y, back.type, back.comment), ('f1', 'n1', 0.25, 140.0, FlagType.vs, 'which is which'));
    final bare = PlacedFlag.fromJson({'id': 'f2', 'note': 'n1', 'x': 2, 'y': -5});
    expect((bare.type, bare.comment, bare.x, bare.y), (FlagType.general, '', 1.0, 0.0));
  });

  test('old inline flags still parse', () {
    final fs = flagsIn('text ⚑<!--flag: why this?--> more');
    expect(fs.single.text, 'why this?');
  });

  test('flags follow their line when lines are added above or the line is edited', () {
    final f = PlacedFlag(id: 'a', noteId: 'n', x: 0.5, y: 0, line: 2, dy: 4, anchor: 'Basic file system');
    var lines = ['# Layers', '- Application', 'Basic file system', '- Disk'];
    expect(resolveFlagLine(f, lines), 2);
    lines = ['# Layers', 'new line', 'another', '- Application', 'Basic file system', '- Disk'];
    expect(resolveFlagLine(f, lines), 4);
    expect(reanchorFlags([f], lines), isTrue);
    expect(f.line, 4);
    lines = ['# Layers', 'new line', 'another', '- Application', 'Basic file system (BFS)', '- Disk'];
    expect(resolveFlagLine(f, lines), 4); // edited in place: same line
    reanchorFlags([f], lines);
    expect(f.anchor, 'Basic file system (BFS)');
    final old = PlacedFlag(id: 'b', noteId: 'n', x: 0.5, y: 120);
    expect(resolveFlagLine(old, lines), isNull);
    expect(PlacedFlag.fromJson(f.toJson()).line, 4);
  });

  test('a habit entry keeps the value from before a tick', () {
    const e = HabitEntry(60, '', [], 49);
    final back = HabitEntry.fromJson(e.toJson());
    expect(back.before, 49);
    expect(HabitEntry.fromJson({'v': 1}).before, isNull);
  });

  test('card templates put the cursor where the question goes on', () {
    final w = cardTemplate(FlagType.why);
    expect(w.text.substring(0, w.cursor), 'Why ');
    final v = cardTemplate(FlagType.vs);
    expect(v.text.substring(0, v.cursor), "What's the difference between ");
    final e = cardTemplate(FlagType.eg);
    expect(e.text.substring(e.cursor), '?');
    expect(cardTemplate(FlagType.key).text, '');
    expect(plainLine('- **Basic** <kw>file</kw> system'), 'Basic file system');
  });

  test('exam plan spreads new cards over the days before the review days', () {
    final p = examPlan(daysLeft: 13, cards: 40, newLeft: 30, due: 2);
    expect(p.newPerDay, 3); // 30 over 10 days
    expect(p.behind, isFalse);
    expect(examPlan(daysLeft: 2, cards: 10, newLeft: 4, due: 0).behind, isTrue);
    expect(examPlan(daysLeft: 6, cards: 200, newLeft: 90, due: 0).behind, isTrue); // 30 a day
    expect(examPlan(daysLeft: 1, cards: 10, newLeft: 0, due: 3).behind, isFalse);
    final e = Exam.fromJson(Exam(id: 'x', name: 'OS', date: '2027-01-12', deck: 'Operating Systems').toJson());
    expect((e.name, e.date, e.deck), ('OS', '2027-01-12', 'Operating Systems'));
  });

  test('phone patches merge into a Mac file that changed meanwhile', () {
    // Ops as sync/pi_server.py _diff writes them (phone: Study 30 -> 49 on the 3rd, Read ticked on the 4th).
    final habitOps = jsonDecode('[[[["@","name","Study"],"entries","2026-12-03","v"],49],'
        '[[["@","name","Read"],"entries","2026-12-04"],{"v":15}]]') as List;
    // The Mac meanwhile ticked Study on the 4th and changed Study's goal.
    final mac = jsonDecode('[{"name":"Study","goal":90,"entries":{"2026-12-03":{"v":30},"2026-12-04":{"v":20}}},'
        '{"name":"Read","entries":{}}]');
    final out = applyPatchOps(mac, habitOps) as List;
    final study = out.firstWhere((h) => h['name'] == 'Study') as Map;
    expect(study['goal'], 90);
    expect(study['entries']['2026-12-03']['v'], 49);
    expect(study['entries']['2026-12-04']['v'], 20);
    expect((out.firstWhere((h) => h['name'] == 'Read') as Map)['entries']['2026-12-04']['v'], 15);

    final taskOps = jsonDecode('[[[["@","id","a"],"title"],"A2"],[[["@","id","b"]]],[[["@","id","c"]],{"id":"c","title":"C"}]]') as List;
    final tasks = applyPatchOps(jsonDecode('[{"id":"a","title":"A"},{"id":"b","title":"B"},{"id":"m","title":"Mac only"}]'), taskOps) as List;
    expect(tasks.map((t) => '${t['id']}:${t['title']}').toList(), ['a:A2', 'm:Mac only', 'c:C']);
    // Deleting what is already gone, and a file the Mac doesn't have yet.
    expect(applyPatchOps(<dynamic>[], jsonDecode('[[[["@","id","zz"]]]]') as List), isEmpty);
    expect(applyPatchOps(null, jsonDecode('[[["x"],[1,2]]]') as List), {'x': [1, 2]});
  });

  test('phone patches add and remove single values in plain lists', () {
    final st = {'pinnedNotes': ['a', 'mac']};
    final out = applyPatchOps(st, jsonDecode('[[["pinnedNotes",["#","b"]],true],[["pinnedNotes",["#","a"]]]]') as List) as Map;
    expect(out['pinnedNotes'], ['mac', 'b']);
    final fresh = applyPatchOps(<String, dynamic>{}, jsonDecode('[[["tags",["#","x"]],true]]') as List) as Map;
    expect(fresh['tags'], ['x']);
  });

  test('weeklyRuns: goal changes stay in one run, a unit change splits, last week has the full goal', () {
    // Mon 30 Nov 2026 .. Tue 8 Dec 2026. Goal 90 min until 3 Dec, then 120, from 8 Dec 180.
    final h = Habit(name: 'Study', unit: 'min', goal: 180, history: [
      const GoalPeriod('2026-12-03', 'min', 90),
      const GoalPeriod('2026-12-08', 'min', 120),
    ]);
    h.entries['2026-12-01'] = const HabitEntry(60);
    h.entries['2026-12-07'] = const HabitEntry(30);
    final runs = weeklyRuns(h, DateTime.utc(2026, 11, 30), DateTime.utc(2026, 12, 8));
    expect(runs.length, 1);
    final w = runs.single.weeks;
    expect(w.map((e) => e.week), [DateTime.utc(2026, 11, 30), DateTime.utc(2026, 12, 7)]);
    expect(w[0].value, 60);
    expect(w[0].goal, 90 * 3 + 120 * 4);
    expect(w[1].value, 30);
    expect(w[1].goal, 120 + 180 * 6);

    final u = Habit(name: 'Read', unit: 'pages', goal: 10,
        history: [const GoalPeriod('2026-12-03', 'min', 20)]);
    final split = weeklyRuns(u, DateTime.utc(2026, 11, 30), DateTime.utc(2026, 12, 8));
    expect(split.map((r) => r.unit), ['pages', 'min']);
    expect(split.last.to, DateTime.utc(2026, 12, 2));
  });
}

