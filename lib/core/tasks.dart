import 'decks.dart';

/// One-off to-dos. Unfinished tasks roll over to the next day; finished ones
/// stay visible on the day they were ticked, then drop out of Today.
class Task {
  Task({required this.id, required this.title, required this.created,
        this.doneOn, this.deadline, this.deadlineEventId, List<String>? tags,
        this.eventUid, this.eventTitle, this.eventStart, List<TaskPart>? parts})
      : tags = tags ?? [],
        parts = parts ?? [];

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

  /// Steps of the task, ticked one by one (JSON `parts`). Ticking the last
  /// one finishes the task.
  List<TaskPart> parts;

  int get partsDone => parts.where((p) => p.done).length;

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
        if (parts.isNotEmpty) 'parts': [for (final p in parts) p.toJson()],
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
        parts: [for (final p in (j['parts'] as List?) ?? const []) TaskPart.fromJson(p as Map<String, dynamic>)],
      );
}

/// One step of a task: its text and whether it is done (JSON {t, d}).
class TaskPart {
  TaskPart(this.title, {this.done = false});
  String title;
  bool done;

  Map<String, dynamic> toJson() => {'t': title, if (done) 'd': true};

  factory TaskPart.fromJson(Map<String, dynamic> j) =>
      TaskPart((j['t'] ?? '') as String, done: j['d'] == true);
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
    this.cexHourlyRate = 0.0,
    CursorPrefs? cursor,
    TypingPrefs? typing,
    List<CalendarFeed>? calendars,
    List<String>? extraFolders,
    List<String>? folderOrder,
    List<String>? noteOrder,
    List<String>? deckOrder,
    Set<String>? collapsedDecks,
    Map<String, DeckSettings>? deckSettings,
    Map<String, String>? folderDecks,
    this.rotaStart,
    this.homeInstead,
    this.rotaRoutine,
  })  : cursor = cursor ?? CursorPrefs(),
        typing = typing ?? TypingPrefs(),
        folderDecks = folderDecks ?? {},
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
        extraFolders = extraFolders ?? [],
        folderOrder = folderOrder ?? [],
        noteOrder = noteOrder ?? [],
        deckOrder = deckOrder ?? [],
        collapsedDecks = collapsedDecks ?? {},
        deckSettings = deckSettings ?? {};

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
  double cexHourlyRate; // 0 = not set
  CursorPrefs cursor;
  TypingPrefs typing;
  List<CalendarFeed> calendars;
  /// Folder names that exist independently of any note (persist even when empty).
  List<String> extraFolders;
  /// Folder paths in the order they were arranged by dragging. Only the order
  /// among folders with the same parent matters; folders not listed come after,
  /// sorted by name.
  List<String> folderOrder;
  /// Note ids in the order arranged by dragging. Only the order among notes in
  /// the same folder matters; notes not listed come after, sorted by title.
  List<String> noteOrder;
  /// Flashcard decks in the order arranged in Cards; decks not listed come after.
  List<String> deckOrder;
  /// Decks whose subdecks are folded away in the Cards sidebar.
  final Set<String> collapsedDecks;
  /// Deck -> its own settings (core/decks.dart). Subdecks without an entry use their parent's.
  final Map<String, DeckSettings> deckSettings;
  /// Note folder path -> flashcard deck. Subfolders inherit the link.
  final Map<String, String> folderDecks;
  /// yyyy-mm-dd that counts as Day 1 of the workout rota (core/rota.dart).
  String? rotaStart;
  /// The built-in routine in use as the rota (Use as my rota); the rota from
  /// before it is in data/rota_previous.json.
  String? rotaRoutine;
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
        if (cexHourlyRate > 0) 'cexHourlyRate': cexHourlyRate,
        'cursor': cursor.toJson(),
        'typing': typing.toJson(),
        'calendars': [for (final c in calendars) c.toJson()],
        'extraFolders': extraFolders..sort(),
        if (folderOrder.isNotEmpty) 'folderOrder': folderOrder,
        if (noteOrder.isNotEmpty) 'noteOrder': noteOrder,
        if (deckOrder.isNotEmpty) 'deckOrder': deckOrder,
        if (collapsedDecks.isNotEmpty) 'collapsedDecks': collapsedDecks.toList()..sort(),
        if (deckSettings.isNotEmpty) 'deckSettings': {for (final e in deckSettings.entries) e.key: e.value.toJson()},
        if (folderDecks.isNotEmpty) 'folderDecks': folderDecks,
        if (rotaStart != null) 'rotaStart': rotaStart,
        if (rotaRoutine != null) 'rotaRoutine': rotaRoutine,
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
      cexHourlyRate: (j['cexHourlyRate'] as num?)?.toDouble() ?? 0.0,
      typing: j['typing'] is Map<String, dynamic>
          ? TypingPrefs.fromJson(j['typing'] as Map<String, dynamic>)
          : null,
      cursor: j['cursor'] is Map<String, dynamic>
          ? CursorPrefs.fromJson(j['cursor'] as Map<String, dynamic>)
          // Before 9 Dec: one switch, cursorGlow (the ring, smoothed).
          : CursorPrefs(style: j['cursorGlow'] == false ? CursorStyle.system : CursorStyle.ring),
      calendars: calendars,
      extraFolders: [for (final s in (j['extraFolders'] as List? ?? const [])) s as String],
      folderOrder: [for (final s in (j['folderOrder'] as List? ?? const [])) s as String],
      noteOrder: [for (final s in (j['noteOrder'] as List? ?? const [])) s as String],
      deckOrder: [for (final s in (j['deckOrder'] as List? ?? const [])) s as String],
      collapsedDecks: {for (final s in (j['collapsedDecks'] as List? ?? const [])) s as String},
      deckSettings: {
        for (final e in (j['deckSettings'] as Map<String, dynamic>? ?? const {}).entries)
          e.key: DeckSettings.fromJson(e.value as Map<String, dynamic>),
      },
      folderDecks: {
        for (final e in (j['folderDecks'] as Map<String, dynamic>? ?? const {}).entries)
          e.key: e.value as String,
      },
      rotaStart: j['rotaStart'] as String?,
      rotaRoutine: j['rotaRoutine'] as String?,
      homeInstead: j['homeInstead'] as String?,
    );
  }
}

