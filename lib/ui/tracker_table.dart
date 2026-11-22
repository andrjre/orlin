import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/tracker.dart';
import 'theme.dart';

String money(double v) => '£${v.toStringAsFixed(2)}';

String _date(DateTime? d) => d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

const _statusOrder = ['bought', 'drafted', 'put up', 'need 2 ship', 'shipped', 'delivered', 'saving'];

int _statusRank(String s) {
  final i = _statusOrder.indexOf(s.toLowerCase());
  return i < 0 ? _statusOrder.length : i;
}

// ------------------------------------------------------------------ picture thumbnails

/// Small cached copies of the tracker's in-cell pictures. The originals are
/// 1-4MB each inside the .xlsm, so each one is read and shrunk once, then
/// kept as a ~20KB file under data/cache/tracker.
class TrackerPics {
  TrackerPics(this.trackerPath, this.cacheDir);

  final String trackerPath;
  final String cacheDir;
  final _pending = <String, Future<File?>>{};
  Future<void> _queue = Future.value();

  static final _byPath = <String, TrackerPics>{};

  static TrackerPics of(AppState s) => _byPath.putIfAbsent(
      s.liyals.tracker.path, () => TrackerPics(s.liyals.tracker.path, '${s.store.root}/data/cache/tracker'));

  Future<File?> thumb(PictureRef ref) => _pending.putIfAbsent(ref.cacheKey, () => _make(ref));

  Future<File?> _make(PictureRef ref) async {
    final out = File('$cacheDir/${ref.cacheKey}.png');
    if (await out.exists()) return out;
    // One at a time: decoding a dozen 4MB PNGs at once would stall the UI.
    final before = _queue;
    final done = Completer<void>();
    _queue = done.future;
    await before;
    try {
      final bytes = await readTrackerPicture(trackerPath, ref);
      if (bytes == null) throw const FormatException('picture not readable');
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 240);
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      if (png == null) throw const FormatException('could not encode thumbnail');
      await out.parent.create(recursive: true);
      final tmp = File('${out.path}.tmp');
      await tmp.writeAsBytes(png.buffer.asUint8List(), flush: true);
      await tmp.rename(out.path);
      return out;
    } catch (_) {
      // e.g. Excel was mid-save: forget the failure so the next rebuild retries.
      unawaited(Future<void>.delayed(const Duration(seconds: 5), () => _pending.remove(ref.cacheKey)));
      return null;
    } finally {
      done.complete();
    }
  }
}

class _Pic extends StatelessWidget {
  const _Pic({required this.pics, required this.ref});

  final TrackerPics pics;
  final PictureRef? ref;

