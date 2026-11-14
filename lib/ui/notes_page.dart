import 'dart:async';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/notes.dart';
import 'theme.dart';

class NotesPage extends StatefulWidget {
  const NotesPage({super.key, required this.state});
  final AppState state;

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  Note? _selected;
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  Timer? _saveTimer;
  bool _keywordsExpanded = true;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _saveTimer?.cancel();
    super.dispose();
  }

  void _select(Note n) {
    _saveTimer?.cancel();
    setState(() {
      _selected = n;
      _titleCtrl.text = n.title;
      _bodyCtrl.text = n.body;
    });
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _flush);
  }

  void _flush() {
    final n = _selected;
    if (n == null) return;
    n.title = _titleCtrl.text.trim().isEmpty ? 'Untitled' : _titleCtrl.text;
    n.body = _bodyCtrl.text;
    widget.state.saveNote(n);
  }

  Future<void> _newNote() async {
    _flush();
    final n = await widget.state.createNote();
    _select(n);
  }

  Future<void> _deleteNote(Note n) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('"${n.title}" will be permanently deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (_selected?.id == n.id) {
      setState(() { _selected = null; _titleCtrl.clear(); _bodyCtrl.clear(); });
    }
    await widget.state.deleteNote(n);
  }

  void _addKeyword() {
    final sel = _bodyCtrl.selection;
    final n = _selected;
    if (n == null) return;
    final text = _bodyCtrl.text;
    final word = sel.isValid && !sel.isCollapsed
        ? text.substring(sel.start, sel.end).trim()
        : '';
    if (word.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a word in the note first')),
      );
      return;
    }
    // Grab a bit of context around the selection
    final ctxStart = (sel.start - 60).clamp(0, text.length);
    final ctxEnd = (sel.end + 60).clamp(0, text.length);
    final context_ = text.substring(ctxStart, ctxEnd).replaceAll('\n', ' ');
    widget.state.addKeyword(word, context: context_, noteId: n.id);
  }

  @override
  Widget build(BuildContext context) {
    final notes = widget.state.notes;
    return Row(
      children: [
        // ---- left: note list ----
        SizedBox(
          width: 240,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                child: Row(
                  children: [
                    const Text('Notes',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Palette.muted)),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.add, size: 20),
                      tooltip: 'New note',
                      color: Palette.accent,
                      onPressed: _newNote,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Palette.line),
              Expanded(
                child: notes.isEmpty
                    ? const Center(
                        child: Text('No notes yet.\nPress + to create one.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Palette.muted, fontSize: 12)))
                    : ListView.separated(
                        itemCount: notes.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, color: Palette.line),
                        itemBuilder: (_, i) => _NoteRow(
                          note: notes[i],
                          selected: _selected?.id == notes[i].id,
                          onTap: () => _select(notes[i]),
                          onDelete: () => _deleteNote(notes[i]),
                        ),
                      ),
              ),
            ],
          ),
        ),
        const VerticalDivider(width: 1, color: Palette.line),
        // ---- right: editor ----
        Expanded(
          child: _selected == null
              ? const Center(
                  child: Text('Select a note to edit',
                      style: TextStyle(color: Palette.muted, fontSize: 13)))
              : Column(
                  children: [
                    // title bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _titleCtrl,
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w600),
                              decoration: const InputDecoration(
                                hintText: 'Title',
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                              onChanged: (_) => _scheduleSave(),
                            ),
                          ),
                          Tooltip(
                            message: 'Add selected text as keyword',
                            child: IconButton(
                              icon: const Icon(Icons.label_outline, size: 18),
                              color: Palette.muted,
                              onPressed: _addKeyword,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: Palette.line),
                    // body editor
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                        child: TextField(
                          controller: _bodyCtrl,
                          maxLines: null,
                          expands: true,
                          style: const TextStyle(fontSize: 13, height: 1.6),
                          decoration: const InputDecoration(
                            hintText: 'Write in markdown...',
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                          onChanged: (_) => _scheduleSave(),
                        ),
                      ),
                    ),
                    // keywords section
                    _KeywordsSection(
                      state: widget.state,
                      note: _selected!,
                      expanded: _keywordsExpanded,
                      onToggle: () =>
                          setState(() => _keywordsExpanded = !_keywordsExpanded),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({
    required this.note,
    required this.selected,
    required this.onTap,
    required this.onDelete,
  });

  final Note note;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          color: selected
              ? Palette.accent.withValues(alpha: 0.08)
              : Colors.transparent,
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      note.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? Palette.accent : Palette.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _fmt(note.modified),
                      style:
                          const TextStyle(fontSize: 10, color: Palette.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 15),
                color: Palette.muted,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: 'Delete',
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _fmt(DateTime d) {
    final now = DateTime.now();
    final diff = now.difference(d);
    if (diff.inDays == 0) {
      return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${d.day} ${_months[d.month - 1]}';
  }

  static const _months = [
    'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'
  ];
}

class _KeywordsSection extends StatefulWidget {
  const _KeywordsSection({
    required this.state,
    required this.note,
    required this.expanded,
    required this.onToggle,
  });

  final AppState state;
  final Note note;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  State<_KeywordsSection> createState() => _KeywordsSectionState();
}

class _KeywordsSectionState extends State<_KeywordsSection> {
  String? _editingId;
  final _defCtrl = TextEditingController();

  @override
  void dispose() {
    _defCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kws = widget.state.keywordsFor(widget.note);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1, color: Palette.line),
        InkWell(
          onTap: widget.onToggle,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
            child: Row(
              children: [
                Text(
                  'Keywords${kws.isEmpty ? '' : ' (${kws.length})'}',
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Palette.muted,
                      letterSpacing: 0.5),
                ),
                const Spacer(),
                Icon(
                  widget.expanded
                      ? Icons.expand_more
                      : Icons.chevron_right,
                  size: 16,
                  color: Palette.muted,
                ),
              ],
            ),
          ),
        ),
        if (widget.expanded && kws.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: kws.length,
              itemBuilder: (_, i) => _KeywordRow(
                keyword: kws[i],
                editing: _editingId == kws[i].id,
                defCtrl: _defCtrl,
                onEdit: () {
                  _defCtrl.text = kws[i].definition ?? '';
                  setState(() => _editingId = kws[i].id);
                },
                onSave: () {
                  widget.state.setDefinition(kws[i], _defCtrl.text);
                  setState(() => _editingId = null);
                },
                onCancel: () => setState(() => _editingId = null),
                onDelete: () => widget.state.deleteKeyword(kws[i]),
              ),
            ),
          ),
        if (widget.expanded && kws.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(
              'Select text in the note and press the label icon to add keywords.',
              style: TextStyle(fontSize: 11, color: Palette.muted),
            ),
          ),
      ],
    );
  }
}

