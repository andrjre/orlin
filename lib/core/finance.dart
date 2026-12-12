class Paycheck {
  Paycheck({required this.id, required this.date, required this.amount, this.notes = ''});

  final String id;
  String date;    // yyyy-mm-dd
  double amount;
  String notes;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'amount': amount,
        if (notes.isNotEmpty) 'notes': notes,
      };

  factory Paycheck.fromJson(Map<String, dynamic> j) => Paycheck(
        id: j['id'] as String,
        date: j['date'] as String,
        amount: (j['amount'] as num).toDouble(),
        notes: (j['notes'] as String?) ?? '',
      );
}

/// One week (Monday to Sunday) of money in: liyals sales and CeX pay.
class WeekMoney {
  const WeekMoney(this.monday, this.sold, this.profit, this.avgDaysToSell, this.pay);
  final String monday; // yyyy-mm-dd
  final int sold;
  final double profit;
  /// Days from put up to sold, averaged over the week's sales that have both dates.
  final double? avgDaysToSell;
  final double pay;
  double get total => profit + pay;
}

const _soldStatuses = ['need 2 ship', 'shipped', 'delivered'];

double _r2(double v) => (v * 100).round() / 100;

/// The last [weeks] weeks, this week first. Inputs as stored: reselling rows
/// {status, putUp, sold, profit} and paychecks {date, amount}.
/// Keep in step with <money-core> in web/index.html (test/finance_test.dart).
List<WeekMoney> weeklyMoney({
  required List<Map<String, dynamic>> reselling,
  required List<Map<String, dynamic>> paychecks,
  required String today,
  int weeks = 12,
}) {
  DateTime day(String k) => DateTime.parse('${k.substring(0, 10)}T00:00:00Z');
  String key(DateTime d) => d.toIso8601String().substring(0, 10);
  final t = day(today);
  final thisMonday = t.subtract(Duration(days: t.weekday - 1));
  final out = <WeekMoney>[];
  for (var w = 0; w < weeks; w++) {
    final from = key(thisMonday.subtract(Duration(days: 7 * w)));
    final to = key(thisMonday.subtract(Duration(days: 7 * w - 7)));
    bool inside(String k) => k.compareTo(from) >= 0 && k.compareTo(to) < 0;
    var sold = 0;
    var profit = 0.0, days = 0, withDays = 0;
    for (final r in reselling) {
      final s = r['sold'] as String?;
      if (s == null || !_soldStatuses.contains(((r['status'] as String?) ?? '').toLowerCase())) continue;
      final k = s.substring(0, 10);
      if (!inside(k)) continue;
      sold++;
      profit += ((r['profit'] as num?) ?? 0).toDouble();
      final p = r['putUp'] as String?;
      if (p != null) {
        days += day(k).difference(day(p)).inDays;
        withDays++;
      }
    }
    var pay = 0.0;
    for (final p in paychecks) {
      if (inside(p['date'] as String)) pay += (p['amount'] as num).toDouble();
    }
    out.add(WeekMoney(from, sold, _r2(profit), withDays == 0 ? null : (days / withDays * 10).round() / 10, _r2(pay)));
  }
  return out;
}
