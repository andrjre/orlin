import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;

import 'core/calendar.dart';
import 'core/calories.dart';
import 'core/decks.dart';
import 'core/finance.dart';
import 'core/exams.dart';
import 'core/patch.dart';
import 'core/flags.dart';
import 'core/flashcard.dart';
import 'core/reverse_cards.dart';
import 'core/goals.dart';
import 'core/gym.dart';
import 'core/local_event.dart';
import 'core/habit_import.dart';
import 'core/habit_stats.dart';
import 'core/listing.dart';
import 'core/liyals_files.dart';
import 'core/models.dart';
import 'core/keyword_graph.dart';
import 'core/natural_sort.dart';
import 'core/notes.dart';
import 'core/relist.dart';
import 'core/calisthenics.dart';
import 'core/revision.dart';
import 'core/rota.dart';
import 'core/store.dart';
import 'core/study.dart';
import 'core/tasks.dart';
import 'core/tracker.dart';
import 'core/weight.dart';

/// The colour a new deadline gets on the calendar (it can be changed there).
const deadlineRed = Color(0xFFE87070); // Palette.bad

class AppState extends ChangeNotifier {
  AppState(this.store, this.liyals);

  final DataStore store;
  final LiyalsFolders liyals;
  Map<String, Habit> habits = {};
  List<GymSession> gym = [];
  List<Task> tasks = [];
  Settings settings = Settings();
  Map<String, Map<String, String>> listingDrafts = {};
  List<LiyalsItem> liyalsItems = [];
  int listedCount = 0;
  String? liyalsNotice;
  String? liyalsError;
  List<TrackerRow> appEntries = [];
  bool loading = true;
  String? error;
  String? lastImport;

  // Study timer — lives here so it survives tab navigation
  int studyTimerSeconds = 0;
  bool studyTimerRunning = false;
  bool studyTimerCountdown = false; // false = count up, true = count down
  int studyCountdownMinutes = 25;   // target for countdown mode
  DateTime? _studySessionStart;
  Timer? _studyTimerTick;

  List<StudySession> studySessions = [];

  /// The habit the timer is timing ("Study", "Read", ...). Any active habit
  /// measured in minutes can be timed.
  String timerHabit = 'Study';

  /// The note the timer was started from (its id), or null.
  String? timerNote;

  /// Minutes studied with the timer started from note [id], including the
  /// timer now if it's on that note.
  int noteStudyMinutes(String id) =>
      studySessions.where((s) => s.note == id).fold(0, (sum, s) => sum + s.minutes) +
      (timerNote == id ? studyTimerSeconds ~/ 60 : 0);

  /// The timer button on a note: starts the Study timer for it, or pauses /
  /// resumes it when it's already on that note.
  void studyNote(String id) {
    if (timerNote == id) {
      studyTimerRunning ? pauseStudyTimer() : startStudyTimer();
      return;
    }
    if (studyTimerRunning || studyTimerSeconds > 0) return; // busy with something else
    timerHabit = 'Study';
    timerNote = id;
    startStudyTimer();
  }

  /// Habits the timer can time: active habits measured in minutes, Study first.
  List<String> get timerHabits {
    final names = [
      for (final h in habits.values)
        if (h.kind == HabitKind.time && !h.quit && !isArchived(h)) h.name,
    ];
    names.sort((a, b) => a == 'Study' ? -1 : b == 'Study' ? 1 : a.compareTo(b));
    if (!names.contains(timerHabit)) names.insert(0, timerHabit);
    return names;
  }

  /// Switch what the timer times. Only while it's at zero, so one session
  /// never mixes two habits.
  void setTimerHabit(String name) {
    if (studyTimerRunning || studyTimerSeconds > 0 || name == timerHabit) return;
    timerHabit = name;
    _persistStudyTimer(force: true);
    notifyListeners();
  }

  /// Minutes timed for [habit] on local day [day] (yyyy-mm-dd).
  int timedMinutes(String habit, String day) => studySessions
      .where((s) => s.habitName == habit && ymd(s.start.toLocal()) == day)
      .fold(0, (sum, s) => sum + s.minutes);

  // The timer works from the clock, not by counting ticks: macOS slows timers
  // in background apps, and counted ticks lost minutes. Seconds shown =
  // _studyBase + time since _studyRunningSince.
  int _studyBase = 0;
  DateTime? _studyRunningSince;

  int _studyElapsed() => _studyRunningSince == null
      ? _studyBase
      : _studyBase + DateTime.now().difference(_studyRunningSince!).inSeconds;

  void startStudyTimer() {
    _studyTimerTick?.cancel();
    _studySessionStart ??= DateTime.now().toUtc();
    _studyBase = studyTimerSeconds;
    _studyRunningSince = DateTime.now();
    _studyTimerTick = Timer.periodic(const Duration(seconds: 1), (_) {
      studyTimerSeconds = _studyElapsed();
      if (studyTimerCountdown && studyTimerSeconds >= studyCountdownMinutes * 60) {
        studyTimerSeconds = studyCountdownMinutes * 60;
        _finishStudySession();
      } else {
        // Checkpoint to disk every 10 s: a quit or crash loses at most that.
        if (studyTimerSeconds % 10 == 0) _persistStudyTimer();
        notifyListeners();
      }
    });
    studyTimerRunning = true;
    _persistStudyTimer();
    notifyListeners();
  }

  void pauseStudyTimer() {
    _studyTimerTick?.cancel();
    studyTimerSeconds = _studyElapsed();
    _studyBase = studyTimerSeconds;
    _studyRunningSince = null;
    studyTimerRunning = false;
    _persistStudyTimer();
    notifyListeners();
  }

  void resetStudyTimer() {
    _studyTimerTick?.cancel();
    studyTimerRunning = false;
    studyTimerSeconds = 0;
    _studyBase = 0;
    _studyRunningSince = null;
    _studySessionStart = null;
    timerNote = null;
    _persistStudyTimer();
    notifyListeners();
  }

  /// Sets the timer to [minutes] (for correcting it), keeping it running or paused.
  void setStudyTimerMinutes(int minutes) {
    studyTimerSeconds = (minutes.clamp(0, 600)) * 60;
    _studyBase = studyTimerSeconds;
    if (_studyRunningSince != null) _studyRunningSince = DateTime.now();
    _studySessionStart ??= DateTime.now().toUtc().subtract(Duration(seconds: studyTimerSeconds));
    _persistStudyTimer();
    notifyListeners();
  }

  void _persistStudyTimer({bool force = false}) {
    final empty = studyTimerSeconds == 0 && !studyTimerRunning && timerHabit == 'Study';
    store.saveStudyTimer(empty && !force ? null : {
      'habit': timerHabit,
      if (timerNote != null) 'note': timerNote,
      'seconds': studyTimerRunning ? _studyElapsed() : studyTimerSeconds,
      'running': studyTimerRunning,
      'start': (_studySessionStart ?? DateTime.now().toUtc()).toIso8601String(),
      'countdown': studyTimerCountdown,
      'countdownMinutes': studyCountdownMinutes,
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    }).catchError((_) {});
  }

  /// Set when a timer left running for hours came back paused.
  String? studyTimerNotice;

  // Brings back the timer from when the app last closed. A running timer keeps
  // running and counts the time the app was closed (restarts for updates no
  // longer pause it), unless it was closed for over 3 hours: then it comes
  // back paused at the last saved time, so a timer left running overnight
  // doesn't log a whole night.
  Future<void> _restoreStudyTimer() async {
    final t = await store.loadStudyTimer();
    if (t == null) return;
    timerHabit = t['habit'] as String? ?? 'Study';
    timerNote = t['note'] as String?;
    studyTimerSeconds = (t['seconds'] as num?)?.toInt() ?? 0;
    _studySessionStart = DateTime.tryParse(t['start'] as String? ?? '');
    studyTimerCountdown = t['countdown'] as bool? ?? studyTimerCountdown;
    studyCountdownMinutes = (t['countdownMinutes'] as num?)?.toInt() ?? studyCountdownMinutes;
    _studyBase = studyTimerSeconds;
    studyTimerRunning = false;
    final savedAt = DateTime.tryParse(t['savedAt'] as String? ?? '');
    if (t['running'] == true && savedAt != null) {
      final gap = DateTime.now().toUtc().difference(savedAt);
      if (gap <= const Duration(hours: 3) && !gap.isNegative) {
        studyTimerSeconds += gap.inSeconds;
        startStudyTimer();
      } else {
        studyTimerNotice = 'The timer was left running while Orlin was closed for '
            '${gap.inHours} hours, so it was paused at ${studyTimerSeconds ~/ 60} min.';
      }
    }
  }

  /// Flashcards to do today: reviews due plus today's share of new cards.
  /// The Today card and the Focus list both use this so they agree.
  ({int due, int newToday}) get flashcardsToday {
    final active = ankiCards.where((c) => !c.suspended);
    final due = active.where((c) => c.isDue && !c.isNew).length;
    final newAvail = active.where((c) => c.isNew).length;
    final newToday = math.min(
        math.max(0, newCardDailyLimit - newCardsStartedToday), newAvail);
    return (due: due, newToday: newToday);
  }

  /// Save the current session and reset the timer.
  Future<void> saveStudySession() async {
    final mins = studyTimerSeconds ~/ 60;
    if (mins > 0) await _finishStudySession();
    else resetStudyTimer();
  }

  Future<void> _finishStudySession() async {
    _studyTimerTick?.cancel();
    studyTimerRunning = false;
    final mins = studyTimerSeconds ~/ 60;
    final start = _studySessionStart ?? DateTime.now().toUtc();
    studyTimerSeconds = 0;
    _studySessionStart = null;
    final note = timerNote;
    timerNote = null;
    if (mins > 0) {
      studySessions.add(StudySession(start: start, minutes: mins,
          habit: timerHabit == 'Study' ? null : timerHabit, note: note));
      studySessions.sort((a, b) => b.start.compareTo(a.start));
      await store.saveStudySessions(studySessions);
      await _addTimedMinutesToHabit(timerHabit, mins, ymd(start.toLocal()));
    }
    _persistStudyTimer();
    notifyListeners();
  }

  /// Adds timed minutes to [habit]'s entry on [day] (on top of anything typed in).
  /// [day] is the day the session started, the day the Study card counts it on:
  /// a session paused one day and stopped the next used to land on the second day.
  Future<void> _addTimedMinutesToHabit(String habit, int mins, String day) async {
    final h = habits[habit];
    if (h == null) return;
    final old = h.entries[day];
    h.entries[day] = HabitEntry((old?.value ?? 0) + mins, old?.memo ?? '');
    await store.saveHabits(habits);
  }

  // ------------------------------------------------- correcting saved sessions

  /// Moves [habit]'s entry on [day] by [delta] minutes (never below 0), so the
  /// habit follows a session that was changed, added or deleted.
  void _shiftTimedMinutes(String habit, String day, int delta) {
    final h = habits[habit];
    if (h == null || delta == 0) return;
    final old = h.entries[day];
    final v = math.max(0, (old?.value ?? 0) + delta).toDouble();
    if (v == 0 && (old == null || old.memo.isEmpty)) {
      h.entries.remove(day);
    } else {
      h.entries[day] = HabitEntry(v, old?.memo ?? '');
    }
  }

  Future<void> _saveSessionsAndHabits() async {
    studySessions.sort((a, b) => b.start.compareTo(a.start));
    await store.saveStudySessions(studySessions);
    await store.saveHabits(habits);
    notifyListeners();
  }

  /// Replaces [old] with a session of [minutes] starting at [start] (local time).
  Future<void> editStudySession(StudySession old, {required DateTime start, required int minutes}) async {
    final i = studySessions.indexOf(old);
    if (i < 0) return;
    _checkpoint('Edit session', {UndoPart.study, UndoPart.habits});
    final next = StudySession(start: start.toUtc(), minutes: math.max(1, minutes), habit: old.habit, note: old.note);
    studySessions[i] = next;
    _shiftTimedMinutes(old.habitName, ymd(old.start.toLocal()), -old.minutes);
    _shiftTimedMinutes(next.habitName, ymd(next.start.toLocal()), next.minutes);
    await _saveSessionsAndHabits();
  }

  /// Logs time that wasn't timed: [minutes] of [habit] starting at [start] (local time).
  Future<void> logStudySession(String habit, {required DateTime start, required int minutes}) async {
    if (minutes <= 0) return;
    _checkpoint('Add session', {UndoPart.study, UndoPart.habits});
    final x = StudySession(start: start.toUtc(), minutes: minutes, habit: habit == 'Study' ? null : habit);
    studySessions.add(x);
    _shiftTimedMinutes(habit, ymd(start), minutes);
    await _saveSessionsAndHabits();
  }

  Future<void> deleteStudySession(StudySession x) async {
    if (!studySessions.contains(x)) return;
    _checkpoint('Delete session', {UndoPart.study, UndoPart.habits});
    studySessions.remove(x);
    _shiftTimedMinutes(x.habitName, ymd(x.start.toLocal()), -x.minutes);
    await _saveSessionsAndHabits();
  }

  /// One rule for deadlines: each is a task with its own calendar entry.
  /// - a done task keeps no deadline (its entry goes);
  /// - a task with a deadline gets an entry if it has none (made on the phone,
  ///   or before this rule), and follows the entry's title and date;
  /// - a deadline entry with no task (made before this rule) becomes a task,
  ///   unless it is already past.
  /// Exams (ex_) are left alone. A task linked to an event is planned for it:
  /// that is never its deadline.
  Future<void> _syncDeadlineEventTitles() async {
    var dirty = false;
    var tasksDirty = false;
    final linked = <String>{};
    for (final t in tasks) {
      if (t.done) {
        if (t.deadline != null || t.deadlineEventId != null) {
          final id = t.deadlineEventId ?? 'td_${t.id}';
          final before = localEvents.length;
          localEvents.removeWhere((e) => e.id == id);
          if (localEvents.length != before) dirty = true;
          t.deadline = null;
          t.deadlineEventId = null;
          tasksDirty = true;
        }
        continue;
      }
      if (t.eventUid != null) linked.add(localIdOf(t.eventUid!));
      // "Due by" a linked event (an old option): the event is when it's planned, not a deadline.
      if (t.deadline != null && t.deadlineEventId == null && t.eventUid != null && t.deadline == t.eventStart) {
        t.deadline = null;
        tasksDirty = true;
      }
      if (t.deadline == null) continue;
      final idx = t.deadlineEventId == null ? -1 : localEvents.indexWhere((e) => e.id == t.deadlineEventId);
      if (idx < 0) {
        final e = LocalEvent(id: t.deadlineEventId ?? 'td_${t.id}', title: t.title, start: t.deadline!,
            color: deadlineRed.toARGB32(), isDeadline: true);
        localEvents.add(e);
        t.deadlineEventId = e.id;
        dirty = tasksDirty = true;
      } else {
        final e = localEvents[idx];
        if (e.title != t.title) { e.title = t.title; dirty = true; }
        if (e.start != t.deadline) { t.deadline = e.start; tasksDirty = true; } // moved on the calendar
      }
      linked.add(t.deadlineEventId!);
    }
    for (final e in localEvents) {
      if (!e.isDeadline || e.id.startsWith('ex_') || linked.contains(e.id)) continue;
      if (e.start.isBefore(today)) continue; // past ones stay on the calendar as they were
      tasks.add(Task(id: 't${DateTime.now().microsecondsSinceEpoch}${e.id.hashCode.abs() % 1000}',
          title: e.title, created: todayKey, deadline: e.start, deadlineEventId: e.id));
      linked.add(e.id);
      tasksDirty = true;
    }
    if (dirty) await store.saveLocalEvents(localEvents);
    if (tasksDirty) await store.saveTasks(tasks);
  }

  /// Changes a deadline from the calendar: its task follows. An exam's entry
  /// only takes the colour (its date and name live with the exam).
  Future<void> editDeadline(LocalEvent e, {required String title, required DateTime start, required int color}) async {
    _checkpoint('Edit deadline', {UndoPart.events, UndoPart.tasks});
    e.color = color;
    if (!e.id.startsWith('ex_')) {
      e.title = title;
      e.start = start;
      for (final t in tasks.where((t) => t.deadlineEventId == e.id)) {
        t.title = title;
        t.deadline = start;
      }
      await store.saveTasks(tasks);
    }
    await store.saveLocalEvents(localEvents);
    notifyListeners();
  }

  /// Makes sure today's entry of every timed habit is at least the minutes
  /// timed today (sessions can arrive from the phone). It never lowers an
  /// entry and keeps its memo, so minutes typed in by hand stay.
  Future<void> _syncStudyHabit() async {
    final today = todayKey;
    var changed = false;
    for (final name in {for (final s in studySessions) s.habitName}) {
      final h = habits[name];
      if (h == null) continue;
      final total = timedMinutes(name, today);
      final old = h.entries[today];
      if (total == 0 || (old?.value ?? 0) >= total) continue;
      h.entries[today] = HabitEntry(total.toDouble(), old?.memo ?? '');
      changed = true;
    }
    if (changed) await store.saveHabits(habits);
  }

  void setStudyCountdownMinutes(int m) {
    studyCountdownMinutes = m.clamp(1, 480);
    notifyListeners();
  }

  void setStudyCountdownMode(bool countdown) {
    studyTimerCountdown = countdown;
    notifyListeners();
  }

  // ---------------------------------------------------------------- finances

  // ── workout rota ───────────────────────────────────────────────────────────

  /// The training-day cycle in use (edited copy, or the original plan).
  List<RotaSession> rota = defaultRota;

  /// Replace the whole cycle (after adding, editing, reordering or removing days).
  Future<void> saveRota(List<RotaSession> r) async {
    rota = r.isEmpty ? defaultRota : List.unmodifiable(r);
    await store.saveRota(rota);
    await store.saveRotaMirror(rota);
    notifyListeners();
  }

  /// Day 1 of the rota. Set to today the first time it's needed, then kept.
  DateTime get rotaStart {
    final saved = settings.rotaStart;
    if (saved != null) return parseYmd(saved);
    var d = today;
    if (d.weekday == DateTime.sunday) d = d.add(const Duration(days: 1));
    settings.rotaStart = ymd(d);
    store.saveSettings(settings);
    return d;
  }

  /// Today's rota session, or null on Sundays.
  /// Today's rota session, or null on Sundays and rest days.
  RotaSession? get rotaToday {
    final i = rotaIndex(rotaStart, today, rota.length);
    return i == null || isRestDay(rota[i]) ? null : rota[i];
  }

