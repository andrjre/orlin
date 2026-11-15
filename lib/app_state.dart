import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'core/calendar.dart';
import 'core/gym.dart';
import 'core/local_event.dart';
import 'core/habit_import.dart';
import 'core/habit_stats.dart';
import 'core/listing.dart';
import 'core/liyals_files.dart';
import 'core/models.dart';
import 'core/notes.dart';
import 'core/picks.dart';
import 'core/store.dart';
import 'core/tasks.dart';
import 'core/tracker.dart';

class AppState extends ChangeNotifier {
  AppState(this.store, this.liyals);

  final DataStore store;
  final LiyalsFolders liyals;
  Map<String, Habit> habits = {};
  List<GymSession> gym = [];
  List<Task> tasks = [];
  Settings settings = Settings();
  Map<String, Map<String, String>> listingDrafts = {};
  Map<String, Set<String>> picks = {};
  List<LiyalsItem> liyalsItems = [];
  int listedCount = 0;
  String? liyalsNotice;
  String? liyalsError;
  List<TrackerRow> tracker = [];
  DateTime? trackerSaved;
  String? trackerError;
  bool loading = true;
  String? error;
  String? lastImport;

  // Notes & keywords
  List<Note> notes = [];
  List<Keyword> keywords = [];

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
      habits = await store.loadHabits();
      gym = await store.loadGym();
      tasks = await store.loadTasks();
      settings = await store.loadSettings();
      listingDrafts = await store.loadListings();
      picks = await store.loadPicks();
      notes = await store.loadNotes();
      keywords = await store.loadKeywords();
      localEvents = await store.loadLocalEvents();
      if (habits.isEmpty) await importLatest();
      await _loadCalendarCache();
      await refreshLiyals();
      _watchLiyals();
      _startCalendarTimer();
    } catch (e) {
      error = '$e';
    }
    loading = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------- refresh

  /// Reloads all data files from disk and refetches every calendar feed.
  Future<void> refresh() async {
    try {
      habits = await store.loadHabits();
      gym = await store.loadGym();
      tasks = await store.loadTasks();
      settings = await store.loadSettings();
      picks = await store.loadPicks();
      notes = await store.loadNotes();
      keywords = await store.loadKeywords();
      localEvents = await store.loadLocalEvents();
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

  /// Habits shown on Today: active, not quit habits. Goal habits (the bigger
  /// tiles with a progress bar) first, then tick habits; A-Z within each.
  List<Habit> get todayHabits => activeHabits.where((h) => !h.quit).toList()
    ..sort((a, b) {
      final big = (a.kind == HabitKind.check ? 1 : 0).compareTo(b.kind == HabitKind.check ? 1 : 0);
      return big != 0 ? big : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

  /// Longest current streak first.
  List<Habit> _sorted(Iterable<Habit> hs) => hs.toList()
    ..sort((a, b) {
      final s = currentStreak(b, today).compareTo(currentStreak(a, today));
      return s != 0 ? s : a.name.compareTo(b.name);
    });

  HabitEntry? entryToday(Habit h) => h.entries[todayKey];

  /// Sets today's value (0 clears the day). Keeps any memo.
  Future<void> setToday(Habit h, double value) async {
    final old = h.entries[todayKey];
    if (value <= 0 && (old == null || old.memo.isEmpty)) {
      h.entries.remove(todayKey);
    } else {
      h.entries[todayKey] = HabitEntry(value < 0 ? 0 : value, old?.memo ?? '');
    }
    await store.saveHabits(habits);
    notifyListeners();
  }

  /// Check habits flip between done and not done; goal habits jump to the goal or back to 0.
  Future<void> toggleToday(Habit h) {
    final done = isDone(h, entryToday(h));
    final target = (h.kind == HabitKind.check) ? 1.0 : (h.goal ?? 1);
    return setToday(h, done ? 0 : target);
  }

  Future<void> stepToday(Habit h, double delta) =>
      setToday(h, ((entryToday(h)?.value ?? 0) + delta).clamp(0, double.infinity).toDouble());

  Future<void> createHabit({
    required String name,
    required String emoji,
    required HabitKind kind,
    double? goal,
    required int color,
  }) async {
    final n = name.trim();
    if (n.isEmpty || habits.containsKey(n)) return;
    habits[n] = Habit(
      name: n,
      emoji: emoji.trim(),
      unit: kind == HabitKind.time ? 'min' : '',
      goal: kind == HabitKind.check ? 1 : goal,
      color: color,
    );
    settings.pinned.add(n);
    settings.archived.remove(n);
    await store.saveHabits(habits);
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> toggleCursorGlow() async {
    settings.cursorGlow = !settings.cursorGlow;
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> archive(Habit h) async {
    settings.archived.add(h.name);
    settings.pinned.remove(h.name);
    await store.saveSettings(settings);
    notifyListeners();
  }

  Future<void> unarchive(Habit h) async {
    settings.archived.remove(h.name);
    settings.pinned.add(h.name);
    await store.saveSettings(settings);
    notifyListeners();
  }

  /// Removes the habit and its history from the dashboard. A later Habit-app import would bring it back.
  Future<void> deleteHabit(Habit h) async {
    habits.remove(h.name);
    settings.archived.remove(h.name);
    settings.pinned.remove(h.name);
    await store.saveHabits(habits);
    await store.saveSettings(settings);
    notifyListeners();
  }

  // ---------------------------------------------------------------- tasks

  List<Task> get todayTasks {
    final t = tasks.where((t) => t.visibleOn(todayKey)).toList()
      ..sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        return a.created.compareTo(b.created);
      });
    return t;
  }

  Future<void> addTask(String title) async {
    final t = title.trim();
    if (t.isEmpty) return;
    tasks.add(Task(id: 't${DateTime.now().microsecondsSinceEpoch}', title: t, created: todayKey));
    await store.saveTasks(tasks);
    notifyListeners();
  }

  Future<void> toggleTask(Task t) async {
    t.doneOn = t.done ? null : todayKey;
    await store.saveTasks(tasks);
    notifyListeners();
  }

  Future<void> deleteTask(Task t) async {
    tasks.removeWhere((x) => x.id == t.id);
    await store.saveTasks(tasks);
    notifyListeners();
  }

  // ---------------------------------------------------------------- Claude's picks

  List<Pick> get visiblePicks => dailyPicks.where((p) => !settings.hiddenPicks.contains(p.id)).toList();

  bool pickDone(Pick p) => picks[p.id]?.contains(todayKey) ?? false;

  int pickStreakOf(Pick p) => pickStreak(picks[p.id] ?? const {}, today);

  Future<void> togglePick(Pick p) async {
    final days = picks.putIfAbsent(p.id, () => <String>{});
    if (!days.remove(todayKey)) days.add(todayKey);
    await store.savePicks(picks);
    notifyListeners();
  }

  Future<void> setPickHidden(Pick p, bool hidden) async {
    hidden ? settings.hiddenPicks.add(p.id) : settings.hiddenPicks.remove(p.id);
    await store.saveSettings(settings);
    notifyListeners();
  }

  /// Today's habits + picks + tasks done, out of total.
  (int, int) get todayProgress {
    final hs = todayHabits;
    final ps = visiblePicks;
    final ts = todayTasks;
    final done = hs.where((h) => isDone(h, entryToday(h))).length +
        ps.where(pickDone).length +
        ts.where((t) => t.done).length;
    return (done, hs.length + ps.length + ts.length);
  }

  /// Share of Today habits done on [day] (for the week strip).
  double dayScore(DateTime day) {
    final hs = todayHabits;
    if (hs.isEmpty) return 0;
    return hs.where((h) => doneOn(h, day)).length / hs.length;
  }

  // ---------------------------------------------------------------- gym

  Future<void> addSession(GymSession s) async {
    gym.add(s);
    gym.sort((a, b) => b.date.compareTo(a.date));
    await store.saveGym(gym);
    notifyListeners();
  }

  Future<void> deleteSession(String id) async {
    gym.removeWhere((s) => s.id == id);
    await store.saveGym(gym);
    notifyListeners();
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

  /// Rescans item folders and re-reads the tracker (the tracker is never written).
  Future<void> refreshLiyals() async {
    await _scanFolders();
    await _readTracker();
    notifyListeners();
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

  Future<void> _readTracker() async {
    try {
      final f = liyals.tracker;
      if (await f.exists()) {
        tracker = await readTracker(f.path);
        trackerSaved = await f.lastModified();
        trackerError = null;
      } else {
        trackerError = 'Tracker not found at ${f.path}';
      }
    } catch (e) {
      // Usually Excel mid-save; keep showing the last good read.
      if (tracker.isEmpty) trackerError = 'Could not read the tracker: $e';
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
  TrackerRow? trackerMatch(LiyalsItem i) => matchFolder(i.name, tracker);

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

  /// Every 15s: pick up folder changes (new photos, finished edits) and
  /// re-read the tracker if it has been saved since the last read.
  void _watchLiyals() {
    _liyalsTimer?.cancel();
    _liyalsTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      try {
        final before = _folderSignature();
        final notice = liyalsNotice;
        await _scanFolders();
        var changed = before != _folderSignature() || notice != liyalsNotice;
        final f = liyals.tracker;
        if (await f.exists()) {
          final m = await f.lastModified();
          if (trackerSaved == null || m != trackerSaved) {
            await _readTracker();
            changed = true;
          }
        }
        if (changed) notifyListeners();
      } catch (_) {}
    });
  }

  // ---------------------------------------------------------------- notes

  Future<Note> createNote() async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final n = Note(id: id, title: 'New note');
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
    notifyListeners();
  }

  Future<void> deleteNote(Note n) async {
    notes.removeWhere((x) => x.id == n.id);
    keywords.removeWhere((k) => k.noteId == n.id);
    await store.deleteNote(n);
    await store.saveKeywords(keywords);
    notifyListeners();
  }

  // ---------------------------------------------------------------- keywords / flashcards

  Future<Keyword> addKeyword(String word, {String? context, String? noteId}) async {
    final k = Keyword(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      word: word.trim(),
      context: context,
      noteId: noteId,
    );
    keywords.add(k);
    await store.saveKeywords(keywords);
    notifyListeners();
    return k;
  }

  Future<void> setDefinition(Keyword k, String definition) async {
    k.definition = definition.trim().isEmpty ? null : definition.trim();
    await store.saveKeywords(keywords);
    notifyListeners();
  }

  Future<void> deleteKeyword(Keyword k) async {
    keywords.removeWhere((x) => x.id == k.id);
    await store.saveKeywords(keywords);
    notifyListeners();
  }

  List<Keyword> keywordsFor(Note n) =>
      keywords.where((k) => k.noteId == n.id).toList()
        ..sort((a, b) => a.created.compareTo(b.created));

  List<Keyword> get flashcards =>
      keywords.where((k) => k.isFlashcard).toList()
        ..sort((a, b) => a.word.compareTo(b.word));

  // ---------------------------------------------------------------- calendar

  /// All calendar events: iCal feeds + locally-created events.
  List<CalendarEvent> get allEvents => [
        ...calendarEvents,
        for (final e in localEvents) e.toCalendarEvent(),
      ];

  Future<void> createLocalEvent(LocalEvent e) async {
    localEvents.add(e);
    await store.saveLocalEvents(localEvents);
    notifyListeners();
  }

  Future<void> updateLocalEvent(LocalEvent e) async {
    final idx = localEvents.indexWhere((x) => x.id == e.id);
    if (idx >= 0) localEvents[idx] = e;
    await store.saveLocalEvents(localEvents);
    notifyListeners();
  }

  Future<void> deleteLocalEvent(String id) async {
    localEvents.removeWhere((e) => e.id == id);
    await store.saveLocalEvents(localEvents);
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
