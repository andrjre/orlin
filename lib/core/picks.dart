import 'models.dart';

/// Daily picks: suggested actions based on Andre's own plan (learning roadmap,
/// Orlin deadline, uni). Kept separate from his habits so they never mix into
/// Habit-app imports. Hide any of them under Manage.
class Pick {
  const Pick(this.id, this.title, this.why);

  final String id;
  final String title;
  final String why;
}

const dailyPicks = [
  Pick('anki', 'Anki reviews before any new cards', 'Keeps the review pile from snowballing'),
  Pick('polish', '20 min of Polish: listen or speak', 'Vocab cards alone won\'t get you talking'),
  Pick('deep', '30 min on the current deep subject', 'History until Christmas, then philosophy'),
  Pick('orlin', 'Push one Orlin commit', 'Due 1 January'),
  Pick('lectures', 'Review today\'s lecture notes', 'Keeps January revision lighter'),
  Pick('plan', 'Plan tomorrow before bed', 'Pick the one task that makes tomorrow a win'),
];

/// Streak of consecutive days a pick was done, not breaking on an unticked today.
int pickStreak(Set<String> days, DateTime today) {
  var d = dayOnly(today);
  if (!days.contains(ymd(d))) d = d.subtract(const Duration(days: 1));
  var n = 0;
  while (days.contains(ymd(d))) {
    n++;
    d = d.subtract(const Duration(days: 1));
  }
  return n;
}
