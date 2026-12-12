import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/revision.dart';
import 'theme.dart';

/// Today: the notes to revise today for each exam in the next 21 days
/// (core/revision.dart). Click a note to open it; studying it with the note's
/// timer ticks it. Hidden when no exam is coming up.
class RevisionCard extends StatelessWidget {
  const RevisionCard({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final plans = state.revisionPlans.where((p) => p.notes > 0).toList();
    if (plans.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: GlowPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SectionTitle('Revise today'),
          for (var i = 0; i < plans.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            _Exam(plan: plans[i], state: state),
          ],
        ]),
      ),
    );
  }
}

class _Exam extends StatelessWidget {
  const _Exam({required this.plan, required this.state});
  final RevisionPlan plan;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p = plan;
    final when = p.daysLeft == 0 ? 'today' : p.daysLeft == 1 ? 'tomorrow' : 'in ${p.daysLeft} days';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: WordText(p.examName, maxLines: 1,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Palette.text))),
        Text(when, style: TextStyle(fontSize: 11, color: p.daysLeft <= 3 ? Palette.warn : Palette.muted)),
      ]),
      const SizedBox(height: 2),
      Text('${p.notes} ${p.notes == 1 ? 'note' : 'notes'}${p.untouched > 0 ? ', ${p.untouched} not studied yet' : ''}',
          style: const TextStyle(fontSize: 11, color: Palette.muted)),
      const SizedBox(height: 6),
      for (final x in p.picks)
        HoverBuilder(builder: (context, hover) => GestureDetector(
          onTap: () => state.requestOpenNote(x.noteId),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 5),
              color: Colors.transparent,
              child: Row(children: [
                Icon(x.done ? Icons.check_circle : Icons.radio_button_unchecked, size: 16,
                    color: x.done ? Palette.accent : Palette.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    WordText(x.title, maxLines: 1, style: TextStyle(fontSize: 13,
                        color: x.done ? Palette.muted : (hover ? Palette.bright : Palette.text),
                        decoration: x.done ? TextDecoration.lineThrough : null)),
                    Text(x.reason, style: const TextStyle(fontSize: 11, color: Palette.muted)),
                  ]),
                ),
              ]),
            ),
          ),
        )),
    ]);
  }
}
