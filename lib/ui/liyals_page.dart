import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/finance.dart';
import '../core/listing.dart';
import '../core/models.dart';
import '../core/liyals_files.dart';
import '../core/tracker.dart';
import 'theme.dart';
import 'tracker_table.dart';

String _money(double v) => money(v);

class LiyalsPage extends StatefulWidget {
  const LiyalsPage({super.key, required this.state});
  final AppState state;
  @override State<LiyalsPage> createState() => _LiyalsPageState();
}

class _LiyalsPageState extends State<LiyalsPage> {
  bool _showSaving = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final allRows = s.allReselling;
    final toShip = allRows.where((r) => r.toShip).toList();
    final rows = _showSaving
        ? allRows.where((r) => r.isSaving).toList()
        : allRows.where((r) => !r.isSaving).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.liyalsError != null) _Banner(text: s.liyalsError!, warn: true),
          if (toShip.isNotEmpty)
            _Banner(
                text: 'To ship: ${toShip.map((r) => r.name).join(', ')}',
                warn: true,
                icon: Icons.local_shipping_outlined),
          if (s.liyalsNotice != null)
            _Banner(text: s.liyalsNotice!, onClose: s.dismissLiyalsNotice, icon: Icons.drive_file_move_outline),
          const SizedBox(height: 4),
          Expanded(child: TrackerTable(
            state: s,
            rows: rows,
            onTapEntry: (r) => _showEditEntryDialog(context, s, r),
            leading: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: false, label: Text('Tracker')),
                ButtonSegment(value: true, label: Text('Saving')),
              ],
              selected: {_showSaving},
              onSelectionChanged: (v) => setState(() => _showSaving = v.first),
            ),
            trailing: _SheetActions(state: s),
          )),
        ],
      ),
    );
  }

}

/// Add item and refresh, shown at the end of the spreadsheet toolbar.
class _SheetActions extends StatelessWidget {
  const _SheetActions({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      FilledButton.icon(
        onPressed: () => showAddListingDialog(context, s),
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        icon: const Icon(Icons.add, size: 16),
        label: const Text('Add item'),
      ),
      IconButton(
        tooltip: 'Refresh photo folders',
        onPressed: s.refreshLiyals,
        icon: const Icon(Icons.refresh, color: Palette.muted),
      ),
    ]);
  }
}

const _statuses = ['Saving', 'Bought', 'Drafted', 'Put Up', 'Need 2 Ship', 'Shipped', 'Delivered'];

Future<void> _showEditEntryDialog(BuildContext context, AppState state, TrackerRow row) async {
  final nameCtrl = TextEditingController(text: row.name);
  final boughtCtrl = TextEditingController(text: row.bought?.toStringAsFixed(2) ?? '');
  final priceCtrl = TextEditingController(text: row.price?.toStringAsFixed(2) ?? '');
  final platformCtrl = TextEditingController(text: row.platform);
  var status = row.status;
  var soldDate = row.sold ?? DateTime.now();

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: WordText(row.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Item name', isDense: true)),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _statuses.contains(status) ? status : _statuses.first,
              decoration: const InputDecoration(labelText: 'Status', isDense: true),
              items: [for (final s in _statuses) DropdownMenuItem(value: s, child: Text(s))],
              onChanged: (v) { if (v != null) setS(() => status = v); },
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: boughtCtrl,
                decoration: const InputDecoration(labelText: 'Bought (£)', isDense: true, prefixText: '£'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              )),
              const SizedBox(width: 12),
              Expanded(child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: priceCtrl,
                decoration: const InputDecoration(labelText: 'Sold price (£)', isDense: true, prefixText: '£'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              )),
            ]),
            const SizedBox(height: 10),
            TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: platformCtrl, decoration: const InputDecoration(labelText: 'Platform', isDense: true)),
            if (status != 'Put Up') ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx, initialDate: soldDate,
                    firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)),
                  );
                  if (d != null) setS(() => soldDate = d);
                },
                icon: const Icon(Icons.calendar_today, size: 14),
                label: Text('Sold date: ${soldDate.day}/${soldDate.month}/${soldDate.year}'),
              ),
            ],
          ]),
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () {
              state.deleteResellingEntry(row.id);
              Navigator.pop(ctx);
            },
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: Palette.muted))),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final bought = double.tryParse(boughtCtrl.text.trim());
                final price = double.tryParse(priceCtrl.text.trim());
                final profit = (price != null && bought != null) ? price - bought : null;
                final isSold = status != 'Put Up';
                state.updateResellingEntry(row.copyWith(
                  name: name,
                  status: status,
                  bought: bought,
                  price: price,
                  profit: profit,
                  platform: platformCtrl.text.trim(),
                  sold: isSold ? soldDate : null,
                ));
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ]),
        ],
      ),
    ),
  );
  disposeAfterClose([nameCtrl, boughtCtrl, priceCtrl, platformCtrl]);
}

