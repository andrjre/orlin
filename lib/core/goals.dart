import 'habit_stats.dart';
import 'models.dart';

/// What fills in a goal's progress. `manual` is typed in by hand.
const goalTracks = ['manual', 'habit', 'workouts', 'study', 'cards', 'profit', 'weight'];
const goalTrackNames = {
  'manual': 'By hand',
  'habit': 'A habit',
  'workouts': 'Workouts',
  'study': 'Study hours',
  'cards': 'Cards reviewed',
  'profit': 'Liyals profit',
  'weight': 'Body weight',
};
/// week / month: the target is per week or month; all: in total, from the start.
const goalPeriods = ['all', 'week', 'month'];
const goalPeriodNames = {'all': 'In total', 'week': 'Each week', 'month': 'Each month'};

class Goal {
  Goal({
    required this.id,
    required this.title,
    this.dueDate,
    this.metric,
    this.target,
    this.current = 0,
    this.done = false,
    required this.createdAt,
    this.track = 'manual',
    this.habit,
    this.byAmount = false,
    this.period = 'all',
    this.startKg,
  });

  /// One of [goalTracks].
  String track;
  /// The habit counted when [track] is 'habit'.
  String? habit;
  /// For a habit with an amount: add up the amounts instead of counting days.
  bool byAmount;
  /// One of [goalPeriods] (weight goals are always 'all').
  String period;
  /// Body weight when the goal was set, for weight goals.
  double? startKg;
  bool get tracked => track != 'manual';

  final String id;
  String title;
  DateTime? dueDate;
  String? metric;   // unit label e.g. "books", "km", "sessions"
  double? target;   // numeric target e.g. 12
  double current;
  bool done;
  final DateTime createdAt;

  double get progress => (target != null && target! > 0) ? (current / target!).clamp(0.0, 1.0) : 0;

  int? get daysUntil {
    if (dueDate == null) return null;
    final today = DateTime.now();
    return DateTime(dueDate!.year, dueDate!.month, dueDate!.day)
        .difference(DateTime(today.year, today.month, today.day))
        .inDays;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (dueDate != null) 'dueDate': dueDate!.toIso8601String(),
        if (metric != null) 'metric': metric,
        if (target != null) 'target': target,
        'current': current,
        if (done) 'done': true,
        'createdAt': createdAt.toIso8601String(),
        if (track != 'manual') 'track': track,
        if (habit != null) 'habit': habit,
        if (byAmount) 'byAmount': true,
        if (period != 'all') 'period': period,
        if (startKg != null) 'startKg': startKg,
      };

  factory Goal.fromJson(Map<String, dynamic> j) => Goal(
        id: j['id'] as String,
        title: j['title'] as String,
        dueDate: j['dueDate'] != null ? DateTime.parse(j['dueDate'] as String) : null,
        metric: j['metric'] as String?,
        target: (j['target'] as num?)?.toDouble(),
        current: (j['current'] as num?)?.toDouble() ?? 0,
        done: (j['done'] as bool?) ?? false,
        createdAt: DateTime.parse(j['createdAt'] as String),
        track: goalTracks.contains(j['track']) ? j['track'] as String : 'manual',
        habit: j['habit'] as String?,
        byAmount: j['byAmount'] == true,
        period: goalPeriods.contains(j['period']) ? j['period'] as String : 'all',
        startKg: (j['startKg'] as num?)?.toDouble(),
      );

  Goal copyWith({
    String? title,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? metric,
    bool clearMetric = false,
    double? target,
    bool clearTarget = false,
    double? current,
    bool? done,
    String? track,
    String? habit,
    bool? byAmount,
    String? period,
    double? startKg,
  }) =>
      Goal(
        id: id,
        title: title ?? this.title,
        dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
        metric: clearMetric ? null : (metric ?? this.metric),
        target: clearTarget ? null : (target ?? this.target),
        current: current ?? this.current,
        done: done ?? this.done,
        createdAt: createdAt,
        track: track ?? this.track,
        habit: habit ?? this.habit,
        byAmount: byAmount ?? this.byAmount,
        period: period ?? this.period,
        startKg: startKg ?? this.startKg,
      );
}

/// What tracked goals read. Days are yyyy-mm-dd.
class GoalData {
  GoalData({
    this.habits = const [],
    this.workoutDays = const [],
    this.cardsByDay = const {},
    this.profitByDay = const {},
    this.weights = const [],
  });
  final List<Habit> habits;
  /// One entry per logged session.
  final List<String> workoutDays;
  /// Cards reviewed per day.
  final Map<String, int> cardsByDay;
  /// Liyals profit per day sold.
  final Map<String, double> profitByDay;
  /// (day, kg), any order.
  final List<(String, double)> weights;
}

class GoalProgress {
  const GoalProgress({
    required this.value,
    required this.unit,
    required this.fraction,
    this.periodLabel = '',
    this.hit,
    this.of,
    this.money = false,
  });
  /// So far (this week / month for periodic goals; current weight for weight).
  final double value;
  final String unit;
  final double fraction;
  /// 'this week', 'this month' or ''.
  final String periodLabel;
  /// Earlier weeks / months where the target was reached, out of [of].
  final int? hit, of;
  /// Show as £.
  final bool money;
  bool get reached => fraction >= 1;
}

