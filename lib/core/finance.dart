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
