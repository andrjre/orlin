# Orlin

Andre's personal productivity app: a Flutter macOS app (Today, Habits, Food, Exercise, Notes, Cards, Calendar,
Finances, Settings) plus a phone web page served by a Raspberry Pi. Andre uses Orlin only (no Habit app now).
Repo: `andrjre/orlin` (private), branch `updates-2026-11-25`. The old planning repo `andrjre/orlin-planning` is superseded.

Before saying something is done: `flutter analyze lib`, `flutter test` (core_test.dart, app_state_test.dart), look at
it on screen (render it in a widget test against a scratch copy of the data, or the phone page in a browser), then
`flutter build macos --release`. Andre reopens the built app himself.

## Run

    bash setup.sh            # once, or after deleting macos/
    flutter run -d macos

`setup.sh` generates `macos/`, turns the App Sandbox off (the app reads and writes `~/Documents`),
sets `PRODUCT_NAME = Orlin`, and opens the window at 1440x920.
After changing anything under `macos/`, do a full rebuild (`flutter clean && flutter run -d macos`), not a hot restart.

## Working with Andre

- For this project he asked for the code to be written for him in full (elsewhere he prefers hints only).
- Direct, short replies. No emojis in replies. Don't invent facts; say what was and wasn't verified.
- He judges by look and feel. Run the app and look at it before saying something is done.
- He likes data shown as tables (spreadsheet style) more than cards and charts.
- The UI should stay calm: when a tab felt "overwhelming" or "all over the place", the fix was fewer things per screen.

## Layout

    lib/core/      pure Dart, no Flutter imports
      models.dart        Habit, HabitEntry; days are UTC midnights (ymd/parseYmd/dayOnly)
      csv.dart           small RFC 4180 parser (quoted multi-line memos)
      habit_import.dart  merges a Habit-app CSV export into habits.json
      habit_stats.dart   streaks, completion rate, weekly totals, heatmap intensity
      gym.dart           GymSession/ExerciseLog; parses Workout memos into sessions
      suggest.dart       next-session targets (progressive overload), move and tip of the day
      picks.dart         "Daily picks": suggested daily actions, ticked separately from habits
      tasks.dart         Task (one-off to-dos) and Settings
      store.dart         DataStore: JSON files, written via temp file + rename
      listing.dart       Vinted listing text from Andre's fixed template
      liyals_files.dart  photo-folder pipeline (toEdit / edited / listed)
      tracker.dart       read-only reader for liyals Tracker.xlsm, incl. in-cell pictures
      flags.dart         note flags (inline ⚑ and placed PlacedFlag), card templates
      exams.dart         exams and their study plan
      patch.dart         applies the Pi's record-level patches (data/inbox)
      natural_sort.dart  "21" after "3"
    lib/ui/        pages; charts are custom-painted (charts.dart)
    lib/app_state.dart   one ChangeNotifier holding everything
    lib/main.dart        welcome overlay + navigation shell

Rules that have held so far:
- No pub dependencies beyond the Flutter SDK. Add one only when there is no reasonable alternative.
- No database. Plain JSON in `data/`.
- State is a plain `ChangeNotifier` (wrappable in Riverpod later).
- Theme is neutral: near-black with one slate accent (`Palette` in `ui/theme.dart`). Andre rejected
  per-habit colours, rarity tiers and anything close to white as an accent.

## Data

Root is `~/Documents/projects/orlin` (override with `ORLIN_HOME`). It is personal data and git-ignored,
except `habit_meta.json`, which the importer needs.

If `~/Documents/projects/orlin` does not exist, the app falls back to `~/Documents/orlin` for existing
installations. Rename the folder when convenient — no data migration needed, just a folder rename.

    data/habits.json      merged habit history
    data/gym.json         sessions: source "habit" (rebuilt from Workout memos on import) or "app" (logged here)
    data/habit_meta.json  colours, goals, emoji exported once from the Habit app's SQLite
    data/tasks.json, settings.json, picks.json, listings.json
    data/cache/tracker/   thumbnails of tracker pictures
    imports/              Habit-app CSV exports; "Import latest export" merges the newest

Things to keep true:
- Importing only adds or updates. A zero/empty row from the Habit app must never wipe a tick made in the app.
- Never rewrite `habits.json` from a fresh import alone: app ticks and app-created habits live only there.
- Habit-app time goals are in seconds; the CSV logs minutes (`applyMeta` converts).
- "Quit" habits succeed when the value stays at or below the goal.
- Day arithmetic uses UTC dates. A local-time version broke streaks at the clock change.

## Liyals (resale business) rules

Andre resells clothing on Vinted as "liyals". His account must not get banned.

- The app never talks to Vinted. No scraping, no automation, no API calls.
- Sales live in `data/reselling.json` (one row per item, with a stable `id`; names repeat, so never
  match rows by name). Pictures are in `data/pictures/`. On 25 Nov 2026 all 54 rows of
  `~/Documents/liyals/liyals Tracker.xlsm` (with their in-cell pictures) were migrated in; the app no
  longer reads or opens the Excel file. Backup of the pre-migration file:
  `data/reselling.before-excel-migration.json`. `core/tracker.dart` still has the .xlsm reader, unused.
- Photo folders are the pipeline, and the folder itself moves:
  `liyals/toEdit/<item>` -> `liyals/edited/<item>` -> `liyals/listed/<item>`.
  toEdit -> edited happens automatically when edits exist (`liyals/ready/<item>` or the Affinity iCloud
  folder of the same name). edited -> listed only when Andre presses Listed. Moves never overwrite.
  Guessing "is it listed" from folder names proved wrong (colour and type words differ), so
  `matchFolder` is a hint only.
- Listing text: `core/listing.dart` is a port of `liyals/liyals-app/listing.py` and must produce
  identical output. Andre does not want the template wording changed.
- Photo editing lives in the separate Python app `liyals/liyals-app` ("liyals studio"); the app just opens it.

## Web / phone version (Raspberry Pi)

`web/index.html` (one file) is served by `sync/pi_server.py`: http://raspberrypi.local:8080 and
https://raspberrypi.local:8443 (password; see Batch 2 below for HTTPS).
- Server: systemd unit `orlin` (copy in sync/orlin.service; Restart=always, log ~/orlin/server.log).
  Deploy: back up the Pi copies, scp web/index.html and sync/pi_server.py, then `sudo systemctl restart orlin`.