  /// Copies a built-in plan into the rota (your workouts, editable), starting
  /// today. The workouts it replaces are kept so [restorePreviousRota] can bring them back.
  Future<void> useRoutine(Routine r) async {
    await store.savePreviousRota(rota);
    settings.rotaRoutine = r.name;
    settings.rotaStart = ymd(today);
    settings.homeInstead = null;
    await store.saveSettings(settings);
    await saveRota(routineAsRota(r));
  }

  /// Back to the rota from before [useRoutine].
  /// Swaps with the kept one, so pressing it twice changes nothing.
  Future<void> restorePreviousRota() async {
    final prev = await store.loadPreviousRota();
    if (prev == null) return;
    await store.savePreviousRota(rota);
    settings.rotaRoutine = null;
    settings.rotaStart = ymd(today);
    settings.homeInstead = null;
    await store.saveSettings(settings);
    await saveRota(prev);
  }

  /// What today's workout actually is: the rota's session, or the home routine
  /// picked because the gym isn't happening today.
  RotaSession? get sessionToday {
    final s = rotaToday;
    if (s == null || !s.gym || !doingHomeToday) return s;
    return homeFor(s) ?? s;
  }

  bool get doingHomeToday =>
      (settings.homeInstead ?? '').startsWith('$todayKey|') && rotaToday?.home != null;

  /// Do today's gym session at home ([title] = which home routine), or null to go back to the gym.
  Future<void> setHomeInstead(String? title) async {
    settings.homeInstead = title == null ? null : '$todayKey|$title';
    await store.saveSettings(settings);
    notifyListeners();
  }

  /// Rota day number (1-8) for [day], or null on Sundays.
  int? rotaDayNumber(DateTime day) {
    final i = rotaIndex(rotaStart, day, rota.length);
    return i == null ? null : i + 1;
  }

  /// Make today rota day [index] (0-based). No-op on Sundays.
  Future<void> setRotaToday(int index) async {
    final cur = rotaIndex(rotaStart, today, rota.length);
    if (cur == null || cur == index) return;
    await shiftRota(index - cur);
  }