Future<void> showAddListingDialog(BuildContext context, AppState state) async {
  final nameCtrl = TextEditingController();
  final boughtCtrl = TextEditingController();
  final platformCtrl = TextEditingController();

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Add item'),
      content: SizedBox(
        width: 320,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
            controller: nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Item name', isDense: true),
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 12),
          TextField(
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
            controller: boughtCtrl,
            decoration: const InputDecoration(labelText: 'Bought price (£)', isDense: true, prefixText: '£'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          ),
          const SizedBox(height: 12),
          TextField(
            cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
            controller: platformCtrl,
            decoration: const InputDecoration(labelText: 'Platform', isDense: true),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: Palette.muted))),
        OutlinedButton(
          onPressed: () {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) return;
            final bought = double.tryParse(boughtCtrl.text.trim());
            final platform = platformCtrl.text.trim();
            state.addResellingEntry(TrackerRow.app(name: name, bought: bought, platform: platform));
            Navigator.pop(ctx);
          },
          child: const Text('Add'),
        ),
      ],
    ),
  );
  disposeAfterClose([nameCtrl, boughtCtrl, platformCtrl]);
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, this.warn = false, this.onClose, this.icon});

  final String text;
  final bool warn;
  final VoidCallback? onClose;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = warn ? Palette.warn : Palette.accent;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      decoration: BoxDecoration(
        color: Color.lerp(Palette.panel, c, 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon ?? Icons.info_outline, size: 16, color: c),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          if (onClose != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 16, color: Palette.muted),
              onPressed: onClose,
            )
          else
            const SizedBox(height: 32),
        ],
      ),
    );
  }
}

void _toast(BuildContext context, String text, {String? undoLabel, VoidCallback? onUndo}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 6),
        action: onUndo == null ? null : SnackBarAction(label: undoLabel ?? 'Undo', onPressed: onUndo),
      ),
    );
}

/// Moves an item and offers an undo.
Future<void> _move(BuildContext context, AppState s, LiyalsItem i, Stage to, String done) async {
  final ok = await s.moveItem(i.name, i.stage, to);
  if (!context.mounted) return;
  if (!ok) {
    _toast(context, 'Could not move ${i.name}: a folder with that name is already there.');
    return;
  }
  _toast(context, '${i.name}: $done', onUndo: () => s.moveItem(i.name, to, i.stage));
}

// ------------------------------------------------------------------ sales page