class _KeywordRow extends StatelessWidget {
  const _KeywordRow({
    required this.keyword,
    required this.editing,
    required this.defCtrl,
    required this.onEdit,
    required this.onSave,
    required this.onCancel,
    required this.onDelete,
  });

  final Keyword keyword;
  final bool editing;
  final TextEditingController defCtrl;
  final VoidCallback onEdit;
  final VoidCallback onSave;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (keyword.isFlashcard)
            const Padding(
              padding: EdgeInsets.only(top: 1, right: 6),
              child: Icon(Icons.style_outlined, size: 13, color: Palette.accent),
            )
          else
            const SizedBox(width: 19),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(keyword.word,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600)),
                if (!editing && keyword.definition != null)
                  Text(keyword.definition!,
                      style: const TextStyle(fontSize: 11, color: Palette.muted)),
                if (editing)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: defCtrl,
                          autofocus: true,
                          style: const TextStyle(fontSize: 11),
                          decoration: const InputDecoration(
                            hintText: 'Definition (makes it a flashcard)',
                            isDense: true,
                            contentPadding:
                                EdgeInsets.symmetric(vertical: 4),
                            border: InputBorder.none,
                          ),
                          onSubmitted: (_) => onSave(),
                        ),
                      ),
                      TextButton(
                          onPressed: onSave,
                          child: const Text('Save',
                              style: TextStyle(fontSize: 11))),
                      TextButton(
                          onPressed: onCancel,
                          child: const Text('Cancel',
                              style: TextStyle(
                                  fontSize: 11, color: Palette.muted))),
                    ],
                  ),
              ],
            ),
          ),
          if (!editing) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 13),
              color: Palette.muted,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: keyword.isFlashcard ? 'Edit definition' : 'Add definition',
              onPressed: onEdit,
            ),
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.close, size: 13),
              color: Palette.muted,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: 'Remove keyword',
              onPressed: onDelete,
            ),
          ],
        ],
      ),
    );
  }
}
