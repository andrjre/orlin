class Goal {
  Goal({
    required this.id,
    required this.title,
    this.dueDate,
    this.metric,
    this.target,
    this.current = 0,
    this.done = false,
    required this.createdAt,
  });

  final String id;
  String title;
  DateTime? dueDate;
  String? metric;   // unit label e.g. "books", "km", "sessions"
  double? target;   // numeric target e.g. 12
  double current;
  bool done;
  final DateTime createdAt;

  double get progress => (target != null && target! > 0) ? (current / target!).clamp(0.0, 1.0) : 0;

  int? get daysUntil {
    if (dueDate == null) return null;
    final today = DateTime.now();
    return DateTime(dueDate!.year, dueDate!.month, dueDate!.day)
        .difference(DateTime(today.year, today.month, today.day))
        .inDays;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (dueDate != null) 'dueDate': dueDate!.toIso8601String(),
        if (metric != null) 'metric': metric,
        if (target != null) 'target': target,
        'current': current,
        if (done) 'done': true,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Goal.fromJson(Map<String, dynamic> j) => Goal(
        id: j['id'] as String,
        title: j['title'] as String,
        dueDate: j['dueDate'] != null ? DateTime.parse(j['dueDate'] as String) : null,
        metric: j['metric'] as String?,
        target: (j['target'] as num?)?.toDouble(),
        current: (j['current'] as num?)?.toDouble() ?? 0,
        done: (j['done'] as bool?) ?? false,
        createdAt: DateTime.parse(j['createdAt'] as String),
      );

  Goal copyWith({
    String? title,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? metric,
    bool clearMetric = false,
    double? target,
    bool clearTarget = false,
    double? current,
    bool? done,
  }) =>
      Goal(
        id: id,
        title: title ?? this.title,
        dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
        metric: clearMetric ? null : (metric ?? this.metric),
        target: clearTarget ? null : (target ?? this.target),
        current: current ?? this.current,
        done: done ?? this.done,
        createdAt: createdAt,
      );
}
