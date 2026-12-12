import 'gym.dart';
import 'models.dart';

/// Andre's workout rota (plan of 25 Nov 2026): four gym workouts on a rolling
/// cycle, each with a home version for days the gym is off. Sundays off. 3 x 8-12 unless noted.
///
/// Rule for progression (double progression): work in the rep range, finishing
/// sets 1-3 reps short of failure; once every set hits the top of the range
/// with good form, the weight goes up next time.
/// At home: make it harder instead (slower reps, harder variation, pause).

class RotaExercise {
  const RotaExercise(
    this.name, {
    this.scheme = '3 x 8-12',
    this.alt,
    this.swap,
    this.check = false,
    this.optional = false,
  });

  final String name;
  final String scheme;

  /// Used instead when the machine turns out not to be there ([check] kit).
  final String? alt;

  /// Used when the gym is busy and the station is taken.
  final String? swap;

  /// The kit for [name] isn't confirmed at the gym yet.
  final bool check;

  /// Finisher that can be skipped.
  final bool optional;

  RotaExercise copyWith({String? name, String? scheme, String? alt, String? swap}) =>
      RotaExercise(name ?? this.name,
          scheme: scheme ?? this.scheme,
          alt: alt ?? this.alt,
          swap: swap ?? this.swap,
          check: check,
          optional: optional);

  Map<String, dynamic> toJson() => {
        'name': name,
        'scheme': scheme,
        if (alt != null) 'alt': alt,
        if (swap != null) 'swap': swap,
        if (check) 'check': true,
        if (optional) 'optional': true,
      };

  factory RotaExercise.fromJson(Map<String, dynamic> j) => RotaExercise(
        j['name'] as String,
        scheme: (j['scheme'] as String?) ?? '3 x 8-12',
        alt: j['alt'] as String?,
        swap: j['swap'] as String?,
        check: (j['check'] as bool?) ?? false,
        optional: (j['optional'] as bool?) ?? false,
      );

  /// Sets and the rep target parsed from [scheme]: "3 x 10" -> (3, 10), and for
  /// a range the top of it, "3 x 8-12" -> (3, 12), since that's what earns more weight.
  (int, int?) get setsReps {
    final m = RegExp(r'^(\d+) x (\d+)(?:-(\d+))?(?![\ds])').firstMatch(scheme);
    if (m != null) return (int.parse(m.group(1)!), int.parse(m.group(3) ?? m.group(2)!));
    final s = RegExp(r'^(\d+) x').firstMatch(scheme);
    return (s != null ? int.parse(s.group(1)!) : 3, null);
  }

  /// Seconds per set for a hold measured in time ("3 x 45s", "30s"), else null.
  int? get seconds {
    final m = RegExp(r'(\d+)\s*s(?:ec(?:ond)?s?)?\b').firstMatch(scheme);
    return m == null ? null : int.parse(m.group(1)!);
  }
}

class RotaBlock {
  const RotaBlock(this.muscle, this.exercises);
  final String muscle;
  final List<RotaExercise> exercises;

  Map<String, dynamic> toJson() =>
      {'muscle': muscle, 'exercises': [for (final e in exercises) e.toJson()]};

  factory RotaBlock.fromJson(Map<String, dynamic> j) => RotaBlock(
        j['muscle'] as String,
        [for (final e in (j['exercises'] as List)) RotaExercise.fromJson(e as Map<String, dynamic>)],
      );
}

class RotaSession {
  const RotaSession(this.title, this.gym, this.blocks, {this.home});
  final String title; // "Upper A", "Lower + Core"
  final bool gym;
  final List<RotaBlock> blocks;

  /// What to do instead on a day the gym isn't happening (gym sessions only).
  final RotaSession? home;

  RotaSession copyWith({String? title, List<RotaBlock>? blocks, Object? home = _keep}) =>
      RotaSession(title ?? this.title, gym, blocks ?? this.blocks,
          home: identical(home, _keep) ? this.home : home as RotaSession?);

  String get label => blocks.isEmpty ? 'Rest day' : '${gym ? 'Gym' : 'Home'}: $title';
  List<RotaExercise> get exercises => [for (final b in blocks) ...b.exercises];

  Map<String, dynamic> toJson() => {
        'title': title,
        'gym': gym,
        'blocks': [for (final b in blocks) b.toJson()],
        if (home != null) 'home': home!.toJson(),
      };

  factory RotaSession.fromJson(Map<String, dynamic> j) => RotaSession(
        j['title'] as String,
        (j['gym'] as bool?) ?? true,
        [for (final b in (j['blocks'] as List)) RotaBlock.fromJson(b as Map<String, dynamic>)],
        home: j['home'] == null ? null : RotaSession.fromJson(j['home'] as Map<String, dynamic>),
      );
}

const _keep = Object();


// ── muscle groups ────────────────────────────────────────────────────────────

const _chestB = RotaBlock('Chest', [
  RotaExercise('Incline dumbbell press'),
  RotaExercise('Pec deck', check: true, alt: 'Low-to-high cable fly'),
]);

