import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/models.dart';
import '../core/relist.dart';
import '../core/tracker.dart';
import 'theme.dart';

String money(double v) => '£${v.toStringAsFixed(2)}';

String _date(DateTime? d) => d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

const _statusOrder = ['bought', 'drafted', 'put up', 'need 2 ship', 'shipped', 'delivered', 'saving'];

int _statusRank(String s) {
  final i = _statusOrder.indexOf(s.toLowerCase());
  return i < 0 ? _statusOrder.length : i;
}

// ------------------------------------------------------------------ the table

class _Col {
  const _Col(this.label, {this.width, this.right = false, this.sortable = true, this.center = false});

  final String label;

  /// Fixed width, or null for the one column that takes the leftover space.
  final double? width;
  final bool right;
  final bool sortable;

  /// Centred with no side padding (the square picture cell).
  final bool center;
}

const _cols = [
  // Square: as wide as a row is tall.
  _Col('PIC', width: _rowHeight, sortable: false, center: true),
  _Col('ITEM NAME'),
  _Col('STATUS', width: 122),
  _Col('DATE PUT UP', width: 112),
  _Col('DATE SOLD', width: 104),
  _Col('UPTIME', width: 80, right: true),
  _Col('BOUGHT', width: 96, right: true),
  _Col('SOLD', width: 100, right: true),
  _Col('PROFIT', width: 100, right: true),
  _Col('PLATFORM', width: 98),
  _Col('MARGIN', width: 84, right: true),
];

const _minWidth = 1120.0;
const _rowHeight = 46.0;

/// The reselling spreadsheet: same columns, same order as the old Excel tracker.
/// Rows live in data/reselling.json and are edited in place.
class TrackerTable extends StatefulWidget {
  const TrackerTable({super.key, required this.state, this.rows, this.onTapEntry,
      this.leading, this.trailing});
  /// Extra controls at the start / end of the toolbar row above the table.
  final Widget? leading;
  final Widget? trailing;

  final AppState state;
  /// Pre-filtered row list; defaults to state.allReselling if omitted.
  final List<TrackerRow>? rows;
  final void Function(TrackerRow)? onTapEntry;

  @override
  State<TrackerTable> createState() => _TrackerTableState();
}

class _TrackerTableState extends State<TrackerTable> {
  String? status; // null = all
  String query = '';
  int? sortCol;
  bool asc = true;
  final _h = ScrollController();

  @override
  void dispose() {
    _h.dispose();
    super.dispose();
  }

  Comparable<Object>? _key(TrackerRow r, int col, DateTime today) {
    final Object? v = switch (col) {
      1 => r.name.toLowerCase(),
      2 => _statusRank(r.status),
      3 => r.putUp,
      4 => r.sold,
      5 => r.uptime(today),
      6 => r.bought,
      7 => r.price,
      8 => r.price == null ? null : r.profit,
      9 => r.platform.toLowerCase(),
      10 => r.margin,
      _ => null,
    };
    if (v is String && v.isEmpty) return null;
    return v as Comparable<Object>?;
  }

