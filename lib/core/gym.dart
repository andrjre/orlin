import 'models.dart';

class ExerciseLog {
  ExerciseLog({
    required this.name,
    this.weight,
    this.unit = 'lbs',
    this.sets,
    this.reps,
    this.seconds,
    this.raw = '',
  });

  String name;

  /// Top working weight for the exercise in this session.
  double? weight;
  String unit;
  int? sets;
  int? reps;
  int? seconds;

  /// The original memo line (or empty for in-app logs).
  String raw;

  /// Grouping key so "Push-ups" and "pushups" land together.
  String get key => exerciseKey(name);

  /// weight x sets x reps, when all three are known.
  double? get volume =>
      (weight != null && sets != null && reps != null) ? weight! * sets! * reps! : null;

  String get summary {
    final parts = <String>[];
    if (weight != null) parts.add('${_fmt(weight!)} $unit');
    if (sets != null && reps != null) {
      parts.add('$sets x $reps');
    } else if (sets != null) {
      parts.add('$sets sets');
    } else if (reps != null) {
      parts.add('$reps reps');
    }
    if (seconds != null) parts.add('${seconds}s');
    return parts.join(', ');
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        if (weight != null) 'weight': weight,
        'unit': unit,
        if (sets != null) 'sets': sets,
        if (reps != null) 'reps': reps,
        if (seconds != null) 'seconds': seconds,
        if (raw.isNotEmpty) 'raw': raw,
      };

  factory ExerciseLog.fromJson(Map<String, dynamic> j) => ExerciseLog(
        name: j['name'] as String,
        weight: (j['weight'] as num?)?.toDouble(),
        unit: (j['unit'] as String?) ?? 'lbs',
        sets: j['sets'] as int?,
        reps: j['reps'] as int?,
        seconds: j['seconds'] as int?,
        raw: (j['raw'] as String?) ?? '',
      );
}

class GymSession {
  GymSession({
    required this.id,
    required this.date,
    this.title = '',
    this.note = '',
    this.source = 'app',
    List<ExerciseLog>? exercises,
  }) : exercises = exercises ?? [];

  final String id;

  /// yyyy-mm-dd
  String date;
  String title;
  String note;

  /// 'habit' = parsed from a Habit Workout memo (rebuilt on every import), 'app' = logged here.
  String source;
  final List<ExerciseLog> exercises;

  bool get fromHabit => source == 'habit';

  double get volume => exercises.fold(0, (s, e) => s + (e.volume ?? 0));

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'title': title,
        if (note.isNotEmpty) 'note': note,
        'source': source,
        'exercises': [for (final e in exercises) e.toJson()],
      };

  factory GymSession.fromJson(Map<String, dynamic> j) => GymSession(
        id: j['id'] as String,
        date: j['date'] as String,
        title: (j['title'] as String?) ?? '',
        note: (j['note'] as String?) ?? '',
        source: (j['source'] as String?) ?? 'app',
        exercises: [
          for (final e in (j['exercises'] as List? ?? const []))
            ExerciseLog.fromJson(e as Map<String, dynamic>),
        ],
      );
}

String exerciseKey(String name) {
  var k = name.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  if (k.length > 4 && k.endsWith('s')) k = k.substring(0, k.length - 1);
  return k;
}

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

final _lead = RegExp(r'^[^A-Za-z0-9]+');
final _weight = RegExp(r'(\d+(?:\.\d+)?)\s*(lbs?|kg)\b', caseSensitive: false);
final _setsReps = RegExp(r'(\d+)\s*[x×]\s*(\d+)(?!\s*s\b)', caseSensitive: false);
final _weightTimes = RegExp(r'(?:lbs?|kg)\s*[x×]\s*(\d+)', caseSensitive: false);
final _timesN = RegExp(r'[x×]\s*(\d+)\s*(s|sec|secs)?\b', caseSensitive: false);
final _leadingCount = RegExp(r'^(\d+)\s+([A-Za-z].*)$');
final _firstNumOrTimes = RegExp(r'[\d×]');

