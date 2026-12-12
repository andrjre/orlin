// Workout plans built into Orlin (12 Dec 2026), gym and home. Picking one copies
// it into your workouts (the rota), where it can be edited like any other day.
// Exercise names are the rota's / catalogue's, so each opens its drawing and
// steps, and gym lifts pick up their last weights from your log.
//
// What they're built on (kept short on purpose; see `trainingRules`):
// - Each muscle trained twice a week grows more than once a week
//   (Schoenfeld, Ogborn & Krieger 2016, Sports Medicine).
// - More weekly sets give more growth, with most of it by about 10 hard sets per
//   muscle a week (Schoenfeld, Ogborn & Krieger 2017, J Sports Sci); as few as
//   4 a week still works (Iversen et al. 2021, Sports Medicine).
// - Light and heavy loads build similar muscle when sets go close to failure
//   (Schoenfeld et al. 2017, J Strength Cond Res), so 6-30 reps all count and
//   bodyweight works at home; push-ups matched bench press for growth
//   (Kikuchi & Nakazato 2017).
// - Big compound lifts and pairing opposite muscles in supersets save the most
//   time (Iversen et al. 2021). 2-3 minutes' rest between heavy sets beats 1
//   (Schoenfeld et al. 2016, J Strength Cond Res).

import 'rota.dart';

class Routine {
  const Routine(this.name, this.where, this.perWeek, this.minutes, this.kit, this.days, this.cycle);
  final String name;
  final String where; // Gym | Home
  final String perWeek; // "2 days a week"
  final int minutes; // about how long one workout takes
  final String kit;
  final List<RotaSession> days;
  /// The rota it becomes: indexes into [days], -1 = rest. The rota moves on one
  /// day every day but Sunday.
  final List<int> cycle;

  String get summary => '$perWeek  ·  about $minutes min';
}

/// How every plan is meant to be trained.
const trainingRules = [
  'Stop each set 1-3 reps before you couldn\'t do another.',
  'When every set reaches the top of the rep range, add weight, or move to the harder version.',
  'Rest 2-3 min after big lifts, 1-2 min after small ones. Supersets: go straight from one to the other, then rest.',
];
const trainingSources = 'Schoenfeld 2016, 2017; Iversen 2021; Kikuchi & Nakazato 2017';

RotaSession _gym(String title, List<RotaBlock> blocks) => RotaSession(title, true, blocks);
RotaSession _home(String title, List<RotaBlock> blocks) => RotaSession(title, false, blocks);