  void _sortBy(int col) {
    setState(() {
      if (sortCol != col) {
        sortCol = col;
        asc = true;
      } else if (asc) {
        asc = false;
      } else {
        sortCol = null; // third click: back to the sheet's own order
        asc = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final today = s.today;
    final all = widget.rows ?? s.allReselling;
    final counts = <String, int>{};
    for (final r in all) {
      counts[r.status] = (counts[r.status] ?? 0) + 1;
    }
    final statuses = counts.keys.toList()..sort((a, b) => _statusRank(a).compareTo(_statusRank(b)));
    final q = query.trim().toLowerCase();
    final rows = all
        .where((r) => (status == null || r.status == status) && (q.isEmpty || r.name.toLowerCase().contains(q)))
        .toList();
    final col = sortCol;
    if (col != null) {
      rows.sort((a, b) {
        final x = _key(a, col, today), y = _key(b, col, today);
        if (x == null && y == null) return a.sheetRow.compareTo(b.sheetRow);
        if (x == null) return 1; // blanks always last
        if (y == null) return -1;
        final c = x.compareTo(y);
        return c != 0 ? (asc ? c : -c) : a.sheetRow.compareTo(b.sheetRow);
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (widget.leading != null) ...[widget.leading!, const SizedBox(width: 10)],
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _chip('All', all.length, null),
                    for (final st in statuses) _chip(st, counts[st]!, st),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 220,
              height: 32,
              child: TextField(
                cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                onChanged: (v) => setState(() => query = v),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Find an item',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 18, color: Palette.muted),
                  contentPadding: EdgeInsets.zero,
                  filled: true,
                  fillColor: Palette.panel,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Palette.line)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Palette.line)),
                ),
              ),
            ),
            if (widget.trailing != null) ...[const SizedBox(width: 6), widget.trailing!],
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Palette.panel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Palette.line),
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth.isInfinite ? _minWidth : box.maxWidth.clamp(_minWidth, double.infinity);
                return Scrollbar(
                  controller: _h,
                  child: SingleChildScrollView(
                    controller: _h,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: width,
                      child: Column(
                        children: [
                          _header(),
                          Expanded(
                            child: rows.isEmpty
                                ? const Center(
                                    child: Text('No rows match.', style: TextStyle(color: Palette.muted)),
                                  )
                                : ListView.builder(
                                    itemCount: rows.length,
                                    itemExtent: _rowHeight,
                                    itemBuilder: (_, i) => _row(rows[i], i, today),
                                  ),
                          ),
                          _totals(rows),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _chip(String label, int n, String? value) {
    final on = status == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        avatar: value == null ? null
            : Container(width: 8, height: 8,
                decoration: BoxDecoration(color: statusColor(value), shape: BoxShape.circle)),
        label: Text('$label  $n'),
        selected: on,
        showCheckmark: false,
        onSelected: (_) => setState(() => status = value),
      ),
    );
  }

  /// Lays out one line of cells using the shared column widths.
  Widget _line(List<Widget> cells, {Color? color, double height = _rowHeight, Border? border}) {
    return Container(
      height: height,
      decoration: BoxDecoration(color: color, border: border),
      child: Row(
        children: [
          for (var i = 0; i < _cols.length; i++)
            _cols[i].width == null
                ? Expanded(child: _cellBox(i, cells[i]))
                : SizedBox(width: _cols[i].width, child: _cellBox(i, cells[i])),
        ],
      ),
    );
  }

  Widget _cellBox(int i, Widget child) => Container(
        height: double.infinity,
        alignment: _cols[i].center
            ? Alignment.center
            : _cols[i].right ? Alignment.centerRight : Alignment.centerLeft,
        padding: _cols[i].center ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: i == _cols.length - 1 ? null : const Border(right: BorderSide(color: Palette.line)),
        ),
        child: child,
      );

  Widget _header() {
    return _line(
      height: 32,
      color: Palette.panelHi,
      border: const Border(bottom: BorderSide(color: Palette.line)),
      [
        for (var i = 0; i < _cols.length; i++)
          _cols[i].sortable
              ? MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _sortBy(i),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: _headText(_cols[i].label, sortCol == i)),
                        if (sortCol == i)
                          Icon(asc ? Icons.arrow_drop_up : Icons.arrow_drop_down, size: 18, color: Palette.text),
                      ],
                    ),
                  ),
                )
              : _headText(_cols[i].label, false),
      ],
    );
  }

  Widget _headText(String t, bool on) => WordText(t,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
          fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: on ? Palette.text : Palette.muted));

  static const _num = TextStyle(fontSize: 13, fontFeatures: [ui.FontFeature.tabularFigures()]);

  Widget _row(TrackerRow r, int i, DateTime today) {
    final up = r.uptime(today);
    final isSold = r.price != null;
    final profit = r.profit ?? 0;

    void save(TrackerRow updated) => widget.state.updateResellingEntry(updated);
    final picCell = _AppPic(row: r, state: widget.state);
    return _line(
      color: i.isOdd ? Palette.panelHi.withValues(alpha: 0.45) : null,
      border: const Border(bottom: BorderSide(color: Palette.line)),
      [
        picCell,
        Row(children: [
          Expanded(child: _InlineText(value: r.name, style: const TextStyle(fontSize: 13),
              onSave: (v) => save(r.copyWith(name: v)))),
          if (r.relisted.isNotEmpty) _RelistedBadge(r.relisted),
        ]),
        _InlineStatus(status: r.status,
            onSave: (v) {
              final prev = r.status.toLowerCase();
              final next = v.toLowerCase();
              save(r.copyWith(
                status: v,
                // Auto-set date posted when first going live.
                putUp: next == 'put up' && r.putUp == null ? DateTime.now() : r.putUp,
                // Auto-set sold date when first selling (Put Up → something sold).
                sold: prev == 'put up' && _platformStatuses.contains(next) && next != 'put up'
                    ? (r.sold ?? DateTime.now()) : r.sold,
              ));
            }),
        _InlineDate(value: r.putUp, hint: 'Today',
            onSave: (d) => save(r.copyWith(putUp: d))),
        _InlineDate(value: r.sold, hint: '—',
            onSave: (d) => save(r.copyWith(sold: d))),
        Text(up == null ? '' : '$up', style: _num),
        _InlineNum(value: r.bought, prefix: '£',
            onSave: (v) => save(r.copyWith(bought: v))),
        _InlineNum(value: r.price, prefix: '£',
            onSave: (v) {
              final p = (v != null && r.bought != null) ? v - r.bought! : null;
              save(r.copyWith(price: v, profit: p));
            }),
        Text(
          isSold ? money(profit) : '',
          style: _num.copyWith(fontWeight: FontWeight.w600,
              color: profit < 0 ? Palette.warn : Palette.bright),
        ),
        _platformStatuses.contains(r.status.toLowerCase())
            ? _InlinePlatform(value: r.platform, onSave: (v) => save(r.copyWith(platform: v)))
            : const SizedBox.shrink(),
        Text(r.margin == null ? '' : '${(r.margin! * 100).round()}%', style: _num),
      ],
    );
  }

  Widget _totals(List<TrackerRow> rows) {
    final bought = rows.fold(0.0, (a, r) => a + (r.bought ?? 0));
    final sold = rows.fold(0.0, (a, r) => a + (r.price ?? 0));
    final profit = rows.where((r) => r.price != null).fold(0.0, (a, r) => a + (r.profit ?? 0));
    const bold = TextStyle(fontSize: 13, fontWeight: FontWeight.w700);
    // Totals stay on one line; a long one shrinks a little rather than wrap.
    Widget one(String t, TextStyle st) => FittedBox(
        fit: BoxFit.scaleDown, child: Text(t, style: st, maxLines: 1, softWrap: false));
    return _line(
      height: 36,
      color: Palette.panelHi,
      border: const Border(top: BorderSide(color: Palette.line)),
      [
        const SizedBox.shrink(),
        Text('${rows.length} item${rows.length == 1 ? '' : 's'}', style: bold),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
        one(money(bought), bold),
        one(money(sold), bold),
        one(money(profit), bold.copyWith(color: profit < 0 ? Palette.warn : Palette.bright)),
        const SizedBox.shrink(),
        one(sold > 0 ? '${(profit / sold * 100).round()}%' : '', bold),
      ],
    );
  }
}

