import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/exams.dart';
import '../core/models.dart';
import 'theme.dart';

/// "12 days", "tomorrow", "today".
String examWhen(int days) => days <= 0 ? 'today' : days == 1 ? 'tomorrow' : 'in $days days';

/// One line about what to do for [p].
String examAdvice(ExamPlan p) {
  if (p.cards == 0) return 'No cards in its deck yet';
  if (p.newLeft == 0) return p.due > 0 ? '${p.due} to review' : 'All cards learned';
  if (p.daysLeft <= examReviewDays) return '${p.newLeft} cards not learned yet';
  return '${p.newPerDay} new ${p.newPerDay == 1 ? 'card' : 'cards'} a day';
}

/// Add or edit an exam (name, date, deck).
Future<void> showExamDialog(BuildContext context, AppState state, {Exam? exam, String deck = ''}) =>
    showDialog(context: context, builder: (_) => _ExamDialog(state: state, exam: exam, deck: deck));

class _ExamDialog extends StatefulWidget {
  const _ExamDialog({required this.state, this.exam, this.deck = ''});
  final AppState state;
  final Exam? exam;
  final String deck;

  @override
  State<_ExamDialog> createState() => _ExamDialogState();
}

class _ExamDialogState extends State<_ExamDialog> {
  late final _name = TextEditingController(text: widget.exam?.name ?? widget.deck);
  late DateTime? _date = widget.exam == null ? null : parseYmd(widget.exam!.date);
  late String _deck = widget.exam?.deck ?? widget.deck;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date ?? now.add(const Duration(days: 14)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2),
    );
    if (d != null) setState(() => _date = DateTime.utc(d.year, d.month, d.day));
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _date == null) {
      setState(() => _error = name.isEmpty ? 'Give it a name' : 'Pick the date');
      return;
    }
    final e = widget.exam ?? Exam(id: '${DateTime.now().microsecondsSinceEpoch}', name: name, date: ymd(_date!));
    e.name = name;
    e.date = ymd(_date!);
    e.deck = _deck;
    await widget.state.saveExam(e);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final decks = widget.state.allDecks;
    return AlertDialog(
      title: Text(widget.exam == null ? 'New exam' : 'Edit exam'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.event, size: 16),
            label: Text(_date == null ? 'Date' : prettyDate(_date!)),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: decks.contains(_deck) ? _deck : '',
            decoration: const InputDecoration(labelText: 'Deck', isDense: true),
            items: [
              const DropdownMenuItem(value: '', child: Text('— No deck —')),
              for (final d in decks) DropdownMenuItem(value: d, child: Text(d)),
            ],
            onChanged: (v) => setState(() => _deck = v ?? ''),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(fontSize: 12, color: Palette.warn)),
          ],
        ]),
      ),
      actions: [
        if (widget.exam != null)
          TextButton(
            onPressed: () async {
              await widget.state.deleteExam(widget.exam!);
              if (context.mounted) Navigator.pop(context);
            },
            style: TextButton.styleFrom(foregroundColor: Palette.muted),
            child: const Text('Delete'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// EXAMS in the Cards sidebar: each exam with days left and the plan.
class ExamList extends StatelessWidget {
  const ExamList({super.key, required this.state, this.deck});
  final AppState state;
  /// The deck selected in the sidebar (a new exam starts with it).
  final String? deck;

  @override
  Widget build(BuildContext context) {
    final exams = state.upcomingExams;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
        child: Row(children: [
          Text('EXAMS${exams.isEmpty ? '' : '  ·  ${exams.length}'}', style: Txt.label),
          const Spacer(),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => showExamDialog(context, state, deck: deck ?? ''),
              child: const Icon(Icons.add, size: 14, color: Palette.muted),
            ),
          ),
        ]),
      ),
      for (final e in exams)
        () {
          final p = state.planFor(e);
          return InkWell(
            onTap: () => showExamDialog(context, state, exam: e),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  ),
                  Text(p.daysLeft <= 0 ? 'today' : '${p.daysLeft}d',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
                          color: p.daysLeft <= 7 ? Palette.warn : Palette.accent)),
                ]),
                const SizedBox(height: 2),
                Text(e.deck.isEmpty ? 'No deck' : examAdvice(p),
                    style: TextStyle(fontSize: 11, color: p.behind ? Palette.warn : Palette.muted)),
              ]),
            ),
          );
        }(),
      const SizedBox(height: 4),
    ]);
  }
}
