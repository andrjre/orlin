import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/calendar.dart';
import 'theme.dart';

class CalendarPage extends StatelessWidget {
  const CalendarPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final events = state.upcomingEvents;
    final hasUrl = state.settings.calendars.isNotEmpty;

    return Column(
      children: [
        // status bar
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
          child: Row(
            children: [
              if (state.calendarError != null)
                Expanded(
                  child: Text(state.calendarError!,
                      style: const TextStyle(fontSize: 12, color: Colors.redAccent)),
                )
              else if (!hasUrl)
                const Expanded(
                  child: Text('Add a calendar in Settings.',
                      style: TextStyle(fontSize: 12, color: Palette.muted)),
                )
              else if (state.calendarLastFetch != null)
                Expanded(
                  child: Text(
                    'Updated ${_ago(state.calendarLastFetch!)}',
                    style: const TextStyle(fontSize: 11, color: Palette.muted),
                  ),
                )
              else
                const Expanded(child: SizedBox()),
              OutlinedButton.icon(
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Refresh'),
                onPressed: state.refreshCalendar,
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Palette.line),
        Expanded(
          child: events.isEmpty
              ? Center(
                  child: Text(
                    hasUrl
                        ? 'No upcoming events in the next 60 days.'
                        : 'No calendars added.',
                    style: const TextStyle(color: Palette.muted, fontSize: 13),
                  ),
                )
              : _EventList(events: events),
        ),
      ],
    );
  }

  static String _ago(DateTime t) {
    final diff = DateTime.now().difference(t);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }
}

class _EventList extends StatelessWidget {
  const _EventList({required this.events});
  final List<CalendarEvent> events;

  @override
  Widget build(BuildContext context) {
    // Group events by local date
    final groups = <DateTime, List<CalendarEvent>>{};
    for (final e in events) {
      final d = DateTime(e.start.toLocal().year, e.start.toLocal().month,
          e.start.toLocal().day);
      groups.putIfAbsent(d, () => []).add(e);
    }
    final days = groups.keys.toList()..sort();

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      itemCount: days.length,
      itemBuilder: (_, i) {
        final day = days[i];
        final dayEvents = groups[day]!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 6),
              child: Text(
                _dayLabel(day),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _isToday(day) ? Palette.accent : Palette.muted,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            ...dayEvents.map((e) => _EventRow(event: e)),
          ],
        );
      },
    );
  }

  static bool _isToday(DateTime d) {
    final now = DateTime.now();
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  static String _dayLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = d.difference(today).inDays;
    if (diff == 0) return 'TODAY';
    if (diff == 1) return 'TOMORROW';
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const mo = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${wd[d.weekday - 1]}  ${d.day} ${mo[d.month - 1]}';
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});
  final CalendarEvent event;

  @override
  Widget build(BuildContext context) {
    final local = event.start.toLocal();
    final timeStr = event.allDay
        ? 'All day'
        : '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              timeStr,
              style: const TextStyle(
                  fontSize: 12,
                  color: Palette.muted,
                  fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w500)),
                if (event.location != null && event.location!.isNotEmpty)
                  Text(event.location!,
                      style: const TextStyle(
                          fontSize: 11, color: Palette.muted)),
                if (event.calendarName.isNotEmpty)
                  Text(event.calendarName,
                      style: TextStyle(
                          fontSize: 10,
                          color: Palette.muted.withValues(alpha: 0.6))),
              ],
            ),
          ),
          if (event.duration != null && !event.allDay)
            Text(
              _dur(event.duration!),
              style: const TextStyle(fontSize: 11, color: Palette.muted),
            ),
        ],
      ),
    );
  }

  static String _dur(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    final h = d.inHours;
    final m = d.inMinutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }
}
