import 'models.dart';

/// A day counts as done when something was logged (build habits) or the
/// value stayed at/below the goal (quit habits). Missing days are not done.
bool isDone(Habit h, HabitEntry? e) {
  if (e == null) return false;
  if (h.quit) return e.value <= (h.goal ?? 0);
  if (h.kind == HabitKind.measure) {
    final g = h.goal;
    return (g != null && g > 0) ? e.value >= g : e.value > 0;
  }
  return e.value > 0;
}

/// Whether the logged value met the habit's goal (only meaningful for count/time habits).
bool goalHit(Habit h, HabitEntry? e) {
  if (e == null || h.quit) return isDone(h, e);
  final g = h.goal;
  if (g == null || g <= 0) return e.value > 0;
  return e.value >= g;
}

bool doneOn(Habit h, DateTime day) => isDone(h, h.entries[ymd(day)]);

/// Consecutive done days ending today. If today isn't done yet it doesn't
/// break the streak; counting starts from yesterday.
int currentStreak(Habit h, DateTime today) {
  var d = dayOnly(today);
  if (!doneOn(h, d)) d = d.subtract(const Duration(days: 1));
  var n = 0;
  while (doneOn(h, d)) {
    n++;
    d = d.subtract(const Duration(days: 1));
  }
  return n;
}

int bestStreak(Habit h) {
  var best = 0, run = 0;
  DateTime? prev;
  for (final e in h.entries.entries) {
    if (!isDone(h, e.value)) {
      run = 0;
      prev = null;
      continue;
    }
    final d = parseYmd(e.key);
    run = (prev != null && d.difference(prev).inDays == 1) ? run + 1 : 1;
    if (run > best) best = run;
    prev = d;
  }
  return best;
}

/// Share of the last [days] days that were done, counting only days since
/// the habit was first logged.
double completionRate(Habit h, DateTime today, int days) {
  final first = h.firstDate;
  if (first == null) return 0;
  final end = dayOnly(today);
  final sinceFirst = end.difference(parseYmd(first)).inDays + 1;
  final window = sinceFirst < days ? sinceFirst : days;
  if (window <= 0) return 0;
  var done = 0;
  for (var i = 0; i < window; i++) {
    if (doneOn(h, end.subtract(Duration(days: i)))) done++;
  }
  return done / window;
}

int totalDoneDays(Habit h) => h.entries.values.where((e) => isDone(h, e)).length;

/// A habit is "active" if it was logged in the last [days] days.
bool isActive(Habit h, DateTime today, {int days = 21}) {
  final last = h.lastDate;
  if (last == null) return false;
  return dayOnly(today).difference(parseYmd(last)).inDays <= days;
}

/// Monday of the week containing [d].
DateTime weekStart(DateTime d) => dayOnly(d).subtract(Duration(days: d.weekday - 1));

/// Sum of values per week (keyed by the Monday), oldest first.
List<MapEntry<DateTime, double>> weeklyTotals(Habit h, {DateTime? from, DateTime? to}) {
  final out = <DateTime, double>{};
  for (final e in h.entries.entries) {
    final d = parseYmd(e.key);
    if (from != null && d.isBefore(from)) continue;
    if (to != null && d.isAfter(to)) continue;
    final w = weekStart(d);
    out[w] = (out[w] ?? 0) + e.value.value;
  }
  final keys = out.keys.toList()..sort();
  return [for (final k in keys) MapEntry(k, out[k]!)];
}

/// 0..1 share of the goal reached that day: 1 when met, a fraction when
/// something was logged towards it (e.g. 1,200 of 2,443 cal), 0 when nothing was.
double completion(Habit h, HabitEntry? e) {
  if (e == null) return 0;
  if (h.quit) return isDone(h, e) ? 1 : 0;
  final g = h.goal;
  if (h.kind == HabitKind.check || g == null || g <= 1) return e.value > 0 ? 1 : 0;
  return (e.value / g).clamp(0.0, 1.0);
}

/// How strongly to colour a day: 1 when complete, partial days clearly
/// lighter (0.2..0.8) but never blank.
double completionStrength(double c) => c <= 0 ? 0 : c >= 1 ? 1 : 0.2 + 0.6 * c;

/// 0..1 intensity per day for heatmaps.
double dayIntensity(Habit h, HabitEntry? e) => completionStrength(completion(h, e));

/// Heatmap intensity for [day], judged by the goal that applied that day.
double dayIntensityOn(Habit h, String day) => dayIntensity(h.asOf(day), h.entries[day]);