- Data: Mac -> Pi every 30s (`sync/mac_to_pi.sh`, launchd; skips data/inbox). Pi -> Mac: notes and images are
  rsynced as files; top-level JSON data files are NOT copied over: each write leaves a record-level patch in
  data/inbox that the Pi delivers to the Mac and deletes once delivered; the Mac app applies patches on start and
  every 5 s (`AppState._applyInbox`, `core/patch.dart`; names applied are remembered in
  data/cache/inbox_applied.txt so a repeat can't undo later changes). Keep `_diff` in pi_server.py and
  `applyPatchOps` in step. A JSON file the Pi writes needs a loader in `_reloadOtherFiles` to show on the Mac.
- The repo copies were behind the Pi until 27 Nov (the Pi had calories, the repo had the study timer);
  they were merged. Keep the repo as the source and deploy from it.
- Notes on the web: list by folder, search, full-screen reader rendered like the app, edit as markdown,
  new notes, tick boxes. Saves send the `modified` stamp they loaded; the server refuses (409) if the
  file changed since. The Mac app reloads notes changed on disk every 5s and refreshes open tabs that
  have no unsaved edits.
- Tabs (27 Nov): bottom bar mirrors the app: Today, Habits, Exercise (workout + food), Notes, Cards,
  Calendar, Money. Page scrolls inside `#scroll`; the bar is a flex footer, not position:fixed.
  New tabs read `/api/data?f=...` (whitelist `_READABLE` in pi_server.py) and write through specific
  endpoints (`/api/gym/add|delete`, `/api/weight/set`, `/api/water/set`, `/api/paycheck/add|delete`,
  `/api/flashcards/review`, `/api/habit/set`, `/api/rota/home`). Each write first pulls the Mac's copy
  of that file (`_pull_file`, rsync --update) so it starts from the latest data.
- The Mac app writes `data/cache/rota_current.json` (the rota in use) for the web, and reloads files the
  web writes when their mtime changes and it wasn't its own save (`store.written`).
- Flashcard scheduling is ported to JS (`reviewCard` in index.html); keep it in step with
  `Flashcard.review` in lib/core/flashcard.dart.
- Barcodes on iPhone: Safari has no BarcodeDetector and no camera stream over plain http, so the food
  log takes a photo (`<input capture>`) and reads it with ZXing (`web/zxing.min.js`, MIT, served at
  /zxing.min.js). Deploy that file with index.html.
- Web can add/edit/suspend/delete flashcards (`/api/flashcards/edit|delete|suspend`) and add photos to
  notes (`/api/note/image`, saved to notes/images and pushed to the Mac). Deleting a note from the web
  (`/api/note/delete`) removes it on the Mac first over ssh and is refused while the Mac is away; the Mac's
  notes watcher drops notes whose file is gone (only ones not modified in the last minute).
- Food search (Mac `searchFood` in core/calories.dart, web `searchOFF` in index.html): names come from
  search.openfoodfacts.org (fast, indexes brands; brand words like "waitrose" become a brands: filter,
  UK products first). Nutrition is fetched from the product API only for the item picked: that API
  answers 429 to bursts. The old /cgi/search.pl and brand-filtered searches mostly return 503.
- Favourite foods: `data/favourite_foods.json`, FoodEntry templates with quantity. Right-click
  a logged food, a Recent row or a search result to add; they list at the top of each meal's add box.
- Food log Manage mode: "Manage" next to the date shows select circles on each food, a
  Select all bar, and per-meal select (tap the meal header). Move / Copy pick a day and a meal ("Keep
  meal" keeps each item's own); Delete asks first. AppState `moveFoodEntries`, `copyFoodEntries`,
  `deleteFoodEntries` resync the Calories habit for every day touched.
- Every food sits in a meal; there is no "Other" section. The Manual form has a meal picker (default: the open
  meal, else time of day: <10 breakfast, <15 lunch, <20 dinner, else snack, same as the phone's `_guessMeal`).
  `addFoodEntry` fills a missing meal the same way, and `_fileUnassignedFoods` files old meal-less entries by the
  time in their id when the food log loads.
- Calorie targets: "Targets" (next to Manage, by the date) opens a Daily targets dialog. Empty protein
  or fat means auto (2 g/kg, 25% of kcal); carbs are what's left. Saved in health_settings.json.
- Phone food tab (30 Nov): Targets sheet (`/api/health_settings/set`), Manage mode (`/api/calories/batch`
  move|copy|delete), favourites in the Log food sheet and "Favourite" in Manage (`/api/favourites/add|delete`).
- Exercises (30 Nov): own illustrations, one style, start + finish frames, drawn by `tool/exercise_art.py`
  (a stick figure solved with 2-bone IK from hip/shoulder/hand/ankle points, plus simple props). The same
  script holds the steps and the rota-name mapping, and writes `lib/core/exercise_catalog.g.dart` and the
  `<script id="exart">` block in web/index.html. Run `python3 tool/exercise_art.py` after editing;
  `python3 tool/exercise_art.py preview out.html` shows every drawing. New rota exercises need an `ex(...)`
  entry, a drawing and a `ROTA` mapping. The figure is a plain stick figure (Andre's choice after two
  shaped versions): every body line the same width (`SW`), round head, far limbs darker. `fig(face=...)`: +1 = chest to the right / lying on the back, -1 = face down;
  feet point right unless `toe` is given (the old guess from the head angle flipped feet). Every exercise must
  have its own drawing with a clearly different start and finish (the script's preview shows them all). Health has two tabs (Overview, Exercises); Exercises is a tile
  grid with a detail panel (`ExerciseLibrary` in ui/exercise_art.dart). Rota exercise names open the same
  detail in a dialog. Phone: Overview / Exercises chips at the top of the Exercise tab.
  No third-party pictures: Darebee is CC BY-NC-ND (no use inside apps), so it is only linked.
- Study timer (Mac, 30 Nov): counts from the clock (`_studyBase` + time since `_studyRunningSince`), not
  ticks; macOS throttles background timers and counted ticks lost minutes. A timer running when the app
  closes comes back running with the gap counted, unless the gap is over 3 hours (then paused, with
  `studyTimerNotice`). Click the time on the Today card to correct it (`setStudyTimerMinutes`).
- Tasks <-> calendar events (1 Dec): `Task.eventUid` (+ `eventTitle`/`eventStart` snapshot, refreshed when
  calendars load) links a task to any event, Google or local. `tasksForEvent(uid)` also counts the task whose
  own deadline event it is. UI: event button and chip on task rows (`ui/event_links.dart`), a Tasks section in
  every event popup (add, tick, link existing; "Due by this" sets deadline = event start without a second
  deadline event), task counts on calendar blocks, Focus line for events within 7 days with open tasks.
  New deadlines from the calendar also create their task (`addDeadlineWithTask`). Phone shows the event line
  under each linked task (read-only).
- Notes find (2 Dec): Cmd+F opens a find bar over the note (Enter / Shift+Enter, Esc). Matches are drawn by
  `_MdController.finds` (offsets map 1:1 because hidden markers keep their characters).
- Line alignment: a line is stored as `<center>…</center>` or `<right>…</right>`. The editor gives each run of
  same-aligned lines its own `_EdText(text, align)` block (text without tags), so Enter keeps the alignment.
  Never add empty text blocks around aligned lines: blocks join with '\n', so they would add blank lines.
  Cmd+L / Cmd+Shift+E / Cmd+R (Cmd+E stays inline code) and ribbon buttons. Preview and phone render it; the
  phone editor keeps it via `data-align`.
- Today tasks: Tasks / Relists tabs (relists = tasks titled "Relist …"), counts beside each. A task with a
  deadline: the clock button opens Change / Remove deadline; the flag line also has an x. Unlinking a task that
  was "due by" its event clears that deadline too.
- Workout mode (2 Dec): "Start workout" on the rota card (Mac `ui/workout_mode.dart`, phone `startWorkout()` in
  index.html). One exercise per screen: one big drawing alternating start/finish every 1.5 s (click to hold),
  steps, set circles (tick starts a 90 s rest timer), Previous/Next (Mac: arrows, Space ticks a set, Esc ends;
  phone: swipe). Finish opens the prefilled Log session / Log workout. Progress isn't saved if you leave.
- Towel exercises removed (Andre: "stupid"): leg curl at home is now Single-leg glute bridge, the Upper A home
  biceps slot is the Under-table row.
- Habit goal history (2 Dec): `Habit.history` is a list of `GoalPeriod(until, unit, goal)`, the settings that
  applied before each change. Entries are never converted. `h.asOf(day)` gives the habit as set up that day
  (same entries map); judge past days with it (heatmaps `dayIntensityOn`, tooltips, Today tile for the viewed
  day, toggleOn). Editing goal or unit in the Edit dialog calls `changeGoal(from: today)`; a second change the
  same day replaces the first. The habit page's weekly chart (`WeekBars`, `weeklyRuns`) is one year of fixed week slots, split only when the unit changes; goal changes show as steps in a dashed weekly-goal line (the current week uses its full-week goal); weekly minutes over 2 h show as hours. The Habit-app import
  leaves unit and goal alone once a habit has history. Phone: `hAt(h, k)` in index.html.
- Timer for any minutes habit (2 Dec): the Study timer times `timerHabit` (Study, Read, any active habit with
  unit min). Switch only at zero (Mac pills under the title; phone pills in #timer-habits). `StudySession.habit`
  is null for Study (all older sessions), else the habit name. A finished session adds its minutes to that habit
  today; `_syncStudyHabit` (on load / phone sessions) only raises an entry to the timed total, never lowers it
  and keeps the memo, so typed-in minutes stay. Phone posts `habit` to /api/study/session (now via _update_json).
- Reloads (2 Dec): the 5 s watcher skips the app's own saves of tasks.json/habits.json (`store.written`), and
  applies outside changes to habits in place (`Habit.refreshFrom`), so screens holding a Habit stay live.
- Sync safety (2 Dec): Pi -> Mac pushes use --update and a failed push is kept in ~/orlin/sync/pending.json and
  retried every 30 s (`/api/pending` lists it). `mac_to_pi.sh` first pulls the pending files (so its --delete
  can't remove a phone note or photo made while the Mac slept), then pushes. /api/sync (phone Reload and its
  5-minute pull) uses --update, so it no longer overwrites newer phone changes. (4 Dec: JSON data files now go
  Pi -> Mac as record-level patches instead, see above, which closed the gap where a Mac save beat a phone change.)
- Backups (2 Dec): `sync/backup.sh`, daily 21:00 via ~/Library/LaunchAgents/com.andrjre.orlin.backup.plist
  (copy in sync/). Dated snapshots of data/ (no cache) in ~/Documents/orlin-backups/ and on the Pi in
  ~/orlin-backups/, hard-linked between days, last 30 kept. Log: /tmp/orlin-backup.log.
- Phone additions (2 Dec): long-press a task -> Edit task / deadline sheet (rename, date + optional time, Remove
  deadline; `/api/task/edit` keeps the red td_<id> deadline event in events.json in step, like `setTaskDeadline`);
  own deadlines show "Due ..." under the task. Orlin's own events now show their repeats on the phone
  (`occursOn` ported from LocalEvent), with their real colours; tapping any event opens it: Orlin events can be
  edited, deleted, and for repeats marked done or skipped for that day (`/api/event/edit`); a task's deadline
  event opens the task sheet; Google events show read-only details. Notes: Pin / Delete in the reader, pinned
  notes listed first (`/api/settings/list` key pinnedNotes). Habit sheet: Archive / Unarchive (same endpoint,
  key archived; also updates `pinned` like the Mac). Food: tap a logged food's name to change its amount.
- Phone calendar (2 Dec): Google-style. Day and Week are one time grid (`renderTimeGrid`, 52 px/hour, whole day,
  scrolls to the first event or an hour before now), events as filled blocks in their calendar colour with dark
  text, title + time + location (iCal LOCATION is now parsed); overlapping events share the width. Title, arrows,
  Today and the Day/Week/Month switch stay pinned (`.cal-stick`), the day header pins under them. Tap an empty
  slot to add an event there, tap a day header for its day view, swipe left/right to move, + button bottom right.
  Month: filled pills, 3 per day then "+N". Events added on the phone store their colour as an ARGB int (a
  "#rrggbb" string would make the Mac's `LocalEvent.fromJson` fail).
- Phone parity (2 Dec), everything on the Mac except Liyals, Anki import and Mac-only settings:
  habit Edit (name, emoji, goal, unit; goal history like `changeGoal`) and Delete (`/api/habit/edit|delete`);
  Goals card on the Habits tab (`goals.json`, `/api/goals/save|delete`); task tags in the task sheet with a tag
  filter above the list (`/api/task/tags`, also adds to settings.taskTags); paycheck edit (tap a row,
  `/api/paycheck/edit`) and CeX hourly rate (`/api/settings/set`); Bury in study (`/api/flashcards/bury`) and deck
  New / Rename / Delete (`/api/decks`, cards, keywords and folder links follow like renameDeck/deleteDeck); notes
  New folder and per-folder Rename / Delete (`/api/notes/folder`, rewrites the affected notes and pushes each),
  Keywords per note with definition / question / deck (`/api/keyword/save|delete`, keeps the kw_<id> flashcard in
  step like setDefinition); New event with Repeat (presets + custom every N days/weeks/months and weekdays), Note,
  and Deadline (red, all-day without a time, optional task via "Add it to my tasks too").
  Watch for id clashes: the always-present New Event modal and Money's add-paycheck form use ev-* and pc-* ids,
  so sheets use es-*, pe-* etc.
- Workout log (3 Dec): `showWorkoutMode` returns the sets ticked per item (null if left); Log session then lists only
  exercises with a ticked set, with that many sets. Each row has a reps / sec switch (`ExerciseLog.seconds`);
  schemes like "3 x 45s" start on sec (`RotaExercise.seconds`). Phone: same, in openLogWorkout(done).
- Theme (3 Dec): text fields are rounded outlined boxes (inputDecorationTheme), outlines use a quiet line colour
  (colorScheme.outline), dialogs have a 16 px radius and a thin border. Fields with `border: InputBorder.none`
  stay borderless.
- Undo (3 Dec): Cmd+Z (Mac) undoes the last change made in the app: habit values and ticks, habits, tasks and
  deadlines, events, food, water, weight, sessions, paychecks, goals, cards. Each action calls
  `_checkpoint(label, parts)` first, which snapshots those parts (`UndoPart`) as JSON; `undo()` restores and saves
  them (habits in place via `refreshFrom`). Checkpoints within 400 ms join one step, so an action that calls
  another (deleteTask -> deleteLocalEvent) undoes in one go. Last 40 steps, in memory only. The key handler in
  `_ShellState._onKey` skips Cmd+Z while a text field has focus. Not covered: changes made on the phone, the timer. Notes have
  their own history (see Note undo). New user actions should get a `_checkpoint` line.
- Count habits and parts (3 Dec): Edit habit always shows a daily goal (not for quit habits); 1 is a tick, more makes
  a tick habit a count (kind comes from goal/unit), via changeGoal so earlier days keep goal 1. `Habit.parts`
  (JSON `parts`) splits a habit into sub-habits; the goal becomes the number of parts, and each day's entry lists
  the parts done (`HabitEntry.parts`, JSON `p`, value = count). `AppState.usesParts(h, day)` is false for days
  before the parts were added (asOf view), so old days stay plain ticks. `togglePart` ticks one; a full tick
  (setOn >= goal) ticks all parts, 0 clears them. Today tiles show part chips instead of +/-. The Habit-app import
  keeps `p`. Pi: `/api/habit/part`, `_uses_parts`, toggle/step/set keep `p`, `/api/habit/edit` takes `parts`;
  phone tiles show the parts checklist (see Parts checklist), the phone Edit habit sheet has a comma-separated Parts field.
- Visual system (3 Dec), keep to it on every page:
  - Top bar: page title + refresh only; the Habit-app import (folder, Import latest export) shows on Habits only.
  - Panels: `GlowPanel` (radius 12, quiet border, faint glow). Lists inside a panel use dividers, not boxes.
  - Headers: `SectionTitle` / `Txt.section` for page sections, `Txt.label` for headers inside sidebars and panels
    ("FLAGS  ·  1", "KEYWORDS  ·  4"). No hand-made letter-spaced styles.
  - Type scale: 10, 11, 12, 13, 15, 18, 22, 28 (+ big numbers). Dialog titles 18 (theme).
  - Row actions (pin, delete, edit) appear on hover (`HoverBuilder`); state markers (pinned, suspended) stay.
  - Status colour on icons only (Focus rows), not tinted boxes. Only the main action is a filled button.
  - No example, "(optional)" or helper text (see memory: Andre dislikes it).
- Food logging (3 Dec), Nutracheck-style. Mac: the + on each meal opens `ui/food_add.dart` (FoodAddDialog): meal
  tabs, search box, and with no search "USUAL FOR <meal>" (your most-logged foods for that meal, newest version of
  each) plus Favourites, with tick circles and "Add N · kcal" to log several at once. Typing ranks YOUR FOODS
  (history, favourites, custom), then UK FOODS (built-in common list + `assets/foods_uk.json`), then PRODUCTS (Open
  Food Facts, debounced, with photos) instantly. Picking opens a portion step (amount, gram/serving chips, live kcal and
  macros); Enter adds and returns to search. The old inline search box in the Calories panel is no longer opened.
  `assets/foods_uk.json` is CoFID 2021 (McCance and Widdowson, PHE, Open Government Licence v3.0), 2,854 foods per
  100 g, built by `tool/cofid_to_json.py`. Nutracheck itself has no public database or API; don't scrape it.
  Phone: same idea in the Log food sheet (meal chips, usual foods with ticks, instant search); `/api/foods/usual`
  (per meal and '*') and `/foods_uk.json` (copy in web/, deploy it with index.html). A + on each meal header opens
  the sheet for that meal.
- The Habit-app import controls were removed (Andre only uses Orlin now). importLatest still runs if habits.json is
  ever empty.
- Portions (3 Dec): `assets/portions.json` (copy in web/, served at /portions.json) maps food names to typical UK
  portions: [label, words, not-words, [[portion, grams], ...]], first match wins, words match whole name words
  (plural -s/-es either way). Per-gram foods (UK list, common list, products) default to their first portion
  ("1 medium potato (175g)"); a product's pack serving comes first. The portion step offers the portions plus
  grams, and counts (½, 1, 1½, 2, 3); a portion logs as unit = label with kcal/macros per portion. Your own foods
  keep the unit and amount you used. Mac `portionsFor` in food_add.dart, phone `portionsFor` in index.html.
- Manual food entry (3 Dec): Mac pencil button in the add-food screen, phone Manual tab: name, portion name,
  calories and P/C/F per portion, how many. Logged as unit = portion; it then appears under "Your foods". Text already
  typed in search becomes the name.
- Tabs (3 Dec): Food has its own tab (Mac `FoodPage` in exercise_page.dart, phone `food` tab with water at the
  bottom). Health is now Exercise: Workout (today's rota card left; progress, body weight, recent sessions right)
  and Exercises (library). No "Usual for <meal>" list any more: an empty search shows favourites only, and while
  typing, foods you've logged come first, most-logged first.
- Food page right column (3 Dec, `_FoodWeek`): THIS WEEK (last 7 days, bar per day against the kcal target, which is
  the thin line; red when over by 10%+; protein), LAST 7 DAYS (average kcal and protein over logged days, days within
  10% of target), MOST CALORIES THIS WEEK (top 6 foods). Stacks under the log below 1050 px.
- Keys (3 Dec): 1-8 open the side-nav pages in order (Today, Habits, Food, Exercise, Notes, Cards, Calendar,
  Finances), 9 Settings. Plain digits only when no text field has focus; Cmd+digit always. Ignored while a dialog is
  open or a note is full screen. The sidebar tooltip shows each page's number.
- Relists (3 Dec): tasks titled "Relist …" are kept out of Today's task list, Focus, event linking and the phone's
  task list (`todayTasks` excludes them). They show in a RELISTS panel on Finances › Spreadsheet (`relistTasks`,
  `_RelistPanel` in liyals_page.dart) and a Relists card on the phone's Money tab. The Today Relists tab is gone.
- Keywords across notes (3 Dec): `KeywordHighlight` (notes_page.dart) draws every keyword word (whole words, any
  case, longest first) with the keyword look wherever it appears in any note, in the editor and preview, without
  changing the text. Phone: `_plainKw` in index.html, tap shows the definition; openNote waits for keywords.
  Hovering a found word shows its definition (Mac). Right-click a found word > "Unlink “x” in this note" (Mac) or tap >
  Unlink here (phone) stops it showing in that note only; right-click again offers Link. Stored as "noteId|word" in
  settings.kwUnlinked (`KeywordHighlight.skip` for the open note; phone `_kwUnlinkedHere`). The note's own <kw> marks
  are never unlinked this way. Folder counts in the notes sidebar include notes in subfolders.
  (4 Dec) Spaces in a keyword match any run of spaces and a word ending in a letter also matches +s/+es
  (`KeywordHighlight.keyOf` maps a match back to its keyword). Keyword.aliases: other phrases standing for a keyword
  (right-click a selection > "Add to keyword…", `_KeywordPicker`; chips with × under the keyword; a phrase belongs to
  one keyword; Pi keeps aliases on /api/keyword/save; phone noteKwAlias). A phrase that is a keyword itself is folded in
  (`addKeywordAlias`: that keyword and its kw_ card go, its phrases move over, its definition only if the target has
  none; merge icon on the keyword row; right-click a <kw> mark; old <kw> marks hover to the owner). Headings never link keywords
  (`KeywordHighlight.off`; phone `_kwOff`). Folders: drop on a folder's top/bottom 30% = place above/below (same
  parent, `placeFolder`), middle = nest. Order in settings.folderOrder (`compareFolders`; follows renames; phone
  `_folderCmp`).
- Barcodes (3 Dec): `barcodeCandidates` also tries EAN-8 codes padded to 13 digits (0000001760224 -> 01760224) and
  the reverse. Not found on the Mac: opens Manual; what you type is saved as a custom food with that barcode
  (custom_foods.json now keeps p/c/f/servingName/code), and the next scan finds it first. Phone: same candidates;
  not found opens the Manual tab (no barcode memory on the phone yet).
- Placed flags (4 Dec): small flags dropped anywhere on a note, on a layer above the text (they can cover words).
  Drag the flag button in the note toolbar onto the note, or click it / ⌘⇧L for one just right of the cursor. A new
  flag is put down with no dialog (last type used); clicking it opens type (keys 1-5: General, Why, Vs, Example, Key)
  and an optional comment. Flag changes have undo steps (UndoPart.flags); in the note editor Cmd+Z undoes the flag
  when the flag change is newer than the last typing (`_flagUndoFirst`), else the text. Old inline ⚑ markers are
  turned into placed flags (General, their text as comment) at the same spot when their note is opened in the
  editor (`_absorbInlineFlags`), and removed from the text. Click a flag to edit, drag to move, right-click for type / Comment / Remove; hover shows the comment.
  Stored in data/note_flags.json (`PlacedFlag`, `FlagType` in core/flags.dart), not in the note file, because the Mac
  and the Pi rewrite the frontmatter. Position: x = fraction of the editor width, y = px from the top of the body, so
  a flag stays on the page and doesn't follow text that moves. Editor only (not the preview, not the phone).
  The FLAGS panel lists placed flags in their colour and old inline ⚑ flags as General (grey); the expand icon opens
  the Flags tab. The expand icon in the sidebar's FLAGS header swaps the Notes page for the Flags screen (no tab row; a Notes
  button goes back); Flags is `FlagsBoard`, a full table with
  type filters and counts (click a row to open the note at the flag, right-click for type / remove). Keyword (⌘K) and
  image are in the note toolbar; the title row keeps only full screen, preview and folder. Deleting a note deletes its flags.
- Batch (4 Dec):
  - Flags hang off a line: `PlacedFlag.line/dy/anchor`, `resolveFlagLine` (core/flags.dart; JS `_flagLine` in index.html
    must match). The editor measures each line's top after layout (`_measureLines`) and draws flags at line top + dy;
    `reanchorFlagsOn` runs on every note save. Flags without a line (older) get one on first layout.
  - Make card from a flag (`makeCardFromFlag`): question from `cardTemplate(type)` with the cursor placed, answer = the
    flagged line (`plainLine`), deck = folder's deck; saving removes the flag. Flags tab: Go through (review bar under
    the editor: Make card / Done / Next).
  - Flags show in preview (`_MarkdownView` flags by line) and in the phone's note reader (`renderMd(body, flags)`).
  - Pi password: ~/orlin/sync/password on the Pi. Phone: login screen on any 401, then an HttpOnly cookie
    (`/api/login`, 5 tries per 10 min). Mac app: X-Orlin-Key header from ~/.orlin_pi_key. No password file = open.
  - Habit ticks: a tick that fills a part-done day stores the old value in the entry (`HabitEntry.before`, JSON `b`);
    unticking restores it (Mac `toggleOn`, Pi `_toggle_habit`).
  - Undo covers deleting notes and folders (UndoPart.notes/keywords; restores missing notes and old folders only).
    In the note editor Cmd+Z undoes those and flag changes when newer than the last typing.
  - Cmd+P: note switcher from anywhere (`ui/note_switcher.dart`, `AppState.requestOpenNote`). Cmd+1-3 stay headings
    while typing in a note.
  - Study timer from a note (timer chip in the note title row): `AppState.studyNote`, `timerNote`, `StudySession.note`,
    minutes per note `noteStudyMinutes`.
  - Phone barcode memory: `/api/custom_food/add` saves a typed-in food with its barcode to custom_foods.json; the
    phone checks custom foods before Open Food Facts.
  - Notes folders show cards due in their deck (`deckOfFolder`: own link or a deck with the folder's name; `dueInDeck`).
  - Food colours are `Palette.protein/carbs/fat` (bright cyan / orange / pink). Andre tried quiet tones and asked for
    the bright ones back: Food should not look dull.
- Phone (4 Dec): hold and drag in an empty part of the Day/Week grid to make an event (mouse drags straight away);
  `_tgSel` in index.html, snaps to 15 min, opens New event with that time; the page doesn't scroll while dragging.
  ‹ › on the Exercise Today card change today's rota day (`shiftRotaWeb`, `/api/settings/set` key rotaStart, like
  the Mac's shiftRota). No scroll bars anywhere on the phone page (CSS).
- Batch 2 (4 Dec):
  - Off-site backup: backup.sh also mirrors data/ to iCloud Drive/Orlin backup/current and keeps 14 daily
    archives (no pictures) in Orlin backup/daily.
  - Cmd+P searches inside notes too (one row per matching line, "IN NOTES"); opening a hit opens the find bar on
    that match (`AppState.requestOpenNote(id, find:, index:)`).
  - Week review: the stats icon on Today's THIS WEEK panel (`ui/week_review.dart`): habits table Mon-Sun, study per day and per
    note, cards reviewed, workouts, food averages, money in; this week so far against the same days last week.
  - Exams (`core/exams.dart`, data/exams.json): name, date, deck; `examPlan` spreads new cards over the days left
    minus 3 review days; EXAMS list in the Cards sidebar (`ui/exams_ui.dart`), a Focus line on Today within 21 days,
    and a deadline event `ex_<id>` on the calendar.
  - Mac reloads note_flags.json, exams.json and custom_foods.json when the Pi writes them.
  - Phone flags: Flag button in the note reader, then tap a line (top-level elements carry data-ln); sheet with type,
    comment, Make card (/api/flashcards/edit, then the flag is removed); Flags list on the Notes tab.
    Pi: /api/flags/save, /api/flags/delete. Note header is Flag / ⋯ (Keywords, Pin, Delete) / Edit so it fits.
    Back from a sheet over a note no longer closes the note (popstate checks history.state.note).
  - Phone study timer per note (`studyThisNote`, `timerNote`, session `note` field on the Pi).
  - HTTPS: home CA in ~/.orlin_ca on the Mac (ca.key never leaves it); the Pi has tls/server.crt+key (valid to Mar
    2029, SANs raspberrypi.local, 192.168.0.102, Tailscale 100.64.209.30) and serves https on 8443 next to http
    8080. The CA downloads (not gzipped) as http://raspberrypi.local:8080/orlin.mobileconfig (iOS profile) or /orlin-ca.crt (DER); both live in ~/orlin/sync/tls on the Pi. To renew,
    re-run the openssl steps with the same CA and copy server.crt/key to ~/orlin/sync/tls.
- Deadline Focus lines (4 Dec): hidden once every task tied to the deadline is done (task.deadlineEventId or a task
  linked to that event), or when ticked on the Focus line itself (adds the day to the event's doneDates).
- Relists (5 Dec): own tab Finances › Relists (`relists_page.dart`): TO RELIST with discount / no-lower price / bought /
  days up, and RELISTED for 14 days (click to untick). Ticking (here or the phone's Money › Relists card) marks the item's
  row: TrackerRow.relisted {stage days: yyyy-mm-dd} in reselling.json, shown as a ↻ 15% badge by the name
  (`AppState.syncRelists`, run on toggle, load, phone task changes and undo; `RelistTitle.parse`).

- Copy out of notes (5 Dec): ⌘C / ⌘X / right-click Copy/Cut and whole-note ⌘A copy put `plainNoteText` (core/notes.dart:
  no <u>/<kw>/align tags, **, *, ~~, `, [[ ]], flags, heading #s, pictures; ticks as ☐/☑) on the clipboard.
  `NoteClipboard` remembers the markdown, so pasting Orlin's own copy into a note keeps the formatting.
- Phone connection (6 Dec): server queue 128 (was 5) and 30 s socket timeout per request; `_pull_file` uses ssh
  ConnectTimeout=2 and skips the Mac for 60 s after it can't be reached (before, every phone write waited ~6 s under
  _file_lock while the Mac slept). Phone: `_fetchPatient` gives up after 15 s, retries GETs once, and shows
  "Can't reach Orlin" (`_netTrouble`).
- Deadlines (6 Dec): every deadline is a task with its own calendar entry (`_syncDeadlineEventTitles`: entry made for a
  task deadline without one; upcoming deadline entries without a task become tasks, past ones left; exams ex_ and
  tasks due by a linked event excepted). No standalone deadline creation (calendar Deadline button and phone event
  Deadline box removed). Today: TASKS / DEADLINES tabs (`_ListTab`, `deadlineTasks`, add with date+time). Calendar:
  a deadline opens `_showDeadlineEdit` (name, date, time, colour; `editDeadline` moves the task too; Remove deadline
  keeps the task). Colour kept by setTaskDeadline and the Pi. Phone: Deadlines chip in the task list.
- Order (6 Dec): EXAMS section removed from Cards (Mac and phone; exams still show in Focus and on the calendar).
  Decks: settings.deckOrder (`allDecks` uses it everywhere, new decks at the end; drag a deck onto another's top/bottom
  half, or right-click > Move up/down/Rename/Delete; follows rename/delete; phone `allDecks()`). Notes folders: right-click
  > Move up / Move down / Move to… (`moveFolderBy`, `_moveFolderTo`) as well as dragging.
- Planned (6 Dec): a task linked to an event is planned for it ("At Library · Mon 7 Dec 09:00–17:00"), never due by
  it: the "Due by this" option is gone and old due-by deadlines are cleared by `_syncDeadlineEventTitles`. `todayTasks`
  leaves out tasks for a later day's event; Today has a PLANNED tab (`plannedTasks`, grouped by day; adding there asks
  for the event). Phone: "At …" line, later-planned tasks hidden, Planned chip.
- Today Tasks tab leaves out tasks with a deadline (they are on Deadlines; Focus overdue lines use deadlineTasks).
  Focus lines have no "Done for today" tick (deadlines go when their task is ticked). Phone list does the same.
- Repeat tasks (6 Dec): LocalEvent.repeatTasks = task titles for every occurrence of a repeating event. In the event's
  tasks (calendar popup) the ↻ button turns it on/off (`setRepeatTask`). `_syncRepeatTasks` (init, 5 s watcher, skip,
  edit, undo) makes today's occurrence's copy (uid id@yyyy-mm-dd) and drops unticked copies for skipped or past days;
  later occurrences list the repeat titles. Tests skip `_pullFromPi` (FLUTTER_TEST).
- Focus (6 Dec): every line is when / what / detail (`_FocusData.when`: Today 19:00, Today, Tomorrow 09:00, Tue 8 Dec,
  Overdue; detail = the task left, "3 tasks", "deadline", exam advice). Order: overdue, then day by day, timed first.
  Events with tasks for today and tomorrow only; a repeating event's line goes once its tasks are ticked. Max 5.
- Keyword scope + graph (7 Dec): a keyword links only in notes in the folder of the note it was made in (and
  subfolders), unless `Keyword.global` (globe button on the keyword row, `setKeywordGlobal`); no home folder = everywhere.
  Rule and matcher in core/keyword_graph.dart (`keywordLinksIn`, `KeywordMatcher`, `buildNoteGraph`); the editor feeds
  `KeywordHighlight` only `keywordsLinkingIn(folder)`; phone `_kwHere`. <kw> marks and [[links]] always count.
  Notes › Graph (hub icon in the NOTES header, `ui/note_graph.dart`): notes as dots coloured by folder, edges from
  [[links]] and keywords made in one note and used in another; force layout that fits the screen once settled; drag
  background to pan, scroll/pinch to zoom, drag a dot to pin it, hover lists its links and the words, click opens.
- Food search matching (7 Dec): `foodTokens` drops apostrophes ("mcdonalds" finds McDonald's) and `foodWordMatch` allows one
 letter off for typed words of 5+ letters; used by `searchLocal` and food_add `_score`. Products naming every typed
 word sort first; a product row shows its pack serving instead of "per 100g" when it has one.
- Card text fields (8 Dec): `EnterField` (ui/enter_field.dart) in the card dialog and the keyword row: Enter moves on /
  saves as before, Shift+Enter is a new line, Cmd+E makes `code` (one line) or a ``` block (several lines / nothing
  selected). Cards render ``` blocks as monospace boxes (`splitCodeBlocks` in core/flashcard.dart; phone `cardHtml`).
- Correcting study time (9 Dec): the Study card's "… today · … this week" line and its chart icon open the sessions
  dialog (`_StudyStatsDialog`): click a session to change date / start / minutes or delete it, Add logs untimed time.
  `editStudySession` / `logStudySession` / `deleteStudySession` move that day's habit entry by the difference only
  (typed-in minutes stay), with undo (UndoPart.study + habits). Mac only for now.
- Note undo (9 Dec): each note has its own history (`NoteHistory`, core/note_history.dart), fed by every change to
  `_bodyCtrl`: typing joins one step (small edits < 1.5 s apart), pastes, pictures, tables and formats are steps of
  their own. Cmd+Z / Cmd+Shift+Z on the Notes page with a note open always use it: in text blocks (`_handleKey`), table
  cells (`_TableEditor._onKey`) and with focus outside the text (the shell calls `NotesPage.undoHook` when index is
  Notes), so it never falls through to the app-wide undo (which once undid a habit tick after a picture paste). Flag
  and note-delete steps newer than the typing still go first (`_flagUndoFirst`). Pictures (paste and pick) go on their
  own line under the cursor's line (`insertOwnLine`, cursor from `cursorOffset()`); `_bodyCtrl.selection` was stale and
  split lines before.
- Cursor (9 Dec): Settings > Cursor (`CursorPrefs` in core/tasks.dart, settings.json key `cursor`; old `cursorGlow:false`
  maps to Normal): style Normal (macOS) / Ring / Dot / Ring + dot, size, smoothing Off / Light / Smooth (time-based follow;
  the dot never lags), reacts to buttons and text, click ripple, glow. Drawn by `CursorLayer` (ui/cursor_layer.dart),
  which wraps the Navigator via MaterialApp.builder so dialogs and menus are under it (the old one sat under them, so
  the system cursor showed there), follows drags too, and only ticks while moving. What's under the pointer: a text
  cursor or RenderEditable -> text bar; a tap handler (semantics onTap/button, max 900 x 160) or a click cursor -> grown
  ring (Material buttons on macOS ask for the plain arrow, so cursors alone missed them); any other cursor (resize, etc.)
  shows the real macOS cursor and hides ours.
- Text (9 Dec): Settings > Text (`TypingPrefs`, settings.json key `typing`): caret Line / Thick / Block (block = 9 px,
  see-through accent so the letter shows) and the APP font: System / SF Mono / Menlo / Monaco (Andre: a mono font only
  in text fields "doesn't look right", so it is the whole app). `Typing` in ui/theme.dart holds them (a ValueNotifier fed
  from main.dart's state listener; OrlinApp rebuilds MaterialApp on change). The font goes through
  `textTheme.apply(fontFamily:)`, so Text and default styles follow; painted text (charts, note graph, exercise chart,
  table column measuring) and the three RichText roots pass `fontFamily: Typing.fontFamily` themselves: new
  TextPainter/RichText code must too. EVERY TextField/TextFormField passes `cursorWidth: Typing.caretWidth,
  cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor` (Flutter has no theme for caret width): new text
  fields need that line too. SF Mono is loaded from /System/Library/Fonts/SFNSMono.ttf at start (not reachable by name);
  Menlo and Monaco by name. Checked all pages in SF Mono at 1440x900 for overflow (none).
- Notes fixes (9 Dec): Backspace at the start of a line joins it to the line above (it used to only move the cursor up,
  so a line split by mistake could never be joined); at the start of a bullet it removes the bullet first. After a
  picture goes in, the cursor is put back on the line after it (the blocks rebuild and focus was lost). Picture
  resize/float finds its block by identity, then file name (not by tag text). FLAGS header label shrinks instead of
  overflowing. Checked: opening all 17 notes in the editor leaves every body unchanged; typing, Enter, table cells and
  undo/redo on "5. Processes 2" change exactly what was typed (test/notes_editor_test.dart covers this on a sample note).
- Ticking a task (9 Dec, `_TaskTicker` in today_page.dart, wraps every `_TaskTile`): the circle fills (CheckOrb burst), a
  line sweeps through the title (`_StrikeSweep`, 320 ms), the row holds (420 ms), folds away (260 ms) and only then is
  `toggleTask` called; the row unfolds in the done list (`_TaskTicker._arrived`). Tapping again before the fold cancels;
  unticking is immediate. Where the list keeps the row in place (Deadlines) it unfolds where it is. The title's
  AnimatedDefaultTextStyle carries `fontFamily: Typing.fontFamily` (it replaces the default style, so it dropped the app font).
- Notes folders (9 Dec): right-click a note row: Open / Move to folder… (`_pickFolder`, `_FolderPickerDialog`, now in
  sidebar order with subfolders indented, scrolls past 360 px) / Pin / Delete. Folder right-click: New note here. New notes
  go in the folder you're "in" (`_hereFolder`: the last folder opened in the sidebar or the folder of the last note
  opened; closing it goes back to its parent; `createNote(folder:)`), open that folder, and put the cursor in the title
  (`_titleFocus`); Enter in the title goes to the body. test/notes_folders_test.dart.
- Floated pictures (9 Dec): `_reflowFloats` decides which lines sit beside a left/right picture from the laid-out width,
  so blank lines typed to push text below a picture worked at one window width and not another. Now a heading, or text
  after two blank lines, always starts below the picture (`_clearsFloat`), and the pull-up never pulls such a line back.
- Undo per page (9 Dec): Andre: Cmd+Z on Cards undid a task tick from Today, "DONT DO CMD Z FOR OTHER PAGES". Each
  `_UndoStep` keeps the page it was made on (`AppState.page`, set by the shell's build from its index); Cmd+Z undoes the
  newest step made on the page on screen (`undo(page:)`, `_undoIndexFor`), and nothing if a newer step from another page
  changed the same data. Otherwise the snackbar says "Nothing to undo on this page". Steps never join across pages.
- Calisthenics (11 Dec): 21 bodyweight exercises with drawings in tool/exercise_art.py (pull-up, chin-up, scapula pull-up,
  inverted row, hanging leg raise, dips, L-sit, archer / pseudo planche / incline / knee push-ups, wall handstand, pistol,
  jump squat, step-up, glute bridge, nordic curl, plank, hollow body, mountain climbers, burpee). `where` can now be
  home | bar | gym (`ex(..., kit=)` for what's needed); `PROGRESSIONS` ladders give each exercise `easier`/`harder`
  ids, shown as chips in `ExerciseDetail` (click opens that one). Library filter: Gym + calisthenics / Calisthenics
  (home or bar) / Gym; phone the same. `forRotaName` falls back to the catalogue name (plural -s ignored).
  The 11 Dec calisthenics routines were replaced by Plans (see Batch 11 Dec).
  test/calisthenics_test.dart checks every routine exercise resolves to a drawing and the ladders link both ways.
- Spell check (11 Dec): note text blocks are checked by the Mac's own NSSpellChecker (method channel `orlin/spell`,
  `SpellBridge` at the bottom of macos/Runner/MainFlutterWindow.swift; `Spell` in ui/spell.dart). `_MdController`
  checks 450 ms after typing stops, draws a red wavy underline (not on the word the cursor is at the end of), and
  shifts the old marks along while typing (`misspelledNow`). Code, tags, [[links]], links/pictures, URLs and e-mails
  are skipped (`Spell.skipRanges`). Right-click a marked word: guesses, Learn (system dictionary), Ignore (until quit).
  Settings > Text > Spell check in notes (`TypingPrefs.spell`). Titles too (`SpellController`, the `SpellMarks`
  mixin both controllers share). Not in table cells. The phone uses the browser's own (spellcheck attributes).
  If macos/ is ever regenerated, the Swift part must be added back.
- Batch (11 Dec), Mac and phone kept in step:
  - Goals track themselves: `Goal.track` manual / habit / workouts / study / cards / profit / weight, with `habit`,
    `byAmount`, `period` (all, week, month), `startKg`. `goalProgress` in core/goals.dart, UI in ui/goals_ui.dart
    (Habits page list + editor, Today card). Phone copy in the `// <goal-core>` block of index.html.
  - Mac logic the phone repeats sits in marked blocks in index.html (`<goal-core>`, `<revision-core>`,
    `<money-core>`); `node tool/web_core.mjs <block> <fn> fixture.json` runs one under node and the Dart tests
    compare both sides. test/web_page_test.dart loads index.html's scripts in node so a syntax slip fails a test.
  - Plans (12 Dec, Andre found routines vs rota confusing): one list of workouts (the rota), always editable.
    `workoutPlans` in core/calisthenics.dart: Gym full body 2 days, Gym upper / lower 4 days, Home full body 3 days,
    Home 20 minutes; research notes at the top of that file, `trainingRules` + `trainingSources` shown with every
    plan. `Routine.cycle` gives the rota order with rest days (-1). The Plans button on the workout card (Mac
    `showPlans`, phone `openPlans`): Gym / Home list, the plan's days, "Use this plan" copies it into the rota
    (`useRoutine`; the replaced rota is always kept in data/rota_previous.json) and "Bring back my previous
    workouts" swaps them back (`restorePreviousRota`; Pi `/api/rota/use|restore` do the same). Plan exercises
    use the rota's exercise names so drawings and last weights work. test/plans_test.dart, calisthenics_test.dart.
  - Exam revision (core/revision.dart, ui/revision_ui.dart): "Revise today" on Today within 21 days of an exam,
    picks notes of the exam's folder by age, weak cards, flags and recent study. Phone the same.
  - Finances "By week" table (`weeklyMoney` in core/finance.dart); phone Money › By week.
  - Phone study: card fills the screen, tap shows the answer, swipe right Good / left Again, buttons at the
    bottom, Undo in the header (Pi `/api/flashcards/review` with `undo`). Deck rows: tap for Study / Browse /
    rename; one Study button. Notes: Recent list, larger folder rows (parent › name), editor toolbar is one
    sticky sideways-scrolling row.
  - Phone offline (`OFF` in index.html, next to the fetch wrapper): every /api and /data read is saved in
    IndexedDB and used when the Pi can't be reached; a saved copy only fills a screen that is still empty
    (`keepOnScreen`), so changes made since stay. Writes in `QUEUE` (ticks, habit values, tasks, reviews, water,
    weight, food, gym, study, note saves) wait in order and are sent when it's back; a note the Mac changed
    meanwhile is saved as "<title> (phone copy)". Other writes say "Orlin can't be reached". All notes are
    fetched in the background so they open offline. Header pill: Offline · N to send (tap: Sync sheet).
    web/sw.js keeps the page itself (https on 8443 only; on http the data still works offline but the page needs
    the Pi to open). Deploy sw.js with index.html. Tasks added on the phone send their own id and day.
  - tool/phone_mock.mjs: the phone page on made-up data (`ROUTINES=... node tool/phone_mock.mjs 8098`);
    /__off and /__on act like the Pi going away, /__posts lists the writes it got.
- Concept cards (12 Dec): one Concepts deck for ideas from papers, fields as tags. Card dialog (`openCardDialog` in
  flashcards_page.dart, phone `openCardEditor`): Question, Answer, Example (shown as "E.g." under the answer in study),
  Deck, Field chips (`Flashcard.tags`, `AppState.cardTags`), Paper (`Flashcard.paper`, "N of 5 from this paper",
  `cardsPerPaper`, warning colour past 5). A new card with no answer is saved as a question to write
  (`CardToWrite`, data/cards_to_write.json, never studied); Cards › To write lists them, answering one makes the card
  (`answerCardToWrite`; Pi `/api/towrite/save|delete`, `/api/flashcards/edit` with `toWriteId`, tags/paper/example).
  Andre disliked fields and To write in the Cards sidebar (note:… tags flooded it): fields are only tags without a
  colon (`AppState.isField`), and they show only inside a deck that uses them, as a tab row over the list
  (All · stats · … · To write N, `_fieldBar`; `cardTagsIn(deck)`). Phone: field chips and To write in the deck's
  sheet (`_deckFields`, `startStudy(deck, extra, field)`). Nothing about fields on the main Cards screens.
  `createDeck` no longer lists a deck twice in deckOrder when a card already used it (that broke deck dropdowns).
- Habit periods (13 Dec): `Habit.period` (HabitPeriod day / week / month, JSON `period`) and `target` (days per period,
  JSON `target`; day = 1). Entries stay one per day; a week/month habit is done on [target] different days whose daily
  goal was met (`goalHit`), capped at target. `periodWindow(date, period)` (core/habit_stats.dart) gives local-midnight
  start / exclusive end built with DateTime(y, m, d ± n), weeks Monday-Sunday; `windowDays`, `periodDone`,
  `periodProgress`, `periodLabel` ("2/3 this week"). `DataStore.loadHabits` writes day / 1 into habits without a
  period, once copying the file to data/habits.before-periods.json. Edit / New habit: `HabitPeriodSwitch` under the name (see the final rule below). Habit cards show the label instead of the streak; the week review shows it instead of the dot row and
  its habit % adds weekly habits as min(days done, target) / target (monthly ones are left out of the week %); the
  Today "Last 7 days" card lists them on top. New habit sits in the HABITS header next to Manage. Tests: test/habit_periods_test.dart (DST weeks, month and year ends,
  duplicates, migration), habit_periods_ui_test.dart. Phone (13 Dec): `// <period-core>` block in index.html
  (`hPeriodDays`, `hPeriodDone`, `hPeriodProgress`, `hPeriodLabel`; habit_periods_test runs it against the Dart);
  "n/3 this week" on tiles, the Habits list and sheet, week stats the same as the Mac; edit sheet Every day / Weekly /
  Monthly chips + Times a week, New habit "How often". Pi `/api/habit/add|edit` take period/target (`_habit_period`).
- Away from the Pi (13 Dec): pi_server.conf on the Pi had MAC_HOST=192.168.0.207 and the old ~/Documents/orlin path,
  so phone patches stopped reaching the Mac around 7 Dec (three were stuck in the Pi's inbox; delivered once fixed).
  It is now MAC_HOST=Andres-MacBook-Air.local, MAC_DATA=~/Documents/projects/orlin/data. The Pi and iPhone are on
  Tailscale (Pi 100.64.209.30, in the TLS cert); the phone works anywhere at https://100.64.209.30:8443 with Tailscale on.
  mac_to_pi.sh and `_pullFromPi` fall back to 100.64.209.30 when raspberrypi.local doesn't answer (HostKeyAlias keeps
  the known host key); that needs Tailscale on the Mac. Since 18 Dec the Pi's MAC_HOST is the Mac's Tailscale
  address 100.88.247.77, so Pi -> Mac pushes work at home and away (the Mac must be awake with Tailscale on).
- Parts checklist (13 Dec, Andre's mock-up): a Today tile with parts looks like any habit ("1 of 3", chevron, tick circle)
  and opens into a checklist (square ticks, done parts crossed out; `_PartRow`, replaces the old chips). Clicking the
  tile or the chevron opens it; the circle still ticks every part. Open tiles: `_openParts` (by name, until quit).
  Habit rows line up at the top (no stretching), so an open checklist doesn't stretch the habit beside it.
  test/habit_parts_ui_test.dart renders TodayPage on scratch data. Phone (18 Dec): same tile ("1 of 3 ⌄", tick circle
  `.habit-ring`); tapping the tile opens the checklist (`habitPartsOpen`, `toggleHabitParts`, reuses `.task-part` rows),
  rows call `tickPart`, the circle `tickAllParts` (/api/habit/set with all parts or 0). Green only when every part is
  done (or the week's target is met). phone_mock has a "Morning routine" habit with parts.
- Weekly habits, final rule (13 Dec; Andre tried weekly totals and Daily / Weekly titles and didn't like them: "i like
  the feeling of doing everything for the day"). One rule: a weekly / monthly habit keeps its normal daily goal and
  `target` is DAYS a week / month (1-7 / 1-31) on which that goal is met (`periodDone`). No weekly totals, no group
  titles: one Today list. `dayStatus(h, date)` -> due (daily always; periodic once days left incl. today = days still
  needed), hitToday, periodMet; `countsOn` = due || hitToday decides the ring, "N left to tick", Focus, `dayScore`,
  `todayProgress` and the phone's "N of M habits done", so the day can always be finished and doing one early only
  adds. Tiles: the day as usual; weekly line "1 / 3 this week", or "0 / 5 · needed today" (accent colour) when due,
  on its own line when there is a day's count; week met = shown done. Dialogs: Every day / Weekly / Monthly, then
  Days a week, then "Goal on those days" + Unit (New habit: Days a week + Goal a day / Minutes a day). Phone mirrors it
  (`hDayStatus`, `hCountsOn` in period-core; the test compares both). Parts checklist rows: no IntrinsicHeight (it made
  opening jerky); AnimatedSize easeOutCubic 240 ms plus a fade.
- Fields removed (14 Dec, Andre: "i dont like field"): no Field picker in the card dialog (Mac, phone), no field tabs in a
  deck (only All · To write N when there are questions to write), no FIELD column in To write, no field chips in the
  phone deck sheet. Card tags still exist and are kept on save (note:… tags etc.); `cardTags`/`cardTagsIn` are unused by the UI.
- Task parts (14 Dec): `Task.parts` (`TaskPart` {t, d}, JSON `parts`) like habit parts. Edit task has a PARTS list
  (`setTaskParts`: a kept title keeps its tick). Today tile: "1 of 3" + chevron opens a checklist (`_PartRow`,
  `_openTaskParts`); ticking the last part ticks the task with its animation (`toggleTaskPart` returns true);
  unticking a part of a done task reopens it; ticking the task ticks every part. Pi `/api/task/part` {id, i, today},
  `/api/task/edit` takes `parts` (titles), `_toggle_task` ticks parts. Phone: same count + checklist on task rows,
  Parts textarea (one per line) in the task sheet. test/task_parts_test.dart.
- Card study time (14 Dec): a card session's minutes go to Study when it ends in any way (end screen, End session,
  Study more, leaving the page: `_saveSession` from dispose), not only at the end screen. Time = gaps between actions
  (flip, rate), each capped at 3 min, rounded to the minute (`studyClock` swappable for tests;
  test/card_study_time_test.dart). Phone card study now saves time the same way when the study sheet closes
  (`_studyTouch`, `_saveStudyTime`; it saved nothing before).
- 14 Dec batch: Settings › Text › Tab width 2 / 4 spaces (`TypingPrefs.tabSize`, JSON `tab`; `Typing.tab`): Tab,
  Shift+Tab and checkbox Backspace in notes use it (existing notes aren't re-indented). Notes list is lighter: one line
  per note (title + short date, "14:02" / "12 Dec"), no first-line preview (search hits keep their snippet), 5 px row
  padding, no divider lines between folders or notes. Cards: Paper removed from the dialog, To write and the phone
  (a card's old `paper` is kept, `cardsFromPaper`/`cardPapers` unused by the UI); Tags is one plain box ("stats, ml",
  lower-case, spaces -> '-'); tags with a colon (note:…) are hidden and kept.
- Card lists show the whole question, wrapped (14 Dec; Mac `_BrowseRow`, phone `drawBrowseList`); the answer stays one line.
- Note order (14 Dec): drag a note onto another's top / bottom half to put it above / below (from another folder it
  moves in), or right-click > Move up / Move down. `settings.noteOrder` (note ids; `compareNotes`: pinned, then the
  order, then title; `placeNote`, `moveNoteBy`). Phone list sorts the same way. Search results can't be reordered.
- Fractions are spaced everywhere: "0 / 10", "1 / 3 this week" (Andre, 13 Dec: unspaced "0/10" looked out of place).
  Only the Today ring's big number stays "1/5".
- Subdecks (15 Dec, Andre: "i cant put decks inside decks"): a subdeck is named like Anki, "Parent::Child", so cards
  keep one `deck` string and Anki imports nest as they are. Tree logic in `core/decks.dart` (`deckTreeOrder`,
  `renameInBranch`, `afterDelete`, `moveTargets`); `allDecks` is in tree order and adds missing parents. Rename,
  move and delete go through `AppState._remapDecks` (cards, cards to write, keywords, exams, folder links, deckOrder,
  collapsedDecks). Delete: the deck's cards go to its parent, its subdecks move up a level. Sidebar: indented leaf
  names, fold arrow (settings.collapsedDecks), counts and filters include subdecks; drag onto a deck's middle nests
  it, its top/bottom edge places it as a sibling there; right-click New subdeck / Move into. Phone: `<deck-tree>`
  block in index.html (folds kept in localStorage), New subdeck / Move into in the deck sheet; Pi `/api/decks`
  rename/delete carry the branch. Tests: test/subdecks_test.dart.
- Done decks (15 Dec): a deck with cards but nothing left today (no reviews/learning due, no new left under the daily
  limit; `AppState.deckDoneToday`, phone `deckDue().active && !due`) shows in the done green (`Palette.done`, phone
  `--done`, same as done habits): Mac study button "✓ Done · Study more" (outlined, 10% tint; still studies more) and a
  small tick by the sidebar count; phone deck rows "✓ More" and the deck sheet "✓ Done · Study more" (`.btn.done`).
- Card editor (15 Dec, Andre: "i want a bigger space to make cards"): `_CardDialog` is a large dialog sized to the
  window (up to 1080x780): QUESTION and ANSWER as two tall boxes side by side (`EnterField(expands: true)`), Example,
  then Deck + Tags in a row, key hints at the bottom. ⌘Enter saves, Esc cancels; new cards also have "Add & next"
  (⌘⇧Enter): `openCardDialog` saves and reopens empty in the same deck. Used by Cards and the Notes ribbon alike.
- Colours (15 Dec, Andre: "something feels off about the colour scheme"): status colours are tokens in `Palette`:
  `good` #72B584 (= `done`, phone --done), `bad` #E87070 (phone --warn), `caution` #E5A84A. No stock Material
  colours (Colors.redAccent / orange etc.) and no one-off hex reds/greens in lib/ui: use the tokens. Cards ratings:
  Again bad, Hard caution, Good accent, Easy good. Today Focus: only overdue (bad) and today (caution) are coloured,
  later rows accent/muted. Flag colours (core/flags.dart, phone the same) are from the calendarPalette family.
  Calendar: Cobalt #6B8DF5, Teal #4ECACE; older stored event colours are shown softened by `eventTone` (theme.dart),
  stored values unchanged. Food's macro colours stay bright on purpose. Notes Flags list fades at the bottom.
- Deck settings and reverse cards (15 Dec, Andre: reversed cards "especially for language learning and polish"):
  `DeckSettings` (core/decks.dart) in settings.deckSettings; a deck without its own uses its nearest parent's
  (`deckSettingsFor`/`deckSettingsSource`). Mac: right-click a deck › Settings…, or its tune icon (`_DeckSettingsDialog`).
  Reverse: `core/reverse_cards.dart` `syncReverseCards` makes a twin per card (id `<id>~r`, `reverseOf`, text swapped,
  own schedule), by default only once the card is learned (`reverseAfterLearned`); answers > 120 chars or with code stay
  one-way; deleting only a twin tags the card `reverse:off`. Turning reverse off parks twins in
  data/cards_reverse_parked.json (progress kept) and turning it on restores them. `AppState._syncReverse` runs after load,
  reloads (flashcards.json, settings.json), reviews, edits, adds, deletes and deck remaps. After a review the other
  direction is buried till tomorrow (`buryTwinOf`, not mid-learning; Pi `_review_card` and phone `rateCard` the same) and
  removed from the session. Editing a twin edits its card (Mac `updateFlashcard`, phone `openCardEditor`). Phone: deck
  sheet "Study both directions" (`/api/settings/set` key deckSettings); only the Mac makes twins. Tests: reverse_cards_test.
- Food database (16 Dec): built-in foods are `_commonFoods` in core/calories.dart plus `dominosMenu` (core/dominos_menu.dart:
  every Domino's UK pizza small/medium/large as a slice and whole, stuffed and thin crust; CalorieKing figures, pizzas
  marked `est` estimated). Sizes are spelled out ("(large, 1 slice)"); renamed foods keep their old names in
  `_oldFoodNames` so old log entries still get macros. Every food has protein/carbs/fat that add up to its kcal
  (test/food_database_test.dart). Search (`_score` in ui/food_add.dart, `_foodScore` on the phone): one-letter typos,
  nicknames (`_aliases`: maccies, dominoes, lg…), and when nothing has every word it shows names missing one word.
  The phone gets the same list from web/foods_chains.json: rerun `dart run tool/export_foods.dart` after editing foods.
