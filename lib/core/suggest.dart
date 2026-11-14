import 'gym.dart';
import 'models.dart';

class GymTarget {
  GymTarget(this.name, this.last, this.target, this.weight, this.unit, this.progressed);
  final String name;

  /// What was done last time, e.g. "20 lbs, 3 x 10".
  final String last;

  /// What to aim for, e.g. "25 lbs · 3 x 8-10".
  final String target;

  /// Target weight as a number, for prefilling the log form.
  final double weight;
  final String unit;

  /// True when the target is a step up from last time.
  final bool progressed;
}

class GymPlan {
  GymPlan(this.lastDate, this.daysSince, this.title, this.targets);
  final DateTime? lastDate;
  final int? daysSince;
  final String title;
  final List<GymTarget> targets;
}

/// Simple progressive overload from the most recent session with weights:
/// all sets of 3 x 10 done -> add 5 lbs; otherwise repeat the weight and aim for 3 x 10.
GymPlan nextGym(List<GymSession> sessions, DateTime today) {
  final weighted = sessions.where((s) => s.exercises.any((e) => e.weight != null)).toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  if (weighted.isEmpty) return GymPlan(null, null, '', []);
  final last = weighted.first;
  final lastDate = parseYmd(last.date);
  final targets = <GymTarget>[];
  for (final e in last.exercises) {
    if (e.weight == null) continue;
    final w = e.weight!;
    final step = e.unit == 'kg' ? 2.5 : 5.0;
    final hitAll = (e.sets ?? 0) >= 3 && (e.reps ?? 0) >= 10;
    targets.add(GymTarget(
      e.name,
      e.summary,
      hitAll ? '${_n(w + step)} ${e.unit} · 3 x 8-10' : '${_n(w)} ${e.unit} · 3 x 10',
      hitAll ? w + step : w,
      e.unit,
      hitAll,
    ));
  }
  return GymPlan(lastDate, dayOnly(today).difference(lastDate).inDays, last.title, targets);
}

String _n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Bodyweight moves that need no equipment (home days, rest days, warm-ups).
const exercises = [
  ('Plank', '3 x 30-45s, ribs down, glutes squeezed'),
  ('Dead bug', '3 x 10 each side, lower back pressed into the floor'),
  ('Hollow body hold', '3 x 20s, bend the knees to make it easier'),
  ('Glute bridge', '3 x 15, pause 1s at the top'),
  ('Leg raises', '3 x 10, slow on the way down'),
  ('Side plank', '2 x 20-30s each side'),
  ('Push-ups', '3 sets, stop 2 reps before failure'),
  ('Bird dog', '3 x 10 each side, keep the hips level'),
  ('Reverse lunges', '3 x 10 each leg'),
  ('Wall sit', '3 x 30-45s'),
  ('Bicycle crunches', '3 x 15 each side, slow and controlled'),
  ('Squats', '3 x 15, full depth you can control'),
  ('Superman hold', '3 x 20s'),
  ('Mountain climbers', '3 x 20s, steady pace'),
];

/// Short, practical nudges tied to Andre's own plan.
const tips = [
  'Do Anki reviews before adding any new cards.',
  'Put Polish audio on for the walk to the gym.',
  'Read one section of your history book, then card three anchors from it.',
  'Write three sentences explaining one philosophy idea in your own words.',
  'Do one proof by hand before opening anything else.',
  'Post one liyals item before midday.',
  'Lay out tomorrow\'s gym kit tonight.',
  'Pick the one task that would make today a win and do it first.',
  'Phone in another room for the first study block.',
  'Ship one small Orlin change today, even if it\'s tiny.',
  'Ten minutes tidying the room before bed makes tomorrow\'s start easier.',
  'Review your capitals deck while the kettle boils.',
  'Skim one news story from a paper you don\'t usually read.',
  'Log gym sets straight after each exercise, not at the end.',
];

int _dayIndex(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2024)).inDays;

(String, String) exerciseOfDay(DateTime d) => exercises[_dayIndex(d) % exercises.length];

/// Offset so the tip and the exercise don't cycle in lockstep.
String tipOfDay(DateTime d) => tips[(_dayIndex(d) * 5 + 3) % tips.length];
