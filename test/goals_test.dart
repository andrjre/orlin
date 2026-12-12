import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/goals.dart';
import 'package:orlin/core/models.dart';

void main() {
  // Today is Thursday 10 Dec 2026; the goals were made on Monday 16 Nov.
  final today = DateTime.utc(2026, 12, 10);
  final made = DateTime(2026, 11, 16, 9);
  final habitsJson = [
    {
      'name': 'Gym', 'quit': false, 'unit': '', 'goal': 1, 'emoji': '',
      'entries': {for (final d in ['2026-11-16', '2026-11-18', '2026-11-20', '2026-11-24', '2026-12-07', '2026-12-09']) d: {'v': 1}},
    },
    {
      'name': 'Read', 'quit': false, 'unit': 'pages', 'goal': 20, 'emoji': '',
      'history': [{'until': '2026-12-01', 'unit': 'pages', 'goal': 10}],
      'entries': {'2026-11-20': {'v': 12}, '2026-11-30': {'v': 5}, '2026-12-02': {'v': 15}, '2026-12-08': {'v': 25}},
    },
    {
      'name': 'Study', 'quit': false, 'unit': 'min', 'goal': 60, 'emoji': '',
      'entries': {'2026-12-07': {'v': 95}, '2026-12-08': {'v': 40}, '2026-11-01': {'v': 300}},
    },
  ];
  final data = {
    'habits': habitsJson,
    'gym': [for (final d in ['2026-11-17', '2026-11-19', '2026-12-08', '2026-12-09', '2026-12-09']) {'date': d}],
    'review_log': {'2026-12-01': [10, 14], '2026-12-09': [20, 31], '2026-11-30': [5, 9]},
    'reselling': [
      {'status': 'Delivered', 'sold': '2026-12-02T00:00:00.000', 'profit': 12.5},
      {'status': 'Shipped', 'sold': '2026-11-28T00:00:00.000', 'profit': 30},
      {'status': 'Put Up', 'sold': '2026-12-03T00:00:00.000', 'profit': 99},
      {'status': 'Need 2 Ship', 'sold': '2026-12-10T00:00:00.000', 'profit': 7.25},
    ],
    'weight': [{'date': '2026-12-09', 'kg': 79.2}, {'date': '2026-11-16', 'kg': 82}],
  };
  Goal g(String track, {String period = 'all', double? target, String? habit, bool byAmount = false, double? startKg}) =>
      Goal(id: track, title: track, target: target, createdAt: made, track: track, period: period, habit: habit,
          byAmount: byAmount, startKg: startKg, current: 3);
  final goals = [
    g('habit', period: 'week', target: 3, habit: 'Gym'),
    g('habit', period: 'all', target: 5, habit: 'Read'),
    g('habit', period: 'month', target: 100, habit: 'Read', byAmount: true),
    g('workouts', period: 'week', target: 2),
    g('workouts', period: 'all', target: 20),
    g('study', period: 'week', target: 5),
    g('cards', period: 'month', target: 40),
    g('profit', period: 'month', target: 50),
    g('profit', period: 'all', target: 100),
    g('weight', target: 75, startKg: 82),
    g('manual', target: 12),
  ];
  final d = GoalData(
    habits: [for (final h in habitsJson) Habit.fromJson(h)],
    workoutDays: [for (final s in data['gym'] as List) (s as Map)['date'] as String],
    cardsByDay: {for (final e in (data['review_log'] as Map).entries) e.key as String: (e.value as List)[1] as int},
    profitByDay: {'2026-12-02': 12.5, '2026-11-28': 30, '2026-12-10': 7.25},
    weights: [('2026-12-09', 79.2), ('2026-11-16', 82)],
  );

  test('tracked goals add up their sources', () {
    final p = [for (final x in goals) goalProgress(x, d, today)];
    // Gym: 2 days this week (7th, 9th); earlier weeks 16 Nov (3), 23 Nov (1), 30 Nov (0).
    expect((p[0].value, p[0].hit, p[0].of), (2.0, 1, 3));
    // Read days hit: 20 Nov (12 >= 10), 2 Dec (15 < 20 no), 8 Dec (25 >= 20) -> 2.
    expect(p[1].value, 2);
    expect(p[2].value, 40); // pages in December
    expect((p[3].value, p[3].fraction), (3.0, 1.0));
    expect(p[4].value, 5);
    expect(p[5].value, 2.3); // 135 min
    expect(p[6].value, 45);
    expect(p[7].value, 19.75);
    expect(p[8].value, 49.75);
    expect(p[9].value, 79.2);
    expect(p[9].fraction, closeTo(2.8 / 7, 1e-9));
    expect(p[10].value, 3);
  });

  test('the phone computes the same progress', () async {
    final node = ['/opt/homebrew/bin/node', '/usr/local/bin/node'].where((p) => File(p).existsSync()).firstOrNull;
    if (node == null) return markTestSkipped('node not installed');
    final tmp = Directory.systemTemp.createTempSync('goal_core');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final f = File('${tmp.path}/fixture.json')
      ..writeAsStringSync(jsonEncode({'calls': [for (final x in goals) [x.toJson(), data, ymd(today)]]}));
    final r = await Process.run(node, ['tool/web_core.mjs', 'goal-core', 'goalProgress', f.path]);
    expect(r.exitCode, 0, reason: r.stderr as String);
    final js = jsonDecode(r.stdout as String) as List;
    for (var i = 0; i < goals.length; i++) {
      final dp = goalProgress(goals[i], d, today);
      final jp = js[i] as Map;
      final what = '${goals[i].track} ${goals[i].period}';
      expect((jp['value'] as num).toDouble(), dp.value, reason: what);
      expect((jp['fraction'] as num).toDouble(), closeTo(dp.fraction, 1e-9), reason: what);
      expect(jp['unit'], dp.unit, reason: what);
      expect(jp['hit'], dp.hit, reason: what);
      expect(jp['of'], dp.of, reason: what);
      expect(jp['periodLabel'], dp.periodLabel, reason: what);
    }
  });
}
