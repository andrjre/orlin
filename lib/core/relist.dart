import 'tracker.dart';

/// Relist reminders for live listings that haven't sold.
///
/// Day 21 up -> relist at 15% off, day 42 -> 30% off. Each item/stage fires
/// once (its key is remembered in Settings.relistSeen), so ticking the todo
/// is all Andre has to do. Keep the original DATE PUT UP in the tracker when
/// relisting, otherwise the day-42 reminder never comes.
const relistStages = <int, int>{42: 30, 21: 15}; // days up -> % off, highest first

/// Never suggest relisting below cost + this margin.
const relistFloorMargin = 3.0;

class RelistDue {
  RelistDue(this.key, this.title);

  /// "<item name>|<stage>", stored once the todo has been created.
  final String key;
  final String title;
}

List<RelistDue> relistDue(Iterable<TrackerRow> rows, DateTime today, Set<String> seen) {
  final out = <RelistDue>[];
  for (final r in rows) {
    if (!r.isLive) continue;
    final days = r.daysUp(today);
    if (days == null) continue;
    for (final e in relistStages.entries) {
      if (days < e.key) continue;
      final key = '${r.name}|${e.key}';
      if (!seen.contains(key)) {
        final floor = r.bought == null
            ? ''
            : ' (min £${(r.bought! + relistFloorMargin).toStringAsFixed(2)})';
        out.add(RelistDue(key, 'Relist ${r.name}: ${e.value}% off$floor'));
      }
      break; // only the highest stage reached
    }
  }
  return out;
}

/// A relist reminder's title split up: "Relist <name>: 15% off (min £9.98)".
class RelistTitle {
  RelistTitle(this.name, this.percent, this.stage, this.min);
  final String name;
  final int percent;
  /// Days up the reminder is for (21 or 42).
  final int stage;
  final double? min;

  static final _re = RegExp(r'^Relist (.+): (\d+)% off(?: \(min £([\d.]+)\))?$');

  static RelistTitle? parse(String title) {
    final m = _re.firstMatch(title);
    if (m == null) return null;
    final pct = int.parse(m.group(2)!);
    final stage = relistStages.entries.where((e) => e.value == pct).firstOrNull?.key;
    if (stage == null) return null;
    return RelistTitle(m.group(1)!, pct, stage, double.tryParse(m.group(3) ?? ''));
  }
}