const _backB = RotaBlock('Back', [
  RotaExercise('Assisted pull-up', check: true, alt: 'Suspension trainer row'),
  RotaExercise('Single-arm dumbbell row'),
]);

const _shouldersB = RotaBlock('Shoulders', [
  RotaExercise('Shoulder press machine', check: true, alt: 'Dumbbell Arnold press'),
  RotaExercise('Cable lateral raise', scheme: '3 x 12-15'),
  RotaExercise('Cable face pull', scheme: '3 x 12-15'),
]);

const _armsB = RotaBlock('Arms', [
  RotaExercise('Dumbbell hammer curl'),
  RotaExercise('Overhead dumbbell tricep extension'),
]);

const _legsA = RotaBlock('Legs', [
  RotaExercise('Leg press', check: true, alt: 'Dumbbell goblet squat'),
  RotaExercise('Leg extension'),
  RotaExercise('Leg curl', check: true, alt: 'Dumbbell Romanian deadlift'),
  RotaExercise('Standing dumbbell calf raise', scheme: '3 x 12-15'),
]);
const _legsB = RotaBlock('Legs', [
  RotaExercise('Smith squat', check: true, alt: 'Goblet squat'),
  RotaExercise('Dumbbell Romanian deadlift'),
  RotaExercise('Dumbbell walking lunges', scheme: '3 x 10 each leg'),
  RotaExercise('Hip abductor + adductor', scheme: '2 x 15 each', optional: true),
]);

const _coreA = RotaBlock('Core', [
  RotaExercise('Cable crunch', swap: 'Crunches on a mat'),
  RotaExercise('Hanging knee raise', check: true, alt: 'Lying leg raise on a bench'),
]);
const _coreB = RotaBlock('Core', [
  RotaExercise('Pallof press', scheme: '3 x 10 each side', swap: 'Crunches on a mat'),
  RotaExercise('Suspension trainer knee tuck'),
]);

// ── the rota ─────────────────────────────────────────────────────────────────

// Home versions: zero equipment, just floor space (plus a chair, a sturdy table or
// the sofa edge). Each one mirrors its gym workout block for block, so a home
// day still hits the same muscles.

const _upperBHome = RotaSession('Upper B', false, [
  RotaBlock('Chest', [
    RotaExercise('Decline push-ups (feet on a chair)', scheme: '3 x 8-15'), // incline press
    RotaExercise('Push-ups, 2s squeeze at the top', scheme: '3 x 10-15'), // pec deck
  ]),
  RotaBlock('Back', [
    RotaExercise('Prone T-raises', scheme: '3 x 12'), // pull-up
    RotaExercise('Superman hold', scheme: '3 x 30s'), // dumbbell row
  ]),
  RotaBlock('Shoulders', [
    RotaExercise('Pike push-ups, feet raised', scheme: '3 x 6-12'), // shoulder press
    RotaExercise('Prone Y-raises', scheme: '3 x 12-15'), // lateral raise
    RotaExercise('Prone W-raises', scheme: '3 x 12'), // face pull
  ]),
  RotaBlock('Arms', [
    RotaExercise('Under-table row, palms up', scheme: '3 x 8-12'), // biceps + back, bodyweight
    RotaExercise('Bodyweight tricep extension (hands on a chair)', scheme: '3 x 8-15'), // overhead extension
  ]),
]);

const _lowerAHome = RotaSession('Lower A', false, [
  RotaBlock('Legs', [
    RotaExercise('Slow squats (3s down)', scheme: '3 x 20'), // leg press
    RotaExercise('Wall sit', scheme: '3 x 45s'), // leg extension
    RotaExercise('Single-leg glute bridge', scheme: '3 x 12 each leg'), // leg curl
    RotaExercise('Single-leg calf raise', scheme: '3 x 15 each'), // calf raise
  ]),
  RotaBlock('Core', [
    RotaExercise('Slow crunches', scheme: '3 x 15'), // cable crunch
    RotaExercise('Lying leg raises', scheme: '3 x 12'), // hanging knee raise
  ]),
]);

const _lowerBHome = RotaSession('Lower B', false, [
  RotaBlock('Legs', [
    RotaExercise('Bulgarian split squat (back foot on the sofa)', scheme: '3 x 10 each leg'), // smith squat
    RotaExercise('Single-leg Romanian deadlift', scheme: '3 x 10 each leg'), // dumbbell RDL
    RotaExercise('Reverse lunges', scheme: '3 x 10 each leg'), // walking lunges
    RotaExercise('Side-lying leg raises', scheme: '2 x 15 each'), // abductor + adductor
  ]),
  RotaBlock('Core', [
    RotaExercise('Side plank', scheme: '3 x 30s each side'), // pallof press
    RotaExercise('Reverse crunch', scheme: '3 x 12'), // knee tuck
  ]),
]);

// Andre's own upper workout (logged 9, 12 and 23 Nov). Names match his logs
// exactly so last weights and targets carry over.
const _myUpper = [
  RotaBlock('Chest', [
    RotaExercise('Converging chest press', scheme: '3 x 10'),
    RotaExercise('Rear delt / pec fly', scheme: '3 x 10'),
  ]),
  RotaBlock('Back', [
    RotaExercise('Seated row', scheme: '3 x 10'),
  ]),
  RotaBlock('Arms', [
    RotaExercise('Bicep curl', scheme: '3 x 10'),
    RotaExercise('Seated dip', scheme: '3 x 10'),
    RotaExercise('Triceps extension', scheme: '3 x 10'),
  ]),
];

