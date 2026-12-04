# Orlin

Andre's personal productivity app: a Flutter desktop app (macOS) with tabs for Today, Habits, Exercise, Liyals, and more to come.
Repo: `andrjre/orlin` (private). The old planning repo `andrjre/orlin-planning` is superseded.

This file is a handover. Everything up to 14 Nov 2026 was written in a cloud chat session that could not
run Flutter: the code was analysed against the Flutter sources and the pure-Dart core was run against
Andre's real data, but the author never saw the app on screen. Andre ran it and reported back.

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
      rarity.dart        UNUSED, delete it
    lib/ui/        pages; charts are custom-painted (charts.dart)
    lib/app_state.dart   one ChangeNotifier holding everything
    lib/main.dart        welcome overlay + navigation shell

Rules that have held so far:
- No pub dependencies beyond the Flutter SDK. Add one only when there is no reasonable alternative
  (the phone app will need `path_provider` at least).
- No database. Plain JSON in `data/`.
- State is a plain `ChangeNotifier` (wrappable in Riverpod later).
- Theme is neutral: near-black with one slate accent (`Palette` in `ui/theme.dart`). Andre rejected
  per-habit colours, rarity tiers and anything close to white as an accent.

## Data

Root is `~/Documents/orlin` (override with `ORLIN_HOME`). It is personal data and git-ignored,
except `habit_meta.json`, which the importer needs.

If `~/Documents/orlin` does not exist, the app falls back to `~/Documents/dashboard` for existing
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

## Verified vs not

Verified by running:
- Core import, stats and gym parsing against the real export (20 habits, about 3,540 entries).
- Tracker reader and picture lookup against the live tracker (51 rows, each mapped to the right image).
- Folder pipeline (auto-move, no overwrite, redo list) against test folders.
- Listing builder output matches the Python version.

Seen working on screen by Andre (13 Nov): Today, Habits, an earlier Exercise and an earlier Liyals tab.

Never seen on screen by anyone yet (written 14 Nov):
- Welcome screen (`ui/welcome.dart`) and the Orlin rename.
- Exercise tab rewrite and the prefilled Log session dialog.
- Liyals: Tracker table (`ui/tracker_table.dart`, thumbnails via `dart:ui` codec, hover preview),
  Pipeline lanes, Sales tables, Listing page.
- Tracker auto-refresh timer.

So the first job is: run it, click through every tab, fix what is broken or ugly.

Known loose ends:
- Analysis was done against Flutter 3.50 sources. Check `flutter --version` and fix deprecations for
  the installed version (`DropdownButtonFormField.value` is one).
- macOS may prompt for access to Affinity's iCloud folder; if refused, auto-detection only sees `liyals/ready`.
- No tests yet. `lib/core` is pure Dart and easy to unit test; start there.

## Next, in the order agreed

0. Finish fixing the unverified screens above (current work).

1. **Notes tab** — markdown files stored in `data/notes/`. Each note is a `.md` file.
   Keyword system: highlight a word in a note → it goes into a keyword inbox. Add a definition to
   a keyword → it becomes a flashcard entry stored as plain text/JSON.

2. **Calendar tab** — read-only view of Andre's Google Calendar, fed from his private iCal (.ics) feed URL.
   No OAuth. Poll the URL periodically and cache locally.

3. **iPhone app and sync** — Today, Habits, Exercise tabs on iPhone. Liyals stays desktop-only.
   Andre uses a free Apple developer account and reinstalls weekly; no data must ever be lost.
   Reinstall over the existing app (same bundle id) so its data survives; never ask him to delete the app.
   Sync: Mac always holds the full copy; merges never lose an entry from either side; must work without
   a paid Apple developer account.

4. **Flashcards** (after the phone app works) — spaced repetition on desktop and phone.
   Import from Andre's Anki decks including review history. Keyword definitions from Notes feed in.

5. **Calories** (after Flashcards) — food log on the phone with Open Food Facts (no API key; send an
   identifying User-Agent; searches limited to 10/min per IP). Barcode scan, saved custom foods for
   home cooking, daily total feeds the existing "Calories" habit.

## Web / phone version (Raspberry Pi)

`web/index.html` (one file) is served by `sync/pi_server.py` on `raspberrypi.local:8080`.
- Data: Mac -> Pi every 30s (`sync/mac_to_pi.sh`, launchd). Pi -> Mac: the server rsyncs each file it
  writes back to the Mac (needs the Mac in the Pi's `~/.ssh/known_hosts`; that entry was missing until 27 Nov).
- Deploy: back up the Pi copies, `scp web/index.html andrjre@raspberrypi.local:orlin/web/` and
  `scp sync/pi_server.py andrjre@raspberrypi.local:orlin/sync/`, then restart. The server is not under
  systemd; restart with `pkill -f 'pi_server.py$'` (a plain `pkill -f "python3 sync/pi_server.py"` kills
  your own ssh command) and `cd ~/orlin && setsid nohup python3 sync/pi_server.py > /tmp/orlin-server.log 2>&1 < /dev/null &`.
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
  same day replaces the first. Weekly charts split at each change so units never add up. The Habit-app import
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
  5-minute pull) uses --update, so it no longer overwrites newer phone changes. Remaining gap: if the Mac app
  saves the same file before a pending phone change arrives, the Mac's newer copy wins.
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
  `_ShellState._onKey` skips Cmd+Z while a text field has focus. Not covered: notes (text fields have their own
  undo), changes made on the phone, the timer. New user actions should get a `_checkpoint` line.
- Count habits and parts (3 Dec): Edit habit always shows a daily goal (not for quit habits); 1 is a tick, more makes
  a tick habit a count (kind comes from goal/unit), via changeGoal so earlier days keep goal 1. `Habit.parts`
  (JSON `parts`) splits a habit into sub-habits; the goal becomes the number of parts, and each day's entry lists
  the parts done (`HabitEntry.parts`, JSON `p`, value = count). `AppState.usesParts(h, day)` is false for days
  before the parts were added (asOf view), so old days stay plain ticks. `togglePart` ticks one; a full tick
  (setOn >= goal) ticks all parts, 0 clears them. Today tiles show part chips instead of +/-. The Habit-app import
  keeps `p`. Pi: `/api/habit/part`, `_uses_parts`, toggle/step/set keep `p`, `/api/habit/edit` takes `parts`;
  phone tiles show part chips, the phone Edit habit sheet has a comma-separated Parts field.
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
    8080. The CA downloads from http://raspberrypi.local:8080/orlin-ca.crt for the iPhone to trust. To renew,
    re-run the openssl steps with the same CA and copy server.crt/key to ~/orlin/sync/tls.

