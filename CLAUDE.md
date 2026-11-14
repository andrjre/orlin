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
- `~/Documents/liyals/liyals Tracker.xlsm` is the source of truth for sales. The app only reads it
  (re-read every 15s when its modified time changes). It is ~96MB: in-cell pictures plus macros.
  Columns A-K: Picture, Item name, Status (Put Up / Need 2 Ship / Shipped / Delivered), Date put up,
  Date sold, Uptime, Bought, Sold, Profit, Platform, Margin. Summary cells: net profit = Delivered,
  pending = Need 2 Ship + Shipped, margin = profit / revenue.
- Do not write to the tracker from the app without: Excel closed, a backup in `liyals/Archive`, and
  rewriting only the changed XML parts while copying every other zip member byte for byte.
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
