# Dashboard

Andre's central dashboard (Flutter, macOS desktop). Feeder for Orlin.

## Run
    bash setup.sh          # once
    flutter run -d macos

## Data (plain JSON, no database)
- `imports/`  drop new Habit app CSV exports here, then press "Import latest export"
- `data/habits.json`  merged habit history (re-imports only add/update)
- `data/gym.json`  gym sessions: parsed from Workout memos + logged in-app
- `data/habit_meta.json`  colours, goals, emoji from the Habit app database
- `data/tasks.json`, `data/settings.json` (archived/pinned habits), `data/listings.json` (liyals listing drafts)

## Tabs
- Today: tick habits (goal habits first), daily picks and tasks, gym targets, move + tip of the day. Manage adds or archives habits.
- Habits: stats and calendars; archived habits are collapsed at the bottom.
- Exercise: next-session targets, one progress chart, recent sessions. Log session opens prefilled with the targets.
- Liyals: Tracker view shows liyals Tracker.xlsm as a table with its pictures (read-only; thumbnails cached in data/cache/tracker). Pipeline view: To edit = liyals/toEdit, To list = liyals/edited; folders move toEdit -> edited automatically when edits exist, and edited -> listed when you press Listed. Sales button opens by-month and by-platform tables.

## Layout
- `lib/core/`  pure Dart (no Flutter): CSV parsing, models, stats, gym parsing, storage. Portable to Orlin as-is.
- `lib/ui/`  pages and custom-painted charts (no chart packages).
- `lib/app_state.dart`  ChangeNotifier holding everything.
