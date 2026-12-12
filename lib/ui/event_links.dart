// Links between tasks and calendar events: the event picker, the chip a linked
// task shows, and the tasks section of an event.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/calendar.dart';
import '../core/local_event.dart';
import '../core/tasks.dart';
import 'theme.dart';
import 'today_page.dart' show CheckOrb;

const _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _day(DateTime d) => '${_wd[d.weekday - 1]} ${d.day} ${_mo[d.month - 1]}';

String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

bool _hasTime(CalendarEvent e) {
  final l = e.start.toLocal();
  return !e.allDay && (l.hour != 0 || l.minute != 0);
}

/// "today", "tomorrow", "in 8 days", "3 days ago".
String relDays(DateTime when) {
  final now = DateTime.now();
  final a = DateTime(now.year, now.month, now.day);
  final l = when.toLocal();
  final n = DateTime(l.year, l.month, l.day).difference(a).inDays;
  return switch (n) {
    0 => 'today',
    1 => 'tomorrow',
    -1 => 'yesterday',
    _ => n > 0 ? 'in $n days' : '${-n} days ago',
  };
}

/// Lets the user pick a calendar event (yesterday to four months ahead).
Future<CalendarEvent?> pickEvent(BuildContext context, AppState state, {String? current}) {
  final q = TextEditingController();
  final now = DateTime.now();
  final from = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
  final to = now.add(const Duration(days: 120));
  final all = state.allEvents.where((e) => e.start.isAfter(from) && e.start.isBefore(to)).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  return showDialog<CalendarEvent>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final words = q.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final list = all.where((e) => words.every(e.title.toLowerCase().contains)).toList();
      final rows = <Widget>[];
      String? lastDay;
      for (final e in list) {
        final day = _day(e.start.toLocal());
        if (day != lastDay) {
          lastDay = day;
          rows.add(Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
            child: Text('$day  ·  ${relDays(e.start)}'.toUpperCase(),
                style: Txt.label),
          ));
        }
        rows.add(_pickRow(ctx, e, e.uid == current));
      }
      return AlertDialog(
        title: const Text('Link to an event', style: TextStyle(fontSize: 15)),
        content: SizedBox(
          width: 420,
          height: 460,
          child: Column(children: [
            TextField(
              cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
              controller: q,
              autofocus: true,
              onChanged: (_) => setS(() {}),
              decoration: const InputDecoration(
                  isDense: true, hintText: 'Search events', prefixIcon: Icon(Icons.search, size: 18)),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('No events', style: TextStyle(color: Palette.muted)))
                  : ListView(children: rows),
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))],
      );
    }),
  ).whenComplete(() => disposeAfterClose([q]));
}

Widget _pickRow(BuildContext ctx, CalendarEvent e, bool current) => Material(
      color: current ? Palette.panelHi : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => Navigator.pop(ctx, e),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(children: [
            SizedBox(
              width: 44,
              child: Text(_hasTime(e) ? _hhmm(e.start.toLocal()) : 'all day',
                  style: const TextStyle(fontSize: 12, color: Palette.muted)),
            ),
            Expanded(child: Text(e.title, style: const TextStyle(fontSize: 13))),
            if (e.calendarName.isNotEmpty)
              Text(e.calendarName, style: const TextStyle(fontSize: 11, color: Palette.muted)),
          ]),
        ),
      ),
    );

/// Under a task: the event it is for, with a countdown. Click to change, x to unlink.
class TaskEventChip extends StatelessWidget {
  const TaskEventChip({super.key, required this.state, required this.task});
  final AppState state;
  final Task task;