/// One colour per status, so the stages tell apart at a glance.
Color statusColor(String status) => switch (status.toLowerCase()) {
      'saving'      => const Color(0xFF6E767E), // grey
      'bought'      => const Color(0xFFA594C9), // lavender
      'drafted'     => const Color(0xFF8C98A4), // slate
      'put up'      => const Color(0xFF6FA8DC), // blue
      'need 2 ship' => const Color(0xFFE0A458), // amber: action needed
      'shipped'     => const Color(0xFF58B9B0), // teal
      'delivered'   => const Color(0xFF7DBF7F), // green
      _             => Palette.muted,
    };

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);

  final String status;

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    final urgent = status.toLowerCase() == 'need 2 ship';
    final fg = urgent ? Palette.bg : c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: urgent ? c : c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: urgent ? 1 : 0.5)),
      ),
      child: Text(status, style: TextStyle(fontSize: 12, color: fg, fontWeight: FontWeight.w500)),
    );
  }
}

// ── inline cell editors ───────────────────────────────────────────────────────

const _statuses = ['Saving', 'Bought', 'Drafted', 'Put Up', 'Need 2 Ship', 'Shipped', 'Delivered'];

// Platform only relevant once sold (platform = where it sold, not where it's listed).
const _platformStatuses = {'need 2 ship', 'shipped', 'delivered'};

