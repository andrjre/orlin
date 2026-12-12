import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/models.dart';
import '../core/relist.dart';
import '../core/tasks.dart';
import '../core/tracker.dart';
import 'theme.dart';

/// Finances › Relists: items to relist at a discount, ticked off here (or on
/// the phone). Ticking marks the item's row on the spreadsheet.
class RelistsPage extends StatelessWidget {
  const RelistsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final open = [for (final t in state.relistTasks) if (!t.done) t];
    final done = state.relistsDone();
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 18, 28, 40),
      children: [
        Text('TO RELIST  ·  ${open.length}', style: Txt.label),
        const SizedBox(height: 10),
        GlowPanel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: open.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('Nothing to relist', style: TextStyle(fontSize: 13, color: Palette.muted)),
                )
              : Column(children: [
                  _head(),
                  for (var i = 0; i < open.length; i++) ...[
                    if (i > 0) const Divider(height: 1, color: Palette.line),
                    _RelistRow(state: state, task: open[i]),
                  ],
                ]),
        ),
        if (done.isNotEmpty) ...[
          const SizedBox(height: 26),
          Text('RELISTED  ·  LAST 14 DAYS', style: Txt.label),
          const SizedBox(height: 10),
          GlowPanel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (var i = 0; i < done.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: Palette.line),
                _RelistRow(state: state, task: done[i]),
              ],
            ]),
          ),
        ],
      ],
    );
  }

  Widget _head() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: Row(children: [
          const SizedBox(width: 30),
          Expanded(child: Text('ITEM', style: Txt.label)),
          SizedBox(width: 90, child: Text('DISCOUNT', style: Txt.label)),
          SizedBox(width: 90, child: Text('NO LOWER', style: Txt.label)),
          SizedBox(width: 80, child: Text('BOUGHT', style: Txt.label)),
          SizedBox(width: 70, child: Text('UP', style: Txt.label, textAlign: TextAlign.right)),
        ]),
      );
}

class _RelistRow extends StatelessWidget {
  const _RelistRow({required this.state, required this.task});
  final AppState state;
  final Task task;

  @override
  Widget build(BuildContext context) {
    final r = RelistTitle.parse(task.title);
    final name = r?.name ?? task.title.replaceFirst('Relist ', '');
    final TrackerRow? row = state.allReselling.where((x) => x.name == name).firstOrNull;
    final days = row?.daysUp(state.today);
    final done = task.done;
    const num = TextStyle(fontSize: 13);
    final muted = done ? Palette.muted : Palette.text;
    return HoverBuilder(
      builder: (_, hover) => InkWell(
        onTap: () => state.toggleTask(task),
        child: Container(
          color: hover ? Palette.panelHi : Colors.transparent,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(children: [
            Icon(done ? Icons.check_circle : (hover ? Icons.check_circle_outline : Icons.radio_button_unchecked),
                size: 18, color: done || hover ? Palette.accent : Palette.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: muted,
                      decoration: done ? TextDecoration.lineThrough : null)),
            ),
            SizedBox(
              width: 90,
              child: Text(r == null ? '' : '${r.percent}% off',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                      color: done ? Palette.muted : Palette.warn)),
            ),
            SizedBox(width: 90, child: Text(r?.min == null ? '—' : '£${r!.min!.toStringAsFixed(2)}', style: num.copyWith(color: muted))),
            SizedBox(width: 80, child: Text(row?.bought == null ? '—' : '£${row!.bought!.toStringAsFixed(2)}',
                style: num.copyWith(color: Palette.muted))),
            SizedBox(
              width: 70,
              child: Text(
                done ? prettyShort(task.doneOn!) : (days == null ? '' : '$days days'),
                textAlign: TextAlign.right,
                style: num.copyWith(color: Palette.muted),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// "5 Dec" for yyyy-mm-dd.
String prettyShort(String key) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final d = parseYmd(key);
  return '${d.day} ${m[d.month - 1]}';
}