/// Every reselling number in one place: this month, all time, by month and
/// by platform. Shown as the Stats tab next to the spreadsheet.
class ResellingStats extends StatelessWidget {
  const ResellingStats({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final rows = state.allReselling;
    final sold = rows.where((r) => r.isSold && r.sold != null).toList();
    // Same definitions as the tracker's own summary cells.
    final net = sold.where((r) => r.status.toLowerCase() == 'delivered').fold(0.0, (a, r) => a + (r.profit ?? 0));
    final pending = sold.where((r) => r.status.toLowerCase() != 'delivered').fold(0.0, (a, r) => a + (r.profit ?? 0));
    final dts = sold.map((r) => r.daysToSell).whereType<int>().toList()..sort();
    final stock = rows.where((r) => r.isLive).fold(0.0, (a, r) => a + (r.bought ?? 0));

    final byMonth = <DateTime, List<TrackerRow>>{};
    final byPlatform = <String, List<TrackerRow>>{};
    for (final r in sold) {
      (byMonth[DateTime.utc(r.sold!.year, r.sold!.month, 1)] ??= []).add(r);
      (byPlatform[r.platform.isEmpty ? '(none)' : r.platform] ??= []).add(r);
    }
    final monthKeys = byMonth.keys.toList()..sort((a, b) => b.compareTo(a));
    final platforms = byPlatform.keys.toList()..sort();

    // This month (saving items excluded from profit, as in the tracker).
    final today = state.today;
    final active = rows.where((r) => !r.isSaving).toList();
    final activeSold = active.where((r) => r.isSold && r.sold != null).toList();
    final month = activeSold.where((r) => r.sold!.year == today.year && r.sold!.month == today.month).toList();
    final monthProfit = month.fold(0.0, (a, r) => a + (r.profit ?? 0));
    final revenue = activeSold.fold(0.0, (a, r) => a + (r.price ?? 0));
    final profit = activeSold.fold(0.0, (a, r) => a + (r.profit ?? 0));
    final savingCost = rows.where((r) => r.isSaving).fold(0.0, (a, r) => a + (r.bought ?? 0));
    final live = rows.where((r) => r.isLive).length;
    final toShip = rows.where((r) => r.toShip).toList();

    return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            children: [
              if (toShip.isNotEmpty) ...[
                _Banner(
                    text: 'To ship: ${toShip.map((r) => r.name).join(', ')}',
                    warn: true,
                    icon: Icons.local_shipping_outlined),
                const SizedBox(height: 14),
              ],
              const SectionTitle('This month'),
              GlowPanel(
                child: Wrap(
                  spacing: 44,
                  runSpacing: 16,
                  children: [
                    Stat('$live', 'LIVE'),
                    Stat('${month.length}', 'SOLD THIS MONTH'),
                    Stat(_money(monthProfit), 'PROFIT THIS MONTH', color: Palette.bright),
                    if (savingCost > 0) Stat(_money(savingCost), 'IN SAVING', color: Palette.muted),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const SectionTitle('By week'),
              _WeekTable(state: state),
              const SizedBox(height: 24),
              const SectionTitle('All time'),
              GlowPanel(
                child: Wrap(
                  spacing: 44,
                  runSpacing: 16,
                  children: [
                    Stat('${sold.length}', 'ITEMS SOLD'),
                    Stat(_money(net), 'NET PROFIT', color: Palette.bright),
                    Stat(_money(pending), 'PENDING PROFIT'),
                    if (dts.isNotEmpty) Stat('${dts[dts.length ~/ 2]}d', 'MEDIAN DAYS TO SELL'),
                    Stat(_money(stock), 'TIED UP IN LIVE STOCK'),
                    Stat(revenue > 0 ? '${(profit / revenue * 100).round()}%' : '-', 'MARGIN'),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const SectionTitle('By month'),
              _SummaryTable(
                first: 'MONTH',
                rows: [for (final m in monthKeys) ('${m.month.toString().padLeft(2, '0')}/${m.year}', byMonth[m]!)],
                total: sold,
              ),
              const SizedBox(height: 24),
              const SectionTitle('By platform'),
              _SummaryTable(
                first: 'PLATFORM',
                rows: [for (final p in platforms) (p, byPlatform[p]!)],
                total: sold,
              ),
            ],
          ),
        ),
    );
  }
}

/// Small spreadsheet-style summary: one line per group, totals at the bottom.
class _SummaryTable extends StatelessWidget {
  const _SummaryTable({required this.first, required this.rows, required this.total});

  final String first;
  final List<(String, List<TrackerRow>)> rows;
  final List<TrackerRow> total;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.line),
      ),
      child: Column(
        children: [
          _line([first, 'SOLD', 'REVENUE', 'PROFIT', 'MARGIN'], head: true),
          for (final (label, items) in rows) _line(_cells(label, items)),
          _line(_cells('Total', total), foot: true),
        ],
      ),
    );
  }

  List<String> _cells(String label, List<TrackerRow> items) {
    final revenue = items.fold(0.0, (a, r) => a + (r.price ?? 0));
    final profit = items.fold(0.0, (a, r) => a + (r.profit ?? 0));
    return [
      label,
      '${items.length}',
      _money(revenue),
      _money(profit),
      revenue > 0 ? '${(profit / revenue * 100).round()}%' : '',
    ];
  }

  Widget _line(List<String> cells, {bool head = false, bool foot = false}) =>
      _tableLine(cells, head: head, foot: foot);
}

/// Spreadsheet-style row, shared by the summary tables. Column [bright] is the
/// one that matters (profit, or the total).
Widget _tableLine(List<String> cells, {bool head = false, bool foot = false, int bright = 3}) {
  final style = head
      ? const TextStyle(fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: Palette.muted)
      : TextStyle(fontSize: 13, fontWeight: foot ? FontWeight.w700 : FontWeight.w400);
  return Container(
    height: head ? 38 : 42,
    decoration: BoxDecoration(
      color: head || foot ? Palette.panelHi : null,
      border: foot ? null : const Border(bottom: BorderSide(color: Palette.line)),
    ),
    child: Row(
      children: [
        for (var i = 0; i < cells.length; i++)
          Expanded(
            flex: i == 0 ? 3 : 2,
            child: Container(
              height: double.infinity,
              alignment: i == 0 ? Alignment.centerLeft : Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: i == cells.length - 1 ? null : const Border(right: BorderSide(color: Palette.line)),
              ),
              child: Text(cells[i],
                  style: (i == bright && !head) ? style.copyWith(color: Palette.bright, fontWeight: FontWeight.w600) : style),
            ),
          ),
      ],
    ),
  );
}