/// The unit a goal's numbers are in.
String goalUnit(Goal g, List<Habit> habits) {
  switch (g.track) {
    case 'habit':
      final h = habits.where((h) => h.name == g.habit).firstOrNull;
      if (h == null) return '';
      return g.byAmount && h.unit.isNotEmpty ? h.unit : 'days';
    case 'workouts': return 'workouts';
    case 'study': return 'h';
    case 'cards': return 'cards';
    case 'profit': return '';
    case 'weight': return 'kg';
  }
  return g.metric ?? '';
}

/// Monday of the week of [d] (UTC midnight).
DateTime _monday(DateTime d) => dayOnly(d).subtract(Duration(days: d.weekday - 1));

/// The period of [period] containing [d]: [start, end) as UTC midnights.
(DateTime, DateTime) goalPeriodOf(String period, DateTime d) {
  d = dayOnly(d);
  if (period == 'week') { final m = _monday(d); return (m, m.add(const Duration(days: 7))); }
  if (period == 'month') return (DateTime.utc(d.year, d.month), DateTime.utc(d.year, d.month + 1));
  throw ArgumentError(period);
}

/// The goal's value over the days [from, to) (yyyy-mm-dd, to exclusive).
double goalValueBetween(Goal g, GoalData d, String from, String to) {
  bool inside(String k) => k.compareTo(from) >= 0 && k.compareTo(to) < 0;
  switch (g.track) {
    case 'habit':
      final h = d.habits.where((h) => h.name == g.habit).firstOrNull;
      if (h == null) return 0;
      var v = 0.0;
      for (final e in h.entries.entries) {
        if (!inside(e.key)) continue;
        if (g.byAmount && h.unit.isNotEmpty) {
          v += e.value.value;
        } else {
          final at = h.asOf(e.key);
          if (at.quit ? isDone(at, e.value) : (at.kind == HabitKind.check ? e.value.value > 0 : goalHit(at, e.value))) v += 1;
        }
      }
      return v;
    case 'workouts':
      return d.workoutDays.where(inside).length.toDouble();
    case 'study':
      final h = d.habits.where((h) => h.name == 'Study').firstOrNull;
      if (h == null) return 0;
      var m = 0.0;
      for (final e in h.entries.entries) {
        if (inside(e.key)) m += e.value.value;
      }
      return (m / 6).round() / 10; // hours, one decimal
    case 'cards':
      return d.cardsByDay.entries.where((e) => inside(e.key)).fold(0, (s, e) => s + e.value).toDouble();
    case 'profit':
      final p = d.profitByDay.entries.where((e) => inside(e.key)).fold(0.0, (s, e) => s + e.value);
      return (p * 100).round() / 100;
  }
  return g.current;
}

/// How far along [g] is on [today].
GoalProgress goalProgress(Goal g, GoalData d, DateTime today) {
  final unit = goalUnit(g, d.habits);
  final t = g.target;
  if (g.track == 'weight') {
    final ws = [...d.weights]..sort((a, b) => a.$1.compareTo(b.$1));
    final cur = ws.isEmpty ? (g.startKg ?? 0) : ws.last.$2;
    final start = g.startKg ?? (ws.isEmpty ? cur : ws.first.$2);
    double f = 0;
    if (t != null) {
      if (t == start) {
        f = 1;
      } else {
        f = ((cur - start) / (t - start)).clamp(0.0, 1.0);
      }
    }
    return GoalProgress(value: cur, unit: unit, fraction: f);
  }
  final end = ymd(dayOnly(today).add(const Duration(days: 1)));
  final start = ymd(dayOnly(g.createdAt));
  if (!g.tracked || g.period == 'all') {
    final v = g.tracked ? goalValueBetween(g, d, start, end) : g.current;
    return GoalProgress(value: v, unit: unit, fraction: t != null && t > 0 ? (v / t).clamp(0.0, 1.0) : 0,
        money: g.track == 'profit');
  }
  final (ps, pe) = goalPeriodOf(g.period, today);
  final v = goalValueBetween(g, d, ymd(ps), ymd(pe));
  // Earlier whole periods since the goal was made (at most 52).
  var hit = 0, of = 0;
  final made = parseYmd(start);
  var cur = ps;
  for (var i = 0; i < 52; i++) {
    final (s0, _) = goalPeriodOf(g.period, cur.subtract(const Duration(days: 1)));
    if (s0.isBefore(goalPeriodOf(g.period, made).$1)) break;
    of++;
    if (t != null && t > 0 && goalValueBetween(g, d, ymd(s0), ymd(cur)) >= t) hit++;
    cur = s0;
  }
  return GoalProgress(
    value: v,
    unit: unit,
    fraction: t != null && t > 0 ? (v / t).clamp(0.0, 1.0) : 0,
    periodLabel: g.period == 'week' ? 'this week' : 'this month',
    hit: of == 0 ? null : hit,
    of: of == 0 ? null : of,
    money: g.track == 'profit',
  );
}