/// Tappable text that becomes a TextField on click; saves on Enter or blur.
class _InlineText extends StatefulWidget {
  const _InlineText({required this.value, required this.onSave, this.style});
  final String value;
  final TextStyle? style;
  final void Function(String) onSave;
  @override State<_InlineText> createState() => _InlineTextState();
}
class _InlineTextState extends State<_InlineText> {
  bool _editing = false;
  late final _ctrl = TextEditingController(text: widget.value);
  @override void didUpdateWidget(_InlineText old) {
    super.didUpdateWidget(old);
    if (!_editing && old.value != widget.value) _ctrl.text = widget.value;
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }
  void _commit() { setState(() => _editing = false); widget.onSave(_ctrl.text.trim()); }
  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return TextField(
        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
        controller: _ctrl, autofocus: true,
        style: widget.style ?? const TextStyle(fontSize: 13),
        decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 4)),
        onSubmitted: (_) => _commit(),
        onTapOutside: (_) => _commit(),
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: GestureDetector(
        onTap: () => setState(() => _editing = true),
        child: WordText(_ctrl.text.isEmpty ? '—' : _ctrl.text,
            maxLines: 2, overflow: TextOverflow.ellipsis,
            style: (widget.style ?? const TextStyle(fontSize: 13))
                .copyWith(color: _ctrl.text.isEmpty ? Palette.muted : null)),
      ),
    );
  }
}

/// Tappable number cell; saves as double on Enter/blur.
class _InlineNum extends StatefulWidget {
  const _InlineNum({required this.value, required this.onSave, this.prefix = ''});
  final double? value;
  final String prefix;
  final void Function(double?) onSave;
  @override State<_InlineNum> createState() => _InlineNumState();
}
class _InlineNumState extends State<_InlineNum> {
  bool _editing = false;
  late final _ctrl = TextEditingController(text: widget.value?.toStringAsFixed(2) ?? '');
  @override void didUpdateWidget(_InlineNum old) {
    super.didUpdateWidget(old);
    if (!_editing && old.value != widget.value) _ctrl.text = widget.value?.toStringAsFixed(2) ?? '';
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }
  void _commit() {
    setState(() => _editing = false);
    widget.onSave(double.tryParse(_ctrl.text.trim()));
  }
  @override
  Widget build(BuildContext context) {
    const num = TextStyle(fontSize: 13, fontFeatures: [ui.FontFeature.tabularFigures()]);
    if (_editing) {
      return TextField(
        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
        controller: _ctrl, autofocus: true,
        style: num,
        decoration: InputDecoration(isDense: true, prefixText: widget.prefix,
            contentPadding: const EdgeInsets.symmetric(vertical: 4)),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onSubmitted: (_) => _commit(),
        onTapOutside: (_) => _commit(),
      );
    }
    final display = widget.value == null ? '' : '${widget.prefix}${widget.value!.toStringAsFixed(2)}';
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: GestureDetector(
        onTap: () => setState(() => _editing = true),
        child: Text(display.isEmpty ? '—' : display,
            style: num.copyWith(color: display.isEmpty ? Palette.muted : null)),
      ),
    );
  }
}

/// Clickable status pill that cycles through statuses on tap.
class _InlineStatus extends StatelessWidget {
  const _InlineStatus({required this.status, required this.onSave});
  final String status;
  final void Function(String) onSave;
  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Change status',
      offset: const Offset(0, 28),
      child: MouseRegion(cursor: SystemMouseCursors.click, child: _StatusPill(status)),
      onSelected: onSave,
      itemBuilder: (_) => [
        for (final s in _statuses)
          PopupMenuItem(value: s, child: Text(s, style: TextStyle(
            fontWeight: s == status ? FontWeight.bold : FontWeight.normal,
            color: s == status ? Palette.accent : null,
          ))),
      ],
    );
  }
}

/// Tappable date cell; opens date picker on click.
class _InlineDate extends StatelessWidget {
  const _InlineDate({required this.value, required this.onSave, this.hint = ''});
  final DateTime? value;
  final String hint;
  final void Function(DateTime?) onSave;
  @override
  Widget build(BuildContext context) {
    const num = TextStyle(fontSize: 13, fontFeatures: [ui.FontFeature.tabularFigures()]);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () async {
          final d = await showDatePicker(
            context: context,
            initialDate: value ?? DateTime.now(),
            firstDate: DateTime(2020),
            lastDate: DateTime.now().add(const Duration(days: 1)),
          );
          if (d != null) onSave(d);
        },
        child: Text(
          value == null ? hint : _date(value),
          style: num.copyWith(color: value == null ? Palette.muted : null),
        ),
      ),
    );
  }
}