const _myUpperHome = RotaSession('Upper A', false, [
  RotaBlock('Chest', [
    RotaExercise('Push-ups', scheme: '3 x 10-20'), // converging chest press
    RotaExercise('Wide push-ups, slow (3s down)', scheme: '3 x 10-15'), // pec fly
  ]),
  RotaBlock('Back', [
    RotaExercise('Reverse snow angels', scheme: '3 x 12'), // seated row
    RotaExercise('Prone Y-raises', scheme: '3 x 12'), // rear delt
  ]),
  RotaBlock('Arms', [
    RotaExercise('Under-table row, palms up', scheme: '3 x 8-12'), // bicep curl
    RotaExercise('Chair dips', scheme: '3 x 8-15'), // seated dip
    RotaExercise('Diamond push-ups', scheme: '3 x 8-15'), // triceps extension
  ]),
]);

/// The plan as first written. The rota in use is AppState.rota, which starts
/// as this and can be edited (saved to data/rota.json).
/// Gym workouts in order, each with its home version for days the gym isn't happening.
const defaultRota = [
  RotaSession('Upper A', true, _myUpper, home: _myUpperHome),
  RotaSession('Lower A', true, [_legsA, _coreA], home: _lowerAHome),
  RotaSession('Upper B', true, [_chestB, _backB, _shouldersB, _armsB], home: _upperBHome),
  RotaSession('Lower B', true, [_legsB, _coreB], home: _lowerBHome),
];

// ── which day is it ──────────────────────────────────────────────────────────

bool _isSunday(DateTime d) => d.weekday == DateTime.sunday;

/// Rota day (0-based) for [day], counting training days (not Sundays) from
/// [start], which is Day 1. Null on Sundays.
int? rotaIndex(DateTime start, DateTime day, int length) {
  final a = dayOnly(start), b = dayOnly(day);
  if (_isSunday(b)) return null;
  var n = 0;
  if (!b.isBefore(a)) {
    for (var d = a; d.isBefore(b); d = d.add(const Duration(days: 1))) {
      if (!_isSunday(d)) n++;
    }
  } else {
    for (var d = b; d.isBefore(a); d = d.add(const Duration(days: 1))) {
      if (!_isSunday(d)) n--;
    }
  }
  return n % length; // Dart's % is never negative here
}

/// Moves the start so [today] lands one rota day later (delta 1) or earlier (-1).
DateTime shiftRotaStart(DateTime start, int delta) {
  var d = dayOnly(start);
  var left = delta.abs();
  while (left > 0) {
    d = d.add(Duration(days: delta > 0 ? -1 : 1));
    if (!_isSunday(d)) left--;
  }
  return d;
}

// ── targets from history ─────────────────────────────────────────────────────

class RotaItem {
  RotaItem(this.ex, this.name, this.last, this.target, this.progressed);
  final RotaExercise ex;

  /// Name to do today (the alt when the machine isn't at the gym).
  final String name;

  /// Most recent log of this exercise (or its alt), if any.
  final ExerciseLog? last;

  /// Weight to use today, when there's history.
  final double? target;
  final bool progressed;

  String get unit => last?.unit ?? 'lbs';
}

/// Names used in older logs for the same lift, so history carries over to the
/// plan's names. Only clear matches; "Triceps extension" is left out because
/// it could be either the pushdown or the overhead version.
const historyAliases = {
  'Dumbbell bicep curl': ['Bicep curl'],
  'Seated cable row': ['Seated row'],
  'Chest press machine': ['Converging chest press'],
  'Pec deck': ['Rear delt / pec fly'],
};

/// The home version of [day] (null if it has none, or is already a home session).
RotaSession? homeFor(RotaSession day) => day.gym ? day.home : null;


List<RotaItem> rotaItems(RotaSession s, List<GymSession> history) {
  final sorted = [...history]..sort((a, b) => b.date.compareTo(a.date));
  ExerciseLog? lastOf(String name) {
    final keys = {exerciseKey(name), for (final a in historyAliases[name] ?? const <String>[]) exerciseKey(a)};
    for (final g in sorted) {
      for (final e in g.exercises) {
        if (keys.contains(e.key) && e.weight != null) return e;
      }
    }
    return null;
  }

  return [
    for (final e in s.exercises)
      () {
        final name = e.name;
        final last = s.gym ? lastOf(name) : null;
        if (last == null) return RotaItem(e, name, null, null, false);
        final (sets, reps) = e.setsReps;
        final hitAll = (last.sets ?? 0) >= sets && (last.reps ?? 0) >= (reps ?? 10);
        final step = last.unit == 'kg' ? 2.5 : 5.0;
        return RotaItem(e, name, last, hitAll ? last.weight! + step : last.weight!, hitAll);
      }(),
  ];
}
