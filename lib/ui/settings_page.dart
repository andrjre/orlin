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
            const SectionTitle('Cursor'),
            _CursorSettings(state: widget.state),
            const SizedBox(height: 28),
            const SectionTitle('Text'),
            _TypingSettings(state: widget.state),
            const SizedBox(height: 28),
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
          cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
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
          cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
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
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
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
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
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


class _CursorSettings extends StatelessWidget {
  const _CursorSettings({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final c = state.settings.cursor;
    void set(CursorPrefs n) => state.setCursor(n);
    final own = c.style != CursorStyle.system;
    return GlowPanel(
      padding: EdgeInsets.zero,
      child: Column(children: _divided([
        _row('Style', SegmentedButton<CursorStyle>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: CursorStyle.system, label: Text('Normal')),
            ButtonSegment(value: CursorStyle.ring, label: Text('Ring')),
            ButtonSegment(value: CursorStyle.dot, label: Text('Dot')),
            ButtonSegment(value: CursorStyle.ringDot, label: Text('Ring + dot')),
          ],
          selected: {c.style},
          onSelectionChanged: (v) => set(c.copyWith(style: v.first)),
        )),
        if (own) ...[
          _row('Size', _pick(['Small', 'Medium', 'Large'], c.size, (i) => set(c.copyWith(size: i)))),
          _row('Smoothing', _pick(['Off', 'Light', 'Smooth'], c.smoothing, (i) => set(c.copyWith(smoothing: i)))),
          _switch('Reacts to buttons and text', c.react, (v) => set(c.copyWith(react: v))),
          _switch('Ripple on click', c.ripple, (v) => set(c.copyWith(ripple: v))),
          _switch('Glow', c.glow, (v) => set(c.copyWith(glow: v))),
        ],
      ])),
    );
  }

  static List<Widget> _divided(List<Widget> rows) => [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: Palette.line),
          rows[i],
        ],
      ];

  static Widget _pick(List<String> labels, int value, void Function(int) on) => SegmentedButton<int>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [for (var i = 0; i < labels.length; i++) ButtonSegment(value: i, label: Text(labels[i]))],
        selected: {value},
        onSelectionChanged: (v) => on(v.first),
      );

  static Widget _switch(String label, bool value, void Function(bool) on) =>
      _row(label, Switch(value: value, onChanged: on));

  static Widget _row(String label, Widget control) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: Palette.text))),
          control,
        ]),
      );
}

class _TypingSettings extends StatelessWidget {
  const _TypingSettings({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = state.settings.typing;
    void set(TypingPrefs n) => state.setTyping(n);
    return GlowPanel(
      padding: EdgeInsets.zero,
      child: Column(children: _CursorSettings._divided([
        _CursorSettings._row('Caret', SegmentedButton<CaretStyle>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: CaretStyle.line, label: Text('Line')),
            ButtonSegment(value: CaretStyle.thick, label: Text('Thick')),
            ButtonSegment(value: CaretStyle.block, label: Text('Block')),
          ],
          selected: {t.caret},
          onSelectionChanged: (v) => set(t.copyWith(caret: v.first)),
        )),
        _CursorSettings._row('Font', SegmentedButton<String>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [
            for (final f in TypingPrefs.fonts)
              ButtonSegment(
                value: f,
                label: Text(Typing.fontNames[f]!,
                    style: TextStyle(fontFamily: f == 'system' ? null : Typing.fontNames[f])),
              ),
          ],
          selected: {t.font},
          onSelectionChanged: (v) => set(t.copyWith(font: v.first)),
        )),
        _CursorSettings._row('Tab width', SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: 2, label: Text('2 spaces')),
            ButtonSegment(value: 4, label: Text('4 spaces')),
          ],
          selected: {t.tabSize},
          onSelectionChanged: (v) => set(t.copyWith(tabSize: v.first)),
        )),
        _CursorSettings._row('Spell check in notes', Switch(
          value: t.spell,
          onChanged: (v) => set(t.copyWith(spell: v)),
        )),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: TextField(
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
            controller: _sample,
            maxLines: 2,
            minLines: 2,
          ),
        ),
      ])),
    );
  }

  static final _sample = TextEditingController();
}
