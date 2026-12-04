import 'package:flutter/material.dart';
import '../app_state.dart';
import '../core/tasks.dart';
import 'theme.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.state});
  final AppState state;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _addNameCtrl = TextEditingController();
  final _addUrlCtrl = TextEditingController();
  bool _adding = false;

  @override
  void dispose() {
    _addNameCtrl.dispose();
    _addUrlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final calendars = widget.state.settings.calendars;
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
          children: [
            const SectionTitle('Appearance'),
            _SettingRow(
              icon: Icons.mouse_outlined,
              title: 'Cursor glow',
              subtitle: '',
              value: widget.state.settings.cursorGlow,
              onToggle: widget.state.toggleCursorGlow,
            ),
            const SizedBox(height: 24),
            const SectionTitle('Calendars'),
            if (calendars.isNotEmpty) ...[
              GlowPanel(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (var i = 0; i < calendars.length; i++) ...[
                    if (i > 0) const Divider(height: 1, color: Palette.line),
                    _CalendarFeedRow(
                      feed: calendars[i],
                      color: calendarPalette[i % calendarPalette.length],
                      onRemove: () => widget.state.removeCalendar(calendars[i].id),
                      onUpdate: (name, url) =>
                          widget.state.updateCalendar(calendars[i].id, name, url),
                    ),
                  ],
                ]),
              ),
              const SizedBox(height: 10),
            ],
            if (_adding) ...[
              _AddCalendarForm(
                nameCtrl: _addNameCtrl,
                urlCtrl: _addUrlCtrl,
                onAdd: () {
                  if (_addNameCtrl.text.trim().isEmpty ||
                      _addUrlCtrl.text.trim().isEmpty) return;
                  widget.state.addCalendar(_addNameCtrl.text, _addUrlCtrl.text);
                  _addNameCtrl.clear();
                  _addUrlCtrl.clear();
                  setState(() => _adding = false);
                },
                onCancel: () {
                  _addNameCtrl.clear();
                  _addUrlCtrl.clear();
                  setState(() => _adding = false);
                },
              ),
              const SizedBox(height: 8),
            ],
            if (!_adding)
              Tooltip(
                message: 'Google Calendar › Settings › your calendar › Secret address in iCal format',
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add calendar'),
                  onPressed: () => setState(() => _adding = true),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CalendarFeedRow extends StatefulWidget {
  const _CalendarFeedRow({
    required this.feed,
    required this.color,
    required this.onRemove,
    required this.onUpdate,
  });

  final CalendarFeed feed;
  final Color color;
  final VoidCallback onRemove;
  final void Function(String name, String url) onUpdate;

  @override
  State<_CalendarFeedRow> createState() => _CalendarFeedRowState();
}

class _CalendarFeedRowState extends State<_CalendarFeedRow> {
  bool _editing = false;
  late final TextEditingController _nameCtrl =
      TextEditingController(text: widget.feed.name);
  late final TextEditingController _urlCtrl =
      TextEditingController(text: widget.feed.url);

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A row in the Calendars panel.
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: _editing ? _editView() : _readView(),
    );
  }

  Widget _readView() {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.feed.name,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600)),
              WordText(
                widget.feed.url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Palette.muted),
              ),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.edit_outlined, size: 16),
          color: Palette.muted,
          tooltip: 'Edit',
          onPressed: () => setState(() => _editing = true),
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline, size: 16),
          color: Palette.muted,
          tooltip: 'Remove',
          onPressed: widget.onRemove,
        ),
      ],
    );
  }

  Widget _editView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _nameCtrl,
          autofocus: true,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'Name',
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 6, horizontal: 10),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _urlCtrl,
          style: const TextStyle(fontSize: 11),
          decoration: const InputDecoration(
            labelText: 'iCal URL',
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 6, horizontal: 10),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () {
                _nameCtrl.text = widget.feed.name;
                _urlCtrl.text = widget.feed.url;
                setState(() => _editing = false);
              },
              child: const Text('Cancel',
                  style: TextStyle(color: Palette.muted)),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () {
                widget.onUpdate(_nameCtrl.text, _urlCtrl.text);
                setState(() => _editing = false);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ],
    );
  }
}

class _AddCalendarForm extends StatelessWidget {
  const _AddCalendarForm({
    required this.nameCtrl,
    required this.urlCtrl,
    required this.onAdd,
    required this.onCancel,
  });

  final TextEditingController nameCtrl;
  final TextEditingController urlCtrl;
  final VoidCallback onAdd;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return GlowPanel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: nameCtrl,
            autofocus: true,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Name',
              isDense: true,
              contentPadding:
                  EdgeInsets.symmetric(vertical: 6, horizontal: 10),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: urlCtrl,
            style: const TextStyle(fontSize: 11),
            decoration: const InputDecoration(
              labelText: 'iCal URL',
              isDense: true,
              contentPadding:
                  EdgeInsets.symmetric(vertical: 6, horizontal: 10),
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => onAdd(),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onCancel,
                child: const Text('Cancel',
                    style: TextStyle(color: Palette.muted)),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: onAdd,
                child: const Text('Add'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onToggle,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return GlowPanel(
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      child: Row(
        children: [
          Icon(icon, size: 20, color: Palette.accent),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style:
                          const TextStyle(fontSize: 12, color: Palette.muted)),
                ],
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: (_) => onToggle(),
            activeThumbColor: Palette.accent,
          ),
        ],
      ),
    );
  }
}