  @override
  Widget build(BuildContext context) {
    final e = state.eventForTask(task);
    if (e == null) return const SizedBox.shrink();
    // Planned for this event: done during it, so show its time span (not a deadline).
    final col = Palette.accent;
    final span = _hasTime(e) ? ' ${_hhmm(e.start.toLocal())}${e.end != null ? '–${_hhmm(e.end!.toLocal())}' : ''}' : '';
    final when = '${_day(e.start.toLocal())}$span';
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () async {
          final picked = await pickEvent(context, state, current: task.eventUid);
          if (picked != null) await state.linkTaskToEvent(task, picked);
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 2, 4, 2),
          decoration: BoxDecoration(
            color: col.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: col.withValues(alpha: 0.35)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.event_outlined, size: 11, color: col),
            const SizedBox(width: 4),
            Flexible(
              child: Text('${e.title} · $when · ${relDays(e.start)}',
                  overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: col)),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: () => state.linkTaskToEvent(task, null),
              child: Icon(Icons.close, size: 11, color: Palette.muted.withValues(alpha: 0.6)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Inside an event: its tasks (tick, unlink), add a new one, or link one you have.
class EventTasks extends StatefulWidget {
  const EventTasks({super.key, required this.state, required this.event});
  final AppState state;
  final CalendarEvent event;
  @override
  State<EventTasks> createState() => _EventTasksState();
}

class _EventTasksState extends State<EventTasks> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final t = await widget.state.addTaskForEvent(widget.event, _ctrl.text);
    if (t != null) _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) {
          final s = widget.state;
          final mine = s.tasksForEvent(widget.event.uid)..sort((a, b) => (a.done ? 1 : 0) - (b.done ? 1 : 0));
          final done = mine.where((t) => t.done).length;
          final others = s.tasks.where((t) => !t.done && !t.isRelist && !mine.contains(t)).toList();
          // A repeating event of Orlin's own: its tasks can come back every time.
          final series = s.localEvents.where((x) => x.id == localIdOf(widget.event.uid) && x.repeats).firstOrNull;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Text('TASKS', style: Txt.label),
              const SizedBox(width: 8),
              if (mine.isNotEmpty)
                Text('$done of ${mine.length} done', style: const TextStyle(fontSize: 11, color: Palette.muted)),
              const Spacer(),
              if (others.isNotEmpty)
                PopupMenuButton<Task>(
                  tooltip: 'Link a task you already have',
                  onSelected: (t) => s.linkTaskToEvent(t, widget.event),
                  itemBuilder: (_) => [
                    for (final t in others.take(30))
                      PopupMenuItem(value: t, height: 34, child: Text(t.title, style: const TextStyle(fontSize: 13))),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.link, size: 14, color: Palette.accent),
                      SizedBox(width: 4),
                      Text('Link a task', style: TextStyle(fontSize: 12, color: Palette.accent)),
                    ]),
                  ),
                ),
            ]),
            const SizedBox(height: 6),
            for (final t in mine)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  CheckOrb(done: t.done, color: Palette.accent, size: 20, onTap: () => s.toggleTask(t)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(t.title,
                        style: TextStyle(
                            fontSize: 13,
                            color: t.done ? Palette.muted : Palette.text,
                            decoration: t.done ? TextDecoration.lineThrough : null)),
                  ),
                  if (series != null && t.eventUid == widget.event.uid)
                    () {
                      final on = series.repeatTasks.contains(t.title);
                      return IconButton(
                        tooltip: on ? 'On every ${series.title} (click for this one only)' : 'Add to every ${series.title}',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.repeat, size: 15, color: on ? Palette.accent : Palette.muted),
                        onPressed: () => s.setRepeatTask(series, t.title, !on),
                      );
                    }(),
                  if (t.eventUid == widget.event.uid)
                    IconButton(
                      tooltip: 'Unlink',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.link_off, size: 14, color: Palette.muted),
                      onPressed: () => s.linkTaskToEvent(t, null),
                    ),
                ]),
              ),
            // On a later day: the series' repeat tasks, made on the day itself.
            if (series != null)
              for (final title in series.repeatTasks)
                if (!mine.any((t) => t.title == title))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      const Icon(Icons.radio_button_unchecked, size: 20, color: Palette.line),
                      const SizedBox(width: 8),
                      Expanded(child: Text(title, style: const TextStyle(fontSize: 13, color: Palette.muted))),
                      IconButton(
                        tooltip: 'On every ${series.title} (click to stop)',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.repeat, size: 15, color: Palette.accent),
                        onPressed: () => s.setRepeatTask(series, title, false),
                      ),
                    ]),
                  ),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(
                child: TextField(
                  cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                  controller: _ctrl,
                  style: const TextStyle(fontSize: 13),
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Add a task for this…',
                    hintStyle: const TextStyle(fontSize: 13, color: Palette.muted),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.line)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Palette.accent)),
                  ),
                ),
              ),
              IconButton(icon: const Icon(Icons.add, size: 18), color: Palette.accent, onPressed: _add),
            ]),
          ]);
        },
      );
}
