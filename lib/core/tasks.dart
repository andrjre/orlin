/// One-off to-dos. Unfinished tasks roll over to the next day; finished ones
/// stay visible on the day they were ticked, then drop out of Today.
class Task {
  Task({required this.id, required this.title, required this.created, this.doneOn, this.deadline, this.deadlineEventId});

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

  bool get done => doneOn != null;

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
      };

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        created: j['created'] as String,
        doneOn: j['doneOn'] as String?,
        deadline: j['deadline'] != null ? DateTime.parse(j['deadline'] as String) : null,
        deadlineEventId: j['deadlineEventId'] as String?,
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
    this.cursorGlow = true,
    this.cexHourlyRate = 0.0,
    List<CalendarFeed>? calendars,
    List<String>? extraFolders,
  })  : archived = archived ?? {'Ordering in'},
        pinned = pinned ?? {},
        hiddenPicks = hiddenPicks ?? {},
        redo = redo ?? {},
        pinnedNotes = pinnedNotes ?? {},
        relistSeen = relistSeen ?? {},
        calendars = calendars ?? [],
        extraFolders = extraFolders ?? [];

  final Set<String> archived;
  final Set<String> pinned;
  final Set<String> hiddenPicks;
  final Set<String> redo;
  final Set<String> pinnedNotes;
  /// Relist reminders already turned into todos ("name|21", "name|42").
  final Set<String> relistSeen;
  bool cursorGlow;
  double cexHourlyRate; // 0 = not set
  List<CalendarFeed> calendars;
  /// Folder names that exist independently of any note (persist even when empty).
  List<String> extraFolders;

  Map<String, dynamic> toJson() => {
        'archived': archived.toList()..sort(),
        'pinned': pinned.toList()..sort(),
        'hiddenPicks': hiddenPicks.toList()..sort(),
        'redo': redo.toList()..sort(),
        'pinnedNotes': pinnedNotes.toList()..sort(),
        'relistSeen': relistSeen.toList()..sort(),
        'cursorGlow': cursorGlow,
        if (cexHourlyRate > 0) 'cexHourlyRate': cexHourlyRate,
        'calendars': [for (final c in calendars) c.toJson()],
        'extraFolders': extraFolders..sort(),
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
      cursorGlow: (j['cursorGlow'] as bool?) ?? true,
      cexHourlyRate: (j['cexHourlyRate'] as num?)?.toDouble() ?? 0.0,
      calendars: calendars,
      extraFolders: [for (final s in (j['extraFolders'] as List? ?? const [])) s as String],
    );
  }
}
