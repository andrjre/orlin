import 'csv.dart';
import 'models.dart';

class ImportResult {
  ImportResult(this.habits, this.added, this.updated);
  final int habits;
  final int added;
  final int updated;

  @override
  String toString() => '$habits habits, $added new entries, $updated updated';
}

/// Merges a Habit app CSV export into [habits] (keyed by habit name).
/// Re-importing a newer export only adds/updates entries; nothing is deleted.
/// [meta] is habit_meta.json: name -> {goal, color (hex), emoji, appUnit}.
ImportResult mergeHabitCsv(
  Map<String, Habit> habits,
  String csvText,
  Map<String, dynamic> meta,
) {
  final rows = parseCsv(csvText);
  if (rows.isEmpty) return ImportResult(habits.length, 0, 0);
  final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
  int col(String name) {
    final i = header.indexOf(name);
    if (i < 0) throw FormatException('Habit CSV is missing the "$name" column');
    return i;
  }

  final cName = col('habit'), cDate = col('date'), cValue = col('value');
  final cUnit = col('unit'), cMemo = col('memo'), cType = col('habit type');

  var added = 0, updated = 0;
  for (final r in rows.skip(1)) {
    if (r.length <= cType) continue;
    final name = r[cName].trim();
    final date = r[cDate].trim();
    if (name.isEmpty || date.length != 10) continue;
    final value = double.tryParse(r[cValue].trim()) ?? 0;

    final h = habits.putIfAbsent(name, () => Habit(name: name));
    h.quit = r[cType].trim().toLowerCase() == 'quit';
    final unit = r[cUnit].trim();
    // A unit changed in Orlin (h.history) wins over the Habit app's.
    if (unit.isNotEmpty && h.history.isEmpty) h.unit = unit;

    final old = h.entries[date];
    // Keep parts ticked in Orlin (the Habit app has no parts).
    final entry = HabitEntry(value, r[cMemo].trim(), old?.parts ?? const []);
    // Never let an empty Habit-app row wipe a tick made in the dashboard.
    if (old != null && old.value > 0 && value == 0 && entry.memo.isEmpty) continue;
    if (old == null) {
      added++;
    } else if (old != entry) {
      updated++;
    }
    h.entries[date] = entry;
  }

  for (final h in habits.values) {
    applyMeta(h, meta[h.name] as Map<String, dynamic>?);
  }
  return ImportResult(habits.length, added, updated);
}

void applyMeta(Habit h, Map<String, dynamic>? m) {
  if (m == null) return;
  final goal = (m['goal'] as num?)?.toDouble();
  if (goal != null && h.history.isEmpty) {
    // The Habit app stores time goals in seconds; the CSV logs minutes.
    h.goal = (m['appUnit'] == 'min') ? goal / 60 : goal;
  }
  final hex = (m['color'] as String?)?.replaceAll('#', '');
  if (hex != null && hex.length == 6) {
    h.color = 0xFF000000 | int.parse(hex, radix: 16);
  }
  final emoji = m['emoji'] as String?;
  if (emoji != null) h.emoji = emoji;
}
