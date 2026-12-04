/// One-off to-dos. Unfinished tasks roll over to the next day; finished ones
/// stay visible on the day they were ticked, then drop out of Today.
class Task {
  Task({required this.id, required this.title, required this.created,
        this.doneOn, this.deadline, this.deadlineEventId, List<String>? tags,
        this.eventUid, this.eventTitle, this.eventStart})
      : tags = tags ?? [];

  final String id;
  String title;

  /// yyyy-mm-dd the task was added.
  final String created;

  /// yyyy-mm-dd it was ticked, or null.
  String? doneOn;

  /// Optional deadline datetime (UTC). Stored as ISO8601.
  DateTime? deadline;

  /// ID of the linked LocalEvent, if one was auto-created for this deadline.
  String? deadlineEventId;

  /// User-defined tag labels (e.g. "coursework", "internships").
  List<String> tags;

  /// Calendar event this task is for (an exam, a meeting, a deadline), by uid.
  /// Title and start are kept as a snapshot so the link still reads right if
  /// the event drops out of the feed, and so the phone can show it.
  String? eventUid;
  String? eventTitle;
  DateTime? eventStart;

  bool get done => doneOn != null;

  /// Relist reminders for Vinted items (core/relist.dart) are tasks titled
  /// "Relist <item>: ..."; Today shows them on their own tab.
  bool get isRelist => title.startsWith('Relist ');

  bool get isOverdue {
    if (deadline == null || done) return false;
    return deadline!.isBefore(DateTime.now());
  }

  /// True if this task should appear in the main Today list.
  /// Undone tasks always show; done tasks show only on the day they were ticked.
  bool visibleOn(String today) => doneOn == null || doneOn == today;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': created,
        if (doneOn != null) 'doneOn': doneOn,
        if (deadline != null) 'deadline': deadline!.toIso8601String(),
        if (deadlineEventId != null) 'deadlineEventId': deadlineEventId,
        if (tags.isNotEmpty) 'tags': tags,
        if (eventUid != null) 'event': eventUid,
        if (eventTitle != null) 'eventTitle': eventTitle,
        if (eventStart != null) 'eventStart': eventStart!.toIso8601String(),
      };

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        created: j['created'] as String,
        doneOn: j['doneOn'] as String?,
        deadline: j['deadline'] != null ? DateTime.parse(j['deadline'] as String) : null,
        deadlineEventId: j['deadlineEventId'] as String?,
        tags: (j['tags'] as List?)?.cast<String>() ?? [],
        eventUid: j['event'] as String?,
        eventTitle: j['eventTitle'] as String?,
        eventStart: j['eventStart'] != null ? DateTime.tryParse(j['eventStart'] as String) : null,
      );
}

/// One iCal feed (name shown in the Calendar tab, url is the private iCal link).
class CalendarFeed {
  CalendarFeed({required this.id, required this.name, required this.url});

  final String id;
  String name;
  String url;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'url': url};

  factory CalendarFeed.fromJson(Map<String, dynamic> j) => CalendarFeed(
        id: j['id'] as String,
        name: j['name'] as String,
        url: j['url'] as String,
      );
}

/// Small persisted preferences (data/settings.json).
class Settings {
  Settings({
    Set<String>? archived,
    Set<String>? pinned,
    Set<String>? hiddenPicks,
    Set<String>? redo,
    Set<String>? pinnedNotes,
    Set<String>? relistSeen,
    Set<String>? taskTags,
    Set<String>? deletedTaskIds,
    Set<String>? kwUnlinked,
    this.cursorGlow = true,
    this.cexHourlyRate = 0.0,
    List<CalendarFeed>? calendars,
    List<String>? extraFolders,
    Map<String, String>? folderDecks,
    this.rotaStart,
    this.homeInstead,
  })  : folderDecks = folderDecks ?? {},
        archived = archived ?? {'Ordering in'},
        pinned = pinned ?? {},
        hiddenPicks = hiddenPicks ?? {},
        redo = redo ?? {},
        pinnedNotes = pinnedNotes ?? {},
        relistSeen = relistSeen ?? {},
        taskTags = taskTags ?? {},
        deletedTaskIds = deletedTaskIds ?? {},
        kwUnlinked = kwUnlinked ?? {},
        calendars = calendars ?? [],
        extraFolders = extraFolders ?? [];

