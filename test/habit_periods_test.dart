import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/habit_stats.dart';
import 'package:orlin/core/models.dart';
import 'package:orlin/core/store.dart';

Habit weekly(int target, Map<String, double> days, {double goal = 1}) => Habit(
      name: 'Workout',
      goal: goal,
      period: HabitPeriod.week,
      target: target,
      entries: SplayTreeMapOf(days),
    );

// ignore: non_constant_identifier_names
SplayTreeMap<String, HabitEntry> SplayTreeMapOf(Map<String, double> m) =>
    SplayTreeMap.of({for (final e in m.entries) e.key: HabitEntry(e.value)});

String k(DateTime d) => ymd(d);

void main() {
  group('periodWindow', () {
    test('week runs Monday to the next Monday, local midnights', () {
      final w = periodWindow(DateTime(2026, 12, 10, 15, 30), HabitPeriod.week); // Thursday afternoon
      expect(w.start, DateTime(2026, 12, 7));
      expect(w.end, DateTime(2026, 12, 14));
      expect(w.start.hour, 0);
      expect(windowDays(w), [for (var d = 7; d <= 13; d++) '2026-12-${d.toString().padLeft(2, '0')}']);
    });

    test('Monday and Sunday belong to the same week', () {
      expect(periodWindow(DateTime(2026, 12, 7), HabitPeriod.week).start, DateTime(2026, 12, 7));
      expect(periodWindow(DateTime(2026, 12, 13, 23, 59), HabitPeriod.week).start, DateTime(2026, 12, 7));
      expect(periodWindow(DateTime(2026, 12, 14), HabitPeriod.week).start, DateTime(2026, 12, 14));
    });

    test('UTC-midnight days (how Orlin keys days) give the same window', () {
      final w = periodWindow(DateTime.utc(2026, 12, 13), HabitPeriod.week);
      expect(k(w.start), '2026-12-07');
      expect(k(w.end), '2026-12-14');
    });

    test('BST ends in the week of Sun 25 Oct 2026: still 7 days, midnight to midnight', () {
      final w = periodWindow(DateTime(2026, 10, 25, 12), HabitPeriod.week);
      expect(k(w.start), '2026-10-19');
      expect(k(w.end), '2026-10-26');
      expect(w.end.hour, 0);
      expect(windowDays(w).length, 7);
      expect(windowDays(w).last, '2026-10-25');
    });

    test('BST starts in the week of Sun 29 Mar 2026: still 7 days', () {
      final w = periodWindow(DateTime(2026, 3, 29, 1, 30), HabitPeriod.week);
      expect(k(w.start), '2026-03-23');
      expect(k(w.end), '2026-03-30');
      expect(w.start.hour, 0);
      expect(windowDays(w).length, 7);
    });

    test('a week spanning two months', () {
      final w = periodWindow(DateTime(2026, 12, 2), HabitPeriod.week);
      expect(windowDays(w), ['2026-11-30', '2026-12-01', '2026-12-02', '2026-12-03', '2026-12-04', '2026-12-05', '2026-12-06']);
    });

    test('a week spanning two years', () {
      final w = periodWindow(DateTime(2027, 1, 1), HabitPeriod.week);
      expect(k(w.start), '2026-12-28');
      expect(k(w.end), '2027-01-04');
      expect(windowDays(w).length, 7);
    });

    test('month ends: 31, 30, February and leap February, December into January', () {
      int len(int y, int m) => windowDays(periodWindow(DateTime(y, m, 15), HabitPeriod.month)).length;
      expect(len(2026, 1), 31);
      expect(len(2026, 4), 30);
      expect(len(2026, 2), 28);
      expect(len(2028, 2), 29);
      final dec = periodWindow(DateTime(2026, 12, 31, 23, 59), HabitPeriod.month);
      expect(dec.start, DateTime(2026, 12, 1));
      expect(dec.end, DateTime(2027, 1, 1));
      expect(windowDays(periodWindow(DateTime(2026, 10, 31), HabitPeriod.month)).length, 31); // BST ends in it
      expect(windowDays(periodWindow(DateTime(2026, 3, 1), HabitPeriod.month)).length, 31); // BST starts in it
    });

    test('day window is the day itself', () {
      final w = periodWindow(DateTime(2026, 10, 25, 18), HabitPeriod.day);
      expect(windowDays(w), ['2026-10-25']);
    });
  });

  group('period completion', () {
    test('distinct days with a tick, capped at the target', () {
      final h = weekly(3, {'2026-12-07': 1, '2026-12-08': 1, '2026-12-09': 1, '2026-12-10': 1});
      expect(periodProgress(h, DateTime(2026, 12, 13)), (done: 3, target: 3));
      expect(periodProgress(h, DateTime(2026, 12, 8)), (done: 2, target: 3)); // only days up to the date
    });

    test('a day counts once, however much is logged or however often it is listed', () {
      final h = weekly(3, {'2026-12-07': 4});
      expect(periodDone(h, ['2026-12-07', '2026-12-07', '2026-12-07']), 1);
      expect(periodProgress(h, DateTime(2026, 12, 13)).done, 1);
    });

    test('a habit with an amount counts days its daily goal was met', () {
      final posts = weekly(5, {'2026-12-07': 2, '2026-12-08': 3, '2026-12-09': 1}, goal: 2); // 2 a day, 5 days a week
      expect(periodProgress(posts, DateTime(2026, 12, 13)).done, 2);
      expect(periodLabel(posts, DateTime(2026, 12, 13)), '2 / 5 this week');
    });

    test('a habit with parts counts days with every part done', () {
      final h = Habit(name: 'Dental', goal: 3, parts: ['a', 'b', 'c'], period: HabitPeriod.week, target: 5,
          entries: SplayTreeMapOf({'2026-12-07': 3, '2026-12-08': 2, '2026-12-09': 3}));
      expect(periodProgress(h, DateTime(2026, 12, 13)).done, 2);
    });

    test('ticks in the neighbouring week or month are not counted', () {
      final h = weekly(3, {'2026-11-29': 1, '2026-11-30': 1, '2026-12-06': 1, '2026-12-07': 1});
      expect(periodProgress(h, DateTime(2026, 12, 6)).done, 2); // week 30 Nov – 6 Dec: not 29 Nov or 7 Dec
      final m = Habit(name: 'Clean', period: HabitPeriod.month, target: 8,
          entries: SplayTreeMapOf({'2026-11-30': 1, '2026-12-01': 1, '2026-12-31': 1, '2027-01-01': 1}));
      expect(periodProgress(m, DateTime(2026, 12, 31)), (done: 2, target: 8));
      expect(periodLabel(m, DateTime(2026, 12, 31)), '2 / 8 this month');
    });

    test('the DST week counts all seven days', () {
      final h = weekly(7, {for (var d = 19; d <= 25; d++) '2026-10-$d': 1});
      expect(periodProgress(h, DateTime(2026, 10, 25, 23)).done, 7);
    });

    test('label', () {
      final h = weekly(3, {'2026-12-07': 1, '2026-12-09': 1});
      expect(periodLabel(h, DateTime(2026, 12, 13)), '2 / 3 this week');
    });
  });

  test('the phone counts the same days (period-core in web/index.html)', () async {
    final node = ['/opt/homebrew/bin/node', '/usr/local/bin/node'].where((p) => File(p).existsSync()).firstOrNull;
    if (node == null) return markTestSkipped('node not installed');
    final tmp = Directory.systemTemp.createTempSync('period_core');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final habits = [
      weekly(3, {'2026-11-29': 1, '2026-11-30': 1, '2026-12-02': 4, '2026-12-03': 1, '2026-12-06': 1, '2026-12-07': 1}),
      weekly(2, {'2026-10-19': 2, '2026-10-21': 1, '2026-10-25': 2}, goal: 2), // DST week, a day under its goal
      Habit(name: 'Study', unit: 'min', goal: 60, period: HabitPeriod.week, target: 4,
          entries: SplayTreeMapOf({'2026-11-30': 90, '2026-12-01': 50, '2026-12-06': 60, '2026-12-07': 45})),
      Habit(name: 'Dental', goal: 3, parts: ['a', 'b', 'c'], period: HabitPeriod.week, target: 5,
          entries: SplayTreeMapOf({'2026-11-30': 3, '2026-12-01': 2, '2026-12-02': 3})),
      Habit(name: 'Clean', period: HabitPeriod.month, target: 8,
          entries: SplayTreeMapOf({'2026-11-30': 1, '2026-12-01': 1, '2026-12-15': 1, '2026-12-31': 1, '2027-01-01': 1})),
      Habit(name: 'Feb', period: HabitPeriod.month, target: 30,
          entries: SplayTreeMapOf({for (var d = 1; d <= 29; d++) '2028-02-${d.toString().padLeft(2, '0')}': 1})),
    ];
    final dates = ['2026-12-02', '2026-12-06', '2026-12-07', '2026-10-25', '2026-12-31', '2027-01-01', '2028-02-29', '2028-03-01'];
    final calls = [for (final h in habits) for (final d in dates) [h.toJson(), d]];
    final f = File('${tmp.path}/f.json')..writeAsStringSync(jsonEncode({'calls': calls}));
    final r = await Process.run(node, ['tool/web_core.mjs', 'period-core', 'hPeriodProgress', f.path]);
    expect(r.exitCode, 0, reason: r.stderr as String);
    final js = jsonDecode(r.stdout as String) as List;
    var i = 0;
    for (final h in habits) {
      for (final d in dates) {
        final mac = periodProgress(h, parseYmd(d));
        expect([js[i]['done'], js[i]['target']], [mac.done, mac.target], reason: '${h.name} $d');
        i++;
      }
    }
    // ...and agrees on which days a weekly habit is needed.
    final r2 = await Process.run(node, ['tool/web_core.mjs', 'period-core', 'hDayStatus', f.path]);
    expect(r2.exitCode, 0, reason: r2.stderr as String);
    final js2 = jsonDecode(r2.stdout as String) as List;
    i = 0;
    for (final h in habits) {
      for (final d in dates) {
        final mac = dayStatus(h, parseYmd(d));
        expect([js2[i]['due'], js2[i]['hitToday'], js2[i]['periodMet']], [mac.due, mac.hitToday, mac.periodMet],
            reason: 'status ${h.name} $d');
        i++;
      }
    }
  });

  group('dayStatus: a weekly habit is needed once it can\'t be skipped', () {
    // Workout 3 days a week; the week of Mon 7 Dec 2026.
    DateTime d(int day) => DateTime.utc(2026, 12, day);
    test('early in the week it is optional; done early, it counts for that day', () {
      final h = weekly(3, {});
      expect(dayStatus(h, d(7)), (due: false, hitToday: false, periodMet: false));
      expect(countsOn(h, d(7)), isFalse);
      h.entries['2026-12-07'] = const HabitEntry(1);
      expect(countsOn(h, d(7)), isTrue);
    });
    test('needed once the days left equal the days still needed', () {
      final h = weekly(3, {'2026-12-07': 1});
      expect(dayStatus(h, d(10)).due, isFalse); // Thu: 2 needed, 4 days left
      expect(dayStatus(h, d(12)).due, isTrue); // Sat: 2 needed, 2 days left
      expect(dayStatus(h, d(13)).due, isTrue); // Sun: still 2 needed, 1 day left
    });
    test('met on earlier days: not needed, shown as met', () {
      final h = weekly(3, {'2026-12-07': 1, '2026-12-08': 1, '2026-12-09': 1});
      expect(dayStatus(h, d(10)), (due: false, hitToday: false, periodMet: true));
      expect(countsOn(h, d(13)), isFalse);
    });
    test('7 days a week is needed every day; daily habits always count', () {
      expect(dayStatus(weekly(7, {}), d(7)).due, isTrue);
      expect(countsOn(Habit(name: 'Read'), d(7)), isTrue);
    });
  });

  group('habits.json', () {
    test('period and target round-trip; old habits read as day / 1', () {
      final h = weekly(3, {'2026-12-07': 1});
      final back = Habit.fromJson(jsonDecode(jsonEncode(h.toJson())) as Map<String, dynamic>);
      expect(back.period, HabitPeriod.week);
      expect(back.target, 3);
      final old = Habit.fromJson({'name': 'Read', 'goal': 10, 'unit': 'min', 'entries': {'2026-12-01': {'v': 5}}});
      expect(old.period, HabitPeriod.day);
      expect(old.target, 1);
    });

    test('loading old habits writes day / 1, keeps every entry, and backs the file up once', () async {
      final dir = await Directory.systemTemp.createTemp('orlin_periods');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/data/habits.json')..createSync(recursive: true);
      final original = jsonEncode([
        {'name': 'Read', 'quit': false, 'unit': 'min', 'goal': 10, 'color': 1, 'emoji': '',
          'entries': {'2026-12-01': {'v': 5, 'm': 'book'}, '2026-12-02': {'v': 12}},
          'history': [{'until': '2026-11-01', 'unit': '', 'goal': 1}]},
        {'name': 'Ordering in', 'quit': true, 'unit': '', 'goal': 0, 'entries': {'2026-12-01': {'v': 1}}},
      ]);
      f.writeAsStringSync(original);

      final store = DataStore(dir.path);
      final habits = await store.loadHabits();
      expect(habits['Read']!.entries.length, 2);
      expect(habits['Read']!.entries['2026-12-01']!.memo, 'book');
      expect(habits['Read']!.history.length, 1);

      final before = File('${dir.path}/data/habits.before-periods.json');
      expect(before.readAsStringSync(), original);
      final saved = jsonDecode(f.readAsStringSync()) as List;
      for (final j in saved) {
        expect((j as Map)['period'], 'day');
        expect(j['target'], 1);
      }
      expect((saved[0] as Map)['entries'], {'2026-12-01': {'v': 5.0, 'm': 'book'}, '2026-12-02': {'v': 12.0}});

      // A second load changes nothing and leaves the backup alone.
      final stamp = f.lastModifiedSync();
      await store.loadHabits();
      expect(f.lastModifiedSync(), stamp);
      expect(before.readAsStringSync(), original);
    });
  });
}