enum CursorStyle { system, ring, dot, ringDot }

/// The app's own pointer (drawn by ui/cursor_layer.dart); system = the normal macOS one.
class CursorPrefs {
  CursorPrefs({
    this.style = CursorStyle.ring,
    this.size = 1,
    this.smoothing = 2,
    this.react = true,
    this.ripple = true,
    this.glow = true,
  });

  CursorStyle style;
  /// 0 small, 1 medium, 2 large.
  int size;
  /// 0 off, 1 light, 2 smooth.
  int smoothing;
  /// Grows over buttons and links, turns into a text bar over text.
  bool react;
  /// A ring spreads out on each click.
  bool ripple;
  /// Soft halo around the ring.
  bool glow;

  double get scale => const [0.8, 1.0, 1.3][size.clamp(0, 2)];
  /// Time constant of the follow, in seconds (0 = sticks to the pointer).
  double get lag => const [0.0, 0.035, 0.07][smoothing.clamp(0, 2)];

  CursorPrefs copyWith({CursorStyle? style, int? size, int? smoothing, bool? react, bool? ripple, bool? glow}) =>
      CursorPrefs(
        style: style ?? this.style,
        size: size ?? this.size,
        smoothing: smoothing ?? this.smoothing,
        react: react ?? this.react,
        ripple: ripple ?? this.ripple,
        glow: glow ?? this.glow,
      );

  Map<String, dynamic> toJson() => {
        'style': style.name,
        'size': size,
        'smoothing': smoothing,
        'react': react,
        'ripple': ripple,
        'glow': glow,
      };

  factory CursorPrefs.fromJson(Map<String, dynamic> j) => CursorPrefs(
        style: CursorStyle.values.where((v) => v.name == j['style']).firstOrNull ?? CursorStyle.ring,
        size: (j['size'] as num?)?.toInt() ?? 1,
        smoothing: (j['smoothing'] as num?)?.toInt() ?? 2,
        react: j['react'] as bool? ?? true,
        ripple: j['ripple'] as bool? ?? true,
        glow: j['glow'] as bool? ?? true,
      );
}

enum CaretStyle { line, thick, block }

/// The text caret and the font of text you type (every text field).
class TypingPrefs {
  TypingPrefs({this.caret = CaretStyle.line, this.font = 'system', this.spell = true, this.tabSize = 2});

  CaretStyle caret;
  /// system, sfmono, menlo or monaco.
  String font;
  /// Red underline under misspelled words in notes.
  bool spell;
  /// Spaces Tab puts in (and takes out) in notes: 2 or 4.
  int tabSize;

  static const fonts = ['system', 'sfmono', 'menlo', 'monaco'];

  TypingPrefs copyWith({CaretStyle? caret, String? font, bool? spell, int? tabSize}) => TypingPrefs(
      caret: caret ?? this.caret, font: font ?? this.font, spell: spell ?? this.spell, tabSize: tabSize ?? this.tabSize);

  Map<String, dynamic> toJson() =>
      {'caret': caret.name, 'font': font, if (!spell) 'spell': false, if (tabSize != 2) 'tab': tabSize};

  factory TypingPrefs.fromJson(Map<String, dynamic> j) => TypingPrefs(
        caret: CaretStyle.values.where((v) => v.name == j['caret']).firstOrNull ?? CaretStyle.line,
        font: fonts.contains(j['font']) ? j['font'] as String : 'system',
        spell: j['spell'] != false,
        tabSize: j['tab'] == 4 ? 4 : 2,
      );
}