/// Platform dropdown: Vinted / Depop / Other (free-text).
class _InlinePlatform extends StatefulWidget {
  const _InlinePlatform({required this.value, required this.onSave});
  final String value;
  final void Function(String) onSave;
  @override State<_InlinePlatform> createState() => _InlinePlatformState();
}
class _InlinePlatformState extends State<_InlinePlatform> {
  static const _options = ['', 'Vinted', 'Depop', 'Other'];
  bool _editingOther = false;
  late final _ctrl = TextEditingController();

  String get _selected {
    if (widget.value.isEmpty) return '';
    if (_options.contains(widget.value)) return widget.value;
    return 'Other';
  }

  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  void _commitOther() {
    setState(() => _editingOther = false);
    widget.onSave(_ctrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    if (_editingOther) {
      return TextField(
        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
        controller: _ctrl, autofocus: true,
        style: const TextStyle(fontSize: 13),
        decoration: const InputDecoration(isDense: true, hintText: 'Platform name',
            contentPadding: EdgeInsets.symmetric(vertical: 4)),
        onSubmitted: (_) => _commitOther(),
        onTapOutside: (_) => _commitOther(),
      );
    }

    final display = _selected.isEmpty ? '—' : widget.value;
    return PopupMenuButton<String>(
      tooltip: 'Set platform',
      offset: const Offset(0, 28),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Text(display, style: TextStyle(fontSize: 13,
            color: _selected.isEmpty ? Palette.muted : null)),
      ),
      onSelected: (v) {
        if (v == 'Other') {
          _ctrl.text = _selected == 'Other' ? widget.value : '';
          setState(() => _editingOther = true);
        } else {
          widget.onSave(v);
        }
      },
      itemBuilder: (_) => [
        for (final opt in _options.where((o) => o.isNotEmpty))
          PopupMenuItem(value: opt, child: Text(opt, style: TextStyle(
            fontWeight: opt == _selected ? FontWeight.bold : FontWeight.normal,
            color: opt == _selected ? Palette.accent : null,
          ))),
      ],
    );
  }
}

/// Picture cell for app-managed rows: shows the image if one is set,
/// otherwise a placeholder; tap to pick a new image via system file dialog.
class _AppPic extends StatelessWidget {
  const _AppPic({required this.row, required this.state});
  final TrackerRow row;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final path = state.picturePathFor(row);
    final hasImage = path != null;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => state.pickPictureForEntry(row),
        child: Tooltip(
          // Hover shows the picture large; click changes it.
          message: hasImage ? null : 'Click to add a picture',
          richMessage: hasImage
              ? WidgetSpan(child: Image.file(File(path), width: 220, height: 220, fit: BoxFit.contain))
              : null,
          padding: hasImage ? const EdgeInsets.all(6) : null,
          decoration: hasImage
              ? BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16)],
                )
              : null,
          waitDuration: const Duration(milliseconds: 250),
          child: hasImage
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: ColoredBox(
                    color: Colors.white,
                    child: Image.file(
                      File(path),
                      width: 40, height: 40, fit: BoxFit.contain,
                      cacheWidth: 96,
                    ),
                  ),
                )
              : Container(
                  width: 40, height: 40,
                  decoration: BoxDecoration(
                    color: Palette.empty,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Palette.line),
                  ),
                  child: const Icon(Icons.add_photo_alternate_outlined, size: 18, color: Palette.muted),
                ),
        ),
      ),
    );
  }
}

/// On a row that has been relisted: the latest discount, with when in a tooltip.
class _RelistedBadge extends StatelessWidget {
  const _RelistedBadge(this.relisted);
  final Map<int, String> relisted;

  @override
  Widget build(BuildContext context) {
    final stages = relisted.keys.toList()..sort();
    final last = stages.last;
    String day(String k) {
      final d = parseYmd(k);
      const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return '${d.day} ${m[d.month - 1]}';
    }
    return Tooltip(
      message: [for (final st in stages) 'Relisted ${relistStages[st]}% off on ${day(relisted[st]!)}'].join('\n'),
      child: Container(
        margin: const EdgeInsets.only(left: 6, right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Palette.warn.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.autorenew, size: 11, color: Palette.warn),
          const SizedBox(width: 3),
          Text('${relistStages[last]}%', style: const TextStyle(fontSize: 10, color: Palette.warn)),
        ]),
      ),
    );
  }
}
