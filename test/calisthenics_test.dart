import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/models.dart';
import 'package:orlin/core/rota.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/core/calisthenics.dart';
import 'package:orlin/core/exercise_catalog.dart';

void main() {
  test('every plan exercise has a drawing and steps; home plans need no gym', () {
    final cat = ExerciseCatalog.instance;
    for (final r in workoutPlans) {
      for (final d in r.days) {
        expect(d.gym, r.where == 'Gym');
        for (final e in d.exercises) {
          final c = cat.forRotaName(e.name);
          expect(c, isNotNull, reason: '${r.name} / ${d.title}: ${e.name}');
          if (r.where == 'Home') expect(c!.where, isNot('gym'), reason: e.name);
          expect(cat.art[c!.art], hasLength(2));
          expect(e.setsReps.$1, greaterThan(0));
        }
      }
    }
  });

  test('easier / harder links point at real exercises, both ways', () {
    final cat = ExerciseCatalog.instance;
    for (final e in cat.all) {
      for (final id in e.harder) {
        expect(cat.byId[id], isNotNull, reason: '${e.id} -> $id');
        expect(cat.byId[id]!.easier, contains(e.id));
      }
      for (final id in e.easier) {
        expect(cat.byId[id], isNotNull, reason: '${e.id} <- $id');
      }
    }
    expect(cat.byId['pull-up']!.easier, contains('chin-up'));
    expect(cat.forRotaName('Pull-ups')?.id, 'pull-up');
  });

  test('each plan\'s rota gives the workouts a week it says', () {
    for (final r in workoutPlans) {
      // Workouts a week: the cycle repeats over 6 training days (Sunday off).
      final perWeek = r.cycle.where((i) => i >= 0).length * 6 / r.cycle.length;
      expect(perWeek, closeTo(int.parse(r.perWeek.split(' ').first), 0.6), reason: r.name);
    }
  });

  test('a plan as the rota gets its rest days; the old rota comes back', () async {
    final tmp = Directory.systemTemp.createTempSync('orlin_rota');
    addTearDown(() => tmp.deleteSync(recursive: true));
    Directory('${tmp.path}/data').createSync(recursive: true);
    File('${tmp.path}/data/habits.json').writeAsStringSync(jsonEncode([]));
    final s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
    await s.init();
    final before = [for (final x in s.rota) x.title];
    final r = workoutPlans.firstWhere((x) => x.name == 'Home full body, 3 days');
    await s.useRoutine(r);
    expect([for (final x in s.rota) x.title], ['Full body A', 'Rest', 'Full body B', 'Rest']);
    expect(s.settings.rotaRoutine, r.name);
    expect(s.settings.rotaStart, ymd(s.today));
    // Today is day 1 (unless Sunday); the next training day is a rest day.
    if (s.today.weekday != DateTime.sunday) expect(s.rotaToday?.title, 'Full body A');
    await s.shiftRota(-1);
    if (s.today.weekday != DateTime.sunday) {
      expect(s.rotaToday, isNull);
      expect(s.rota[s.rotaDayNumber(s.today)! - 1].label, 'Rest day');
    }
    // Bringing back the previous workouts swaps: pressing it again returns to the plan.
    await s.restorePreviousRota();
    expect([for (final x in s.rota) x.title], before);
    expect(s.settings.rotaRoutine, isNull);
    await s.restorePreviousRota();
    expect([for (final x in s.rota) x.title], ['Full body A', 'Rest', 'Full body B', 'Rest']);
    // The phone's copy of the plans.
    final mirror = jsonDecode(File('${tmp.path}/data/cache/routines.json').readAsStringSync()) as List;
    expect(mirror.first['where'], 'Gym');
    expect(mirror.first['rules'], hasLength(3));
    expect(mirror.first['rota'], hasLength(6));
    s.dispose();
  });
}
