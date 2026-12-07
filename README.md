# Orlin

A local-first personal operating system: one desktop app for habits, food, training, notes, flashcards, calendar, money and a small resale business, with a phone companion served from a Raspberry Pi.

Built with Flutter for macOS. Everything is stored as plain JSON and Markdown files that you own: no database, no account, no cloud.

## What's in it

- **Today**: habits, tasks and suggested "daily picks" on one screen, with deadlines that drop out of focus once they're done.
- **Habits**: streaks, completion rates, weekly totals and heatmaps. Imports history from the Habit app's CSV export.
- **Food**: calorie and macro tracking against a bundled UK food database, with barcode scanning on the phone.
- **Exercise**: next-session targets from progressive overload, a guided workout mode and progress charts.
- **Notes**: Markdown notes with folders, images, flags you can resolve, and keywords that are highlighted wherever they appear.
- **Flashcards**: spaced-repetition decks (SM-2).
- **Calendar**: local events plus multiple iCal feeds, an exam planner and a work rota.
- **Finances**: pay tracking.
- **Liyals**: a resale pipeline (photo folders from "to edit" to "listed"), listing text from a template, relist tracking, and a read-only view of an `.xlsm` tracker including its in-cell pictures.

## How it's built

- `lib/core/` is pure Dart with no Flutter imports: CSV parsing, models, stats, scheduling, the xlsm reader. It's tested on its own (`flutter test`).
- `lib/ui/` holds the pages. Charts are custom-painted rather than pulled from a package.
- One `ChangeNotifier` holds app state. There are no pub dependencies beyond the Flutter SDK.
- Writes go through a temp file and a rename, so a crash never leaves half a file.
- `sync/` is the phone side: a small Python server on a Raspberry Pi serves `web/index.html` as a home-screen app, protected by a password, and applies record-level patches so the Mac and phone can both edit. A launchd job syncs the Mac with the Pi, and another takes daily snapshots.

## Run

    bash setup.sh            # once: generates macos/ and lets the app read ~/Documents
    flutter run -d macos

or `bash build.sh` to build a release and copy `Orlin.app` to `~/Applications`.

Data lives in `data/` next to the code (set `ORLIN_HOME` to put it elsewhere). It's git-ignored.

## Licence

GPL-3.0
