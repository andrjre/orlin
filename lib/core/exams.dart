/// Exams: a date and the flashcard deck that covers it. Kept in data/exams.json.
/// The plan spreads the deck's unlearned cards over the days left, keeping the
/// last few days for review only.
class Exam {
  Exam({required this.id, required this.name, required this.date, this.deck = '', this.eventId});

  final String id;
  String name;
  String date; // yyyy-mm-dd
  String deck; // '' = no deck
  String? eventId; // the deadline event on the calendar

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'date': date,
        if (deck.isNotEmpty) 'deck': deck,
        if (eventId != null) 'eventId': eventId,
      };

  factory Exam.fromJson(Map<String, dynamic> j) => Exam(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? '',
        date: j['date'] as String,
        deck: (j['deck'] as String?) ?? '',
        eventId: j['eventId'] as String?,
      );
}

/// Days kept at the end for review only (no new cards).
const examReviewDays = 3;

class ExamPlan {
  const ExamPlan({
    required this.daysLeft,
    required this.cards,
    required this.newLeft,
    required this.due,
    required this.newPerDay,
    required this.behind,
  });
  final int daysLeft;  // 0 = today
  final int cards;     // cards in the deck (not suspended)
  final int newLeft;   // not studied yet
  final int due;       // due now
  final int newPerDay; // new cards a day to see them all before the review days
  /// More new cards a day than [dailyLimit], or new cards left inside the review days.
  final bool behind;
}

/// [daysLeft]: whole days from today to the exam. [dailyLimit]: the most new
/// cards a day that's realistic (the app's daily new-card limit).
ExamPlan examPlan({
  required int daysLeft,
  required int cards,
  required int newLeft,
  required int due,
  int dailyLimit = 20,
}) {
  final learnDays = daysLeft - examReviewDays;
  final perDay = newLeft == 0 ? 0 : (learnDays <= 0 ? newLeft : (newLeft / learnDays).ceil());
  return ExamPlan(
    daysLeft: daysLeft,
    cards: cards,
    newLeft: newLeft,
    due: due,
    newPerDay: perDay,
    behind: newLeft > 0 && (learnDays <= 0 || perDay > dailyLimit),
  );
}
