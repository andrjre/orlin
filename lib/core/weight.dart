class WeightEntry {
  WeightEntry({required this.date, required this.kg});

  final String date; // yyyy-mm-dd
  double kg;

  Map<String, dynamic> toJson() => {'date': date, 'kg': kg};

  factory WeightEntry.fromJson(Map<String, dynamic> j) =>
      WeightEntry(date: j['date'] as String, kg: (j['kg'] as num).toDouble());
}
