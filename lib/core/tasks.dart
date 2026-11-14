/// One-off to-dos. Unfinished tasks roll over to the next day; finished ones
/// stay visible on the day they were ticked, then drop out of Today.
class Task {
  Task({required this.id, required this.title, required this.created, this.doneOn});

  final String id;
  String title;

  /// yyyy-mm-dd the task was added.
  final String created;

  /// yyyy-mm-dd it was ticked, or null.
  String? doneOn;

  bool get done => doneOn != null;

  bool visibleOn(String today) => doneOn == null || doneOn == today;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': created,
        if (doneOn != null) 'doneOn': doneOn,
      };

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        created: j['created'] as String,
        doneOn: j['doneOn'] as String?,
      );
}

/// Small persisted preferences (data/settings.json).
class Settings {
  Settings({
    Set<String>? archived,
    Set<String>? pinned,
    Set<String>? hiddenPicks,
    Set<String>? redo,
    this.cursorGlow = true,
    this.calendarUrl = '',
  })  : archived = archived ?? {'Ordering in'},
        pinned = pinned ?? {},
        hiddenPicks = hiddenPicks ?? {},
        redo = redo ?? {};

  final Set<String> archived;
  final Set<String> pinned;
  final Set<String> hiddenPicks;
  final Set<String> redo;
  bool cursorGlow;
  String calendarUrl;

  Map<String, dynamic> toJson() => {
        'archived': archived.toList()..sort(),
        'pinned': pinned.toList()..sort(),
        'hiddenPicks': hiddenPicks.toList()..sort(),
        'redo': redo.toList()..sort(),
        'cursorGlow': cursorGlow,
        'calendarUrl': calendarUrl,
      };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        archived: {for (final s in (j['archived'] as List? ?? const [])) s as String},
        pinned: {for (final s in (j['pinned'] as List? ?? const [])) s as String},
        hiddenPicks: {for (final s in (j['hiddenPicks'] as List? ?? const [])) s as String},
        redo: {for (final s in (j['redo'] as List? ?? const [])) s as String},
        cursorGlow: (j['cursorGlow'] as bool?) ?? true,
        calendarUrl: (j['calendarUrl'] as String?) ?? '',
      );
}