  final Set<String> archived;
  final Set<String> pinned;
  final Set<String> hiddenPicks;
  final Set<String> redo;
  final Set<String> pinnedNotes;
  /// Relist reminders already turned into todos ("name|21", "name|42").
  final Set<String> relistSeen;
  /// User-created tag labels for tasks.
  final Set<String> taskTags;
  /// IDs of tasks deleted on this device; prevents Pi sync from re-adding them.
  final Set<String> deletedTaskIds;
  /// "noteId|word" (word lower case): a keyword word not linked in that note.
  final Set<String> kwUnlinked;
  bool cursorGlow;
  double cexHourlyRate; // 0 = not set
  List<CalendarFeed> calendars;
  /// Folder names that exist independently of any note (persist even when empty).
  List<String> extraFolders;
  /// Note folder path -> flashcard deck. Subfolders inherit the link.
  final Map<String, String> folderDecks;
  /// yyyy-mm-dd that counts as Day 1 of the workout rota (core/rota.dart).
  String? rotaStart;
  /// "yyyy-mm-dd|<home routine title>" when that day's gym session is being
  /// done at home instead. Ignored on any other day.
  String? homeInstead;

  Map<String, dynamic> toJson() => {
        'archived': archived.toList()..sort(),
        'pinned': pinned.toList()..sort(),
        'hiddenPicks': hiddenPicks.toList()..sort(),
        'redo': redo.toList()..sort(),
        'pinnedNotes': pinnedNotes.toList()..sort(),
        'relistSeen': relistSeen.toList()..sort(),
        if (taskTags.isNotEmpty) 'taskTags': taskTags.toList()..sort(),
        if (deletedTaskIds.isNotEmpty) 'deletedTaskIds': deletedTaskIds.toList()..sort(),
        if (kwUnlinked.isNotEmpty) 'kwUnlinked': kwUnlinked.toList()..sort(),
        'cursorGlow': cursorGlow,
        if (cexHourlyRate > 0) 'cexHourlyRate': cexHourlyRate,
        'calendars': [for (final c in calendars) c.toJson()],
        'extraFolders': extraFolders..sort(),
        if (folderDecks.isNotEmpty) 'folderDecks': folderDecks,
        if (rotaStart != null) 'rotaStart': rotaStart,
        if (homeInstead != null) 'homeInstead': homeInstead,
      };

  factory Settings.fromJson(Map<String, dynamic> j) {
    // Migrate old single calendarUrl field if present.
    List<CalendarFeed> calendars = [];
    final legacy = j['calendarUrl'] as String?;
    if (j['calendars'] != null) {
      calendars = [
        for (final c in j['calendars'] as List)
          CalendarFeed.fromJson(c as Map<String, dynamic>)
      ];
    } else if (legacy != null && legacy.isNotEmpty) {
      calendars = [CalendarFeed(id: 'default', name: 'Calendar', url: legacy)];
    }
    return Settings(
      archived: {for (final s in (j['archived'] as List? ?? const [])) s as String},
      pinned: {for (final s in (j['pinned'] as List? ?? const [])) s as String},
      hiddenPicks: {for (final s in (j['hiddenPicks'] as List? ?? const [])) s as String},
      redo: {for (final s in (j['redo'] as List? ?? const [])) s as String},
      pinnedNotes: {for (final s in (j['pinnedNotes'] as List? ?? const [])) s as String},
      relistSeen: {for (final s in (j['relistSeen'] as List? ?? const [])) s as String},
      taskTags: {for (final s in (j['taskTags'] as List? ?? const [])) s as String},
      deletedTaskIds: {for (final s in (j['deletedTaskIds'] as List? ?? const [])) s as String},
      kwUnlinked: {for (final s in (j['kwUnlinked'] as List? ?? const [])) s as String},
      cursorGlow: (j['cursorGlow'] as bool?) ?? true,
      cexHourlyRate: (j['cexHourlyRate'] as num?)?.toDouble() ?? 0.0,
      calendars: calendars,
      extraFolders: [for (final s in (j['extraFolders'] as List? ?? const [])) s as String],
      folderDecks: {
        for (final e in (j['folderDecks'] as Map<String, dynamic>? ?? const {}).entries)
          e.key: e.value as String,
      },
      rotaStart: j['rotaStart'] as String?,
      homeInstead: j['homeInstead'] as String?,
    );
  }
}
