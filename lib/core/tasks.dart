/// One-off to-dos. Unfinished tasks roll over to the next day; finished ones
/// stay visible on the day they were ticked, then drop out of Today.
class Task {
  Task({required this.id, required this.title, required this.created, this.doneOn, this.dueDate});

  final String id;
  String title;

  /// yyyy-mm-dd the task was added.
  final String created;

  /// yyyy-mm-dd it was ticked, or null.
  String? doneOn;

  /// Optional due date (yyyy-mm-dd). Undone tasks past this date are overdue.
  String? dueDate;

  bool get done => doneOn != null;

  bool isOverdue(String today) => !done && dueDate != null && dueDate!.compareTo(today) < 0;

  /// True if this task should appear in the main Today list.
  /// Undone tasks always show; done tasks show only on the day they were ticked.
  bool visibleOn(String today) => doneOn == null || doneOn == today;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': created,
        if (doneOn != null) 'doneOn': doneOn,
        if (dueDate != null) 'dueDate': dueDate,
      };

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        created: j['created'] as String,
        doneOn: j['doneOn'] as String?,
        dueDate: j['dueDate'] as String?,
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
    this.cursorGlow = true,
    this.cexHourlyRate = 0.0,
    List<CalendarFeed>? calendars,
    List<String>? extraFolders,
    this.lastNotifDate,
  })  : archived = archived ?? {'Ordering in'},
        pinned = pinned ?? {},
        hiddenPicks = hiddenPicks ?? {},
        redo = redo ?? {},
        pinnedNotes = pinnedNotes ?? {},
        calendars = calendars ?? [],
        extraFolders = extraFolders ?? [];

  final Set<String> archived;
  final Set<String> pinned;
  final Set<String> hiddenPicks;
  final Set<String> redo;
  final Set<String> pinnedNotes;
  bool cursorGlow;
  double cexHourlyRate; // 0 = not set
  List<CalendarFeed> calendars;
  /// Folder names that exist independently of any note (persist even when empty).
  List<String> extraFolders;
  /// yyyy-mm-dd of last due-flashcard notification sent (avoid repeating daily).
  String? lastNotifDate;

  Map<String, dynamic> toJson() => {
        'archived': archived.toList()..sort(),
        'pinned': pinned.toList()..sort(),
        'hiddenPicks': hiddenPicks.toList()..sort(),
        'redo': redo.toList()..sort(),
        'pinnedNotes': pinnedNotes.toList()..sort(),
        'cursorGlow': cursorGlow,
        if (cexHourlyRate > 0) 'cexHourlyRate': cexHourlyRate,
        'calendars': [for (final c in calendars) c.toJson()],
        'extraFolders': extraFolders..sort(),
        if (lastNotifDate != null) 'lastNotifDate': lastNotifDate,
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
      cursorGlow: (j['cursorGlow'] as bool?) ?? true,
      cexHourlyRate: (j['cexHourlyRate'] as num?)?.toDouble() ?? 0.0,
      calendars: calendars,
      extraFolders: [for (final s in (j['extraFolders'] as List? ?? const [])) s as String],
      lastNotifDate: j['lastNotifDate'] as String?,
    );
  }
}