  /// Nudge which rota day today is (after a missed or extra session).
  Future<void> shiftRota(int delta) async {
    settings.rotaStart = ymd(shiftRotaStart(rotaStart, delta));
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setCexHourlyRate(double rate) async {
    settings.cexHourlyRate = rate;
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> addPaycheck(Paycheck p) async {
    _checkpoint('Add paycheck', {UndoPart.paychecks});
    paychecks.add(p);
    paychecks.sort((a, b) => b.date.compareTo(a.date));
    await store.savePaychecks(paychecks);
    notifyListeners();
  }

  Future<void> deletePaycheck(String id) async {
    _checkpoint('Delete paycheck', {UndoPart.paychecks});
    paychecks.removeWhere((p) => p.id == id);
    await store.savePaychecks(paychecks);
    notifyListeners();
  }

  /// Meal for a food logged now, by time of day (same rule as the phone).
  static String guessMeal([DateTime? at]) {
    final h = (at ?? DateTime.now()).hour;
    return h < 10 ? 'breakfast' : h < 15 ? 'lunch' : h < 20 ? 'dinner' : 'snack';
  }

  /// Every food sits in a meal. Entries without one (older quick-adds) get the
  /// meal for the time they were logged (ids are ms timestamps), else snack.
  Future<void> _fileUnassignedFoods() async {
    var changed = false;
    for (final e in foodLog) {
      if (e.meal != null) continue;
      final ms = int.tryParse(e.id);
      e.meal = ms != null && ms > 1000000000000 ? guessMeal(DateTime.fromMillisecondsSinceEpoch(ms)) : 'snack';
      changed = true;
    }
    if (changed) await store.saveCalories(foodLog);
  }

  Future<void> addFoodEntry(FoodEntry e) async {
    _checkpoint('Log food', {UndoPart.food, UndoPart.habits});
    e.meal ??= guessMeal();
    foodLog.add(e);
    await store.saveCalories(foodLog);
    await _syncCaloriesHabit(dates: {e.date});
    notifyListeners();
  }

  Future<void> deleteFoodEntry(String id) async {
    _checkpoint('Delete food', {UndoPart.food, UndoPart.habits});
    final date = foodLog.firstWhere((e) => e.id == id, orElse: () => throw StateError('not found')).date;
    foodLog.removeWhere((e) => e.id == id);
    await store.saveCalories(foodLog);
    await _syncCaloriesHabit(dates: {date});
    notifyListeners();
  }

  /// Moves entries [ids] to [date]. [meal] null keeps each entry's own meal.
  Future<void> moveFoodEntries(Set<String> ids, String date, {String? meal}) async {
    _checkpoint('Move food', {UndoPart.food, UndoPart.habits});
    final touched = <String>{date};
    for (final e in foodLog.where((e) => ids.contains(e.id))) {
      touched.add(e.date);
      e.date = date;
      if (meal != null) e.meal = meal;
    }
    await store.saveCalories(foodLog);
    await _syncCaloriesHabit(dates: touched);
    notifyListeners();
  }

  /// Copies entries [ids] to [date]. [meal] null keeps each entry's own meal.
  Future<void> copyFoodEntries(Set<String> ids, String date, {String? meal}) async {
    _checkpoint('Copy food', {UndoPart.food, UndoPart.habits});
    final now = DateTime.now().millisecondsSinceEpoch;
    var i = 0;
    final copies = [
      for (final e in foodLog.where((e) => ids.contains(e.id)))
        FoodEntry(
          id: '${now}_c${i++}', date: date, name: e.name, meal: meal ?? e.meal,
          kcal: e.kcal, quantity: e.quantity, unit: e.unit,
          protein: e.protein, carbs: e.carbs, fat: e.fat,
        ),
    ];
    foodLog.addAll(copies);
    await store.saveCalories(foodLog);
    await _syncCaloriesHabit(dates: {date});
    notifyListeners();
  }

  Future<void> deleteFoodEntries(Set<String> ids) async {
    _checkpoint('Delete food', {UndoPart.food, UndoPart.habits});
    final dates = foodLog.where((e) => ids.contains(e.id)).map((e) => e.date).toSet();
    foodLog.removeWhere((e) => ids.contains(e.id));
    await store.saveCalories(foodLog);
    await _syncCaloriesHabit(dates: dates);
    notifyListeners();
  }

  Future<void> saveHealthSettings(HealthSettings s) async {
    healthSettings = s;
    await store.saveHealthSettings(s);
    notifyListeners();
  }

  Future<void> editFoodEntry(String id, double newQty) async {
    _checkpoint('Change amount', {UndoPart.food, UndoPart.habits});
    final entry = foodLog.firstWhere((e) => e.id == id, orElse: () => throw StateError('not found'));
    entry.quantity = newQty;
    await store.saveCalories(foodLog);
    await _syncCaloriesHabit(dates: {entry.date});
    notifyListeners();
  }

  /// Writes calorie totals for all affected dates into any habit with unit 'cal'.
  Future<void> _syncCaloriesHabit({Set<String>? dates}) async {
    final affectedDates = dates ?? foodLog.map((e) => e.date).toSet();
    var changed = false;
    for (final date in affectedDates) {
      final total = foodLog
          .where((e) => e.date == date)
          .fold(0.0, (s, e) => s + e.total)
          .round();
      for (final h in habits.values) {
        if (h.unit.toLowerCase() == 'cal') {
          h.entries[date] = HabitEntry(total.toDouble());
          changed = true;
        }
      }
    }
    if (changed) await store.saveHabits(habits);
  }

  Future<void> saveCustomFood(OffProduct p) async {
    if (p.isLocal) return; // only save OFF results
    if (customFoods.any((f) => f.name.toLowerCase() == p.name.toLowerCase())) return;
    customFoods = [...customFoods, p];
    await store.saveCustomFoods(customFoods);
    notifyListeners();
  }

  Future<void> addFoodEntries(List<FoodEntry> entries) async {
    _checkpoint('Log food', {UndoPart.food, UndoPart.habits});
    for (final e in entries) {
      e.meal ??= guessMeal();
    }
    foodLog.addAll(entries);
    await store.saveCalories(foodLog);
    await _syncCaloriesHabit(dates: entries.map((e) => e.date).toSet());
    notifyListeners();
  }

  /// Saves [e] (with its quantity) as a favourite. Same food at the same
  /// quantity is kept once.
  Future<void> addFavourite(FoodEntry e) async {
    favouriteFoods.removeWhere((f) => f.name == e.name && f.unit == e.unit && f.quantity == e.quantity);
    favouriteFoods.add(FoodEntry(
      id: 'fav${DateTime.now().millisecondsSinceEpoch}', date: '', name: e.name,
      kcal: e.kcal, quantity: e.quantity, unit: e.unit,
      protein: e.protein, carbs: e.carbs, fat: e.fat,
    ));
    await store.saveFavouriteFoods(favouriteFoods);
    notifyListeners();
  }

  Future<void> removeFavourite(String id) async {
    favouriteFoods.removeWhere((f) => f.id == id);
    await store.saveFavouriteFoods(favouriteFoods);
    notifyListeners();
  }

  Future<void> setFavouriteQty(String id, double qty) async {
    for (final f in favouriteFoods) {
      if (f.id == id) f.quantity = qty;
    }
    await store.saveFavouriteFoods(favouriteFoods);
    notifyListeners();
  }

  Future<void> saveMeal(SavedMeal meal) async {
    savedMeals.removeWhere((m) => m.id == meal.id);
    savedMeals.add(meal);
    await store.saveMeals(savedMeals);
    notifyListeners();
  }

  Future<void> deleteMeal(String id) async {
    savedMeals.removeWhere((m) => m.id == id);
    await store.saveMeals(savedMeals);
    notifyListeners();
  }

  Future<void> addWater(String date, int ml) async {
    _checkpoint('Add water', {UndoPart.water});
    waterLog[date] = (waterLog[date] ?? 0) + ml;
    await store.saveWater(waterLog);
    notifyListeners();
  }

  Future<void> removeWater(String date, int ml) async {
    _checkpoint('Remove water', {UndoPart.water});
    final cur = waterLog[date] ?? 0;
    final next = (cur - ml).clamp(0, 99999);
    if (next == 0) waterLog.remove(date); else waterLog[date] = next;
    await store.saveWater(waterLog);
    notifyListeners();
  }

  // Goals
  Future<void> addGoal(Goal g) async {
    _checkpoint('Add goal', {UndoPart.goals});
    goals.add(g);
    await store.saveGoals(goals);
    notifyListeners();
  }

  Future<void> updateGoal(Goal g) async {
    _checkpoint('Edit goal', {UndoPart.goals});
    final i = goals.indexWhere((x) => x.id == g.id);
    if (i >= 0) goals[i] = g;
    await store.saveGoals(goals);
    notifyListeners();
  }

  Future<void> deleteGoal(String id) async {
    _checkpoint('Delete goal', {UndoPart.goals});
    goals.removeWhere((g) => g.id == id);
    await store.saveGoals(goals);
    notifyListeners();
  }

  /// What tracked goals read (habits, workouts, cards, liyals profit, weight).
  GoalData get goalData => GoalData(
        habits: habits.values.toList(),
        workoutDays: [for (final g in gym) g.date],
        cardsByDay: {for (final e in reviewLog.entries) e.key: e.value[1]},
        profitByDay: () {
          final m = <String, double>{};
          for (final r in appEntries) {
            if (r.sold == null || r.profit == null || !r.isSold) continue;
            final k = ymd(dayOnly(r.sold!));
            m[k] = (m[k] ?? 0) + r.profit!;
          }
          return m;
        }(),
        weights: [for (final w in weightEntries) (w.date, w.kg)],
      );

  GoalProgress goalProgressOf(Goal g) => goalProgress(g, goalData, today);

  /// "Revise today" for each exam in the next [revisionWindow] days, soonest first.
  List<RevisionPlan> get revisionPlans {
    final t = ymd(today);
    final soon = exams.where((e) {
      final d = parseYmd(e.date).difference(today).inDays;
      return d >= 0 && d <= revisionWindow;
    }).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    if (soon.isEmpty) return const [];
    final noteMaps = [for (final n in notes) {'id': n.id, 'title': n.title, 'folder': n.folder}];
    final sessions = [for (final s in studySessions) if (s.note != null) s.toJson()];
    final cards = [for (final c in ankiCards) if (c.id.startsWith('kw_')) c.toJson()];
    final kws = [for (final k in keywords) k.toJson()];
    final flags = [for (final f in noteFlags) f.toJson()];
    return [
      for (final e in soon)
        revisionPlan(
          exam: e.toJson(),
          notes: noteMaps,
          folderDecks: settings.folderDecks,
          decks: allDecks,
          sessions: sessions,
          cards: cards,
          keywords: kws,
          flags: flags,
          today: t,
        ),
    ].whereType<RevisionPlan>().toList();
  }

  /// Body weight now (latest entry), for new weight goals.
  double? get latestKg {
    if (weightEntries.isEmpty) return null;
    return ([...weightEntries]..sort((a, b) => a.date.compareTo(b.date))).last.kg;
  }

  // Notes & keywords
  List<Note> notes = [];
  List<Keyword> keywords = [];

  // Flashcards (Anki imports + keyword-sourced)
  List<Flashcard> ankiCards = [];
  /// Reverse twins set aside while their deck has reverse off (core/reverse_cards.dart).
  List<Flashcard> reverseParked = [];
  List<String> flashcardDecks = [];
  List<WeightEntry> weightEntries = [];
  List<Paycheck> paychecks = [];
  List<FoodEntry> foodLog = [];
  List<SavedMeal> savedMeals = [];
  List<OffProduct> customFoods = [];
  List<FoodEntry> favouriteFoods = [];
  HealthSettings healthSettings = HealthSettings();

  // Review log: date string → [correct, total]
  Map<String, List<int>> reviewLog = {};

  // Water log: date string → ml logged
  Map<String, int> waterLog = {};
  List<Goal> goals = [];
  /// Flags dropped on notes (data/note_flags.json).
  List<PlacedFlag> noteFlags = [];
  /// Exams with the deck that covers each (data/exams.json).
  List<Exam> exams = [];

  static const int newCardDailyLimit = 20;

  // Habit ordering (names in display order; habits not in list keep auto-sort)
  List<String> _habitOrder = [];
  List<String> _taskOrder  = [];

  // Calendar
  List<CalendarEvent> calendarEvents = [];
  List<LocalEvent> localEvents = [];
  DateTime? calendarLastFetch;
  String? calendarError;
  Timer? _calendarTimer;

  DateTime get today => dayOnly(DateTime.now());
  String get todayKey => ymd(today);

  Future<void> init() async {
    try {
      // Phone changes that arrived while Orlin was closed. Never fatal: if the
      // folder can't be read, the rest still loads and it is retried every 5 s.
      try {
        await _applyInbox();
      } catch (_) {}
      habits = await store.loadHabits();
      gym = await store.loadGym();
      tasks = await store.loadTasks();
      settings = await store.loadSettings();
      listingDrafts = await store.loadListings();
      notes = await store.loadNotes();
      keywords = await store.loadKeywords();
      localEvents = await store.loadLocalEvents();
      rota = await store.loadRota() ?? defaultRota;
      unawaited(store.saveRotaMirror(rota));
      unawaited(store.saveRoutinesMirror(routinesJson()));
      _habitOrder = await store.loadHabitOrder();
      _taskOrder  = await store.loadTaskOrder();
      ankiCards = await store.loadFlashcards();
      await _syncKeywordNames(notes); // after cards are loaded: it may save them
      flashcardDecks = await store.loadFlashcardDecks();
      cardsToWrite = await store.loadCardsToWrite();
      reverseParked = await store.loadReverseParked();
      await _syncReverse();
      weightEntries = await store.loadWeight();
      studySessions = await store.loadStudySessions();
      await _restoreStudyTimer();
      paychecks = await store.loadPaychecks();
      foodLog = await store.loadCalories();
      await _fileUnassignedFoods();
      savedMeals = await store.loadMeals();
      customFoods = await store.loadCustomFoods();
      favouriteFoods = await store.loadFavouriteFoods();
      healthSettings = await store.loadHealthSettings();
      reviewLog = await store.loadReviewLog();
      waterLog = await store.loadWater();
      goals = await store.loadGoals();
      noteFlags = await store.loadNoteFlags();
      exams = await store.loadExams();
      appEntries = (await store.loadReselling()).map(TrackerRow.fromJson).toList();
      await syncRelists();
      if (habits.isEmpty) await importLatest();
      await _syncDeadlineEventTitles();
      await _syncRepeatTasks();
      await _syncCaloriesHabit();
      await _syncStudyHabit();
      await _syncWorkoutHabit(todayKey, clear: false);
      await _loadCalendarCache();
      await _refreshTaskEventSnapshots();
      await refreshLiyals();
      _watchLiyals();
      _startCalendarTimer();
      _tasksMtime = await store.tasksFile.exists() ? await store.tasksFile.lastModified() : null;
      _habitsMtime = await store.habitsFile.exists() ? await store.habitsFile.lastModified() : null;
      _watchDataFiles();
      _startPiSync();
      unawaited(_pullFromPi());
    } catch (e) {
      error = '$e';
    }
    loading = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------- undo (Cmd+Z)

  /// Undo for changes made in the app (not typing in a text field, which has its
  /// own undo). Each user action records a snapshot of the data it touches
  /// before changing it; undo puts that snapshot back and saves it. Actions that
  /// call other actions (deleting a task also deletes its deadline event) land in
  /// one step: snapshots taken within 400 ms join the same step.
  final List<_UndoStep> _undo = [];
  DateTime? _undoOpenUntil;
  /// The page on screen (the shell's index). Each undo step remembers the page
  /// it was made on, and Cmd+Z only undoes steps made on the page you're on.
  int page = -1;
  bool get canUndo => _undo.isNotEmpty;
  String? get undoLabel => _undo.isEmpty ? null : _undo.last.label;

  void _checkpoint(String label, Set<UndoPart> parts) {
    if (_undoing || loading) return;
    final now = DateTime.now();
    final open = _undoOpenUntil != null && now.isBefore(_undoOpenUntil!) && _undo.isNotEmpty
        && _undo.last.page == page;
    _undoOpenUntil = now.add(const Duration(milliseconds: 400));
    if (open) {
      final step = _undo.last;
      for (final part in parts) {
        step.data.putIfAbsent(part, () => _dump(part));
      }
      return;
    }
    _undo.add(_UndoStep(label, page, {for (final part in parts) part: _dump(part)}));
    if (_undo.length > 40) _undo.removeAt(0);
  }

  bool _undoing = false;

  /// The step Cmd+Z on [page] would undo: the newest one made on that page,
  /// unless a newer step from another page changed the same data (undoing it
  /// would then wipe that later change too).
  int _undoIndexFor(int page) {
    for (var i = _undo.length - 1; i >= 0; i--) {
      if (_undo[i].page != page) continue;
      final parts = _undo[i].data.keys.toSet();
      for (var j = i + 1; j < _undo.length; j++) {
        if (_undo[j].data.keys.any(parts.contains)) return -1;
      }
      return i;
    }
    return -1;
  }

  /// Reverts the last action made on [page] (default: the page on screen).
  /// Returns its label, or null if there was nothing to undo there.
  Future<String?> undo({int? page}) async {
    final i = _undoIndexFor(page ?? this.page);
    if (i < 0) return null;
    final step = _undo.removeAt(i);
    _undoOpenUntil = null;
    _undoing = true;
    try {
      for (final e in step.data.entries) {
        await _restore(e.key, e.value);
      }
    } finally {
      _undoing = false;
    }
    if (step.data.containsKey(UndoPart.tasks)) await syncRelists();
    if (step.data.containsKey(UndoPart.events)) await _syncRepeatTasks();
    notifyListeners();
    return step.label;
  }

  String _dump(UndoPart part) => jsonEncode(switch (part) {
        UndoPart.habits => [for (final h in habits.values) h.toJson()],
        UndoPart.tasks => [for (final t in tasks) t.toJson()],
        UndoPart.food => [for (final e in foodLog) e.toJson()],
        UndoPart.gym => [for (final g in gym) g.toJson()],
        UndoPart.events => [for (final e in localEvents) e.toJson()],
        UndoPart.paychecks => [for (final x in paychecks) x.toJson()],
        UndoPart.water => waterLog,
        UndoPart.weight => [for (final w in weightEntries) w.toJson()],
        UndoPart.cards => [for (final c in ankiCards) c.toJson()],
        UndoPart.goals => [for (final g in goals) g.toJson()],
        UndoPart.settings => settings.toJson(),
        UndoPart.flags => [for (final f in noteFlags) f.toJson()],
        // Notes as their file text; restoring only brings back deleted notes and
        // old folders (note text has the editor's own undo).
        UndoPart.notes => {for (final n in notes) n.id: n.toFileContent()},
        UndoPart.keywords => [for (final k in keywords) k.toJson()],
        UndoPart.study => [for (final x in studySessions) x.toJson()],
      });

  Future<void> _restore(UndoPart part, String json) async {
    final j = jsonDecode(json);
    List<Map<String, dynamic>> rows() => [for (final x in j as List) x as Map<String, dynamic>];
    switch (part) {
      case UndoPart.habits:
        // In place, so screens holding a Habit stay live (as on reload).
        final fresh = [for (final r in rows()) Habit.fromJson(r)];
        final next = <String, Habit>{};
        for (final f in fresh) {
          final cur = habits[f.name];
          if (cur != null) {
            cur.refreshFrom(f);
            next[f.name] = cur;
          } else {
            next[f.name] = f;
          }
        }
        habits = next;
        await store.saveHabits(habits);
      case UndoPart.tasks:
        tasks = [for (final r in rows()) Task.fromJson(r)];
        await store.saveTasks(tasks);
      case UndoPart.food:
        foodLog = [for (final r in rows()) FoodEntry.fromJson(r)];
        await store.saveCalories(foodLog);
      case UndoPart.gym:
        gym = [for (final r in rows()) GymSession.fromJson(r)];
        await store.saveGym(gym);
      case UndoPart.events:
        localEvents = [for (final r in rows()) LocalEvent.fromJson(r)];
        await store.saveLocalEvents(localEvents);
      case UndoPart.paychecks:
        paychecks = [for (final r in rows()) Paycheck.fromJson(r)];
        await store.savePaychecks(paychecks);
      case UndoPart.water:
        waterLog = {for (final e in (j as Map<String, dynamic>).entries) e.key: (e.value as num).toInt()};
        await store.saveWater(waterLog);
      case UndoPart.weight:
        weightEntries = [for (final r in rows()) WeightEntry.fromJson(r)];
        await store.saveWeight(weightEntries);
      case UndoPart.cards:
        ankiCards = [for (final r in rows()) Flashcard.fromJson(r)];
        await store.saveFlashcards(ankiCards);
        await _syncReverse();
      case UndoPart.goals:
        goals = [for (final r in rows()) Goal.fromJson(r)];
        await store.saveGoals(goals);
      case UndoPart.settings:
        settings = Settings.fromJson(j as Map<String, dynamic>);
        await store.saveSettings(settings);
      case UndoPart.notes:
        final byId = {for (final n in notes) n.id: n};
        for (final e in (j as Map<String, dynamic>).entries) {
          final was = Note.fromFile(e.key, e.value as String);
          final cur = byId[e.key];
          if (cur == null) {
            notes.add(was);
            await store.saveNote(was);
          } else if (cur.folder != was.folder) {
            cur.folder = was.folder;
            await store.saveNote(cur);
          }
        }
        notesRev++;
      case UndoPart.keywords:
        keywords = [for (final r in rows()) Keyword.fromJson(r)];
        await store.saveKeywords(keywords);
      case UndoPart.study:
        studySessions = [for (final r in rows()) StudySession.fromJson(r)];
        await store.saveStudySessions(studySessions);
      case UndoPart.flags:
        noteFlags = [for (final r in rows()) PlacedFlag.fromJson(r)];
        lastFlagChange = DateTime.now();
        await store.saveNoteFlags(noteFlags);
    }
  }

  // ---------------------------------------------------------------- refresh

  /// Reloads all data files from disk and refetches every calendar feed.
  Future<void> refresh() async {
    try {
      habits = await store.loadHabits();
      gym = await store.loadGym();
      tasks = await store.loadTasks();
      settings = await store.loadSettings();
      notes = await store.loadNotes();
      keywords = await store.loadKeywords();
      localEvents = await store.loadLocalEvents();
      rota = await store.loadRota() ?? defaultRota;
      unawaited(store.saveRotaMirror(rota));
      unawaited(store.saveRoutinesMirror(routinesJson()));
      _habitOrder = await store.loadHabitOrder();
      _taskOrder  = await store.loadTaskOrder();
      ankiCards = await store.loadFlashcards();
      await _syncKeywordNames(notes); // after cards are loaded: it may save them
      flashcardDecks = await store.loadFlashcardDecks();
      cardsToWrite = await store.loadCardsToWrite();
      reverseParked = await store.loadReverseParked();
      await _syncReverse();
      weightEntries = await store.loadWeight();
      studySessions = await store.loadStudySessions();
      paychecks = await store.loadPaychecks();
      foodLog = await store.loadCalories();
      await _fileUnassignedFoods();
      savedMeals = await store.loadMeals();
      customFoods = await store.loadCustomFoods();
      favouriteFoods = await store.loadFavouriteFoods();
      healthSettings = await store.loadHealthSettings();
      reviewLog = await store.loadReviewLog();
      waterLog = await store.loadWater();
      goals = await store.loadGoals();
      noteFlags = await store.loadNoteFlags();
      exams = await store.loadExams();
      await _syncCaloriesHabit();
      await _syncStudyHabit();
      await _syncWorkoutHabit(todayKey, clear: false);
      await refreshCalendar();
    } catch (_) {}
    notifyListeners();
  }

  // ---------------------------------------------------------------- import

  /// Merges the newest CSV in imports/ and rebuilds gym sessions parsed from Workout memos.
  Future<String> importLatest() async {
    final f = await store.newestImport();
    if (f == null) return 'No CSV found in ${store.importsDir.path}';
    final r = mergeHabitCsv(habits, await f.readAsString(), await store.loadMeta());
    gym = rebuildFromHabit(gym, habits['Workout']);
    await store.saveHabits(habits);
    await store.saveGym(gym);
    final name = f.uri.pathSegments.last;
    lastImport = '$name: $r';
    notifyListeners();
    return 'Imported $name ($r)';
  }

  Future<void> openImportsFolder() async {
    await store.importsDir.create(recursive: true);
    if (Platform.isMacOS) await Process.run('open', [store.importsDir.path]);
  }

  // ---------------------------------------------------------------- habits

  bool isArchived(Habit h) {
    if (settings.archived.contains(h.name)) return true;
    if (settings.pinned.contains(h.name) || h.entries.isEmpty) return false;
    return !isActive(h, today);
  }

  List<Habit> get activeHabits => _sorted(habits.values.where((h) => !isArchived(h)));
  List<Habit> get archivedHabits => _sorted(habits.values.where(isArchived));

  /// Habits shown on Today: active, not quit habits, in user-defined order.
  List<Habit> get todayHabits {
    final base = activeHabits.where((h) => !h.quit).toList();
    if (_habitOrder.isEmpty) {
      return base
        ..sort((a, b) {
          final big = (a.kind == HabitKind.check ? 1 : 0).compareTo(b.kind == HabitKind.check ? 1 : 0);
          return big != 0 ? big : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    }
    final ordered = <Habit>[];
    for (final name in _habitOrder) {
      final h = base.firstWhere((x) => x.name == name, orElse: () => Habit(name: ''));
      if (h.name.isNotEmpty) ordered.add(h);
    }
    // Append any habits not yet in the saved order
    for (final h in base) {
      if (!_habitOrder.contains(h.name)) ordered.add(h);
    }
    return ordered;
  }

  Future<void> reorderHabits(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    final order = todayHabits.map((h) => h.name).toList();
    final item = order.removeAt(oldIndex);
    order.insert(newIndex, item);
    _habitOrder = order;
    notifyListeners();
    return store.saveHabitOrder(order);
  }

  /// Longest current streak first.
  List<Habit> _sorted(Iterable<Habit> hs) => hs.toList()
    ..sort((a, b) {
      final s = currentStreak(b, today).compareTo(currentStreak(a, today));
      return s != 0 ? s : a.name.compareTo(b.name);
    });

  HabitEntry? entryToday(Habit h) => h.entries[todayKey];
  HabitEntry? entryOn(Habit h, String dk) => h.entries[dk];

  Future<void> setOn(Habit h, double value, String dk, {double? before}) async {
    _checkpoint('Change ${h.name.trim()}', {UndoPart.habits});
    final old = h.entries[dk];
    // A habit with parts: a full tick ticks every part, clearing clears them.
    var parts = old?.parts ?? const <String>[];
    if (usesParts(h, dk)) {
      if (value <= 0) {
        parts = const [];
      } else if (value >= h.parts.length) {
        parts = List.of(h.parts);
      } else {
        parts = parts.take(value.toInt()).toList();
      }
    }
    if (value <= 0 && (old == null || old.memo.isEmpty)) {
      h.entries.remove(dk);
    } else {
      h.entries[dk] = HabitEntry(value < 0 ? 0 : value, old?.memo ?? '', parts, before);
    }
    await store.saveHabits(habits);
    notifyListeners();
  }

  /// Whether [h] is split into parts on day [dk] (days before the parts were
  /// added are plain ticks).
  bool usesParts(Habit h, String dk) => h.parts.isNotEmpty && identical(h.asOf(dk), h);

  /// Ticks or unticks one part of [h] on day [dk]; the value is the parts done.
  Future<void> togglePart(Habit h, String part, String dk) async {
    _checkpoint('${h.name.trim()}: $part', {UndoPart.habits});
    final old = h.entries[dk];
    final done = {...?old?.parts};
    if (!done.remove(part)) done.add(part);
    final ordered = [for (final p in h.parts) if (done.contains(p)) p];
    if (ordered.isEmpty && (old == null || old.memo.isEmpty)) {
      h.entries.remove(dk);
    } else {
      h.entries[dk] = HabitEntry(ordered.length.toDouble(), old?.memo ?? '', ordered);
    }
    await store.saveHabits(habits);
    notifyListeners();
  }

  /// Sets today's value (0 clears the day). Keeps any memo.
  Future<void> setToday(Habit h, double value) => setOn(h, value, todayKey);

  Future<void> toggleOn(Habit h, String dk) {
    // Part-way there: the tick completes it. Only a completed day goes back to 0.
    // Judged by the goal that applied on that day (see Habit.history).
    // Unticking a day that a tick filled goes back to what was there before
    // (49 min of Study stays 49 min), not to nothing.
    final v = h.asOf(dk);
    final e = entryOn(h, dk);
    final done = goalHit(v, e);
    final target = (v.kind == HabitKind.check) ? 1.0 : (v.goal ?? 1);
    if (done) return setOn(h, e?.before ?? 0, dk);
    final now = e?.value ?? 0;
    return setOn(h, target, dk, before: now > 0 && v.kind != HabitKind.check ? now : null);
  }

  /// Check habits flip between done and not done; goal habits jump to the goal or back to 0.
  Future<void> toggleToday(Habit h) => toggleOn(h, todayKey);

  Future<void> stepOn(Habit h, double delta, String dk) =>
      setOn(h, ((entryOn(h, dk)?.value ?? 0) + delta).clamp(0, double.infinity).toDouble(), dk);

  Future<void> stepToday(Habit h, double delta) => stepOn(h, delta, todayKey);

  Future<void> createHabit({
    required String name,
    required String emoji,
    required HabitKind kind,
    double? goal,
    required int color,
    HabitPeriod period = HabitPeriod.day,
    int target = 1,
  }) async {
    _checkpoint('New habit', {UndoPart.habits, UndoPart.settings});
    final n = name.trim();
    if (n.isEmpty || habits.containsKey(n)) return;
    habits[n] = Habit(
      name: n,
      emoji: emoji.trim(),
      unit: kind == HabitKind.time ? 'min' : '',
      goal: kind == HabitKind.check ? 1 : goal,
      color: color,
      period: period,
      // Days a week / month on which the daily goal is met.
      target: period == HabitPeriod.day ? 1 : target.clamp(1, period == HabitPeriod.week ? 7 : 31),
    );
    settings.pinned.add(n);
    settings.archived.remove(n);
    await store.saveHabits(habits);
    await store.saveSettings(settings);
    notifyListeners();
  }

  /// Change a habit's name, emoji and daily goal. Renaming carries its
  /// history, order, pin and archive state over to the new name.
  /// Returns false if the new name is empty or already taken.
  Future<bool> editHabit(Habit h,
      {required String name, required String emoji, double? goal, String? unit, List<String>? parts,
      HabitPeriod? period, int? target}) async {
    _checkpoint('Edit ${h.name.trim()}', {UndoPart.habits, UndoPart.settings});
    final n = name.trim();
    if (n.isEmpty || (n != h.name && habits.containsKey(n))) return false;
    final old = h.name;
    h.emoji = emoji.trim();
    if (period != null) {
      h.period = period;
      h.target = period == HabitPeriod.day ? 1 : (target ?? h.target).clamp(1, period == HabitPeriod.week ? 7 : 31);
    }
    if (parts != null) {
      // Parts set the goal: one per part, no unit. Removing them makes it a tick habit again.
      final ps = [for (final p in parts) if (p.trim().isNotEmpty) p.trim()].toSet().toList();
      if (!sameParts(ps, h.parts)) {
        if (ps.isNotEmpty) {
          goal = ps.length.toDouble();
          unit = '';
        } else if (h.parts.isNotEmpty) {
          goal = 1;
          unit = '';
        }
        h.parts
          ..clear()
          ..addAll(ps);
      }
    }
    // A tick habit becomes a count habit by giving it a goal above 1 (e.g. 2 a day).
    final hasAmount = h.kind != HabitKind.check || (unit != null && unit.trim().isNotEmpty) ||
        (goal != null && goal != (h.goal ?? 1)) || h.parts.isNotEmpty;
    if (goal != null && goal > 0 && hasAmount) {
      var u = unit?.trim() ?? h.unit;
      if (const {'mins', 'minute', 'minutes'}.contains(u.toLowerCase())) u = 'min';
      // Goal or unit change from today on; earlier days keep theirs (Habit.history).
      if (u != h.unit || goal != h.goal) h.changeGoal(from: todayKey, unit: u, goal: goal);
    }
    if (n != old) {
      habits.remove(old);
      h.name = n;
      habits[n] = h;
      if (settings.pinned.remove(old)) settings.pinned.add(n);
      if (settings.archived.remove(old)) settings.archived.add(n);
      _habitOrder = [for (final x in _habitOrder) x == old ? n : x];
      await store.saveHabitOrder(_habitOrder);
      await store.saveSettings(settings);
    }
    await store.saveHabits(habits);
    notifyListeners();
    return true;
  }

  Future<void> setTyping(TypingPrefs t) async {
    settings.typing = t;
    notifyListeners();
    await store.saveSettings(settings);
  }

  Future<void> setCursor(CursorPrefs c) async {
    settings.cursor = c;
    notifyListeners();
    await store.saveSettings(settings);
  }

  Future<void> archive(Habit h) async {
    _checkpoint('Archive ${h.name.trim()}', {UndoPart.settings});
    settings.archived.add(h.name);
    settings.pinned.remove(h.name);
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> unarchive(Habit h) async {
    _checkpoint('Unarchive ${h.name.trim()}', {UndoPart.settings});
    settings.archived.remove(h.name);
    settings.pinned.add(h.name);
    await store.saveSettings(settings);
    notifyListeners();
  }

  /// Removes the habit and its history from the dashboard. A later Habit-app import would bring it back.
  Future<void> deleteHabit(Habit h) async {
    _checkpoint('Delete ${h.name.trim()}', {UndoPart.habits, UndoPart.settings});
    habits.remove(h.name);
    settings.archived.remove(h.name);
    settings.pinned.remove(h.name);
    await store.saveHabits(habits);
    await store.saveSettings(settings);
    notifyListeners();
  }

  // ---------------------------------------------------------------- tasks

  /// Relist reminders ("Relist <item>: 15% off"): open ones plus those ticked
  /// today. They live on Finances › Spreadsheet, not in the task list.
  List<Task> get relistTasks =>
      tasks.where((t) => t.isRelist && t.visibleOn(todayKey)).toList()
        ..sort((a, b) => (a.done ? 1 : 0).compareTo(b.done ? 1 : 0));

  List<Task> get todayTasks {
    // Relists are kept out of the task list, Focus and event linking.
    // Tasks planned for an event on a later day wait for that day (see plannedTasks).
    // Tasks with a deadline live on the Deadlines tab, not here.
    final base = tasks.where((t) =>
        !t.isRelist && t.visibleOn(todayKey) && !_plannedLater(t) && (t.done || t.deadline == null)).toList();
    final undone = base.where((t) => !t.done).toList();
    final done   = base.where((t) =>  t.done).toList();
    // Newest first: ids carry the creation time in microseconds.
    int newestFirst(Task a, Task b) {
      final c = b.created.compareTo(a.created);
      return c != 0 ? c : b.id.compareTo(a.id);
    }
    // Apply user-defined order to undone tasks; tasks added since go on top.
    if (_taskOrder.isNotEmpty) {
      final ordered = <Task>[];
      for (final id in _taskOrder) {
        final t = undone.firstWhere((x) => x.id == id, orElse: () => Task(id: '', title: '', created: ''));
        if (t.id.isNotEmpty) ordered.add(t);
      }
      final fresh = undone.where((t) => !_taskOrder.contains(t.id)).toList()..sort(newestFirst);
      return [...fresh, ...ordered, ...done..sort((a, b) => (b.doneOn ?? '').compareTo(a.doneOn ?? ''))];
    }
    return [...undone..sort(newestFirst),
            ...done..sort((a, b) => (b.doneOn ?? '').compareTo(a.doneOn ?? ''))];
  }

  Future<void> reorderTasks(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    final undone = todayTasks.where((t) => !t.done).toList();
    final item = undone.removeAt(oldIndex);
    undone.insert(newIndex, item);
    _taskOrder = undone.map((t) => t.id).toList();
    notifyListeners();
    return store.saveTaskOrder(_taskOrder);
  }

  /// Reorders within [group] (a subset of today's open tasks, e.g. one tab)
  /// while every other task keeps its place.
  Future<void> reorderTasksIn(List<Task> group, int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    final undone = todayTasks.where((t) => !t.done).toList();
    final slots = [for (var i = 0; i < undone.length; i++) if (group.contains(undone[i])) i];
    final moved = [...group];
    moved.insert(newIndex, moved.removeAt(oldIndex));
    for (var k = 0; k < slots.length && k < moved.length; k++) {
      undone[slots[k]] = moved[k];
    }
    _taskOrder = undone.map((t) => t.id).toList();
    notifyListeners();
    return store.saveTaskOrder(_taskOrder);
  }

  Future<void> editTask(Task t, String newTitle) async {
    _checkpoint('Edit task', {UndoPart.tasks});
    final s = newTitle.trim();
    if (s.isEmpty || s == t.title) return;
    t.title = s;
    if (t.deadlineEventId != null) {
      final idx = localEvents.indexWhere((e) => e.id == t.deadlineEventId);
      if (idx >= 0) {
        localEvents[idx].title = s;
        await store.saveLocalEvents(localEvents);
      }
    }
    await store.saveTasks(tasks);
    notifyListeners();
  }

  /// Sets a task's parts from their titles, in order. A part whose title is
  /// kept keeps its tick.
  Future<void> setTaskParts(Task t, List<String> titles) async {
    final clean = [for (final x in titles) if (x.trim().isNotEmpty) x.trim()];
    final old = {for (final p in t.parts) p.title: p.done};
    if (clean.length == t.parts.length && [for (var i = 0; i < clean.length; i++) clean[i] == t.parts[i].title].every((b) => b)) return;
    _checkpoint('Edit task', {UndoPart.tasks});
    t.parts = [for (final x in clean) TaskPart(x, done: old[x] ?? false)];
    await store.saveTasks(tasks);
    notifyListeners();
  }

  /// Ticks or unticks part [i]. Returns true when every part is now done and
  /// the task isn't yet (the caller then ticks the task, with its animation).
  /// Unticking a part of a done task reopens the task.
  Future<bool> toggleTaskPart(Task t, int i) async {
    if (i < 0 || i >= t.parts.length) return false;
    _checkpoint('Tick part', {UndoPart.tasks});
    final p = t.parts[i];
    p.done = !p.done;
    if (!p.done && t.done) t.doneOn = null;
    await store.saveTasks(tasks);
    notifyListeners();
    return !t.done && t.parts.every((p) => p.done);
  }

  /// Adds a task; with [deadline] it also goes on the calendar.
  Future<void> addTask(String title, {DateTime? deadline}) async {
    _checkpoint('Add task', {UndoPart.tasks, UndoPart.events});
    final t = title.trim();
    if (t.isEmpty) return;
    final task = Task(id: 't${DateTime.now().microsecondsSinceEpoch}', title: t, created: todayKey);
    tasks.add(task);
    if (deadline != null) {
      final e = LocalEvent(id: 'td_${task.id}', title: t, start: deadline,
          color: deadlineRed.toARGB32(), isDeadline: true);
      localEvents.add(e);
      task.deadline = deadline;
      task.deadlineEventId = e.id;
      await store.saveLocalEvents(localEvents);
    }
    await store.saveTasks(tasks);
    notifyListeners();
  }

  /// The day (yyyy-mm-dd, local) of the event [t] is planned for, or null.
  String? plannedDay(Task t) => t.eventUid == null || t.eventStart == null ? null : ymd(t.eventStart!.toLocal());

  bool _plannedLater(Task t) {
    final d = plannedDay(t);
    return !t.done && d != null && d.compareTo(todayKey) > 0;
  }

  /// Open tasks planned for events from today on, by when the event starts.
  List<Task> get plannedTasks {
    final out = [for (final t in tasks) if (!t.done && !t.isRelist && (plannedDay(t) ?? '').compareTo(todayKey) >= 0) t];
    return out..sort((a, b) => a.eventStart!.compareTo(b.eventStart!));
  }

  /// Open tasks with a deadline, soonest first.
  List<Task> get deadlineTasks => [for (final t in tasks) if (!t.done && t.deadline != null && !t.isRelist) t]
    ..sort((a, b) => a.deadline!.compareTo(b.deadline!));

  // ------------------------------------------------- tasks <-> calendar events

  /// Links [t] to calendar event [e] (null unlinks).
  Future<void> linkTaskToEvent(Task t, CalendarEvent? e) async {
    _checkpoint('Link task', {UndoPart.tasks});
    t.eventUid = e?.uid;
    t.eventTitle = e?.title;
    t.eventStart = e?.start;
    await store.saveTasks(tasks);
    notifyListeners();
  }

  /// Adds a task planned for event [e] (done during it, e.g. at the library).
  Future<Task?> addTaskForEvent(CalendarEvent e, String title) async {
    _checkpoint('Add task', {UndoPart.tasks, UndoPart.events});
    final tt = title.trim();
    if (tt.isEmpty) return null;
    final t = Task(id: 't${DateTime.now().microsecondsSinceEpoch}', title: tt, created: todayKey,
        eventUid: e.uid, eventTitle: e.title, eventStart: e.start);
    tasks.add(t);
    await store.saveTasks(tasks);
    notifyListeners();
    return t;
  }

  /// Tasks that belong to event [uid]: linked to it, or whose own deadline it is.
  List<Task> tasksForEvent(String uid) {
    final local = localIdOf(uid);
    return tasks.where((t) => t.eventUid == uid || (t.deadlineEventId != null && t.deadlineEventId == local)).toList();
  }

  /// The live event a task is linked to, or one rebuilt from its snapshot when
  /// the event is no longer in any calendar.
  CalendarEvent? eventForTask(Task t) {
    if (t.eventUid == null) return null;
    final live = allEvents.where((e) => e.uid == t.eventUid).firstOrNull;
    if (live != null) return live;
    if (t.eventStart == null) return null;
    return CalendarEvent(uid: t.eventUid!, title: t.eventTitle ?? 'Event', start: t.eventStart!);
  }

  /// Keeps each linked task's snapshot (title, start) in step with its event.
  Future<void> _refreshTaskEventSnapshots() async {
    var changed = false;
    final byUid = {for (final e in allEvents) e.uid: e};
    for (final t in tasks) {
      final e = t.eventUid == null ? null : byUid[t.eventUid];
      if (e == null) continue;
      if (t.eventTitle != e.title || t.eventStart != e.start) {
        t.eventTitle = e.title;
        t.eventStart = e.start;
        changed = true;
      }
    }
    if (changed) await store.saveTasks(tasks);
  }

  Future<void> toggleTask(Task t) async {
    _checkpoint(t.done ? 'Untick task' : 'Tick task', {UndoPart.tasks, UndoPart.events});
    t.doneOn = t.done ? null : todayKey;
    if (t.done) {
      // Done means every part is done; unticking leaves the parts as they were.
      for (final p in t.parts) {
        p.done = true;
      }
      // A finished task no longer has a deadline: drop it and its calendar/Focus event.
      if (t.deadlineEventId != null) await deleteLocalEvent(t.deadlineEventId!);
      t.deadlineEventId = null;
      t.deadline = null;
    }
    await store.saveTasks(tasks);
    if (t.isRelist) await syncRelists();
    notifyListeners();
  }

  /// Marks each item's spreadsheet row with the relists ticked off (here or on
  /// the phone), and clears the mark when a relist is unticked.
  Future<void> syncRelists() async {
    var changed = false;
    for (final t in tasks) {
      final r = RelistTitle.parse(t.title);
      if (r == null) continue;
      for (var i = 0; i < appEntries.length; i++) {
        final row = appEntries[i];
        if (row.name != r.name) continue;
        final has = row.relisted[r.stage];
        if (t.done && has == null) {
          appEntries[i] = row.copyWith()..relisted[r.stage] = t.doneOn!;
          changed = true;
        } else if (!t.done && has != null) {
          appEntries[i] = row.copyWith()..relisted.remove(r.stage);
          changed = true;
        }
      }
    }
    if (!changed) return;
    await store.saveReselling(appEntries.map((r) => r.toJson()).toList());
    notifyListeners();
  }

  /// Relist reminders ticked off in the last [days] days, newest first.
  List<Task> relistsDone({int days = 14}) {
    final from = ymd(today.subtract(Duration(days: days)));
    return [for (final t in tasks) if (t.isRelist && t.done && t.doneOn!.compareTo(from) >= 0) t]
      ..sort((a, b) => b.doneOn!.compareTo(a.doneOn!));
  }

  Future<void> deleteTask(Task t) async {
    _checkpoint('Delete task', {UndoPart.tasks, UndoPart.events, UndoPart.settings});
    if (t.deadlineEventId != null) await deleteLocalEvent(t.deadlineEventId!);
    tasks.removeWhere((x) => x.id == t.id);
    settings.deletedTaskIds.add(t.id); // tombstone prevents Pi re-sync
    await store.saveTasks(tasks);
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> swapTasks(int i, int j) async {
    final undone = todayTasks.where((t) => !t.done).toList();
    if (i < 0 || j < 0 || i >= undone.length || j >= undone.length) return;
    final tmp = undone[i];
    undone[i] = undone[j];
    undone[j] = tmp;
    _taskOrder = undone.map((t) => t.id).toList();
    await store.saveTaskOrder(_taskOrder);
    notifyListeners();
  }

  Future<void> addTagToTask(Task t, String tag) async {
    _checkpoint('Add tag', {UndoPart.tasks, UndoPart.settings});
    final tg = tag.trim().toLowerCase();
    if (tg.isEmpty || t.tags.contains(tg)) return;
    t.tags.add(tg);
    settings.taskTags.add(tg);
    await store.saveTasks(tasks);
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> removeTagFromTask(Task t, String tag) async {
    _checkpoint('Remove tag', {UndoPart.tasks});
    t.tags.remove(tag);
    await store.saveTasks(tasks);
    notifyListeners();
  }

  Future<void> createTaskTag(String tag) async {
    final tg = tag.trim().toLowerCase();
    if (tg.isEmpty) return;
    settings.taskTags.add(tg);
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> deleteTaskTag(String tag) async {
    settings.taskTags.remove(tag);
    for (final t in tasks) t.tags.remove(tag);
    await store.saveTasks(tasks);
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setTaskDeadline(Task t, DateTime? deadline) async {
    _checkpoint('Change deadline', {UndoPart.tasks, UndoPart.events});
    if (deadline == null) {
      if (t.deadlineEventId != null) {
        await deleteLocalEvent(t.deadlineEventId!);
        t.deadlineEventId = null;
      }
      t.deadline = null;
    } else {
      t.deadline = deadline;
      final had = localEvents.where((e) => e.id == t.deadlineEventId).firstOrNull;
      final event = LocalEvent(
        id: t.deadlineEventId ?? 'td_${t.id}',
        title: t.title,
        start: deadline,
        color: had?.color ?? deadlineRed.toARGB32(), // keeps a colour picked on the calendar
        isDeadline: true,
      );
      if (t.deadlineEventId == null) {
        t.deadlineEventId = event.id;
        await createLocalEvent(event);
      } else {
        await updateLocalEvent(event);
      }
    }
    await store.saveTasks(tasks);
    notifyListeners();
  }

  Future<void> addStudySession(DateTime start, int minutes) async {
    if (minutes <= 0) return;
    studySessions.add(StudySession(start: start.toUtc(), minutes: minutes));
    studySessions.sort((a, b) => b.start.compareTo(a.start));
    await store.saveStudySessions(studySessions);
    await _addTimedMinutesToHabit('Study', minutes, ymd(start.toLocal()));
    notifyListeners();
  }

  /// Tasks completed on a previous day (not today). Sorted newest first.
  List<Task> get archivedTasks => tasks
      .where((t) => t.done && t.doneOn != todayKey)
      .toList()
    ..sort((a, b) => b.doneOn!.compareTo(a.doneOn!));

  /// Delete archived tasks completed more than 7 days ago.
  Future<void> clearOldArchivedTasks() async {
    final cutoff = DateTime.now().toUtc().subtract(const Duration(days: 7));
    final cutoffStr = ymd(cutoff);
    tasks.removeWhere((t) => t.done && t.doneOn != null && t.doneOn!.compareTo(cutoffStr) < 0);
    await store.saveTasks(tasks);
    notifyListeners();
  }

  /// Today's habits + tasks done, out of total.
  (int, int) get todayProgress {
    // Weekly / monthly habits count once due or done that day (`countsOn`).
    final today = dayOnly(DateTime.now());
    final hs = todayHabits.where((h) => countsOn(h, today)).toList();
    final ts = todayTasks;
    final done = hs.where((h) => isDone(h, entryToday(h))).length +
        ts.where((t) => t.done).length;
    return (done, hs.length + ts.length);
  }

  /// Share of Today habits done on [day] (for the week strip).
  double dayScore(DateTime day) {
    final hs = todayHabits.where((h) => countsOn(h, day)).toList();
    if (hs.isEmpty) return 0;
    return hs.where((h) => doneOn(h, day)).length / hs.length;
  }

  // ---------------------------------------------------------------- gym

  Future<void> addSession(GymSession s) async {
    _checkpoint('Log session', {UndoPart.gym, UndoPart.habits});
    gym.add(s);
    gym.sort((a, b) => b.date.compareTo(a.date));
    await store.saveGym(gym);
    await _syncWorkoutHabit(s.date);
    notifyListeners();
  }

  Future<void> deleteSession(String id) async {
    _checkpoint('Delete session', {UndoPart.gym, UndoPart.habits});
    final gone = gym.where((s) => s.id == id).map((s) => s.date).toSet();
    gym.removeWhere((s) => s.id == id);
    await store.saveGym(gym);
    for (final d in gone) {
      await _syncWorkoutHabit(d);
    }
    notifyListeners();
  }

  /// The habit that tracks training days: named Workout, else the 💪 one.
  Habit? get _workoutHabit =>
      habits['Workout'] ??
      habits.values.where((h) => h.emoji == '💪' && !isArchived(h)).firstOrNull;

  /// Ticks the workout habit on [date] when a session is logged that day, and
  /// clears it again when the last session that day is deleted (unless the
  /// day has a memo, which came from the habit app's own log).
  Future<void> _syncWorkoutHabit(String date, {bool clear = true}) async {
    final h = _workoutHabit;
    if (h == null) return;
    final target = h.kind == HabitKind.check ? 1.0 : (h.goal ?? 1);
    final old = h.entries[date];
    final logged = gym.any((s) => s.date == date);
    if (logged) {
      if ((old?.value ?? 0) >= target) return;
      h.entries[date] = HabitEntry(target, old?.memo ?? '');
    } else {
      if (!clear || old == null || old.memo.isNotEmpty) return;
      h.entries.remove(date);
    }
    await store.saveHabits(habits);
  }

  /// Most recent log per exercise, for quick-add in the log dialog.
  Map<String, ExerciseLog> get lastLogs {
    final out = <String, ExerciseLog>{};
    for (final s in gym) {
      for (final e in s.exercises) {
        out.putIfAbsent(e.key, () => e);
      }
    }
    return out;
  }

  // ---------------------------------------------------------------- liyals

  /// Rescans item folders. (Reselling rows live in data/reselling.json; the old
  /// Excel tracker was migrated on 25 Nov 2026 and is no longer read.)
  Future<void> refreshLiyals() async {
    await _scanFolders();
    await _addRelistTasks();
    notifyListeners();
  }

  /// Turns relist reminders (core/relist.dart) into normal Today todos.
  /// Returns true if any were added.
  Future<bool> _addRelistTasks() async {
    final due = relistDue(allReselling, today, settings.relistSeen);
    if (due.isEmpty) return false;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (var i = 0; i < due.length; i++) {
      tasks.add(Task(id: 't$stamp$i', title: due[i].title, created: todayKey));
      settings.relistSeen.add(due[i].key);
    }
    await store.saveTasks(tasks);
    await store.saveSettings(settings);
    return true;
  }

  Future<void> _scanFolders() async {
    try {
      final r = await liyals.scan(keep: settings.redo);
      liyalsItems = r.items;
      listedCount = r.listedCount;
      if (r.promoted.isNotEmpty) {
        liyalsNotice = 'Edits found, moved out of To edit: ${r.promoted.join(', ')}';
      }
      liyalsError = null;
    } catch (e) {
      liyalsItems = [];
      liyalsError = 'Could not read the liyals folders: $e';
    }
  }

  String _folderSignature() => liyalsItems
      .map((i) => '${i.stage.index}:${i.name}:${i.raw.length}:${i.editedPhotos.length}:${i.listingFile != null}')
      .join('|');

  void dismissLiyalsNotice() {
    liyalsNotice = null;
    notifyListeners();
  }

  /// Tracker row that looks like this item (brand + colour in the name). A hint only.
  TrackerRow? trackerMatch(LiyalsItem i) => matchFolder(i.name, appEntries);

  Future<void> addResellingEntry(TrackerRow row) async {
    appEntries.insert(0, row);
    await store.saveReselling(appEntries.map((r) => r.toJson()).toList());
    notifyListeners();
  }

  /// All reselling rows, by status then most recently put up first.
  List<TrackerRow> get allReselling {
    final merged = [...appEntries];
    const order = ['bought', 'drafted', 'put up', 'need 2 ship', 'shipped', 'delivered', 'saving'];
    int rank(TrackerRow r) {
      final idx = order.indexOf(r.status.toLowerCase());
      return idx < 0 ? order.length : idx;
    }
    merged.sort((a, b) {
      final cmp = rank(a).compareTo(rank(b));
      if (cmp != 0) return cmp;
      if (a.putUp == null && b.putUp == null) return 0;
      if (a.putUp == null) return 1;
      if (b.putUp == null) return -1;
      return b.putUp!.compareTo(a.putUp!);
    });
    return merged;
  }

  /// Opens a macOS file picker, copies the chosen image into data/pictures/,
  /// and saves the path on the row.
  /// The row's picture on disk, or null. A path from before the project moved
  /// (~/Documents/orlin) is found again by file name in data/pictures.
  String? picturePathFor(TrackerRow row) {
    final path = row.picturePath;
    if (path == null || path.isEmpty) return null;
    if (File(path).existsSync()) return path;
    final here = File('${store.root}/data/pictures/${path.split('/').last}');
    return here.existsSync() ? here.path : null;
  }

  Future<void> pickPictureForEntry(TrackerRow row) async {
    try {
      final result = await Process.run('osascript', [
        '-e',
        'try\n  POSIX path of (choose file of type {"png","jpg","jpeg","gif","webp","PNG","JPG","JPEG"} with prompt "Choose picture for ${row.name}")\non error\n  ""\nend try',
      ]);
      final chosen = (result.stdout as String).trim();
      if (chosen.isEmpty) return;
      final slug = row.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
      final ext = chosen.split('.').last.toLowerCase();
      final dir = Directory('${store.root}/data/pictures');
      await dir.create(recursive: true);
      final dest = File('${dir.path}/${slug}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await File(chosen).copy(dest.path);
      await updateResellingEntry(row.copyWith(picturePath: dest.path));
    } catch (_) {}
  }

  Future<void> updateResellingEntry(TrackerRow updated) async {
    // Force sheetRow=0 so it's always treated as app-managed after promotion.
    // Use copyWith instead of fromJson(toJson()) to preserve in-memory picture bytes.
    final promoted = updated.copyWith(sheetRow: 0);
    final idx = appEntries.indexWhere((r) => r.id == promoted.id);
    if (idx >= 0) {
      appEntries[idx] = promoted;
    } else {
      appEntries.insert(0, promoted);
    }
    await store.saveReselling(appEntries.map((r) => r.toJson()).toList());
    notifyListeners();
  }

  Future<void> deleteResellingEntry(String id) async {
    appEntries.removeWhere((r) => r.id == id);
    await store.saveReselling(appEntries.map((r) => r.toJson()).toList());
    notifyListeners();
  }

  /// Moves an item's folder between toEdit / edited / listed.
  Future<bool> moveItem(String name, Stage from, Stage to) async {
    var ok = false;
    try {
      ok = await liyals.move(name, from, to);
    } catch (e) {
      liyalsError = 'Could not move $name: $e';
    }
    if (ok) {
      // Sent back for a redo: don't auto-move it again just because old edits exist.
      to == Stage.toEdit ? settings.redo.add(name) : settings.redo.remove(name);
      await store.saveSettings(settings);
    }
    await _scanFolders();
    notifyListeners();
    return ok;
  }

  Timer? _liyalsTimer;
  Timer? _dataWatcher;
  DateTime? _tasksMtime;
  DateTime? _habitsMtime;

  /// Every 5s: reload tasks and habits if their files were modified externally
  /// (e.g. iCloud sync from a mobile shortcut or another device).
  void _watchDataFiles() {
    _dataWatcher?.cancel();
    _dataWatcher = Timer.periodic(const Duration(seconds: 5), (_) async {
      try {
        var changed = false;
        // Patches from the phone first, so the reloads below take them in at once.
        if (await _applyInbox()) changed = true;
        // Reload only changes made elsewhere (the phone via the Pi). Our own
        // saves are skipped: reloading them swapped in new objects, and an
        // open screen holding the old one then edited a copy nobody saved.
        final tf = store.tasksFile;
        if (await tf.exists()) {
          final m = await tf.lastModified();
          if (_tasksMtime != null && m.isAfter(_tasksMtime!) && store.written[tf.path] != m) {
            tasks = await store.loadTasks();
            await syncRelists(); // relists ticked on the phone
            await _syncDeadlineEventTitles(); // deadlines set on the phone
            changed = true;
          }
          _tasksMtime = m;
        }
        final hf = store.habitsFile;
        if (await hf.exists()) {
          final m = await hf.lastModified();
          if (_habitsMtime != null && m.isAfter(_habitsMtime!) && store.written[hf.path] != m) {
            _refreshHabits(await store.loadHabits());
            changed = true;
          }
          _habitsMtime = m;
        }
        if (await _reloadChangedNotes()) changed = true;
        if (await _reloadOtherFiles()) changed = true;
        // Repeating events' tasks: new days come into the week ahead, and a day
        // skipped on the phone loses its tasks.
        if (await _syncRepeatTasks()) changed = true;
        if (changed) notifyListeners();
      } catch (_) {}
    });
  }

  /// Applies the phone's patches in data/inbox (sync/pi_server.py writes one per
  /// change, with only what changed) to the data files here, oldest first, so a
  /// phone change never overwrites a Mac change or the other way round. The
  /// watchers then reload the files as changed elsewhere. True if any applied.
  Future<bool> _applyInbox() async {
    final dir = Directory('${store.root}/data/inbox');
    if (!await dir.exists()) {
      await dir.create(recursive: true); // the Pi delivers into it
      return false;
    }
    final files = [
      for (final e in await dir.list().toList())
        if (e is File && e.path.endsWith('.json')) e,
    ]..sort((a, b) => a.path.compareTo(b.path));
    // Names already applied (a patch delivered twice must not undo later changes).
    final seenFile = File('${store.root}/data/cache/inbox_applied.txt');
    final seen = await seenFile.exists() ? (await seenFile.readAsLines()).toSet() : <String>{};
    var any = false;
    for (final f in files) {
      final name = f.uri.pathSegments.last;
      if (seen.contains(name)) {
        try { await f.delete(); } catch (_) {}
        continue;
      }
      try {
        final p = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final rel = p['file'] as String? ?? '';
        if (rel.isEmpty || rel.contains('/') || !rel.endsWith('.json')) {
          await f.delete();
          continue;
        }
        final target = File('${store.root}/data/$rel');
        dynamic data;
        if (await target.exists()) data = jsonDecode(await target.readAsString());
        data = applyPatchOps(data, p['ops'] as List);
        final tmp = File('${target.path}.inbox.tmp');
        // Settings go into memory first: otherwise a save from here before the
        // watcher reloaded them wrote the old copy back over the phone's change
        // (an archived habit came back).
        if (rel == 'settings.json' && data is Map<String, dynamic>) settings = Settings.fromJson(data);
        await tmp.writeAsString(const JsonEncoder.withIndent(' ').convert(data));
        await tmp.rename(target.path);
        seen.add(name);
        await f.delete();
        any = true;
      } catch (_) {
        // Unreadable for over a minute: set aside so it doesn't block the rest.
        try {
          if (DateTime.now().difference(await f.lastModified()) > const Duration(minutes: 1)) {
            final bad = Directory('${dir.path}/failed')..createSync();
            await f.rename('${bad.path}/${f.uri.pathSegments.last}');
          }
        } catch (_) {}
      }
    }
    if (any) {
      await seenFile.parent.create(recursive: true);
      final keep = seen.toList()..sort();
      await seenFile.writeAsString('${keep.skip(keep.length > 2000 ? keep.length - 2000 : 0).join('\n')}\n');
    }
    return any;
  }

  /// Applies a fresh load of habits.json onto the habits in memory, keeping
  /// the same Habit objects (new habits are added, removed ones dropped).
  void _refreshHabits(Map<String, Habit> fresh) {
    final next = <String, Habit>{};
    for (final e in fresh.entries) {
      final cur = habits[e.key];
      next[e.key] = cur == null ? e.value : (cur..refreshFrom(e.value));
    }
    habits = next;
  }

  final Map<String, DateTime> _seenMtimes = {};

  /// Reloads data files the web version writes (gym, weight, water, money,
  /// flashcards, food, settings, study, events) when they change on disk and
  /// the change wasn't this app's own save.
  Future<bool> _reloadOtherFiles() async {
    final loaders = <String, Future<void> Function()>{
      'gym.json': () async {
        gym = await store.loadGym();
        await _syncWorkoutHabit(todayKey, clear: false);
      },
      'weight.json': () async => weightEntries = await store.loadWeight(),
      'water.json': () async => waterLog = await store.loadWater(),
      'paychecks.json': () async => paychecks = await store.loadPaychecks(),
      'review_log.json': () async => reviewLog = await store.loadReviewLog(),
      'calories.json': () async {
        foodLog = await store.loadCalories();
      await _fileUnassignedFoods();
        await _syncCaloriesHabit();
      },
      'settings.json': () async {
        settings = await store.loadSettings();
        await _syncReverse(); // the phone may have turned reverse on or off for a deck
      },
      'favourite_foods.json': () async => favouriteFoods = await store.loadFavouriteFoods(),
      'health_settings.json': () async => healthSettings = await store.loadHealthSettings(),
      'study_sessions.json': () async {
        studySessions = await store.loadStudySessions();
        await _syncStudyHabit();
      },
      'events.json': () async => localEvents = await store.loadLocalEvents(),
      'note_flags.json': () async => noteFlags = await store.loadNoteFlags(),
      'keywords.json': () async => keywords = await store.loadKeywords(),
      'goals.json': () async => goals = await store.loadGoals(),
      'rota.json': () async {
        rota = await store.loadRota() ?? defaultRota;
        unawaited(store.saveRotaMirror(rota));
      },
      'habit_order.json': () async => _habitOrder = await store.loadHabitOrder(),
      'reselling.json': () async =>
          appEntries = (await store.loadReselling()).map(TrackerRow.fromJson).toList(),
      'exams.json': () async => exams = await store.loadExams(),
      'custom_foods.json': () async => customFoods = await store.loadCustomFoods(),
      'flashcard_decks.json': () async => flashcardDecks = await store.loadFlashcardDecks(),
      'cards_to_write.json': () async => cardsToWrite = await store.loadCardsToWrite(),
      'flashcards.json': () async {
        final fresh = await store.loadFlashcards();
        final byId = {for (final c in ankiCards) c.id: c};
        ankiCards = [
          for (final c in fresh)
            if (byId[c.id] != null) (byId[c.id]!..updateFrom(c)) else c,
        ];
        await _syncReverse(); // cards edited, learned or deleted on the phone
      },
    };
    var changed = false;
    for (final e in loaders.entries) {
      final f = File('${store.root}/data/${e.key}');
      if (!await f.exists()) continue;
      final m = await f.lastModified();
      final prev = _seenMtimes[f.path];
      _seenMtimes[f.path] = m;
      if (prev == null || !m.isAfter(prev) || store.written[f.path] == m) continue;
      try {
        await e.value();
        changed = true;
      } catch (_) {}
    }
    return changed;
  }

  /// Bumped when notes were changed by another device (the phone, via the Pi).
  /// The notes page refreshes open tabs that have no unsaved edits.
  int notesRev = 0;

  /// Picks up note files written outside the app: new notes, and notes whose
  /// `modified` stamp is newer than the one in memory (our own saves match).
  Future<bool> _reloadChangedNotes() async {
    final dir = store.notesDir;
    if (!await dir.exists()) return false;
    final byId = {for (final n in notes) n.id: n};
    var changed = false;
    final onDisk = <String>{};
    await for (final e in dir.list()) {
      if (e is! File || !e.path.endsWith('.md')) continue;
      final id = e.uri.pathSegments.last.replaceAll('.md', '');
      onDisk.add(id);
      final Note fresh;
      try {
        fresh = Note.fromFile(id, await e.readAsString());
      } catch (_) {
        continue;
      }
      final cur = byId[id];
      if (cur != null && !fresh.modified.isAfter(cur.modified)) continue;
      final i = notes.indexWhere((n) => n.id == id);
      if (i >= 0) notes[i] = fresh; else notes.add(fresh);
      changed = true;
    }
    // A note deleted outside the app (from the phone) leaves the list too.
    // Only notes older than a minute, so one being created right now is safe.
    final cutoff = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    final before = notes.length;
    notes.removeWhere((n) => !onDisk.contains(n.id) && n.modified.isBefore(cutoff));
    if (notes.length != before) changed = true;
    if (changed) await _syncKeywordNames(notes);
    if (changed) {
      notes.sort((a, b) => b.modified.compareTo(a.modified));
      notesRev++;
    }
    return changed;
  }

  Timer? _piSyncTimer;
  // On the Pi's network by name; away from it through Tailscale (needs Tailscale on this Mac).
  static const _piUrls = ['http://raspberrypi.local:8080', 'http://100.64.209.30:8080'];
  String _piUrl = _piUrls.first;

  /// Every 30s: pull tasks (and habits) from the Pi web server and merge
  /// them locally so tasks added on mobile appear without SSH write-back.
  void _startPiSync() {
    _piSyncTimer?.cancel();
    _piSyncTimer = Timer.periodic(const Duration(seconds: 30), (_) => _pullFromPi());
  }

  /// The Pi's password (~/.orlin_pi_key), sent with each request to the Pi.
  String _piKey() {
    try {
      return File('${Platform.environment['HOME']}/.orlin_pi_key').readAsStringSync().trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> _pullFromPi() async {
    // Tests run on a throwaway folder: never mix the real Pi's tasks into it.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 5);
      HttpClientRequest req;
      try {
        req = await client.getUrl(Uri.parse('$_piUrl/api/all'));
      } catch (_) {
        // The other address next time (and right away).
        _piUrl = _piUrls[(_piUrls.indexOf(_piUrl) + 1) % _piUrls.length];
        req = await client.getUrl(Uri.parse('$_piUrl/api/all'));
      }
      final key = _piKey();
      if (key.isNotEmpty) req.headers.set('X-Orlin-Key', key);
      final res = await req.close();
      if (res.statusCode != 200) { client.close(); return; }
      final body = await res.transform(const Utf8Decoder()).join();
      client.close();
      final data = jsonDecode(body) as Map<String, dynamic>;

      var changed = false;

      // Merge tasks: union by id; Pi adds new ones, Mac keeps doneOn state
      final piTasks = (data['tasks'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (piTasks.isNotEmpty) {
        final macById = { for (final t in tasks) t.id: t };
        // Add Pi tasks not on Mac (skip tombstoned deletions)
        for (final pt in piTasks) {
          final id = pt['id']?.toString() ?? '';
          if (!macById.containsKey(id) && !settings.deletedTaskIds.contains(id)) {
            tasks.insert(0, Task.fromJson(pt));
            changed = true;
          }
        }
      }

      if (changed) {
        await store.saveTasks(tasks);
        _tasksMtime = await store.tasksFile.lastModified();
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Every 15s: pick up folder changes (new photos, finished edits).
  void _watchLiyals() {
    _liyalsTimer?.cancel();
    _liyalsTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      try {
        final before = _folderSignature();
        final notice = liyalsNotice;
        await _scanFolders();
        var changed = before != _folderSignature() || notice != liyalsNotice;
        if (await _addRelistTasks()) changed = true;
        if (changed) notifyListeners();
      } catch (_) {}
    });
  }

  // ---------------------------------------------------------------- notes

  Future<Note> createNote({String folder = ''}) async {
    // Millisecond ids, made unique: two notes in the same millisecond got one id.
    var ms = DateTime.now().millisecondsSinceEpoch;
    while (notes.any((n) => n.id == '$ms')) {
      ms++;
    }
    final id = '$ms';
    final n = Note(id: id, title: '')..folder = folder;
    notes.insert(0, n);
    await store.saveNote(n);
    notifyListeners();
    return n;
  }

  Future<void> saveNote(Note n) async {
    n.modified = DateTime.now().toUtc();
    final idx = notes.indexWhere((x) => x.id == n.id);
    if (idx >= 0) {
      notes[idx] = n;
    } else {
      notes.add(n);
    }
    notes.sort((a, b) => b.modified.compareTo(a.modified));
    await store.saveNote(n);
    await _syncKeywordNames([n]);
    notifyListeners();
  }

  /// A keyword's name follows the marked text in its note: retyping
  /// <kw>Process Table</kw> as <kw>process table</kw> renames the keyword (and
  /// its flashcard, unless the card has its own question). Matched ignoring case.
  Future<void> _syncKeywordNames(Iterable<Note> ns) async {
    final kwRe = RegExp(r'<kw>(.+?)</kw>');
    var changed = false, cardsChanged = false;
    for (final n in ns) {
      final marked = {for (final m in kwRe.allMatches(n.body)) m.group(1)!.trim().toLowerCase(): m.group(1)!.trim()};
      if (marked.isEmpty) continue;
      for (final k in keywords.where((k) => k.noteId == n.id)) {
        final now = marked[k.word.trim().toLowerCase()];
        if (now == null || now == k.word) continue;
        k.word = now;
        changed = true;
        if (k.front == null || k.front!.trim().isEmpty) {
          for (final c in ankiCards.where((c) => c.id == 'kw_${k.id}')) {
            c.front = now;
            cardsChanged = true;
          }
        }
      }
    }
    if (!changed) return;
    await store.saveKeywords(keywords);
    if (cardsChanged) await store.saveFlashcards(ankiCards);
  }

  /// All distinct folder paths, sorted. Empty string excluded (root).
  /// Includes implied parent paths and paths from settings with no notes yet.
  List<String> get noteFolders {
    final folders = <String>{...settings.extraFolders};
    for (final n in notes) {
      if (n.folder.isNotEmpty) {
        folders.add(n.folder);
        // "Work/Projects" implies "Work"
        final parts = n.folder.split('/');
        for (var i = 1; i < parts.length; i++) {
          folders.add(parts.take(i).join('/'));
        }
      }
    }
    return folders.toList()..sort();
  }

  Future<void> createFolder(String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return;
    if (!settings.extraFolders.contains(trimmed)) {
      settings.extraFolders.add(trimmed);
      await store.saveSettings(settings);
      notifyListeners();
    }
  }

  /// Deck linked to [folder], or to its nearest parent folder; '' if none.
  String deckForFolder(String folder) {
    var f = folder;
    while (f.isNotEmpty) {
      final d = settings.folderDecks[f];
      if (d != null && d.isNotEmpty) return d;
      final i = f.lastIndexOf('/');
      f = i < 0 ? '' : f.substring(0, i);
    }
    return '';
  }

  // ── exams ──
  /// Exams from today on, soonest first.
  List<Exam> get upcomingExams => [for (final e in exams) if (e.date.compareTo(todayKey) >= 0) e]
    ..sort((a, b) => a.date.compareTo(b.date));

  ExamPlan planFor(Exam e) {
    final inDeck = ankiCards.where((c) => !c.suspended && e.deck.isNotEmpty &&
        (c.deck == e.deck || c.deck.startsWith('${e.deck}::')));
    return examPlan(
      daysLeft: parseYmd(e.date).difference(today).inDays,
      cards: inDeck.length,
      newLeft: inDeck.where((c) => c.isNew).length,
      due: inDeck.where((c) => !c.isNew && c.isDue).length,
      dailyLimit: newCardDailyLimit,
    );
  }

  /// Adds or updates an exam; its deadline shows on the calendar.
  Future<void> saveExam(Exam e) async {
    final d = parseYmd(e.date);
    final evId = e.eventId ?? 'ex_${e.id}';
    final ev = localEvents.where((x) => x.id == evId).firstOrNull;
    if (ev == null) {
      await createLocalEvent(LocalEvent(
          id: evId, title: 'Exam: ${e.name}', start: DateTime(d.year, d.month, d.day), isDeadline: true));
    } else {
      ev.title = 'Exam: ${e.name}';
      ev.start = DateTime(d.year, d.month, d.day);
      await store.saveLocalEvents(localEvents);
    }
    e.eventId = evId;
    exams.removeWhere((x) => x.id == e.id);
    exams.add(e);
    await store.saveExams(exams);
    notifyListeners();
  }

  Future<void> deleteExam(Exam e) async {
    exams.removeWhere((x) => x.id == e.id);
    await store.saveExams(exams);
    if (e.eventId != null) await deleteLocalEvent(e.eventId!);
    notifyListeners();
  }

  /// Cards due now (reviews and learning, not new) in [deck] and its subdecks.
  int dueInDeck(String deck) {
    if (deck.isEmpty) return 0;
    return ankiCards
        .where((c) => !c.suspended && !c.isNew && c.isDue && inDeck(c.deck, deck))
        .length;
  }

  /// True when [deck] ('' = all cards) has cards but nothing left for today:
  /// no reviews or learning cards due and no new cards left under the daily limit.
  bool deckDoneToday(String deck) {
    final cards = ankiCards.where((c) => !c.suspended && (deck.isEmpty || inDeck(c.deck, deck)));
    if (cards.isEmpty) return false;
    final reviewsDue = cards.any((c) => !c.isNew && c.isDue);
    final newLeft = newCardsStartedToday < newCardDailyLimit && cards.any((c) => c.isNew && c.isDue);
    return !reviewsDue && !newLeft;
  }

  /// The deck a notes folder stands for: its own link, else a deck with the
  /// folder's name. '' if none (subfolders don't repeat their parent's count).
  String deckOfFolder(String folder) {
    final own = settings.folderDecks[folder];
    if (own != null && own.isNotEmpty) return own;
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final name = norm(folder.split('/').last);
    return allDecks.where((d) => norm(d.split('::').last) == name).firstOrNull ?? '';
  }

  /// Every deck in use (created decks, decks cards point at, and the parents
  /// of subdecks), in tree order: each deck straight before its subdecks,
  /// siblings in the order arranged in Cards (new ones at the end).
  List<String> get allDecks => deckTreeOrder(
      {...flashcardDecks, ...ankiCards.map((c) => c.deck), ...cardsToWrite.map((c) => c.deck)},
      settings.deckOrder);

  /// Puts [deck] just above (or below, when [after]) [target], as its sibling:
  /// a deck dropped next to a subdeck becomes a subdeck of the same parent.
  Future<void> placeDeck(String deck, String target, {required bool after}) async {
    if (deck == target || inDeck(target, deck)) return;
    final parent = deckParent(target);
    if (deckParent(deck) != parent) {
      final moved = parent.isEmpty ? deckLeaf(deck) : '$parent$deckSep${deckLeaf(deck)}';
      if (allDecks.contains(moved)) return; // a sibling already has that name
      await renameDeck(deck, moved);
      deck = moved;
    }
    final list = allDecks..remove(deck);
    final at = list.indexOf(target);
    if (at < 0) return;
    list.insert(after ? at + 1 : at, deck);
    settings.deckOrder = list;
    notifyListeners(); // move at once; the save follows
    await store.saveSettings(settings);
  }

  /// Moves [deck] one place up (-1) or down (1) among its siblings.
  Future<void> moveDeckBy(String deck, int delta) async {
    final siblings = allDecks.where((d) => deckParent(d) == deckParent(deck)).toList();
    final i = siblings.indexOf(deck), j = i + delta;
    if (i < 0 || j < 0 || j >= siblings.length) return;
    await placeDeck(deck, siblings[j], after: delta > 0);
  }

  /// Makes [deck] (and its subdecks) a subdeck of [parent]; '' moves it to the
  /// top level. Returns the new name, or null when it can't move there.
  Future<String?> nestDeck(String deck, String parent) async {
    if (parent.isNotEmpty && inDeck(parent, deck)) return null; // not into itself
    final moved = parent.isEmpty ? deckLeaf(deck) : '$parent$deckSep${deckLeaf(deck)}';
    if (moved == deck) return deck;
    if (allDecks.contains(moved)) return null; // that parent already has one by this name
    await renameDeck(deck, moved);
    // Put it last among its new siblings.
    settings.deckOrder = [...settings.deckOrder.where((d) => d != moved), moved];
    await store.saveSettings(settings);
    notifyListeners();
    return moved;
  }

  /// Folds a deck's subdecks away in the Cards sidebar (or opens them again).
  Future<void> toggleDeckCollapsed(String deck) async {
    if (!settings.collapsedDecks.remove(deck)) settings.collapsedDecks.add(deck);
    notifyListeners();
    await store.saveSettings(settings);
  }

  /// Deck a new card from a note in [folder] should start in: the folder's
  /// link if that deck exists, else a deck named like the folder or one of
  /// its parents. '' when nothing fits.
  String defaultDeckForFolder(String folder) {
    final decks = allDecks;
    final linked = deckForFolder(folder);
    if (linked.isNotEmpty && decks.contains(linked)) return linked;
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    var f = folder;
    while (f.isNotEmpty) {
      final name = norm(f.split('/').last);
      for (final d in decks) {
        if (norm(d) == name) return d;
      }
      for (final d in decks) {
        final nd = norm(d);
        if (nd.length >= 4 && name.length >= 4 && (nd.contains(name) || name.contains(nd))) return d;
      }
      final i = f.lastIndexOf('/');
      f = i < 0 ? '' : f.substring(0, i);
    }
    return '';
  }

  /// Links [folder] to [deck]; an empty deck removes the link.
  Future<void> linkFolderDeck(String folder, String deck) async {
    final d = deck.trim();
    if (d.isEmpty) {
      settings.folderDecks.remove(folder);
    } else {
      settings.folderDecks[folder] = d;
      if (!flashcardDecks.contains(d)) {
        flashcardDecks = ([...flashcardDecks, d]..sort());
        await store.saveFlashcardDecks(flashcardDecks);
      }
    }
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> deleteFolder(String path) async {
    _checkpoint('Delete folder', {UndoPart.notes, UndoPart.settings});
    lastFlagChange = DateTime.now();
    // Remove this folder and all subfolders from the explicit list
    settings.extraFolders.removeWhere((f) => f == path || f.startsWith('$path/'));
    settings.folderDecks.removeWhere((f, _) => f == path || f.startsWith('$path/'));
    // Move notes in this folder or any subfolder to root
    for (final n in notes) {
      if (n.folder == path || n.folder.startsWith('$path/')) {
        n.folder = '';
        await store.saveNote(n);
      }
    }
    await store.saveSettings(settings);
    notifyListeners();
  }

  /// Move [from] folder (and all its children) under [to].
  /// e.g. moveFolder('Work', 'Archive') renames Work→Archive/Work.
  Future<void> moveFolder(String from, String to) async {
    if (from == to || to.startsWith('$from/')) return; // no-op / would create a cycle
    final newParent = to.isEmpty ? '' : to;
    final fromName = from.split('/').last;
    final newPath = newParent.isEmpty ? fromName : '$newParent/$fromName';
    if (newPath == from) return;
    await _renameFolderPath(from, newPath);
  }

  /// Orders folder paths with the same parent: as arranged by dragging, then
  /// the rest by name.
  int compareFolders(String a, String b) {
    final o = settings.folderOrder;
    final ia = o.indexOf(a), ib = o.indexOf(b);
    if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
    if (ia >= 0) return -1;
    if (ib >= 0) return 1;
    return naturalCompare(a, b);
  }

  /// Puts folder [from] just above (or below, when [after]) folder [target],
  /// moving it into [target]'s parent first if needed.
  Future<void> placeFolder(String from, String target, {required bool after}) async {
    if (from == target || target.startsWith('$from/')) return;
    String parentOf(String p) => p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';
    final parent = parentOf(target);
    var path = from;
    if (parentOf(from) != parent) {
      final name = from.split('/').last;
      path = parent.isEmpty ? name : '$parent/$name';
      if (allFolderPaths.contains(path)) return; // a folder with that name is already there
      await _renameFolderPath(from, path);
    }
    final siblings = allFolderPaths.where((f) => f != path && parentOf(f) == parent).toList()
      ..sort(compareFolders);
    final at = siblings.indexOf(target);
    siblings.insert(after ? at + 1 : at, path);
    settings.folderOrder
      ..removeWhere((f) => siblings.contains(f) || !allFolderPaths.contains(f))
      ..addAll(siblings);
    notifyListeners(); // move at once; the save follows
    await store.saveSettings(settings);
  }

  /// Moves folder [path] one place up (-1) or down (1) among its siblings.
  Future<void> moveFolderBy(String path, int delta) async {
    String parentOf(String p) => p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';
    final sibs = allFolderPaths.where((f) => parentOf(f) == parentOf(path)).toList()..sort(compareFolders);
    final i = sibs.indexOf(path), j = i + delta;
    if (i < 0 || j < 0 || j >= sibs.length) return;
    await placeFolder(path, sibs[j], after: delta > 0);
  }

  /// All folder paths in use (explicit folders and folders holding notes).
  Set<String> get allFolderPaths {
    final out = <String>{...settings.extraFolders};
    for (final n in notes) {
      var f = n.folder;
      while (f.isNotEmpty) {
        out.add(f);
        final i = f.lastIndexOf('/');
        f = i < 0 ? '' : f.substring(0, i);
      }
    }
    return out;
  }

  /// Renames the last part of [path]. Returns an error message, or null on success.
  Future<String?> renameFolder(String path, String newName) async {
    final name = newName.trim();
    if (name.isEmpty) return 'Name can\'t be empty.';
    if (name.contains('/')) return 'Name can\'t contain "/".';
    final i = path.lastIndexOf('/');
    final newPath = i < 0 ? name : '${path.substring(0, i)}/$name';
    if (newPath == path) return null;
    if (allFolderPaths.contains(newPath)) return 'A folder called "$name" already exists here.';
    await _renameFolderPath(path, newPath);
    return null;
  }

  /// Moves folder [from] and everything under it to [newPath].
  Future<void> _renameFolderPath(String from, String newPath) async {

    // Rename in extraFolders (all descendants too)
    final updated = <String>[];
    for (final f in settings.extraFolders) {
      if (f == from) {
        updated.add(newPath);
      } else if (f.startsWith('$from/')) {
        updated.add('$newPath/${f.substring(from.length + 1)}');
      } else {
        updated.add(f);
      }
    }
    settings.extraFolders
      ..clear()
      ..addAll(updated);

    // So does its place in the order.
    for (var i = 0; i < settings.folderOrder.length; i++) {
      final f = settings.folderOrder[i];
      if (f == from) {
        settings.folderOrder[i] = newPath;
      } else if (f.startsWith('$from/')) {
        settings.folderOrder[i] = '$newPath/${f.substring(from.length + 1)}';
      }
    }

    // Deck links follow the folder.
    final links = Map<String, String>.of(settings.folderDecks);
    settings.folderDecks.clear();
    for (final e in links.entries) {
      final f = e.key;
      final moved = f == from
          ? newPath
          : f.startsWith('$from/') ? '$newPath/${f.substring(from.length + 1)}' : f;
      settings.folderDecks[moved] = e.value;
    }

    // Update notes
    for (final n in notes) {
      if (n.folder == from) {
        n.folder = newPath;
        await store.saveNote(n);
      } else if (n.folder.startsWith('$from/')) {
        n.folder = '$newPath/${n.folder.substring(from.length + 1)}';
        await store.saveNote(n);
      }
    }
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setNoteFolder(Note n, String folder) async {
    n.folder = folder;
    n.modified = DateTime.now().toUtc();
    await store.saveNote(n);
    notifyListeners();
  }

  /// A note to open on the Notes page (⌘P from anywhere); the page clears it.
  String? openNoteRequest;
  /// With it: text to find in that note, and which match to show.
  String? openNoteFind;
  int openNoteFindIndex = 0;
  void requestOpenNote(String id, {String? find, int index = 0}) {
    openNoteRequest = id;
    openNoteFind = find;
    openNoteFindIndex = index;
    notifyListeners();
  }

  // ── placed flags ──
  List<PlacedFlag> flagsOn(String noteId) => [for (final f in noteFlags) if (f.noteId == noteId) f];

  /// When a flag was last added, moved, changed or removed (the note editor's
  /// Cmd+Z undoes the flag when that is newer than the last typing).
  DateTime? lastFlagChange;
  /// The last undo step is a Notes-page action (flags, deleting a note or folder),
  /// which the note editor's Cmd+Z should undo before its own text.
  bool get undoIsFlag {
    final i = _undoIndexFor(page);
    return i >= 0 &&
        const {'Add flag', 'Move flag', 'Edit flag', 'Remove flag', 'Delete note', 'Delete folder'}
            .contains(_undo[i].label);
  }

  Future<PlacedFlag> addNoteFlag(String noteId, double x, double y,
      {FlagType type = FlagType.general, String comment = '', int? line, double dy = 0, String anchor = ''}) async {
    _checkpoint('Add flag', {UndoPart.flags});
    lastFlagChange = DateTime.now();
    final f = PlacedFlag(
        id: 'f${DateTime.now().microsecondsSinceEpoch}', noteId: noteId, x: x, y: y, type: type, comment: comment,
        line: line, dy: dy, anchor: anchor);
    noteFlags.add(f);
    notifyListeners();
    unawaited(store.saveNoteFlags(noteFlags)); // the type dialog opens straight away
    return f;
  }

  Future<void> updateNoteFlag(PlacedFlag f,
      {double? x, double? y, FlagType? type, String? comment, int? line, double? dy, String? anchor}) async {
    final moves = x != null || y != null;
    final changes = (x != null && x != f.x) || (y != null && y != f.y) ||
        (type != null && type != f.type) || (comment != null && comment.trim() != f.comment);
    if (!changes) return;
    _checkpoint(moves ? 'Move flag' : 'Edit flag', {UndoPart.flags});
    lastFlagChange = DateTime.now();
    if (line != null) {
      f.line = line;
      f.dy = dy ?? 0;
      f.anchor = anchor ?? '';
    }
    if (x != null) f.x = x.clamp(0.0, 1.0);
    if (y != null) f.y = y < 0 ? 0 : y;
    if (type != null) f.type = type;
    if (comment != null) f.comment = comment.trim();
    notifyListeners();
    await store.saveNoteFlags(noteFlags);
  }

  /// Gives old flags (no line) their line. No undo step: nothing visible changes.
  Future<void> anchorNoteFlags(List<(PlacedFlag, ({int line, double dy, String anchor}))> list) async {
    for (final (f, a) in list) {
      f.line = a.line;
      f.dy = a.dy;
      f.anchor = a.anchor;
    }
    notifyListeners();
    await store.saveNoteFlags(noteFlags);
  }

  /// After [n]'s text was saved: keeps each of its flags on its line.
  Future<void> reanchorFlagsOn(Note n) async {
    if (reanchorFlags(flagsOn(n.id), n.body.split('\n'))) await store.saveNoteFlags(noteFlags);
  }

  /// Adds flags converted from old inline ⚑ markers (no undo step: the markers
  /// are gone from the note text by then).
  Future<void> importNoteFlags(List<PlacedFlag> fs) async {
    noteFlags.addAll(fs);
    notifyListeners();
    await store.saveNoteFlags(noteFlags);
  }

  Future<void> removeNoteFlag(PlacedFlag f) async {
    _checkpoint('Remove flag', {UndoPart.flags});
    lastFlagChange = DateTime.now();
    noteFlags.removeWhere((x) => x.id == f.id);
    notifyListeners();
    await store.saveNoteFlags(noteFlags);
  }

  /// Keyword words (lower case) that are not linked in note [n].
  Set<String> unlinkedWords(Note n) {
    final pre = '${n.id}|';
    return {for (final k in settings.kwUnlinked) if (k.startsWith(pre)) k.substring(pre.length)};
  }

  /// Stops (or restarts) [word] showing as a keyword in note [n].
  Future<void> setKeywordLinked(Note n, String word, bool linked) async {
    final key = '${n.id}|${word.trim().toLowerCase()}';
    if (linked) {
      settings.kwUnlinked.remove(key);
    } else {
      settings.kwUnlinked.add(key);
    }
    notifyListeners();
    await store.saveSettings(settings);
  }

  bool isNotePinned(Note n) => settings.pinnedNotes.contains(n.id);

  /// Notes in a folder: pinned first, then as arranged by dragging, then the
  /// rest by title.
  int compareNotes(Note a, Note b) {
    final pa = isNotePinned(a) ? 0 : 1, pb = isNotePinned(b) ? 0 : 1;
    if (pa != pb) return pa - pb;
    final o = settings.noteOrder;
    final ia = o.indexOf(a.id), ib = o.indexOf(b.id);
    if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
    if (ia >= 0) return -1;
    if (ib >= 0) return 1;
    return naturalCompare(a.title, b.title);
  }

  /// Puts [note] just above (or below, when [after]) [target], moving it into
  /// [target]'s folder first if needed. The whole folder's order is written
  /// down, so later notes don't jump in by title.
  Future<void> placeNote(Note note, Note target, {required bool after}) async {
    if (note.id == target.id) return;
    _checkpoint('Move note', {UndoPart.settings});
    if (note.folder != target.folder) await setNoteFolder(note, target.folder);
    final sibs = notes.where((n) => n.folder == target.folder && n.id != note.id).toList()
      ..sort(compareNotes);
    final at = sibs.indexWhere((n) => n.id == target.id);
    sibs.insert(after ? at + 1 : at, note);
    final ids = {for (final n in sibs) n.id};
    final alive = {for (final n in notes) n.id};
    settings.noteOrder
      ..removeWhere((id) => ids.contains(id) || !alive.contains(id))
      ..addAll(ids);
    notifyListeners();
    await store.saveSettings(settings);
  }

  /// Moves [note] one place up (-1) or down (1) in its folder.
  Future<void> moveNoteBy(Note note, int delta) async {
    final sibs = notes.where((n) => n.folder == note.folder).toList()..sort(compareNotes);
    final i = sibs.indexWhere((n) => n.id == note.id), j = i + delta;
    if (i < 0 || j < 0 || j >= sibs.length) return;
    await placeNote(note, sibs[j], after: delta > 0);
  }

  Future<void> toggleNotePin(Note n) async {
    if (settings.pinnedNotes.contains(n.id)) {
      settings.pinnedNotes.remove(n.id);
    } else {
      settings.pinnedNotes.add(n.id);
    }
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> deleteNote(Note n) async {
    _checkpoint('Delete note', {UndoPart.notes, UndoPart.keywords, UndoPart.flags});
    lastFlagChange = DateTime.now();
    notes.removeWhere((x) => x.id == n.id);
    keywords.removeWhere((k) => k.noteId == n.id);
    if (noteFlags.any((f) => f.noteId == n.id)) {
      noteFlags.removeWhere((f) => f.noteId == n.id);
      await store.saveNoteFlags(noteFlags);
    }
    await store.deleteNote(n);
    await store.saveKeywords(keywords);
    notifyListeners();
  }

  // ---------------------------------------------------------------- keywords / flashcards

  Future<Keyword> addKeyword(String word, {String? context, String? noteId, String? noteTitle}) async {
    final k = Keyword(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      word: word.trim(),
      context: context,
      noteId: noteId,
      noteTitle: noteTitle,
    );
    // Keywords from a note in a linked folder go to that folder's deck.
    final note = notes.where((n) => n.id == noteId).firstOrNull;
    if (note != null) k.deck = defaultDeckForFolder(note.folder);
    keywords.add(k);
    await store.saveKeywords(keywords);
    notifyListeners();
    return k;
  }

  /// The folder (subject) of the note keyword [k] was made in: where it links.
  String keywordHome(Keyword k) => notes.where((n) => n.id == k.noteId).firstOrNull?.folder ?? '';

  /// Keywords that link in a note in [folder].
  List<Keyword> keywordsLinkingIn(String folder) =>
      [for (final k in keywords) if (keywordLinksIn(global: k.global, home: keywordHome(k), folder: folder)) k];

  /// Lets [k] link in every note (true) or only in its own subject (false).
  Future<void> setKeywordGlobal(Keyword k, bool on) async {
    _checkpoint(on ? 'Link keyword everywhere' : 'Link keyword in its subject', {UndoPart.keywords});
    k.global = on;
    await store.saveKeywords(keywords);
    notifyListeners();
  }

  /// Makes [phrase] stand for keyword [k] wherever it's written. If [phrase]
  /// is a keyword of its own ("PCB" into "process control block"), that keyword
  /// is folded in: it goes, its other phrases come along, and its definition is
  /// kept only when [k] has none.
  Future<void> addKeywordAlias(Keyword k, String phrase) async {
    String norm(String w) => w.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final p = phrase.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (p.isEmpty || norm(p) == norm(k.word)) return;
    final merged = [for (final o in keywords) if (o.id != k.id && norm(o.word) == norm(p)) o];
    if (merged.isEmpty && k.aliases.any((a) => norm(a) == norm(p))) return;
    _checkpoint('Add to keyword', {UndoPart.keywords, if (merged.isNotEmpty) UndoPart.cards});
    final extra = [p, for (final o in merged) ...o.aliases];
    // A phrase stands for one keyword only.
    for (final o in keywords) {
      o.aliases.removeWhere((a) => extra.any((e) => norm(e) == norm(a)));
    }
    for (final e in extra) {
      if (norm(e) != norm(k.word) && !k.aliases.any((a) => norm(a) == norm(e))) k.aliases.add(e);
    }
    String? def;
    for (final o in merged) {
      keywords.removeWhere((x) => x.id == o.id);
      ankiCards.removeWhere((c) => c.id == 'kw_${o.id}');
      if (!k.isFlashcard && def == null && o.isFlashcard) def = o.definition;
    }
    if (def != null) {
      await setDefinition(k, def); // saves keywords and cards
    } else {
      await store.saveKeywords(keywords);
      if (merged.isNotEmpty) await store.saveFlashcards(ankiCards);
    }
    notifyListeners();
  }

  /// The keyword [word] is a phrase of, if any.
  Keyword? keywordWithAlias(String word) {
    final w = word.trim().toLowerCase();
    return keywords.where((k) => k.aliases.any((a) => a.toLowerCase() == w)).firstOrNull;
  }

  Future<void> removeKeywordAlias(Keyword k, String phrase) async {
    if (!k.aliases.contains(phrase)) return;
    _checkpoint('Remove from keyword', {UndoPart.keywords});
    k.aliases.remove(phrase);
    await store.saveKeywords(keywords);
    notifyListeners();
  }

  Future<void> setDefinition(Keyword k, String definition, {String? deck, String? front}) async {
    k.definition = definition.trim().isEmpty ? null : definition.trim();
    if (deck != null) k.deck = deck;
    if (front != null) k.front = front.trim().isEmpty || front.trim() == k.word ? null : front.trim();
    await store.saveKeywords(keywords);
    // Keep ankiCards in sync: add/update/remove the keyword-sourced card.
    final cardId = 'kw_${k.id}';
    if (k.isFlashcard) {
      final idx = ankiCards.indexWhere((c) => c.id == cardId);
      if (idx >= 0) {
        ankiCards[idx].back = k.definition!;
        ankiCards[idx].deck = k.deck;
        ankiCards[idx].front = k.cardFront;
      } else {
        ankiCards.add(Flashcard(
          id: cardId, front: k.cardFront, back: k.definition!,
          source: 'keyword', deck: k.deck,
          tags: k.noteTitle != null ? ['note:${k.noteTitle}'] : [],
        ));
      }
    } else {
      ankiCards.removeWhere((c) => c.id == cardId);
    }
    await store.saveFlashcards(ankiCards);
    notifyListeners();
  }

  Future<void> deleteKeyword(Keyword k) async {
    keywords.removeWhere((x) => x.id == k.id);
    ankiCards.removeWhere((c) => c.id == 'kw_${k.id}');
    await store.saveKeywords(keywords);
    await store.saveFlashcards(ankiCards);
    notifyListeners();
  }

  List<Keyword> keywordsFor(Note n) =>
      keywords.where((k) => k.noteId == n.id).toList()
        ..sort((a, b) => a.created.compareTo(b.created));

  List<Keyword> get flashcards =>
      keywords.where((k) => k.isFlashcard).toList()
        ..sort((a, b) => a.word.compareTo(b.word));

  // All cards for study: anki imports + keyword-based
  List<Flashcard> get allStudyCards {
    final kCards = flashcards.map((k) => Flashcard(
          id: 'kw_${k.id}',
          front: k.cardFront,
          back: k.definition!,
          source: 'keyword',
        )).toList();
    return [...ankiCards, ...kCards];
  }

  List<Flashcard> get dueCards => ankiCards.where((c) => c.isDue).toList()
    ..sort((a, b) => (a.due ?? DateTime(0)).compareTo(b.due ?? DateTime(0)));

  Future<void> reviewCard(Flashcard card, int rating) async {
    card.review(rating);
    _logReview(rating >= 2);
    buryTwinOf(card);
    await _syncReverse();
    await store.saveFlashcards(ankiCards);
    await store.saveReviewLog(reviewLog);
    notifyListeners();
  }

  /// Restore a card to a previous state (for undo). Saves without reviewing.
  Future<void> restoreCard(Flashcard card, Map<String, dynamic> snap) async {
    card.due = snap['due'] != null ? DateTime.parse(snap['due'] as String) : null;
    card.interval = (snap['interval'] as num).toInt();
    card.easeFactor = (snap['easeFactor'] as num).toDouble();
    card.reviews = (snap['reviews'] as num).toInt();
    card.lapses = (snap['lapses'] as num).toInt();
    card.learningStep = (snap['learningStep'] as num? ?? 0).toInt();
    card.firstSeen = snap['firstSeen'] != null ? DateTime.parse(snap['firstSeen'] as String) : null;
    card.suspended = (snap['suspended'] as bool?) ?? false;
    card.reviewHistory = (snap['reviewHistory'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        [];
    _undoLastLog();
    await store.saveFlashcards(ankiCards);
    await store.saveReviewLog(reviewLog);
    notifyListeners();
  }

  void _logReview(bool correct) {
    final n = DateTime.now().toUtc();
    final key = '${n.year}-${n.month.toString().padLeft(2,'0')}-${n.day.toString().padLeft(2,'0')}';
    final entry = reviewLog[key] ?? [0, 0];
    reviewLog[key] = [entry[0] + (correct ? 1 : 0), entry[1] + 1];
  }

  void _undoLastLog() {
    final n = DateTime.now().toUtc();
    final key = '${n.year}-${n.month.toString().padLeft(2,'0')}-${n.day.toString().padLeft(2,'0')}';
    final entry = reviewLog[key];
    if (entry == null || entry[1] == 0) return;
    // Best effort: decrement total, keep correct the same (we don't know if the undone review was correct)
    reviewLog[key] = [math.max(0, entry[0] - 1), math.max(0, entry[1] - 1)];
  }

  int get newCardsStartedToday {
    final n = DateTime.now().toUtc();
    final today = DateTime.utc(n.year, n.month, n.day);
    return ankiCards.where((c) => c.firstSeen != null &&
        c.firstSeen!.year == today.year &&
        c.firstSeen!.month == today.month &&
        c.firstSeen!.day == today.day).length;
  }

  Future<void> suspendCard(Flashcard card, {bool? value}) async {
    _checkpoint('Suspend card', {UndoPart.cards});
    card.suspended = value ?? !card.suspended;
    await store.saveFlashcards(ankiCards);
    notifyListeners();
  }

  Future<void> buryCard(Flashcard card) async {
    _checkpoint('Bury card', {UndoPart.cards});
    card.buriedUntil = Flashcard.todayUtc();
    await store.saveFlashcards(ankiCards);
    notifyListeners();
  }

  Future<({int added, int duplicates})> importAnki(String content, {String deck = ''}) async {
    final existing = {for (final c in ankiCards) c.dupKey};
    final result = parseAnkiTxt(content, existing);
    if (deck.isNotEmpty) {
      for (final c in result.cards) c.deck = deck;
    }
    ankiCards.addAll(result.cards);
    await store.saveFlashcards(ankiCards);
    if (deck.isNotEmpty) await _ensureDeck(deck);
    notifyListeners();
    return (added: result.cards.length, duplicates: result.duplicates);
  }

  Future<({int added, int duplicates, String deckName})> importApkg(
      String path, {String deck = ''}) async {
    final existing = {for (final c in ankiCards) c.dupKey};
    final result = await parseApkg(path, existing);
    // User-supplied name takes precedence; fall back to database-detected name.
    final finalDeck = deck.trim().isNotEmpty ? deck.trim() : result.deckName;
    if (finalDeck.isNotEmpty) {
      for (final c in result.cards) c.deck = finalDeck;
    }
    ankiCards.addAll(result.cards);
    await store.saveFlashcards(ankiCards);
    if (finalDeck.isNotEmpty) await _ensureDeck(finalDeck);
    notifyListeners();
    return (added: result.cards.length, duplicates: result.duplicates, deckName: finalDeck);
  }

  Future<void> _ensureDeck(String name) async {
    if (!flashcardDecks.contains(name)) {
      flashcardDecks = ([...flashcardDecks, name]..sort());
      await store.saveFlashcardDecks(flashcardDecks);
    }
  }

  Future<void> updateFlashcard(Flashcard card, String front, String back, List<String> tags,
      {String? deck, String? paper, String? example}) async {
    // A reverse twin is edited through its card (the twin's question is the
    // card's answer), so both directions always say the same thing.
    if (card.isReverse) {
      final src = twinOf(card);
      if (src != null) {
        await updateFlashcard(src, back, front, tags, deck: deck, paper: paper, example: example);
        return;
      }
    }
    card.front = front;
    card.back = back;
    card.tags = tags;
    if (deck != null) card.deck = deck;
    if (paper != null) card.paper = paper;
    if (example != null) card.example = example;
    // A keyword card edited in Cards keeps its keyword in step; the word in
    // the note is never changed.
    if (card.id.startsWith('kw_')) {
      final k = keywords.where((k) => 'kw_${k.id}' == card.id).firstOrNull;
      if (k != null) {
        k.front = front.trim() == k.word ? null : front.trim();
        k.definition = back.trim().isEmpty ? k.definition : back.trim();
        k.deck = card.deck;
        await store.saveKeywords(keywords);
      }
    }
    await store.saveFlashcards(ankiCards);
    await _syncReverse();
    notifyListeners();
  }

  /// Log [minutes] to a time-based habit by name. Returns true if the habit was found.
  Future<bool> logStudyTime(String habitName, int minutes) async {
    final todayKey = ymd(DateTime.now().toUtc());
    final h = habits.values.firstWhere(
      (h) => h.name.toLowerCase() == habitName.toLowerCase() &&
          !settings.archived.contains(h.name),
      orElse: () => Habit(name: ''),
    );
    if (h.name.isEmpty) return false;
    final existing = h.entries[todayKey];
    final added = (existing?.value ?? 0) + minutes;
    h.entries[todayKey] = HabitEntry(added, existing?.memo ?? '');
    await store.saveHabits(habits);
    notifyListeners();
    return true;
  }

  // ---------------------------------------------------------------- weight

  Future<void> logWeight(String date, double kg) async {
    _checkpoint('Log weight', {UndoPart.weight});
    final i = weightEntries.indexWhere((e) => e.date == date);
    if (i >= 0) {
      weightEntries[i].kg = kg;
    } else {
      weightEntries.add(WeightEntry(date: date, kg: kg));
      weightEntries.sort((a, b) => a.date.compareTo(b.date));
    }
    await store.saveWeight(weightEntries);
    notifyListeners();
  }

  Future<void> deleteWeightEntry(String date) async {
    _checkpoint('Delete weight', {UndoPart.weight});
    weightEntries.removeWhere((e) => e.date == date);
    await store.saveWeight(weightEntries);
    notifyListeners();
  }

  Future<void> addFlashcard(String front, String back, List<String> tags,
      {String deck = '', String paper = '', String example = ''}) async {
    ankiCards.add(Flashcard(id: _newCardId(), front: front, back: back, tags: tags, source: 'manual', deck: deck,
        paper: paper, example: example));
    await store.saveFlashcards(ankiCards);
    await _syncReverse();
    notifyListeners();
  }

  String _newCardId() {
    final rng = math.Random();
    return '${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}'
        '${rng.nextInt(0xfffff).toRadixString(16).padLeft(5, '0')}';
  }

  // ── concept cards: fields (tags), papers, questions still to answer ──

  /// Questions saved while reading, answer not written yet (never studied).
  List<CardToWrite> cardsToWrite = [];

  /// Every tag used on a card or a question to write, by how often, most first.
  /// Fields: card tags you chose. Tags with a colon (note:…, imported Anki tags) are
  /// the app's own bookkeeping, not fields.
  static bool isField(String t) => !t.contains(':');

  /// Fields used by cards (or questions to write) in [deck].
  List<String> cardTagsIn(String deck) {
    final used = {
      for (final c in ankiCards) if (c.deck == deck) ...c.tags,
      for (final c in cardsToWrite) if (c.deck == deck) ...c.tags,
    };
    return cardTags.where(used.contains).toList();
  }

  List<String> get cardTags {
    final n = <String, int>{};
    for (final t in [for (final c in ankiCards) ...c.tags, for (final c in cardsToWrite) ...c.tags]
        .where(isField)) {
      n[t] = (n[t] ?? 0) + 1;
    }
    return n.keys.toList()..sort((a, b) => n[b]!.compareTo(n[a]!) != 0 ? n[b]!.compareTo(n[a]!) : a.compareTo(b));
  }

  /// Papers cards came from, newest first.
  List<String> get cardPapers {
    final last = <String, DateTime>{};
    for (final (p, d) in [for (final c in ankiCards) (c.paper, c.created), for (final c in cardsToWrite) (c.paper, c.created)]) {
      if (p.isEmpty) continue;
      if (last[p] == null || d.isAfter(last[p]!)) last[p] = d;
    }
    return last.keys.toList()..sort((a, b) => last[b]!.compareTo(last[a]!));
  }

  /// Cards and questions to write from [paper] (case and spaces ignored).
  int cardsFromPaper(String paper, {String? exceptId}) {
    final k = paper.trim().toLowerCase();
    if (k.isEmpty) return 0;
    return ankiCards.where((c) => c.id != exceptId && c.paper.trim().toLowerCase() == k).length +
        cardsToWrite.where((c) => c.id != exceptId && c.paper.trim().toLowerCase() == k).length;
  }

  Future<void> saveCardToWrite({String? id, required String front, String deck = '', List<String> tags = const [],
      String paper = ''}) async {
    final c = id == null ? null : cardsToWrite.where((x) => x.id == id).firstOrNull;
    if (c == null) {
      cardsToWrite.add(CardToWrite(id: _newCardId(), front: front, deck: deck, tags: tags, paper: paper));
    } else {
      c..front = front..deck = deck..tags = tags..paper = paper;
    }
    await store.saveCardsToWrite(cardsToWrite);
    if (deck.isNotEmpty) await createDeck(deck);
    notifyListeners();
  }

  Future<void> deleteCardToWrite(String id) async {
    cardsToWrite.removeWhere((c) => c.id == id);
    await store.saveCardsToWrite(cardsToWrite);
    notifyListeners();
  }

  /// The answer is written: the question becomes a card.
  Future<void> answerCardToWrite(String id, {required String front, required String back, String example = '',
      String deck = '', List<String> tags = const [], String paper = ''}) async {
    await addFlashcard(front, back, tags, deck: deck, paper: paper, example: example);
    await deleteCardToWrite(id);
  }

  /// Deleting a card deletes its reverse twin too. Deleting only a twin keeps
  /// the card and marks it one-way, so the twin isn't made again.
  Future<void> deleteFlashcard(Flashcard card) async {
    _checkpoint('Delete card', {UndoPart.cards});
    if (card.isReverse) {
      final src = twinOf(card);
      if (src != null && !src.tags.contains(noReverseTag)) src.tags = [...src.tags, noReverseTag];
    }
    ankiCards.removeWhere((c) => c.id == card.id);
    await _syncReverse();
    await store.saveFlashcards(ankiCards);
    notifyListeners();
  }

  // ── deck settings and reverse cards ──

  /// The settings that apply to [deck] (its own, else its nearest parent's).
  DeckSettings deckSettingsOf(String deck) => deckSettingsFor(deck, settings.deckSettings);

  /// Gives [deck] its own settings, or (null) makes it use its parent's again.
  /// Reverse twins are added, set aside or brought back to match.
  Future<void> setDeckSettings(String deck, DeckSettings? s) async {
    if (s == null) {
      settings.deckSettings.remove(deck);
    } else {
      settings.deckSettings[deck] = s;
    }
    await store.saveSettings(settings);
    await _syncReverse();
    notifyListeners();
  }

  /// Reverse twins in [deck] and its subdecks: active now, and cards that will
  /// get one once they are learned.
  ({int active, int waiting, int oneWay}) reverseCountsIn(String deck) {
    final inIt = ankiCards.where((c) => inDeck(c.deck, deck));
    final twins = {for (final c in inIt) if (c.isReverse) c.reverseOf};
    var waiting = 0, oneWay = 0;
    for (final c in inIt.where((c) => !c.isReverse)) {
      if (twins.contains(c.id)) continue;
      if (!canReverse(c)) {
        oneWay++;
      } else if (deckSettingsOf(c.deck).reverse) {
        waiting++;
      }
    }
    return (active: twins.length, waiting: waiting, oneWay: oneWay);
  }

  /// The other direction of [card]: its twin, or the card a twin reverses.
  Flashcard? twinOf(Flashcard card) {
    final id = card.isReverse ? card.reverseOf : reverseIdOf(card.id);
    return ankiCards.where((c) => c.id == id && (card.isReverse ? true : c.reverseOf == card.id)).firstOrNull;
  }

  /// After [card] is answered, its other direction waits until tomorrow, so
  /// the second side isn't answered from what was just seen. Cards in the
  /// middle of learning are left alone (their steps are minutes apart).
  void buryTwinOf(Flashcard card) {
    final t = twinOf(card);
    if (t == null || t.learningStep > 0) return;
    t.buriedUntil = Flashcard.todayUtc();
  }

  /// Adds, sets aside, brings back or updates reverse twins to match the deck
  /// settings; saves what changed.
  Future<void> _syncReverse() async {
    if (!syncReverseCards(ankiCards, reverseParked, deckSettingsOf)) return;
    await store.saveFlashcards(ankiCards);
    await store.saveReverseParked(reverseParked);
  }

  Future<void> createDeck(String name) async {
    final trimmed = cleanDeckName(name);
    if (trimmed.isEmpty || flashcardDecks.contains(trimmed)) return;
    // A new deck goes at the end. A card may already use the name (saved before
    // the deck), so it is left out first: listed twice broke the deck menus.
    settings.deckOrder = [...allDecks.where((d) => d != trimmed), trimmed];
    await store.saveSettings(settings);
    flashcardDecks = ([...flashcardDecks, trimmed]..sort());
    await store.saveFlashcardDecks(flashcardDecks);
    notifyListeners();
  }

  /// Deletes [name]. Its cards go to the parent deck (no deck at the top
  /// level) and its subdecks move up a level, so nothing is lost.
  Future<void> deleteDeck(String name) async {
    await _remapDecks((d) => afterDelete(d, name), dropFromOrder: name);
  }

  /// Renames [oldName]; its subdecks, cards, questions to write, keywords,
  /// exams and folder links follow. Renaming onto an existing deck merges them.
  Future<void> renameDeck(String oldName, String newName) async {
    final trimmed = cleanDeckName(newName);
    if (trimmed.isEmpty || trimmed == oldName || inDeck(trimmed, oldName)) return;
    await _remapDecks((d) => renameInBranch(d, oldName, trimmed));
  }

  /// Applies [map] to every deck name stored anywhere, then saves.
  Future<void> _remapDecks(String Function(String) map, {String? dropFromOrder}) async {
    for (final c in ankiCards) {
      if (c.deck.isNotEmpty) c.deck = map(c.deck);
    }
    for (final c in cardsToWrite) {
      if (c.deck.isNotEmpty) c.deck = map(c.deck);
    }
    for (final k in keywords) {
      if (k.deck.isNotEmpty) k.deck = map(k.deck);
    }
    var examsChanged = false;
    for (final e in exams) {
      if (e.deck.isEmpty) continue;
      final d = map(e.deck);
      if (d != e.deck) { e.deck = d; examsChanged = true; }
    }
    settings.folderDecks.updateAll((_, d) => map(d));
    settings.folderDecks.removeWhere((_, d) => d.isEmpty);
    settings.deckOrder = [
      for (final d in {for (final d in settings.deckOrder) if (d != dropFromOrder) map(d)}) if (d.isNotEmpty) d,
    ];
    // A deck's own settings follow it; a deleted deck's go (its subdecks then
    // use their new parent's). On a merge, the deck that was there keeps its own.
    final ownSettings = Map.of(settings.deckSettings);
    settings.deckSettings.clear();
    for (final e in ownSettings.entries) {
      if (e.key == dropFromOrder) continue;
      final to = map(e.key);
      if (to.isNotEmpty) settings.deckSettings.putIfAbsent(to, () => e.value);
    }
    final collapsed = {for (final d in settings.collapsedDecks) if (d != dropFromOrder) map(d)}..remove('');
    settings.collapsedDecks..clear()..addAll(collapsed);
    flashcardDecks = ({for (final d in flashcardDecks) map(d)}..remove('')).toList()..sort();
    await store.saveKeywords(keywords);
    await store.saveSettings(settings);
    await store.saveFlashcardDecks(flashcardDecks);
    await store.saveFlashcards(ankiCards);
    await store.saveCardsToWrite(cardsToWrite);
    if (examsChanged) await store.saveExams(exams);
    await _syncReverse();
    notifyListeners();
  }

  // ---------------------------------------------------------------- calendar

  /// All calendar events: iCal feeds + locally-created events.
  List<CalendarEvent> get allEvents => [
        ...calendarEvents,
        // Repeating events are expanded from 120 days back to a year ahead.
        for (final e in localEvents)
          ...e.occurrences(DateTime.now().subtract(const Duration(days: 120)),
              DateTime.now().add(const Duration(days: 366))),
      ];

  Future<void> createLocalEvent(LocalEvent e) async {
    _checkpoint('New event', {UndoPart.events});
    localEvents.add(e);
    await store.saveLocalEvents(localEvents);
    notifyListeners();
  }

  Future<void> updateLocalEvent(LocalEvent e) async {
    _checkpoint('Edit event', {UndoPart.events, UndoPart.tasks});
    final idx = localEvents.indexWhere((x) => x.id == e.id);
    if (idx >= 0) {
      localEvents[idx] = e;
    } else {
      localEvents.add(e);
    }
    await store.saveLocalEvents(localEvents);
    await _refreshTaskEventSnapshots();
    await _syncRepeatTasks();
    notifyListeners();
  }

  /// Repeating events' tasks are made on the day (a daily event would otherwise
  /// fill Planned with copies); the calendar shows them on later occurrences.
  static const repeatTaskDays = 1;

  /// Makes [title] a task for every occurrence of repeating event [e] (or stops it).
  Future<void> setRepeatTask(LocalEvent e, String title, bool on) async {
    _checkpoint(on ? 'Repeat task' : 'Stop repeating task', {UndoPart.events, UndoPart.tasks});
    e.repeatTasks.remove(title);
    if (on) {
      e.repeatTasks.add(title);
    } else {
      // Unticked copies on later days go; today's stays.
      tasks.removeWhere((t) => !t.done && t.title == title && (t.eventUid ?? '').startsWith('${e.id}@') &&
          t.eventUid!.substring(e.id.length + 1).compareTo(todayKey) > 0);
      await store.saveTasks(tasks);
    }
    await store.saveLocalEvents(localEvents);
    await _syncRepeatTasks();
    notifyListeners();
  }

  /// Each repeating event with repeat tasks gets them for its occurrence today
  /// ([repeatTaskDays]); a skipped day, a day already gone by, or a
  /// title no longer repeated loses its unticked ones. True if anything changed.
  Future<bool> _syncRepeatTasks() async {
    var changed = false;
    final byId = {for (final e in localEvents) e.id: e};
    // Remove the ones that no longer belong.
    tasks.removeWhere((t) {
      final uid = t.eventUid;
      if (t.done || uid == null || !uid.contains('@')) return false;
      final at = uid.indexOf('@');
      final e = byId[uid.substring(0, at)];
      final day = uid.substring(at + 1);
      if (e == null || !e.repeatTasks.contains(t.title)) return false;
      final gone = e.skipDates.contains(day) || day.compareTo(todayKey) < 0;
      if (gone) changed = true;
      return gone;
    });
    var n = 0;
    for (final e in localEvents) {
      if (!e.repeats || e.repeatTasks.isEmpty) continue;
      final s0 = e.start.toLocal();
      for (var i = 0; i < repeatTaskDays; i++) {
        final d = today.add(Duration(days: i));
        if (!e.occursOn(d)) continue;
        final uid = '${e.id}@${ymd(d)}';
        for (final title in e.repeatTasks) {
          if (tasks.any((t) => t.eventUid == uid && t.title == title)) continue;
          tasks.add(Task(
            id: 't${DateTime.now().microsecondsSinceEpoch}${n++}',
            title: title,
            created: todayKey,
            eventUid: uid,
            eventTitle: e.title,
            eventStart: DateTime(d.year, d.month, d.day, s0.hour, s0.minute),
          ));
          changed = true;
        }
      }
    }
    if (changed) await store.saveTasks(tasks);
    return changed;
  }

  /// Drop one occurrence of a repeating event (uid "<id>@<yyyy-mm-dd>").
  Future<void> skipOccurrence(String uid) async {
    _checkpoint('Skip event', {UndoPart.events, UndoPart.tasks});
    final at = uid.indexOf('@');
    if (at < 0) return;
    final e = localEvents.where((x) => x.id == uid.substring(0, at)).firstOrNull;
    if (e == null) return;
    e.skipDates.add(uid.substring(at + 1));
    await store.saveLocalEvents(localEvents);
    await _syncRepeatTasks(); // that day's repeat tasks go with it
    notifyListeners();
  }

  /// Tick or untick a repeating event for the day [dayKey] (yyyy-mm-dd).
  Future<void> toggleLocalEventDone(String id, String dayKey) async {
    _checkpoint('Tick event', {UndoPart.events});
    final e = localEvents.where((x) => x.id == id).firstOrNull;
    if (e == null) return;
    if (!e.doneDates.remove(dayKey)) e.doneDates.add(dayKey);
    notifyListeners(); // show it at once; the save follows
    await store.saveLocalEvents(localEvents);
  }

  Future<void> deleteLocalEvent(String id) async {
    _checkpoint('Delete event', {UndoPart.events, UndoPart.tasks});
    localEvents.removeWhere((e) => e.id == id);
    await store.saveLocalEvents(localEvents);
    // A task whose deadline entry is deleted no longer has a deadline (the task stays).
    var changed = false;
    for (final t in tasks) {
      if (t.deadlineEventId == id) { t.deadlineEventId = null; t.deadline = null; changed = true; }
    }
    if (changed) await store.saveTasks(tasks);
    notifyListeners();
  }

  Future<void> _loadCalendarCache() async {
    final all = <CalendarEvent>[];
    for (final feed in settings.calendars) {
      final cached = await store.loadCalendarCache(feed.id);
      if (cached != null) {
        all.addAll(parseIcal(cached, calendarName: feed.name, calendarId: feed.id));
      }
    }
    calendarEvents = all;
  }

  Future<void> refreshCalendar() async {
    if (settings.calendars.isEmpty) {
      calendarError = 'No calendars added — add an iCal URL in Settings.';
      notifyListeners();
      return;
    }
    final results = await Future.wait(
      settings.calendars.map((feed) => _fetchFeed(feed)),
    );
    calendarEvents = [for (final r in results) ...r];
    calendarLastFetch = DateTime.now();
    await _refreshTaskEventSnapshots();
    // Surface first error, if any (others are silently cached).
    calendarError = null;
    notifyListeners();
  }

  Future<List<CalendarEvent>> _fetchFeed(CalendarFeed feed) async {
    final url = feed.url;
    final id = feed.id;
    final name = feed.name;
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 20);
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'Orlin/1.0 (personal calendar reader)');
      final res = await req.close();
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final ics = await res.transform(const Utf8Decoder()).join();
      client.close();
      await store.saveCalendarCache(id, ics);
      return parseIcal(ics, calendarName: name, calendarId: id);
    } catch (_) {
      final cached = await store.loadCalendarCache(id);
      if (cached != null) return parseIcal(cached, calendarName: name, calendarId: id);
      return [];
    }
  }

  void _startCalendarTimer() {
    _calendarTimer?.cancel();
    if (settings.calendars.isEmpty) return;
    if (calendarEvents.isEmpty) refreshCalendar();
    _calendarTimer =
        Timer.periodic(const Duration(minutes: 15), (_) => refreshCalendar());
  }

  /// Events from now up to 60 days ahead, sorted chronologically.
  List<CalendarEvent> get upcomingEvents {
    final now = DateTime.now();
    final cutoff = now.add(const Duration(days: 60));
    return allEvents
        .where((e) =>
            e.start.isAfter(now.subtract(const Duration(hours: 1))) &&
            e.start.isBefore(cutoff))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
  }

  Future<void> addCalendar(String name, String url) async {
    final feed = CalendarFeed(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name.trim(),
      url: url.trim(),
    );
    settings.calendars.add(feed);
    await store.saveSettings(settings);
    _startCalendarTimer();
    // Fetch the new feed immediately in background.
    _fetchFeed(feed).then((events) {
      calendarEvents
        ..removeWhere((e) => e.calendarId == feed.id)
        ..addAll(events);
      calendarLastFetch = DateTime.now();
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> removeCalendar(String id) async {
    settings.calendars.removeWhere((c) => c.id == id);
    calendarEvents.removeWhere((e) => e.calendarId == id);
    await store.saveSettings(settings);
    if (settings.calendars.isEmpty) _calendarTimer?.cancel();
    notifyListeners();
  }

  Future<void> updateCalendar(String id, String name, String url) async {
    final feed = settings.calendars.firstWhere((c) => c.id == id);
    feed.name = name.trim();
    feed.url = url.trim();
    await store.saveSettings(settings);
    _fetchFeed(feed).then((events) {
      calendarEvents
        ..removeWhere((e) => e.calendarId == feed.id)
        ..addAll(events);
      calendarLastFetch = DateTime.now();
      notifyListeners();
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _liyalsTimer?.cancel();
    _calendarTimer?.cancel();
    _studyTimerTick?.cancel();
    _dataWatcher?.cancel();
    _piSyncTimer?.cancel();
    super.dispose();
  }

  /// Saved form values, falling back to a guess from the folder name.
  Map<String, String> draftFor(String name) =>
      {...guessFromName(name), 'gender': 'men', ...?listingDrafts[name]};

  Future<void> saveDraft(String name, Map<String, String> fields) async {
    listingDrafts[name] = {for (final e in fields.entries) if (e.value.trim().isNotEmpty) e.key: e.value};
    await store.saveListings(listingDrafts);
  }

  /// Writes listing.txt (liyals studio format) next to the item's photos.
  Future<String> writeListingFile(LiyalsItem item, Map<String, String> fields) async {
    await saveDraft(item.name, fields);
    final f = await liyals.listingTarget(item);
    await f.writeAsString(buildListing(fields).toFile(fields));
    await _scanFolders();
    notifyListeners();
    return f.path;
  }

  Future<String?> openStudio() async {
    final f = liyals.studioLauncher;
    if (!await f.exists()) return 'liyals studio not found at ${f.path}';
    await Process.run('open', [f.path]);
    return null;
  }

  Future<void> openFolder(Directory d) => openPath(d.path);

  /// Opens a file or folder with its default app (Finder, Excel, ...).
  Future<void> openPath(String path) async {
    if (Platform.isMacOS) await Process.run('open', [path]);
  }
}

/// Which data an undo step snapshots.
enum UndoPart { habits, tasks, food, gym, events, paychecks, water, weight, cards, goals, settings, flags, notes, keywords, study }

class _UndoStep {
  _UndoStep(this.label, this.page, this.data);
  final String label;
  final int page;
  final Map<UndoPart, String> data;
}