  @override
  Widget build(BuildContext context) {
    const blank = SizedBox(width: 42, height: 42);
    final r = ref;
    if (r == null) return blank;
    return FutureBuilder<File?>(
      future: pics.thumb(r),
      builder: (context, snap) {
        final f = snap.data;
        if (f == null) {
          return Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: Palette.empty, borderRadius: BorderRadius.circular(6)),
          );
        }
        final image = FileImage(f);
        return Tooltip(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16)],
          ),
          waitDuration: const Duration(milliseconds: 250),
          richMessage: WidgetSpan(child: Image(image: image, width: 220, height: 220, fit: BoxFit.contain)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: ColoredBox(
              color: Colors.white,
              child: Image(image: ResizeImage(image, width: 96), width: 42, height: 42, fit: BoxFit.contain),
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------ the table

class _Col {
  const _Col(this.label, {this.width, this.right = false, this.sortable = true});

  final String label;

  /// Fixed width, or null for the one column that takes the leftover space.
  final double? width;
  final bool right;
  final bool sortable;
}

const _cols = [
  _Col('PICTURE', width: 70, sortable: false),
  _Col('ITEM NAME'),
  _Col('STATUS', width: 122),
  _Col('DATE PUT UP', width: 112),
  _Col('DATE SOLD', width: 104),
  _Col('UPTIME', width: 80, right: true),
  _Col('BOUGHT', width: 86, right: true),
  _Col('SOLD', width: 86, right: true),
  _Col('PROFIT', width: 90, right: true),
  _Col('PLATFORM', width: 98),
  _Col('MARGIN', width: 84, right: true),
];

const _minWidth = 1120.0;
const _rowHeight = 54.0;

/// liyals Tracker.xlsm as a table: same columns, same order as the sheet.
/// Read-only: edits still happen in Excel and show up here within seconds of a save.
class TrackerTable extends StatefulWidget {
  const TrackerTable({super.key, required this.state, this.rows, this.onTapEntry});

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
    final pics = TrackerPics.of(s);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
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
              height: 38,
              child: TextField(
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
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: () => s.openPath(s.liyals.tracker.path),
              icon: const Icon(Icons.open_in_new, size: 15),
              label: const Text('Edit in Excel'),
            ),
          ],
        ),
        const SizedBox(height: 12),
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
                                    itemBuilder: (_, i) => _row(rows[i], i, today, pics),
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
        alignment: _cols[i].right ? Alignment.centerRight : Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: i == _cols.length - 1 ? null : const Border(right: BorderSide(color: Palette.line)),
        ),
        child: child,
      );

  Widget _header() {
    return _line(
      height: 40,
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

  Widget _headText(String t, bool on) => Text(t,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
          fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: on ? Palette.text : Palette.muted));

  static const _num = TextStyle(fontSize: 13, fontFeatures: [ui.FontFeature.tabularFigures()]);

  Widget _row(TrackerRow r, int i, DateTime today, TrackerPics pics) {
    final up = r.uptime(today);
    final isSold = r.price != null;
    final profit = r.profit ?? 0;

    void save(TrackerRow updated) => widget.state.updateResellingEntry(updated);
    final picCell = r.isAppEntry
        ? _AppPic(row: r, state: widget.state)
        : _Pic(pics: pics, ref: r.picture);
    return _line(
      color: i.isOdd ? Palette.panelHi.withValues(alpha: 0.45) : null,
      border: const Border(bottom: BorderSide(color: Palette.line)),
      [
        picCell,
        _InlineText(value: r.name, style: const TextStyle(fontSize: 13),
            onSave: (v) => save(r.copyWith(name: v))),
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
    return _line(
      height: 44,
      color: Palette.panelHi,
      border: const Border(top: BorderSide(color: Palette.line)),
      [
        const SizedBox.shrink(),
        Text('${rows.length} item${rows.length == 1 ? '' : 's'}', style: bold),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
        Text(money(bought), style: bold),
        Text(money(sold), style: bold),
        Text(money(profit), style: bold.copyWith(color: profit < 0 ? Palette.warn : Palette.bright)),
        const SizedBox.shrink(),
        Text(sold > 0 ? '${(profit / sold * 100).round()}%' : '', style: bold),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);

  final String status;

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color? fill) = switch (status.toLowerCase()) {
      'bought'      => (Palette.muted, null),
      'drafted'     => (Palette.muted, Palette.panelHi),
      'put up'      => (Palette.bright, null),
      'need 2 ship' => (Palette.bg, Palette.warn),
      'shipped'     => (Palette.accent, Palette.accent.withValues(alpha: 0.12)),
      'delivered'   => (Palette.bright, Palette.bright.withValues(alpha: 0.1)),
      'saving'      => (Palette.muted, Palette.panelHi),
      _             => (Palette.muted, null),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: fill != null && fg == Palette.bg ? Palette.warn : fg.withValues(alpha: 0.45)),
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
        child: Text(_ctrl.text.isEmpty ? '—' : _ctrl.text,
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
    final path = row.picturePath;
    final hasImage = path != null && File(path).existsSync();

    // When promoted from Excel (sheetRow=0 but picture ref still set), fall back
    // to the Excel in-cell thumbnail until a local picture is chosen.
    if (!hasImage && row.picture != null) {
      return GestureDetector(
        onTap: () => state.pickPictureForEntry(row),
        child: Tooltip(
          message: 'Tap to replace with local picture',
          waitDuration: const Duration(milliseconds: 400),
          child: _Pic(pics: TrackerPics.of(state), ref: row.picture),
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => state.pickPictureForEntry(row),
        child: Tooltip(
          message: hasImage ? 'Tap to change picture' : 'Tap to add picture',
          waitDuration: const Duration(milliseconds: 400),
          child: hasImage
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: ColoredBox(
                    color: Colors.white,
                    child: Image.file(
                      File(path),
                      width: 42, height: 42, fit: BoxFit.contain,
                      cacheWidth: 96,
                    ),
                  ),
                )
              : Container(
                  width: 42, height: 42,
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