final workoutPlans = [
  // ── gym ──
  Routine('Gym full body, 2 days', 'Gym', '2 days a week', 45, 'Machines and dumbbells', [
    _gym('Full body A', const [
      RotaBlock('Legs', [
        RotaExercise('Leg press', scheme: '3 x 8-12'),
        RotaExercise('Dumbbell Romanian deadlift', scheme: '3 x 8-12'),
      ]),
      RotaBlock('Superset: chest + back', [
        RotaExercise('Incline dumbbell press', scheme: '3 x 8-12'),
        RotaExercise('Seated row', scheme: '3 x 8-12'),
      ]),
      RotaBlock('Shoulders', [RotaExercise('Cable lateral raise', scheme: '2 x 12-20')]),
    ]),
    _gym('Full body B', const [
      RotaBlock('Legs', [
        RotaExercise('Smith squat', scheme: '3 x 6-10'),
        RotaExercise('Leg curl', scheme: '3 x 10-15'),
      ]),
      RotaBlock('Superset: chest + back', [
        RotaExercise('Converging chest press', scheme: '3 x 8-12'),
        RotaExercise('Assisted pull-up', scheme: '3 x 6-10'),
      ]),
      RotaBlock('Shoulders', [RotaExercise('Shoulder press machine', scheme: '2 x 8-12')]),
    ]),
  ], [0, -1, -1, 1, -1, -1]),
  Routine('Gym upper / lower, 4 days', 'Gym', '4 days a week', 55, 'Machines and dumbbells', [
    _gym('Upper A', const [
      RotaBlock('Superset: chest + back', [
        RotaExercise('Incline dumbbell press', scheme: '3 x 6-10'),
        RotaExercise('Seated row', scheme: '3 x 8-12'),
      ]),
      RotaBlock('Superset: shoulders + back', [
        RotaExercise('Shoulder press machine', scheme: '2 x 8-12'),
        RotaExercise('Assisted pull-up', scheme: '3 x 6-10'),
      ]),
      RotaBlock('Superset: arms', [
        RotaExercise('Triceps extension', scheme: '2 x 10-15'),
        RotaExercise('Bicep curl', scheme: '2 x 10-15'),
      ]),
    ]),
    _gym('Lower A', const [
      RotaBlock('Legs', [
        RotaExercise('Smith squat', scheme: '3 x 6-10'),
        RotaExercise('Dumbbell Romanian deadlift', scheme: '3 x 8-10'),
        RotaExercise('Leg extension', scheme: '2 x 12-15'),
        RotaExercise('Leg curl', scheme: '2 x 10-15'),
      ]),
      RotaBlock('Calves', [RotaExercise('Standing dumbbell calf raise', scheme: '3 x 10-15')]),
    ]),
    _gym('Upper B', const [
      RotaBlock('Superset: chest + back', [
        RotaExercise('Converging chest press', scheme: '3 x 8-12'),
        RotaExercise('Single-arm dumbbell row', scheme: '3 x 8-12'),
      ]),
      RotaBlock('Shoulders', [
        RotaExercise('Cable lateral raise', scheme: '3 x 12-20'),
        RotaExercise('Rear delt / pec fly', scheme: '2 x 12-20'),
      ]),
      RotaBlock('Superset: arms', [
        RotaExercise('Overhead dumbbell tricep extension', scheme: '2 x 10-15'),
        RotaExercise('Dumbbell hammer curl', scheme: '2 x 10-15'),
      ]),
    ]),
    _gym('Lower B', const [
      RotaBlock('Legs', [
        RotaExercise('Leg press', scheme: '3 x 10-15'),
        RotaExercise('Dumbbell walking lunges', scheme: '2 x 8-12 each leg'),
        RotaExercise('Leg curl', scheme: '3 x 10-15'),
      ]),
      RotaBlock('Core', [RotaExercise('Cable crunch', scheme: '3 x 10-15')]),
    ]),
  ], [0, 1, -1, 2, 3, -1]),
  // ── home ──
  Routine('Home full body, 3 days', 'Home', '3 days a week', 30, 'A chair, a sofa, a sturdy table', [
    _home('Full body A', const [
      RotaBlock('Superset: chest + back', [
        RotaExercise('Push-ups', scheme: '3 x 6-30'),
        RotaExercise('Under-table row, palms up', scheme: '3 x 6-20'),
      ]),
      RotaBlock('Legs', [
        RotaExercise('Bulgarian split squat (back foot on the sofa)', scheme: '3 x 8-15 each leg'),
        RotaExercise('Single-leg Romanian deadlift', scheme: '3 x 8-12 each leg'),
      ]),
      RotaBlock('Shoulders + core', [
        RotaExercise('Pike push-ups, feet raised', scheme: '2 x 6-12'),
        RotaExercise('Reverse crunch', scheme: '2 x 10-15'),
      ]),
    ]),
    _home('Full body B', const [
      RotaBlock('Superset: chest + back', [
        RotaExercise('Decline push-ups (feet on a chair)', scheme: '3 x 6-20'),
        RotaExercise('Under-table row, palms up', scheme: '3 x 6-20'),
      ]),
      RotaBlock('Legs', [
        RotaExercise('Reverse lunges', scheme: '3 x 10-15 each leg'),
        RotaExercise('Single-leg glute bridge', scheme: '3 x 10-15 each leg'),
        RotaExercise('Single-leg calf raise', scheme: '2 x 10-20 each leg'),
      ]),
      RotaBlock('Arms + core', [
        RotaExercise('Chair dips', scheme: '2 x 8-15'),
        RotaExercise('Side plank', scheme: '2 x 20-40s each side'),
      ]),
    ]),
  ], [0, -1, 1, -1]),
  Routine('Home 20 minutes', 'Home', '3 days a week', 20, 'A sofa, a sturdy table', [
    _home('20 minutes', const [
      RotaBlock('Superset 1', [
        RotaExercise('Push-ups', scheme: '3 x 6-30'),
        RotaExercise('Under-table row, palms up', scheme: '3 x 6-20'),
      ]),
      RotaBlock('Superset 2', [
        RotaExercise('Bulgarian split squat (back foot on the sofa)', scheme: '3 x 8-15 each leg'),
        RotaExercise('Single-leg glute bridge', scheme: '3 x 10-15 each leg'),
      ]),
    ]),
  ], [0, -1]),
];

/// A day off inside a rota (no exercises). Today shows it as a rest day.
const restDay = RotaSession('Rest', false, []);
bool isRestDay(RotaSession s) => s.blocks.isEmpty;

/// The plan as a rota: its days in the order of [Routine.cycle], rest days between.
List<RotaSession> routineAsRota(Routine r) => [for (final i in r.cycle) i < 0 ? restDay : r.days[i]];

/// For the phone, which can't run Dart: data/cache/routines.json.
List<Map<String, dynamic>> routinesJson() => [
      for (final r in workoutPlans)
        {
          'name': r.name,
          'where': r.where,
          'perWeek': r.perWeek,
          'minutes': r.minutes,
          'kit': r.kit,
          'days': [for (final d in r.days) d.toJson()],
          'rota': [for (final d in routineAsRota(r)) d.toJson()],
          'rules': trainingRules,
          'sources': trainingSources,
        },
    ];
