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

/// One week's total. [goal] is the week's share of the daily goal (the goal
/// of each day as it was set up then, added up), null when there was none.
class WeekTotal {
  const WeekTotal(this.week, this.value, this.goal);
  final DateTime week; // Monday
  final double value;
  final double? goal;
}

/// A stretch of days logged in one unit.
class WeekRun {
  const WeekRun(this.unit, this.from, this.to, this.weeks);
  final String unit;
  final DateTime from, to;
  final List<WeekTotal> weeks; // every week from [from] to [to], oldest first
}

/// Weekly totals from [from] to [to], split only where the unit changed
/// (goal changes alone stay in one run), newest run first. Weeks with nothing
/// logged are there with value 0, so a run is an even row of weeks.
List<WeekRun> weeklyRuns(Habit h, DateTime from, DateTime to) {
  final runs = <WeekRun>[];
  final start = dayOnly(from), end = dayOnly(to);
  if (end.isBefore(start)) return runs;
  String? unit;
  DateTime? runFrom;
  final weeks = <DateTime, ({double v, double g, bool hasGoal})>{};
  void close(DateTime last) {
    if (unit == null) return;
    final keys = weeks.keys.toList()..sort();
    runs.insert(0, WeekRun(unit, runFrom!, last, [
      for (final k in keys) WeekTotal(k, weeks[k]!.v, weeks[k]!.hasGoal ? weeks[k]!.g : null),
    ]));
    weeks.clear();
  }
  // The last week runs to Sunday so its goal is the whole week's goal
  // (later days count nothing logged yet).
  final last = weekStart(end).add(const Duration(days: 6));
  for (var d = start; !d.isAfter(last); d = d.add(const Duration(days: 1))) {
    final key = ymd(d);
    final setup = h.asOf(key);
    if (d.isAfter(end)) {
      final w = weekStart(d);
      final cur = weeks[w]!;
      final g = setup.goal;
      weeks[w] = (v: cur.v, g: cur.g + (g ?? 0), hasGoal: cur.hasGoal || g != null);
      continue;
    }
    if (setup.unit != unit) {
      close(d.subtract(const Duration(days: 1)));
      unit = setup.unit;
      runFrom = d;
    }
    final w = weekStart(d);
    final cur = weeks[w] ?? (v: 0.0, g: 0.0, hasGoal: false);
    final g = setup.goal;
    weeks[w] = (
      v: cur.v + (h.entries[key]?.value ?? 0),
      g: cur.g + (g ?? 0),
      hasGoal: cur.hasGoal || g != null,
    );
  }
  close(end);
  return runs;
}

// ── periods (week / month habits) ──

/// The week (Monday to Sunday) or month containing [date], or just that day.
/// [start] is the first day's local midnight; [end] is the local midnight
/// after the last day (exclusive). Built from y/m/d with DateTime(), never by
/// adding hours, so BST/GMT changes and month/year ends come out right.
({DateTime start, DateTime end}) periodWindow(DateTime date, HabitPeriod period) {
  final y = date.year, m = date.month, d = date.day;
  return switch (period) {
    HabitPeriod.day => (start: DateTime(y, m, d), end: DateTime(y, m, d + 1)),
    HabitPeriod.week => (
        start: DateTime(y, m, d - (date.weekday - 1)),
        end: DateTime(y, m, d - (date.weekday - 1) + 7),
      ),
    HabitPeriod.month => (start: DateTime(y, m, 1), end: DateTime(y, m + 1, 1)),
  };
}

/// yyyy-mm-dd keys of every day in [w], first to last.
List<String> windowDays(({DateTime start, DateTime end}) w) {
  final s = w.start;
  return [
    for (var i = 0; ymd(DateTime(s.year, s.month, s.day + i)).compareTo(ymd(w.end)) < 0; i++)
      ymd(DateTime(s.year, s.month, s.day + i)),
  ];
}

/// Days in the week / month (up to [days]) on which [h]'s daily goal was met
/// (every part done; quit habits kept under their limit), capped at the target.
/// A day counts once however often it is listed.
int periodDone(Habit h, Iterable<String> days) {
  var n = 0;
  for (final k in days.toSet()) {
    if (goalHit(h.asOf(k), h.entries[k])) n++;
  }
  return n < h.target ? n : h.target;
}

/// Progress in the week / month containing [date], counting days up to and
/// including [date] (nothing after it is known yet).
({int done, int target}) periodProgress(Habit h, DateTime date) {
  final upTo = ymd(date);
  final days = windowDays(periodWindow(date, h.period)).where((k) => k.compareTo(upTo) <= 0);
  return (done: periodDone(h, days), target: h.target);
}

/// "2 / 3 this week", "4 / 8 this month".
String periodLabel(Habit h, DateTime date) {
  final p = periodProgress(h, date);
  return '${p.done} / ${p.target} this ${h.period == HabitPeriod.month ? 'month' : 'week'}';
}

/// Where a habit stands on [date] (a UTC-midnight day, like entry keys):
/// [due] it belongs to the day's list (daily habits always; weekly / monthly
/// ones once they can't be skipped: days left, today included, = days still
/// needed), [hitToday] the day's goal met, [periodMet] the week's / month's
/// target met on earlier days already.
({bool due, bool hitToday, bool periodMet}) dayStatus(Habit h, DateTime date) {
  final k = ymd(date);
  final hit = goalHit(h.asOf(k), h.entries[k]);
  if (h.period == HabitPeriod.day) return (due: true, hitToday: hit, periodMet: false);
  final w = periodWindow(DateTime(date.year, date.month, date.day), h.period);
  final before = windowDays(w).where((d) => d.compareTo(k) < 0);
  final done = periodDone(h, before);
  final left = windowDays(w).where((d) => d.compareTo(k) >= 0).length; // today and later
  final need = h.target - done;
  return (due: need > 0 && need >= left, hitToday: hit, periodMet: need <= 0);
}

/// Counts in the day's tally (ring, "left to tick", week strip): every daily
/// habit, a weekly / monthly one when it's due or was done that day, so the day
/// can always be finished and doing one early only adds.
bool countsOn(Habit h, DateTime date) {
  final s = dayStatus(h, date);
  return s.due || s.hitToday;
}