/// Parses one memo line into an exercise, or null if it's just text
/// (a title like "Upper" or a note like "9k steps").
ExerciseLog? parseExerciseLine(String line) {
  final s = line.replaceFirst(_lead, '').trim();
  if (s.isEmpty) return null;

  final weights = _weight.allMatches(s).map((m) => double.parse(m.group(1)!)).toList();
  final sr = _setsReps.firstMatch(s);
  final lead = _leadingCount.firstMatch(s);

  if (weights.isEmpty && sr == null && lead != null) {
    return ExerciseLog(name: _clean(lead.group(2)!), reps: int.parse(lead.group(1)!), raw: line.trim());
  }

  final times = _timesN.firstMatch(s);
  if (weights.isEmpty && sr == null && times == null) return null;

  final cut = s.indexOf(_firstNumOrTimes);
  final name = _clean(cut > 0 ? s.substring(0, cut) : s);
  if (name.isEmpty) return null;

  final log = ExerciseLog(name: name, raw: line.trim());
  if (weights.isNotEmpty) {
    log.weight = weights.reduce((a, b) => a > b ? a : b);
    final unit = _weight.firstMatch(s)!.group(2)!.toLowerCase();
    log.unit = unit.startsWith('kg') ? 'kg' : 'lbs';
  }
  if (sr != null) {
    log.sets = int.parse(sr.group(1)!);
    log.reps = int.parse(sr.group(2)!);
  } else if (weights.length > 1 || _weightTimes.hasMatch(s)) {
    // e.g. "50 lbs x 1, 40 lbs x 2" -> 3 sets, top weight 50
    final n = _weightTimes.allMatches(s).fold<int>(0, (a, m) => a + int.parse(m.group(1)!));
    if (n > 0) log.sets = n;
  } else if (times != null) {
    final n = int.parse(times.group(1)!);
    if (times.group(2) != null) {
      log.seconds = n;
    } else {
      log.reps = n;
    }
  }
  return log;
}

String _clean(String s) => s.replaceAll(RegExp(r'[\s:,\-–•]+$'), '').trim();

/// Turns a Habit "Workout" memo into a session. Returns null for empty memos.
GymSession? sessionFromMemo(String date, String memo) {
  final lines = memo.split(RegExp(r'\r?\n'));
  final s = GymSession(id: 'habit-$date', date: date, source: 'habit');
  final notes = <String>[];
  for (final line in lines) {
    final ex = parseExerciseLine(line);
    if (ex != null) {
      s.exercises.add(ex);
      continue;
    }
    final text = line.replaceFirst(_lead, '').trim();
    if (text.isEmpty) continue;
    if (s.title.isEmpty && s.exercises.isEmpty) {
      s.title = text;
    } else {
      notes.add(text);
    }
  }
  s.note = notes.join('\n');
  if (s.title.isEmpty && s.exercises.isEmpty && s.note.isEmpty) return null;
  return s;
}

/// Rebuilds the habit-sourced sessions from the Workout habit, keeping in-app logs.
List<GymSession> rebuildFromHabit(List<GymSession> existing, Habit? workout) {
  final kept = existing.where((s) => !s.fromHabit).toList();
  if (workout != null) {
    for (final e in workout.entries.entries) {
      if (e.value.memo.isEmpty || e.value.value <= 0) continue;
      final s = sessionFromMemo(e.key, e.value.memo);
      if (s != null) kept.add(s);
    }
  }
  kept.sort((a, b) => b.date.compareTo(a.date));
  return kept;
}

class ProgressPoint {
  ProgressPoint(this.date, this.weight, this.unit);
  final DateTime date;
  final double weight;
  final String unit;
}

/// Top weight per session for each weighted exercise, keyed by exerciseKey.
Map<String, List<ProgressPoint>> weightProgress(List<GymSession> sessions) {
  final out = <String, List<ProgressPoint>>{};
  for (final s in sessions) {
    final best = <String, ExerciseLog>{};
    for (final e in s.exercises) {
      if (e.weight == null) continue;
      final cur = best[e.key];
      if (cur == null || e.weight! > cur.weight!) best[e.key] = e;
    }
    best.forEach((k, e) => (out[k] ??= []).add(ProgressPoint(parseYmd(s.date), e.weight!, e.unit)));
  }
  for (final l in out.values) {
    l.sort((a, b) => a.date.compareTo(b.date));
  }
  return out;
}

/// Display name for each exercise key (first spelling seen, newest session first).
Map<String, String> exerciseNames(List<GymSession> sessions) {
  final out = <String, String>{};
  for (final s in sessions) {
    for (final e in s.exercises) {
      out.putIfAbsent(e.key, () => e.name);
    }
  }
  return out;
}
