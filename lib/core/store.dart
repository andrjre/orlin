import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'calories.dart';
import 'finance.dart';
import 'flashcard.dart';
import 'exams.dart';
import 'flags.dart';
import 'goals.dart';
import 'gym.dart';
import 'local_event.dart';
import 'models.dart';
import 'notes.dart';
import 'rota.dart';
import 'study.dart';
import 'tasks.dart';
import 'weight.dart';

/// Plain JSON files on disk, no database.
///
/// Layout (default root: ~/Documents/projects/orlin, override with ORLIN_HOME):
///   data/habits.json      merged habit history
///   data/gym.json         gym sessions (parsed + logged in-app)
///   data/habit_meta.json  colours, goals and emoji from the Habit app
///   data/tasks.json       one-off to-dos
///   data/settings.json    archived / pinned habits
///   data/listings.json    liyals listing drafts, keyed by item folder name
///   data/picks.json       Claude's daily picks: days ticked
///   imports/              drop new Habit CSV exports here
class DataStore {
  DataStore(this.root);

  factory DataStore.standard() {
    final env = Platform.environment;
    // ORLIN_HOME takes precedence; DASHBOARD_HOME kept for existing installs.
    final override = env['ORLIN_HOME'] ?? env['DASHBOARD_HOME'];
    if (override != null && override.isNotEmpty) return DataStore(override);
    final home = env['HOME'] ?? env['USERPROFILE'] ?? '.';
    // Lives in ~/Documents/projects/orlin; ~/Documents/orlin was the old spot.
    final orlin = '$home/Documents/projects/orlin';
    final legacy = '$home/Documents/orlin';
    return DataStore(Directory(orlin).existsSync() ? orlin : legacy);
  }

  final String root;

  File get _habits => File('$root/data/habits.json');
  File get habitsFile => _habits;
  File get _gym => File('$root/data/gym.json');
  File get _meta => File('$root/data/habit_meta.json');
  File get _tasks => File('$root/data/tasks.json');
  File get tasksFile => _tasks;
  File get _settings => File('$root/data/settings.json');
  File get _listings => File('$root/data/listings.json');
  File get _picks => File('$root/data/picks.json');
  Directory get importsDir => Directory('$root/imports');
  Directory get _notesDir => Directory('$root/data/notes');
  Directory get notesDir => _notesDir;
  Directory get notesImagesDir => Directory('$root/data/notes/images');
  File get _keywords => File('$root/data/keywords.json');
  File _calendarCache(String id) => File('$root/data/cache/calendar_$id.ics');
  File get _localEvents => File('$root/data/events.json');
  File get _flashcards => File('$root/data/flashcards.json');
  File get _flashcardDecks => File('$root/data/flashcard_decks.json');
  File get _cardsToWrite => File('$root/data/cards_to_write.json');
  /// Reverse twins set aside when their deck turned reverse off (progress kept).
  File get _reverseParked => File('$root/data/cards_reverse_parked.json');
  File get _habitOrder => File('$root/data/habit_order.json');
  File get _taskOrder  => File('$root/data/task_order.json');
  File get _weight => File('$root/data/weight.json');
  File get _study     => File('$root/data/study_sessions.json');
  File get _studyTimer => File('$root/data/study_timer.json');
  File get _paychecks => File('$root/data/paychecks.json');
  File get _calories    => File('$root/data/calories.json');
  File get _meals       => File('$root/data/meals.json');
  File get _customFoods  => File('$root/data/custom_foods.json');
  File get _favFoods     => File('$root/data/favourite_foods.json');
  File get _reviewLog      => File('$root/data/review_log.json');
  File get _healthSettings => File('$root/data/health_settings.json');

  bool get hasHabits => _habits.existsSync();

  Future<Map<String, Habit>> loadHabits() async {
    if (!await _habits.exists()) return {};
    final list = jsonDecode(await _habits.readAsString()) as List;
    final habits = {
      for (final j in list)
        (j as Map<String, dynamic>)['name'] as String: Habit.fromJson(j),
    };
    // Habits from before periods (week / month) existed get period day,
    // target 1 written in. The file as it was is kept once, next to it.
    if (list.any((j) => (j as Map<String, dynamic>)['period'] == null)) {
      final before = File('$root/data/habits.before-periods.json');
      if (!await before.exists()) await _habits.copy(before.path);
      await saveHabits(habits);
    }
    return habits;
  }

