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
  Settings({Set<String>? archived, Set<String>? pinned, Set<String>? hiddenPicks, Set<String>? redo})
      : archived = archived ?? {'Ordering in'},
        pinned = pinned ?? {},
        hiddenPicks = hiddenPicks ?? {},
        redo = redo ?? {};

  /// Habits the user archived by hand (history kept, hidden from Today).
  final Set<String> archived;

  /// Habits kept active even if they haven't been logged recently.
  final Set<String> pinned;

  /// Claude's daily picks the user switched off.
  final Set<String> hiddenPicks;

  /// Liyals items sent back to toEdit for a redo (not auto-moved to edited).
  final Set<String> redo;

  Map<String, dynamic> toJson() => {
        'archived': archived.toList()..sort(),
        'pinned': pinned.toList()..sort(),
        'hiddenPicks': hiddenPicks.toList()..sort(),
        'redo': redo.toList()..sort(),
      };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        archived: {for (final s in (j['archived'] as List? ?? const [])) s as String},
        pinned: {for (final s in (j['pinned'] as List? ?? const [])) s as String},
        hiddenPicks: {for (final s in (j['hiddenPicks'] as List? ?? const [])) s as String},
        redo: {for (final s in (j['redo'] as List? ?? const [])) s as String},
      );
}