/// Last 12 weeks: liyals sales and CeX pay, this week first (core/finance.dart).
class _WeekTable extends StatelessWidget {
  const _WeekTable({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final weeks = weeklyMoney(
      reselling: [for (final r in state.allReselling) r.toJson()],
      paychecks: [for (final p in state.paychecks) p.toJson()],
      today: ymd(state.today),
    );
    String m(double v) => v == 0 ? '' : _money(v);
    String label(String k) => shortDate(DateTime.parse(k));
    final sold = weeks.fold(0, (a, w) => a + w.sold);
    final withDays = weeks.where((w) => w.avgDaysToSell != null);
    final n = withDays.fold(0, (a, w) => a + w.sold);
    final avg = n == 0 ? null : withDays.fold(0.0, (a, w) => a + w.avgDaysToSell! * w.sold) / n;
    final profit = weeks.fold(0.0, (a, w) => a + w.profit), pay = weeks.fold(0.0, (a, w) => a + w.pay);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.line),
      ),
      child: Column(children: [
        _tableLine(['WEEK OF', 'SOLD', 'DAYS TO SELL', 'PROFIT', 'CEX PAY', 'TOTAL'], head: true, bright: 5),
        for (final w in weeks)
          _tableLine([
            label(w.monday),
            w.sold == 0 ? '' : '${w.sold}',
            w.avgDaysToSell == null ? '' : '${fmtNum(w.avgDaysToSell!)}d',
            m(w.profit),
            m(w.pay),
            m(w.total),
          ], bright: 5),
        _tableLine(['12 weeks', '$sold', avg == null ? '' : '${avg.round()}d', _money(profit), _money(pay), _money(profit + pay)],
            foot: true, bright: 5),
      ]),
    );
  }
}

// ------------------------------------------------------------------ listing page

/// Full-page listing builder for one item in To list.
class ListingPage extends StatelessWidget {
  const ListingPage({super.key, required this.itemName, required this.state});

  final String itemName;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final item = state.liyalsItems.where((i) => i.name == itemName).firstOrNull;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: Palette.bg,
            title: Text(itemName),
            actions: [
              if (item != null) ...[
                IconButton(
                  tooltip: 'Open folder',
                  icon: const Icon(Icons.folder_open, color: Palette.muted),
                  onPressed: () => state.openFolder(item.dir),
                ),
                if (item.stage == Stage.edited)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: FilledButton.icon(
                      onPressed: () async {
                        final nav = Navigator.of(context);
                        await _move(context, state, item, Stage.listed, 'marked as listed');
                        nav.pop();
                      },
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Posted: mark as listed'),
                    ),
                  ),
              ],
            ],
          ),
          body: item == null
              ? const Center(
                  child: Text('This item has moved.', style: TextStyle(color: Palette.muted)),
                )
              : _ListingEditor(key: ValueKey(itemName), item: item, state: state),
        );
      },
    );
  }
}

class _ListingEditor extends StatefulWidget {
  const _ListingEditor({super.key, required this.item, required this.state});

  final LiyalsItem item;
  final AppState state;

  @override
  State<_ListingEditor> createState() => _ListingEditorState();
}