  Future<void> saveHabits(Map<String, Habit> habits) =>
      _write(_habits, [for (final h in habits.values) h.toJson()]);

  Future<List<String>> loadHabitOrder() async {
    if (!await _habitOrder.exists()) return [];
    final list = jsonDecode(await _habitOrder.readAsString()) as List;
    return [for (final s in list) s as String];
  }

  Future<void> saveHabitOrder(List<String> order) => _write(_habitOrder, order);

  Future<List<String>> loadTaskOrder() async {
    if (!await _taskOrder.exists()) return [];
    final list = jsonDecode(await _taskOrder.readAsString()) as List;
    return [for (final s in list) s as String];
  }

  Future<void> saveTaskOrder(List<String> order) => _write(_taskOrder, order);

  Future<List<GymSession>> loadGym() async {
    if (!await _gym.exists()) return [];
    final list = jsonDecode(await _gym.readAsString()) as List;
    return [for (final j in list) GymSession.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveGym(List<GymSession> sessions) =>
      _write(_gym, [for (final s in sessions) s.toJson()]);

  Future<Map<String, dynamic>> loadMeta() async {
    if (!await _meta.exists()) return {};
    return jsonDecode(await _meta.readAsString()) as Map<String, dynamic>;
  }

  Future<List<Task>> loadTasks() async {
    if (!await _tasks.exists()) return [];
    final list = jsonDecode(await _tasks.readAsString()) as List;
    return [for (final j in list) Task.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveTasks(List<Task> tasks) => _write(_tasks, [for (final t in tasks) t.toJson()]);

  Future<Settings> loadSettings() async {
    if (!await _settings.exists()) return Settings();
    return Settings.fromJson(jsonDecode(await _settings.readAsString()) as Map<String, dynamic>);
  }

  Future<void> saveSettings(Settings s) => _write(_settings, s.toJson());

  Future<Map<String, Map<String, String>>> loadListings() async {
    if (!await _listings.exists()) return {};
    final raw = jsonDecode(await _listings.readAsString()) as Map<String, dynamic>;
    return {
      for (final e in raw.entries)
        e.key: {for (final f in (e.value as Map<String, dynamic>).entries) f.key: '${f.value}'},
    };
  }

  Future<void> saveListings(Map<String, Map<String, String>> l) => _write(_listings, l);

  /// Claude's daily picks: pick id -> days ticked.
  Future<Map<String, Set<String>>> loadPicks() async {
    if (!await _picks.exists()) return {};
    final raw = jsonDecode(await _picks.readAsString()) as Map<String, dynamic>;
    return {for (final e in raw.entries) e.key: {for (final d in e.value as List) d as String}};
  }

  Future<void> savePicks(Map<String, Set<String>> p) =>
      _write(_picks, {for (final e in p.entries) e.key: (e.value.toList()..sort())});

  Future<List<Note>> loadNotes() async {
    if (!await _notesDir.exists()) return [];
    final notes = <Note>[];
    await for (final e in _notesDir.list()) {
      if (e is File && e.path.endsWith('.md')) {
        final id = e.uri.pathSegments.last.replaceAll('.md', '');
        try {
          notes.add(Note.fromFile(id, await e.readAsString()));
        } catch (_) {}
      }
    }
    notes.sort((a, b) => b.modified.compareTo(a.modified));
    return notes;
  }

  Future<void> saveNote(Note n) async {
    await _notesDir.create(recursive: true);
    final tmp = File('${_notesDir.path}/${n.id}.md.tmp');
    await tmp.writeAsString(n.toFileContent());
    await tmp.rename('${_notesDir.path}/${n.id}.md');
  }

  Future<void> deleteNote(Note n) async {
    final f = File('${_notesDir.path}/${n.id}.md');
    if (await f.exists()) await f.delete();
  }

  Future<List<Keyword>> loadKeywords() async {
    if (!await _keywords.exists()) return [];
    final list = jsonDecode(await _keywords.readAsString()) as List;
    return [for (final j in list) Keyword.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveKeywords(List<Keyword> kws) =>
      _write(_keywords, [for (final k in kws) k.toJson()]);

  Future<String?> loadCalendarCache(String feedId) async {
    final f = _calendarCache(feedId);
    if (!await f.exists()) return null;
    return f.readAsString();
  }

  File get _rota => File('$root/data/rota.json');

  /// The edited workout rota, or null if it was never changed from the default.
  Future<List<RotaSession>?> loadRota() async {
    if (!await _rota.exists()) return null;
    final list = jsonDecode(await _rota.readAsString()) as List;
    final r = [for (final j in list) RotaSession.fromJson(j as Map<String, dynamic>)];
    return r.isEmpty ? null : r;
  }

  Future<void> saveRota(List<RotaSession> rota) =>
      _write(_rota, [for (final s in rota) s.toJson()]);

  File get _rotaPrevious => File('$root/data/rota_previous.json');

  /// The rota from before a built-in routine replaced it.
  Future<List<RotaSession>?> loadPreviousRota() async {
    if (!await _rotaPrevious.exists()) return null;
    final list = jsonDecode(await _rotaPrevious.readAsString()) as List;
    return [for (final j in list) RotaSession.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> savePreviousRota(List<RotaSession> rota) =>
      _write(_rotaPrevious, [for (final s in rota) s.toJson()]);

  Future<List<LocalEvent>> loadLocalEvents() async {
    if (!await _localEvents.exists()) return [];
    final list = jsonDecode(await _localEvents.readAsString()) as List;
    return [for (final j in list) LocalEvent.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveLocalEvents(List<LocalEvent> events) =>
      _write(_localEvents, [for (final e in events) e.toJson()]);

  Future<List<Flashcard>> loadFlashcards() async {
    if (!await _flashcards.exists()) return [];
    final list = jsonDecode(await _flashcards.readAsString()) as List;
    return [for (final j in list) Flashcard.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveFlashcards(List<Flashcard> cards) =>
      _write(_flashcards, [for (final c in cards) c.toJson()]);

  Future<List<String>> loadFlashcardDecks() async {
    if (!await _flashcardDecks.exists()) return [];
    final list = jsonDecode(await _flashcardDecks.readAsString()) as List;
    return [for (final d in list) d as String];
  }

  Future<void> saveFlashcardDecks(List<String> decks) =>
      _write(_flashcardDecks, decks);

  Future<List<Flashcard>> loadReverseParked() async {
    if (!await _reverseParked.exists()) return [];
    final list = jsonDecode(await _reverseParked.readAsString()) as List;
    return [for (final j in list) Flashcard.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveReverseParked(List<Flashcard> cards) =>
      _write(_reverseParked, [for (final c in cards) c.toJson()]);

  Future<List<CardToWrite>> loadCardsToWrite() async {
    if (!await _cardsToWrite.exists()) return [];
    final list = jsonDecode(await _cardsToWrite.readAsString()) as List;
    return [for (final j in list) CardToWrite.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveCardsToWrite(List<CardToWrite> l) => _write(_cardsToWrite, [for (final c in l) c.toJson()]);

  Future<List<WeightEntry>> loadWeight() async {
    if (!await _weight.exists()) return [];
    final list = jsonDecode(await _weight.readAsString()) as List;
    return [for (final j in list) WeightEntry.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveWeight(List<WeightEntry> entries) =>
      _write(_weight, [for (final e in entries) e.toJson()]);

  Future<List<StudySession>> loadStudySessions() async {
    if (!await _study.exists()) return [];
    final list = jsonDecode(await _study.readAsString()) as List;
    return [for (final j in list) StudySession.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveStudySessions(List<StudySession> sessions) =>
      _write(_study, [for (final s in sessions) s.toJson()]);

  /// The study timer in progress, so a restart or crash doesn't lose it.
  Future<Map<String, dynamic>?> loadStudyTimer() async {
    if (!await _studyTimer.exists()) return null;
    try {
      return jsonDecode(await _studyTimer.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Pass null to clear it once the session is saved or reset.
  Future<void> saveStudyTimer(Map<String, dynamic>? timer) async {
    if (timer == null) {
      if (await _studyTimer.exists()) await _studyTimer.delete();
      return;
    }
    await _write(_studyTimer, timer);
  }

  Future<List<Paycheck>> loadPaychecks() async {
    if (!await _paychecks.exists()) return [];
    final list = jsonDecode(await _paychecks.readAsString()) as List;
    return [for (final j in list) Paycheck.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> savePaychecks(List<Paycheck> paychecks) =>
      _write(_paychecks, [for (final p in paychecks) p.toJson()]);

  Future<List<FoodEntry>> loadCalories() async {
    if (!await _calories.exists()) return [];
    final list = jsonDecode(await _calories.readAsString()) as List;
    final entries = [for (final j in list) FoodEntry.fromJson(j as Map<String, dynamic>)];
    // Backfill macros for entries logged before macro tracking was added
    var anyEnriched = false;
    for (final e in entries) {
      if (e.protein != null) continue;
      final match = commonFoodsMap[e.name.toLowerCase()];
      if (match == null || match.protein == null) continue;
      if (match.perServing) {
        e.protein = match.protein;
        e.carbs   = match.carbs;
        e.fat     = match.fat;
      } else {
        // per-unit macros stored as (macro_per_100g * unitFactor / 100)
        final factor = unitGramsMap[e.unit] ?? 1.0;
        e.protein = match.protein! * factor / 100.0;
        e.carbs   = match.carbs   != null ? match.carbs!   * factor / 100.0 : null;
        e.fat     = match.fat     != null ? match.fat!     * factor / 100.0 : null;
      }
      anyEnriched = true;
    }
    if (anyEnriched) unawaited(saveCalories(entries));
    return entries;
  }

  Future<void> saveCalories(List<FoodEntry> entries) =>
      _write(_calories, [for (final e in entries) e.toJson()]);

  Future<List<SavedMeal>> loadMeals() async {
    if (!await _meals.exists()) return [];
    final list = jsonDecode(await _meals.readAsString()) as List;
    return [for (final j in list) SavedMeal.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveMeals(List<SavedMeal> meals) =>
      _write(_meals, [for (final m in meals) m.toJson()]);

  /// Favourite foods: FoodEntry templates (quantity included; date unused).
  Future<List<FoodEntry>> loadFavouriteFoods() async {
    if (!await _favFoods.exists()) return [];
    final list = jsonDecode(await _favFoods.readAsString()) as List;
    return [for (final j in list) FoodEntry.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveFavouriteFoods(List<FoodEntry> favs) =>
      _write(_favFoods, [for (final e in favs) e.toJson()]);

  Future<List<OffProduct>> loadCustomFoods() async {
    if (!await _customFoods.exists()) return [];
    final list = jsonDecode(await _customFoods.readAsString()) as List;
    return [
      for (final j in list)
        OffProduct(
          name: (j as Map<String, dynamic>)['name'] as String,
          kcalPer100g: (j['kcal'] as num).toDouble(),
          isLocal: true,
          perServing: (j['perServing'] as bool?) ?? false,
          imageUrl: j['imageUrl'] as String?,
          protein: (j['p'] as num?)?.toDouble(),
          carbs: (j['c'] as num?)?.toDouble(),
          fat: (j['f'] as num?)?.toDouble(),
          servingName: j['servingName'] as String?,
          code: j['code'] as String?,
        ),
    ];
  }

  Future<HealthSettings> loadHealthSettings() async {
    if (!await _healthSettings.exists()) return HealthSettings();
    return HealthSettings.fromJson(jsonDecode(await _healthSettings.readAsString()) as Map<String, dynamic>);
  }

  Future<void> saveHealthSettings(HealthSettings s) =>
      _write(_healthSettings, s.toJson());

  Future<void> saveCustomFoods(List<OffProduct> foods) async {
    await _write(_customFoods, [
      for (final f in foods)
        {'name': f.name, 'kcal': f.kcalPer100g, 'perServing': f.perServing,
          if (f.imageUrl != null) 'imageUrl': f.imageUrl,
          if (f.protein != null) 'p': f.protein,
          if (f.carbs != null) 'c': f.carbs,
          if (f.fat != null) 'f': f.fat,
          if (f.servingName != null) 'servingName': f.servingName,
          // A barcode typed in by hand (not in Open Food Facts): scanning it finds this food.
          if (f.code != null) 'code': f.code},
    ]);
  }

  /// review_log.json: { "YYYY-MM-DD": [correct, total], ... }
  Future<Map<String, List<int>>> loadReviewLog() async {
    if (!await _reviewLog.exists()) return {};
    final raw = jsonDecode(await _reviewLog.readAsString()) as Map<String, dynamic>;
    return {
      for (final e in raw.entries)
        e.key: [(e.value as List)[0] as int, (e.value as List)[1] as int],
    };
  }

  Future<void> saveReviewLog(Map<String, List<int>> log) => _write(_reviewLog, log);

  File get _goals => File('$root/data/goals.json');

  Future<List<Goal>> loadGoals() async {
    if (!await _goals.exists()) return [];
    final list = jsonDecode(await _goals.readAsString()) as List;
    return [for (final j in list) Goal.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveGoals(List<Goal> goals) =>
      _write(_goals, [for (final g in goals) g.toJson()]);

  File get _exams => File('$root/data/exams.json');

  Future<List<Exam>> loadExams() async {
    if (!await _exams.exists()) return [];
    final list = jsonDecode(await _exams.readAsString()) as List;
    return [for (final j in list) Exam.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveExams(List<Exam> exams) => _write(_exams, [for (final e in exams) e.toJson()]);

  File get _noteFlags => File('$root/data/note_flags.json');

  Future<List<PlacedFlag>> loadNoteFlags() async {
    if (!await _noteFlags.exists()) return [];
    final list = jsonDecode(await _noteFlags.readAsString()) as List;
    return [for (final j in list) PlacedFlag.fromJson(j as Map<String, dynamic>)];
  }

  Future<void> saveNoteFlags(List<PlacedFlag> flags) =>
      _write(_noteFlags, [for (final f in flags) f.toJson()]);

  File get _water => File('$root/data/water.json');

  Future<Map<String, int>> loadWater() async {
    if (!await _water.exists()) return {};
    final raw = jsonDecode(await _water.readAsString()) as Map<String, dynamic>;
    return {for (final e in raw.entries) e.key: (e.value as num).toInt()};
  }

  Future<void> saveWater(Map<String, int> log) => _write(_water, log);

  File get _reselling => File('$root/data/reselling.json');
  Future<List<Map<String, dynamic>>> loadReselling() async {
    final f = _reselling;
    if (!await f.exists()) return [];
    final raw = jsonDecode(await f.readAsString());
    return (raw as List).cast<Map<String, dynamic>>();
  }
  Future<void> saveReselling(List<Map<String, dynamic>> rows) => _write(_reselling, rows);

  Future<void> saveCalendarCache(String feedId, String ics) async {
    final f = _calendarCache(feedId);
    await f.parent.create(recursive: true);
    await f.writeAsString(ics);
  }

  /// Newest .csv in imports/ by modified time.
  Future<File?> newestImport() async {
    if (!await importsDir.exists()) return null;
    final files = await importsDir
        .list()
        .where((e) => e is File && e.path.toLowerCase().endsWith('.csv'))
        .cast<File>()
        .toList();
    if (files.isEmpty) return null;
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files.first;
  }

  /// Writes via a temp file + rename so a crash never leaves half a file.
  Future<void> _write(File f, Object json) async {
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent(' ').convert(json));
    await tmp.rename(f.path);
    written[f.path] = await File(f.path).lastModified();
  }

  /// Modification time of each file as this app last wrote it, so the file
  /// watcher can tell its own saves from changes made on another device.
  final Map<String, DateTime> written = {};

  /// The rota in use, mirrored for the web version (which can't run Dart).
  Future<void> saveRotaMirror(List<RotaSession> rota) =>
      _write(File('$root/data/cache/rota_current.json'), [for (final s in rota) s.toJson()]);

  /// The built-in calisthenics routines, for the web version.
  Future<void> saveRoutinesMirror(List<Map<String, dynamic>> routines) =>
      _write(File('$root/data/cache/routines.json'), routines);
}
