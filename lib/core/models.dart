import 'dart:collection';

/// yyyy-mm-dd key for a calendar day.
String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseYmd(String s) {
  final p = s.split('-');
  return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

/// Calendar day as a UTC midnight, so day arithmetic never trips over BST changes.
DateTime dayOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// How a habit's values should be read.
enum HabitKind {
  /// Done / not done (goal of 1, no unit).
  check,

  /// A count towards a goal (pushups, pages, posts).
  count,

  /// Minutes.
  time,

  /// A logged measurement with no "done" meaning beyond being logged.
  measure,
}

/// How often a habit is due: every day, or a number of days a week / month
/// (e.g. Workout 3 times a week).
enum HabitPeriod { day, week, month }

class HabitEntry {
  const HabitEntry(this.value, [this.memo = '', this.parts = const [], this.before]);

  final double value;
  final String memo;

  /// The value before a tick filled the day to its goal (minutes or a count
  /// done part-way). Unticking goes back to it instead of wiping the day.
  final double? before;

  /// For a habit with parts (Habit.parts): the parts done that day. The value
  /// is then the number of parts done.
  final List<String> parts;

  Map<String, dynamic> toJson() =>
      {'v': value, if (memo.isNotEmpty) 'm': memo, if (parts.isNotEmpty) 'p': parts, if (before != null) 'b': before};

  factory HabitEntry.fromJson(Map<String, dynamic> j) => HabitEntry(
        (j['v'] as num).toDouble(),
        (j['m'] as String?) ?? '',
        [for (final x in (j['p'] as List?) ?? const []) x as String],
        (j['b'] as num?)?.toDouble(),
      );

  @override
  bool operator ==(Object other) =>
      other is HabitEntry && other.value == value && other.memo == memo && sameParts(other.parts, parts) &&
      other.before == before;

  @override
  int get hashCode => Object.hash(value, memo, Object.hashAll(parts), before);
}

bool sameParts(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A habit's unit and goal before a change. They applied to every day
/// before [until] (yyyy-mm-dd, the day the next setting took over).
class GoalPeriod {
  const GoalPeriod(this.until, this.unit, this.goal);
  final String until;
  final String unit;
  final double? goal;

  Map<String, dynamic> toJson() => {'until': until, 'unit': unit, 'goal': goal};
  factory GoalPeriod.fromJson(Map<String, dynamic> j) =>
      GoalPeriod(j['until'] as String, (j['unit'] as String?) ?? '', (j['goal'] as num?)?.toDouble());
}

class Habit {
  Habit({
    required this.name,
    this.quit = false,
    this.unit = '',
    this.goal,
    this.color = 0xFF00D4FF,
    this.emoji = '',
    SplayTreeMap<String, HabitEntry>? entries,
    List<GoalPeriod>? history,
    List<String>? parts,
    this.period = HabitPeriod.day,
    this.target = 1,
  })  : entries = entries ?? SplayTreeMap<String, HabitEntry>(),
        history = history ?? [],
        parts = parts ?? [];

  /// Sub-habits that make up this one (e.g. Vitamin D3, Fish oil). Empty for a
  /// plain habit. With parts, the goal is the number of parts (set through
  /// changeGoal, so days before keep their old goal) and a day is done when
  /// every part is ticked.
  final List<String> parts;

  String name;

  /// Daily habits have period day and target 1. A weekly or monthly habit is
  /// done once [target] different days in that week / month met the daily goal.
  HabitPeriod period;
  int target;

  /// "Quit" habits (e.g. Ordering in): a day is a success when the value stays at/below goal.
  bool quit;
  String unit;
  double? goal;

  /// ARGB colour, kept as an int so this file stays free of Flutter imports.
  int color;
  String emoji;

  /// Keyed by yyyy-mm-dd, sorted.
  final SplayTreeMap<String, HabitEntry> entries;

  /// Earlier unit/goal settings, oldest first. Entries are never converted:
  /// a day is read with the unit and goal that applied on that day.
  final List<GoalPeriod> history;

  HabitKind get kind {
    final u = unit.toLowerCase();
    if (u == 'min') return HabitKind.time;
    if (u == 'cal') return HabitKind.measure;
    if ((goal ?? 1) <= 1 && u.isEmpty) return HabitKind.check;
    return HabitKind.count;
  }

  /// The day the current unit and goal started, or null if they never changed.
  String? get changedOn => history.isEmpty ? null : history.last.until;

  final Map<String, Habit> _views = {};

  /// This habit as it was set up on [day]: the same entries, with the unit and
  /// goal of that day. Returns this habit for days under the current setting.
  Habit asOf(String day) {
    final c = changedOn;
    if (c == null || day.compareTo(c) >= 0) return this;
    final p = history.firstWhere((p) => day.compareTo(p.until) < 0);
    return _views.putIfAbsent(
        p.until,
        () => Habit(
            name: name, quit: quit, unit: p.unit, goal: p.goal, color: color, emoji: emoji, entries: entries,
            period: period, target: target));
  }

  /// Takes on [other]'s data (a fresh load of the same habit), keeping this
  /// object, so screens holding it stay live.
  void refreshFrom(Habit other) {
    quit = other.quit;
    unit = other.unit;
    goal = other.goal;
    color = other.color;
    emoji = other.emoji;
    period = other.period;
    target = other.target;
    entries
      ..clear()
      ..addAll(other.entries);
    history
      ..clear()
      ..addAll(other.history);
    parts
      ..clear()
      ..addAll(other.parts);
    _views.clear();
  }

  /// Change unit and/or goal from [from] on. Days before keep the old ones.
  /// A second change on the same day just replaces the first.
  void changeGoal({required String from, required String unit, double? goal}) {
    _views.clear();
    if (changedOn == null || changedOn!.compareTo(from) < 0) {
      history.add(GoalPeriod(from, this.unit, this.goal));
    }
    this.unit = unit;
    this.goal = goal;
    // Nothing changed after all: drop the period again.
    final last = history.isEmpty ? null : history.last;
    if (last != null && last.until == from && last.unit == unit && last.goal == goal) history.removeLast();
  }

  String? get firstDate => entries.isEmpty ? null : entries.firstKey();
  String? get lastDate => entries.isEmpty ? null : entries.lastKey();

  Map<String, dynamic> toJson() => {
        'name': name,
        'quit': quit,
        'unit': unit,
        'goal': goal,
        'color': color,
        'emoji': emoji,
        'entries': {for (final e in entries.entries) e.key: e.value.toJson()},
        if (history.isNotEmpty) 'history': [for (final p in history) p.toJson()],
        if (parts.isNotEmpty) 'parts': parts,
        'period': period.name,
        'target': target,
      };

  factory Habit.fromJson(Map<String, dynamic> j) {
    final raw = (j['entries'] as Map<String, dynamic>? ?? const {});
    final entries = SplayTreeMap<String, HabitEntry>();
    raw.forEach((k, v) => entries[k] = HabitEntry.fromJson(v as Map<String, dynamic>));
    return Habit(
      name: j['name'] as String,
      quit: (j['quit'] as bool?) ?? false,
      unit: (j['unit'] as String?) ?? '',
      goal: (j['goal'] as num?)?.toDouble(),
      color: (j['color'] as int?) ?? 0xFF00D4FF,
      emoji: (j['emoji'] as String?) ?? '',
      entries: entries,
      history: [
        for (final p in (j['history'] as List?) ?? const []) GoalPeriod.fromJson(p as Map<String, dynamic>),
      ],
      parts: [for (final x in (j['parts'] as List?) ?? const []) x as String],
      // Habits from before periods existed are daily, once a day.
      period: HabitPeriod.values.asNameMap()[j['period']] ?? HabitPeriod.day,
      // Days a week / month for tick habits; a total (posts, minutes) for habits with an amount.
      target: ((j['target'] as num?)?.toInt() ?? 1).clamp(1, 1000000),
    );
  }
}