class _ListingEditorState extends State<_ListingEditor> {
  late final Map<String, String> fields = widget.state.draftFor(widget.item.name);
  late final Map<String, TextEditingController> ctl = {
    for (final k in listingFields)
      if (k != 'type' && k != 'gender') k: TextEditingController(text: fields[k] ?? ''),
  };
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    widget.state.saveDraft(widget.item.name, fields);
    for (final c in ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed(String k, String v) {
    setState(() => fields[k] = v);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => widget.state.saveDraft(widget.item.name, fields));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final l = buildListing(fields);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      children: [
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: item.photos.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.file(
                item.photos[i],
                height: 150,
                width: 150,
                fit: BoxFit.cover,
                cacheWidth: 300,
                errorBuilder: (_, __, ___) => const SizedBox(width: 150, child: ColoredBox(color: Palette.empty)),
              ),
            ),
          ),
        ),
        if (item.editedPhotos.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Showing the raw photos: the edited ones are in Affinity.',
              style: TextStyle(fontSize: 12, color: Palette.muted),
            ),
          ),
        const SizedBox(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _form()),
            const SizedBox(width: 24),
            Expanded(child: _preview(l)),
          ],
        ),
      ],
    );
  }

  Widget _form() {
    Widget tf(String k, String label, {bool number = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
        controller: ctl[k],
        decoration: InputDecoration(labelText: label, isDense: true),
        inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
        onChanged: (v) => _changed(k, v),
      ),
    );
    Widget pair(Widget a, Widget b) => Row(
      children: [
        Expanded(child: a),
        const SizedBox(width: 10),
        Expanded(child: b),
      ],
    );

    return GlowPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Details'),
          pair(
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: DropdownButtonFormField<String>(
                key: ValueKey('type:${fields['type']}'),
                initialValue: itemTypes.containsKey(fields['type']) ? fields['type'] : 'other',
                isDense: true,
                decoration: const InputDecoration(labelText: 'Type', isDense: true),
                items: [for (final e in itemTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value.label))],
                onChanged: (v) => _changed('type', v ?? 'other'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: DropdownButtonFormField<String>(
                key: ValueKey('gender:${fields['gender']}'),
                initialValue: fields['gender'] == 'women' ? 'women' : 'men',
                isDense: true,
                decoration: const InputDecoration(labelText: 'Gender', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'men', child: Text('Men')),
                  DropdownMenuItem(value: 'women', child: Text('Women')),
                ],
                onChanged: (v) => _changed('gender', v ?? 'men'),
              ),
            ),
          ),
          pair(tf('brand', 'Brand'), tf('colour', 'Colour')),
          pair(tf('size_tag', 'Size on tag'), tf('fits_like', 'Fits like')),
          pair(tf('condition', 'Condition /10', number: true), tf('flaws', 'Flaws')),
          pair(tf('pit', 'Pit to pit'), tf('length', 'Length')),
          tf('selling_point', 'Selling point'),
          pair(tf('cost', 'Paid £', number: true), tf('price_vinted', 'Vinted price £', number: true)),
          const Text(
            'Brand, type and colour were guessed from the folder name: check them.',
            style: TextStyle(fontSize: 11, color: Palette.muted),
          ),
        ],
      ),
    );
  }

  Widget _preview(Listing l) {
    final profit = (double.tryParse(fields['price_vinted'] ?? '') ?? 0) - (double.tryParse(fields['cost'] ?? '') ?? 0);
    final hasPrices = (fields['price_vinted'] ?? '').isNotEmpty && (fields['cost'] ?? '').isNotEmpty;
    return GlowPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            'Listing',
            trailing: _CopyButton(label: 'Copy all', text: '${l.title}\n\n${l.description}'),
          ),
          Row(
            children: [
              Expanded(
                child: Text(l.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
              _CopyButton(label: 'Title', text: l.title),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Palette.bg, borderRadius: BorderRadius.circular(10)),
            child: SelectableText(l.description, style: const TextStyle(fontSize: 13, height: 1.45)),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: _CopyButton(label: 'Description', text: l.description),
          ),
          const SizedBox(height: 8),
          _kv('Category', l.category + (l.categoryVerified ? '' : '  (check)')),
          _kv('Size', l.size),
          _kv('Condition', l.condition),
          _kv('Parcel', l.parcel),
          _kv('Colour', l.colour),
          if (hasPrices) _kv('Profit at asking', '£${profit.toStringAsFixed(2)}'),
          if (l.missing.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Missing: ${l.missing.join(', ')}', style: const TextStyle(fontSize: 12, color: Palette.warn)),
          ],
          for (final c in l.checks)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(c, style: const TextStyle(fontSize: 12, color: Palette.muted)),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: l.missing.isNotEmpty
                ? null
                : () async {
                    final path = await widget.state.writeListingFile(widget.item, fields);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved $path')));
                    }
                  },
            icon: const Icon(Icons.save_alt, size: 18),
            label: const Text('Save listing.txt'),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(k, style: const TextStyle(fontSize: 12, color: Palette.muted)),
        ),
        Expanded(child: Text(v.isEmpty ? '-' : v, style: const TextStyle(fontSize: 12))),
      ],
    ),
  );
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('$label copied'), duration: const Duration(seconds: 1)));
        }
      },
      icon: const Icon(Icons.copy, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }
}
