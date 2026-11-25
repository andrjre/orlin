import 'gym.dart';
import 'models.dart';

/// Andre's workout rota (plan of 25 Nov 2026): eight sessions on a rolling
/// cycle, gym and home days alternating, Sundays off. 3 x 10 unless noted.
///
/// Rule for progression: all 3 x 10 with good form -> heavier next time.
/// At home: make it harder instead (slower reps, harder variation, pause).

class RotaExercise {
  const RotaExercise(
    this.name, {
    this.scheme = '3 x 10',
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
        scheme: (j['scheme'] as String?) ?? '3 x 10',
        alt: j['alt'] as String?,
        swap: j['swap'] as String?,
        check: (j['check'] as bool?) ?? false,
        optional: (j['optional'] as bool?) ?? false,
      );

  /// Default sets/reps parsed from [scheme] for prefilling the log ("3 x 10" -> 3, 10).
  (int, int?) get setsReps {
    final m = RegExp(r'^(\d+) x (\d+)(?![\ds])').firstMatch(scheme);
    if (m != null) return (int.parse(m.group(1)!), int.parse(m.group(2)!));
    final s = RegExp(r'^(\d+) x').firstMatch(scheme);
    return (s != null ? int.parse(s.group(1)!) : 3, null);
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
  const RotaSession(this.title, this.gym, this.blocks);
  final String title; // "Upper A", "Lower + Core"
  final bool gym;
  final List<RotaBlock> blocks;

  String get label => '${gym ? 'Gym' : 'Home'}: $title';
  List<RotaExercise> get exercises => [for (final b in blocks) ...b.exercises];

  Map<String, dynamic> toJson() =>
      {'title': title, 'gym': gym, 'blocks': [for (final b in blocks) b.toJson()]};

  factory RotaSession.fromJson(Map<String, dynamic> j) => RotaSession(
        j['title'] as String,
        (j['gym'] as bool?) ?? true,
        [for (final b in (j['blocks'] as List)) RotaBlock.fromJson(b as Map<String, dynamic>)],
      );
}

const _homeCore = 'home core on a mat';

// ── muscle groups ────────────────────────────────────────────────────────────

const _chestA = RotaBlock('Chest', [
  RotaExercise('Chest press machine', check: true, alt: 'Flat dumbbell bench press'),
  RotaExercise('Cable fly (mid height)', swap: 'Dumbbell fly'),
]);
const _chestB = RotaBlock('Chest', [
  RotaExercise('Incline dumbbell press'),
  RotaExercise('Pec deck', check: true, alt: 'Low-to-high cable fly'),
]);
const _chestHome = RotaBlock('Chest', [
  RotaExercise('Push-ups'),
  RotaExercise('Wide push-ups'),
]);

const _backA = RotaBlock('Back', [
  RotaExercise('Lat pulldown', check: true, alt: 'Kneeling cable pulldown'),
  RotaExercise('Seated cable row', swap: 'Single-arm dumbbell row'),
]);
const _backB = RotaBlock('Back', [
  RotaExercise('Assisted pull-up', check: true, alt: 'Suspension trainer row'),
  RotaExercise('Single-arm dumbbell row'),
]);
const _backHome = RotaBlock('Back', [
  RotaExercise('Reverse snow angels', scheme: '3 x 12'),
  RotaExercise('Superman hold', scheme: '3 x 30s'),
]);

const _shouldersA = RotaBlock('Shoulders', [
  RotaExercise('Seated dumbbell shoulder press'),
  RotaExercise('Cable lateral raise', swap: 'Dumbbell lateral raise'),
]);
const _shouldersB = RotaBlock('Shoulders', [
  RotaExercise('Shoulder press machine', check: true, alt: 'Dumbbell Arnold press'),
  RotaExercise('Cable face pull'),
]);
const _shouldersHome = RotaBlock('Shoulders', [
  RotaExercise('Pike push-ups'),
  RotaExercise('Prone Y-raises', scheme: '3 x 12'),
]);

const _armsA = RotaBlock('Arms', [
  RotaExercise('Dumbbell bicep curl'),
  RotaExercise('Cable tricep pushdown', swap: 'Overhead dumbbell tricep extension'),
]);
const _armsB = RotaBlock('Arms', [
  RotaExercise('Dumbbell hammer curl'),
  RotaExercise('Overhead dumbbell tricep extension'),
]);
const _armsHome = RotaBlock('Arms', [
  RotaExercise('Diamond push-ups'),
  RotaExercise('Self-resisted curl', scheme: '3 x 30s each arm'),
]);

const _legsA = RotaBlock('Legs', [
  RotaExercise('Leg press', check: true, alt: 'Dumbbell goblet squat'),
  RotaExercise('Leg extension'),
  RotaExercise('Leg curl', check: true, alt: 'Dumbbell Romanian deadlift'),
  RotaExercise('Standing dumbbell calf raise', scheme: '3 x 15'),
]);
const _legsB = RotaBlock('Legs', [
  RotaExercise('Smith squat', check: true, alt: 'Goblet squat'),
  RotaExercise('Dumbbell Romanian deadlift'),
  RotaExercise('Dumbbell walking lunges', scheme: '3 x 10 each leg'),
  RotaExercise('Hip abductor + adductor', scheme: '2 x 15 each', optional: true),
]);
const _legsHome = RotaBlock('Legs', [
  RotaExercise('Slow bodyweight squats (3s down)', scheme: '3 x 20'),
  RotaExercise('Reverse lunges', scheme: '3 x 10 each leg'),
  RotaExercise('Single-leg glute bridge', scheme: '3 x 10 each leg'),
  RotaExercise('Single-leg calf raise', scheme: '3 x 15 each'),
]);

const _coreA = RotaBlock('Core', [
  RotaExercise('Cable crunch', swap: _homeCore),
  RotaExercise('Hanging knee raise', check: true, alt: 'Lying leg raise on a bench'),
]);
const _coreB = RotaBlock('Core', [
  RotaExercise('Pallof press', scheme: '3 x 10 each side', swap: _homeCore),
  RotaExercise('Suspension trainer knee tuck'),
]);
const _coreHome = RotaBlock('Core', [
  RotaExercise('Hollow body hold', scheme: '3 x 30s'),
  RotaExercise('Lying leg raises'),
  RotaExercise('Plank', scheme: '3 x 45s'),
  RotaExercise('Bicycle crunches', scheme: '3 x 20'),
]);

// ── the rota ─────────────────────────────────────────────────────────────────

const _upperA = RotaSession('Upper A', true, [_chestA, _backA, _shouldersA, _armsA]);
const _upperB = RotaSession('Upper B', true, [_chestB, _backB, _shouldersB, _armsB]);
const _lowerA = RotaSession('Lower A', true, [_legsA, _coreA]);
const _lowerB = RotaSession('Lower B', true, [_legsB, _coreB]);
const _homeUpper = RotaSession('Upper', false, [_chestHome, _backHome, _shouldersHome, _armsHome]);
const _homeLower = RotaSession('Lower + Core', false, [_legsHome, _coreHome]);

/// The plan as first written. The rota in use is AppState.rota, which starts
/// as this and can be edited (saved to data/rota.json).
const defaultRota = [_upperA, _homeLower, _lowerA, _homeUpper, _upperB, _homeLower, _lowerB, _homeUpper];

/// Every gym exercise whose machine still needs confirming, in rota order.
List<RotaExercise> kitToCheck(List<RotaSession> rota) {
  final seen = <String>{};
  return [
    for (final s in rota)
      for (final e in s.exercises)
        if (e.check && seen.add(e.name)) e,
  ];
}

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

/// [kit] maps a check exercise name to 'there' or 'missing'.
List<RotaItem> rotaItems(RotaSession s, List<GymSession> history, Map<String, String> kit) {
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
        final name = e.check && kit[e.name] == 'missing' && e.alt != null ? e.alt! : e.name;
        final last = s.gym ? lastOf(name) : null;
        if (last == null) return RotaItem(e, name, null, null, false);
        final (sets, reps) = e.setsReps;
        final hitAll = (last.sets ?? 0) >= sets && (last.reps ?? 0) >= (reps ?? 10);
        final step = last.unit == 'kg' ? 2.5 : 5.0;
        return RotaItem(e, name, last, hitAll ? last.weight! + step : last.weight!, hitAll);
      }(),
  ];
}
