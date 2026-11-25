import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/calendar.dart';
import '../core/finance.dart';
import '../core/models.dart';
import 'liyals_page.dart';
import 'theme.dart';

class FinancesPage extends StatefulWidget {
  const FinancesPage({super.key, required this.state});
  final AppState state;

  @override
  State<FinancesPage> createState() => _FinancesPageState();
}

class _FinancesPageState extends State<FinancesPage> {
  int _tab = 0; // 0 = Finance, 1 = Reselling spreadsheet, 2 = Reselling stats
  DateTime _month = _firstOfMonth(DateTime.now());

  static DateTime _firstOfMonth(DateTime d) =>
      DateTime(d.year, d.month, 1);

  void _prevMonth() => setState(() => _month = DateTime(_month.year, _month.month - 1));
  void _nextMonth() => setState(() => _month = DateTime(_month.year, _month.month + 1));

  static const _months = [
    'January','February','March','April','May','June',
    'July','August','September','October','November','December',
  ];

  String get _monthLabel => '${_months[_month.month - 1]} ${_month.year}';

  // Shifts this month: calendar events whose title contains "shift" (case-insensitive)
  List<CalendarEvent> _shifts(AppState s) {
    final start = _month;
    final end   = DateTime(_month.year, _month.month + 1);
    return s.allEvents
        .where((e) =>
            e.title.toLowerCase().contains('shift') &&
            e.start.isAfter(start.subtract(const Duration(seconds: 1))) &&
            e.start.isBefore(end) &&
            !e.allDay &&
            e.end != null)
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
  }

  double _shiftHours(CalendarEvent e) {
    if (e.end == null) return 0;
    return e.end!.difference(e.start).inMinutes / 60.0;
  }

  List<Paycheck> _monthPaychecks(AppState s) {
    final prefix = '${_month.year}-${_month.month.toString().padLeft(2, '0')}';
    return s.paychecks.where((p) => p.date.startsWith(prefix)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  // Liyals profit on items sold this month: Excel tracker plus rows logged in the app
  double _liyalsProfit(AppState s) {
    return s.allReselling
        .where((r) =>
            r.isSold &&
            r.sold != null &&
            r.sold!.year == _month.year &&
            r.sold!.month == _month.month)
        .fold(0.0, (sum, r) => sum + (r.profit ?? 0.0));
  }

  String _fmtGbp(double v) =>
      '£${v.toStringAsFixed(2)}';

  String _fmtHours(double h) {
    final hrs  = h.floor();
    final mins = ((h - hrs) * 60).round();
    return mins == 0 ? '${hrs}h' : '${hrs}h ${mins}m';
  }

  static String _fmtDate(String d) {
    // yyyy-mm-dd -> D Mon
    try {
      final dt = DateTime.parse(d);
      const mo = ['Jan','Feb','Mar','Apr','May','Jun',
                  'Jul','Aug','Sep','Oct','Nov','Dec'];
      return '${dt.day} ${mo[dt.month - 1]}';
    } catch (_) {
      return d;
    }
  }

  static String _fmtTime(DateTime d) {
    final local = d.toLocal();
    final h = local.hour.toString().padLeft(2,'0');
    final m = local.minute.toString().padLeft(2,'0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tab switcher
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
          child: Row(children: [
            _TabChip(label: 'Finance',   selected: _tab == 0, onTap: () => setState(() => _tab = 0)),
            const SizedBox(width: 8),
            _TabChip(label: 'Spreadsheet', selected: _tab == 1, onTap: () {
              setState(() => _tab = 1);
              widget.state.refreshLiyals();
            }),
            const SizedBox(width: 8),
            _TabChip(label: 'Stats', selected: _tab == 2, onTap: () {
              setState(() => _tab = 2);
              widget.state.refreshLiyals();
            }),
          ]),
        ),
        const Divider(height: 13, color: Palette.line),
        Expanded(child: switch (_tab) {
          1 => LiyalsPage(state: widget.state),
          2 => ListenableBuilder(
              listenable: widget.state,
              builder: (_, __) => ResellingStats(state: widget.state)),
          _ => _financeBody(),
        }),
      ],
    );
  }

  Widget _financeBody() {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final s      = widget.state;
        final shifts = _shifts(s);
        final rate   = s.settings.cexHourlyRate;
        final totalH = shifts.fold(0.0, (sum, e) => sum + _shiftHours(e));
        final cexEst = rate > 0 ? totalH * rate : null;
        final mpays  = _monthPaychecks(s);
        final liyals = _liyalsProfit(s);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 40),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // month navigator
            Row(children: [
              _NavBtn(icon: Icons.chevron_left, onTap: _prevMonth),
              const SizedBox(width: 6),
              Text(_monthLabel,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              _NavBtn(icon: Icons.chevron_right, onTap: _nextMonth),
              const Spacer(),
              // hourly rate setting
              _RateField(rate: rate, onSave: (r) => s.setCexHourlyRate(r)),
            ]),
            const SizedBox(height: 24),
            // main content — two columns
            LayoutBuilder(builder: (ctx, box) {
              final wide = !box.maxWidth.isInfinite && box.maxWidth > 700;
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _ShiftsPanel(
                      shifts: shifts, rate: rate,
                      totalH: totalH, cexEst: cexEst,
                      fmtGbp: _fmtGbp, fmtHours: _fmtHours,
                      fmtDate: _fmtDate, fmtTime: _fmtTime,
                    )),
                    const SizedBox(width: 20),
                    Expanded(child: _PaychecksPanel(
                      paychecks: mpays, state: s, fmtGbp: _fmtGbp,
                    )),
                  ],
                );
              }
              return Column(children: [
                _ShiftsPanel(
                  shifts: shifts, rate: rate,
                  totalH: totalH, cexEst: cexEst,
                  fmtGbp: _fmtGbp, fmtHours: _fmtHours,
                  fmtDate: _fmtDate, fmtTime: _fmtTime,
                ),
                const SizedBox(height: 20),
                _PaychecksPanel(paychecks: mpays, state: s, fmtGbp: _fmtGbp),
              ]);
            }),
            const SizedBox(height: 24),
            // summary
            _SummaryPanel(
              cexEst: cexEst,
              paychecksTotal: mpays.fold(0.0, (s, p) => s + p.amount),
              liyals: liyals,
              fmtGbp: _fmtGbp,
              state: s,
              onViewReselling: () => setState(() { _tab = 1; s.refreshLiyals(); }),
            ),
          ]),
        );
      },
    );
  }
}

// ── tab chip ─────────────────────────────────────────────────────────────────

class _TabChip extends StatelessWidget {
  const _TabChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? Palette.accent.withValues(alpha: 0.15) : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? Palette.accent : Palette.line),
      ),
      child: Text(label, style: TextStyle(
        fontSize: 13, fontWeight: FontWeight.w600,
        color: selected ? Palette.accent : Palette.muted,
      )),
    ),
  );
}

// ── rate field ────────────────────────────────────────────────────────────────

class _RateField extends StatefulWidget {
  const _RateField({required this.rate, required this.onSave});
  final double rate;
  final ValueChanged<double> onSave;

  @override
  State<_RateField> createState() => _RateFieldState();
}

class _RateFieldState extends State<_RateField> {
  bool _editing = false;
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
        text: widget.rate > 0 ? widget.rate.toStringAsFixed(2) : '');
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  void _save() {
    final v = double.tryParse(_ctrl.text.replaceAll('£', '').trim()) ?? 0;
    if (v > 0) widget.onSave(v);
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        const Text('£ ', style: TextStyle(color: Palette.muted, fontSize: 13)),
        SizedBox(
          width: 70,
          child: TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              hintText: '0.00',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _save(),
          ),
        ),
        const SizedBox(width: 4),
        const Text('/hr', style: TextStyle(color: Palette.muted, fontSize: 12)),
        const SizedBox(width: 6),
        TextButton(onPressed: _save, child: const Text('Save', style: TextStyle(fontSize: 12))),
      ]);
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => setState(() => _editing = true),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: Palette.line),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            widget.rate > 0 ? '£${widget.rate.toStringAsFixed(2)}/hr' : 'Set hourly rate',
            style: TextStyle(
              fontSize: 12,
              color: widget.rate > 0 ? Palette.text : Palette.muted,
            ),
          ),
        ),
      ),
    );
  }
}

// ── shifts panel ──────────────────────────────────────────────────────────────

class _ShiftsPanel extends StatelessWidget {
  const _ShiftsPanel({
    required this.shifts,
    required this.rate,
    required this.totalH,
    required this.cexEst,
    required this.fmtGbp,
    required this.fmtHours,
    required this.fmtDate,
    required this.fmtTime,
  });

  final List<CalendarEvent> shifts;
  final double rate;
  final double totalH;
  final double? cexEst;
  final String Function(double) fmtGbp;
  final String Function(double) fmtHours;
  final String Function(String) fmtDate;
  final String Function(DateTime) fmtTime;

  @override
  Widget build(BuildContext context) {
    return GlowPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const SectionTitle('CeX shifts'),
          const Spacer(),
          if (totalH > 0)
            Text(fmtHours(totalH),
                style: const TextStyle(fontSize: 12, color: Palette.muted)),
        ]),
        const SizedBox(height: 10),
        if (shifts.isEmpty)
          const Text('No shifts this month.\nAdd shifts to your calendar with "Shift" in the title.',
              style: TextStyle(fontSize: 12, color: Palette.muted))
        else
          Table(
            columnWidths: const {
              0: FlexColumnWidth(2.2),
              1: FlexColumnWidth(1.5),
              2: FlexColumnWidth(1),
              3: FlexColumnWidth(1.3),
            },
            children: [
              TableRow(children: [
                for (final h in ['Date', 'Time', 'Hours', 'Pay'])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(h, style: const TextStyle(fontSize: 11, color: Palette.muted)),
                  ),
              ]),
              for (final e in shifts) ...[
                TableRow(children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(fmtDate(ymd(e.start)), style: const TextStyle(fontSize: 13)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text('${fmtTime(e.start)}–${fmtTime(e.end!)}',
                        style: const TextStyle(fontSize: 12, color: Palette.muted)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(fmtHours(_shiftHours(e)), style: const TextStyle(fontSize: 13)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      rate > 0 ? fmtGbp(_shiftHours(e) * rate) : '—',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ]),
              ],
            ],
          ),
        if (shifts.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Divider(height: 1, color: Palette.line),
          const SizedBox(height: 8),
          Row(children: [
            const Text('Total', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const Spacer(),
            Text(
              cexEst != null ? '${fmtHours(totalH)} · ${fmtGbp(cexEst!)} est.' : fmtHours(totalH),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Palette.accent),
            ),
          ]),
        ],
      ]),
    );
  }

  double _shiftHours(CalendarEvent e) {
    if (e.end == null) return 0;
    return e.end!.difference(e.start).inMinutes / 60.0;
  }
}

// ── paychecks panel ───────────────────────────────────────────────────────────

class _PaychecksPanel extends StatelessWidget {
  const _PaychecksPanel({
    required this.paychecks,
    required this.state,
    required this.fmtGbp,
  });

  final List<Paycheck> paychecks;
  final AppState state;
  final String Function(double) fmtGbp;

  @override
  Widget build(BuildContext context) {
    return GlowPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const SectionTitle('Paychecks'),
          const Spacer(),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _showAdd(context),
              child: const Icon(Icons.add, size: 18, color: Palette.muted),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        if (paychecks.isEmpty)
          const Text('No paychecks logged this month.',
              style: TextStyle(fontSize: 12, color: Palette.muted))
        else
          for (final p in paychecks)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(fmtGbp(p.amount),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    if (p.notes.isNotEmpty)
                      Text(p.notes, style: const TextStyle(fontSize: 11, color: Palette.muted)),
                  ]),
                ),
                Text(_fmtDate(p.date),
                    style: const TextStyle(fontSize: 12, color: Palette.muted)),
                const SizedBox(width: 8),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => state.deletePaycheck(p.id),
                    child: const Icon(Icons.close, size: 14, color: Palette.muted),
                  ),
                ),
              ]),
            ),
      ]),
    );
  }

  static String _fmtDate(String d) {
    try {
      final dt = DateTime.parse(d);
      const mo = ['Jan','Feb','Mar','Apr','May','Jun',
                  'Jul','Aug','Sep','Oct','Nov','Dec'];
      return '${dt.day} ${mo[dt.month - 1]}';
    } catch (_) { return d; }
  }

  Future<void> _showAdd(BuildContext context) async {
    final result = await showDialog<Paycheck>(
      context: context,
      builder: (_) => _AddPaycheckDialog(state: state),
    );
    if (result != null) state.addPaycheck(result);
  }
}

// ── add paycheck dialog ───────────────────────────────────────────────────────

class _AddPaycheckDialog extends StatefulWidget {
  const _AddPaycheckDialog({required this.state});
  final AppState state;
  @override
  State<_AddPaycheckDialog> createState() => _AddPaycheckDialogState();
}

class _AddPaycheckDialogState extends State<_AddPaycheckDialog> {
  final _amount = TextEditingController();
  final _notes  = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() { _amount.dispose(); _notes.dispose(); super.dispose(); }

  void _submit() {
    final v = double.tryParse(_amount.text.replaceAll('£', '').trim());
    if (v == null || v <= 0) return;
    Navigator.pop(context, Paycheck(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      date: ymd(_date),
      amount: v,
      notes: _notes.text.trim(),
    ));
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: Theme.of(ctx).colorScheme.copyWith(primary: Palette.accent),
        ),
        child: child!,
      ),
    );
    if (d != null) setState(() => _date = d);
  }

  @override
  Widget build(BuildContext context) {
    const mo = ['Jan','Feb','Mar','Apr','May','Jun',
                'Jul','Aug','Sep','Oct','Nov','Dec'];
    return AlertDialog(
      backgroundColor: Palette.panelHi,
      title: const Text('Add paycheck'),
      content: SizedBox(
        width: 320,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
            decoration: const InputDecoration(
              labelText: 'Amount (£)',
              prefixText: '£ ',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: Text('${_date.day} ${mo[_date.month - 1]} ${_date.year}',
                  style: const TextStyle(fontSize: 13)),
            ),
            TextButton(onPressed: _pickDate, child: const Text('Change date')),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _notes,
            decoration: const InputDecoration(
              labelText: 'Notes (optional)',
              border: OutlineInputBorder(),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(backgroundColor: Palette.accent),
          child: const Text('Add'),
        ),
      ],
    );
  }
}

// ── summary panel ─────────────────────────────────────────────────────────────

class _SummaryPanel extends StatelessWidget {
  const _SummaryPanel({
    required this.cexEst,
    required this.paychecksTotal,
    required this.liyals,
    required this.fmtGbp,
    required this.state,
    required this.onViewReselling,
  });

  final double? cexEst;
  final double paychecksTotal;
  final double liyals;
  final String Function(double) fmtGbp;
  final AppState state;
  final VoidCallback onViewReselling;

  @override
  Widget build(BuildContext context) {
    final hasAny = (cexEst != null && cexEst! > 0) || paychecksTotal > 0 || liyals > 0;
    // Always show if no data yet — we still want the Add listing button
    final received = paychecksTotal + liyals;
    final showCexPending = cexEst != null && cexEst! > 0 && paychecksTotal == 0;

    return GlowPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: SectionTitle('Monthly summary')),
          TextButton.icon(
            onPressed: () => showAddListingDialog(context, state),
            icon: const Icon(Icons.add, size: 14),
            label: const Text('Add listing', style: TextStyle(fontSize: 12)),
            style: TextButton.styleFrom(
              foregroundColor: Palette.accent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 28),
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            onPressed: onViewReselling,
            style: TextButton.styleFrom(
              foregroundColor: Palette.muted,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 28),
            ),
            child: const Text('View all', style: TextStyle(fontSize: 12)),
          ),
        ]),
        const SizedBox(height: 12),
        if (!hasAny)
          const Text('No income logged this month.',
              style: TextStyle(fontSize: 13, color: Palette.muted))
        else ...[
          if (paychecksTotal > 0)
            _SumRow('Paychecks logged', fmtGbp(paychecksTotal)),
          if (liyals > 0)
            _SumRow('Liyals profit', fmtGbp(liyals)),
          if (received > 0) ...[
            const SizedBox(height: 6),
            const Divider(height: 1, color: Palette.line),
            const SizedBox(height: 6),
            _SumRow('Total received', fmtGbp(received), bold: true),
          ],
          if (showCexPending) ...[
            const SizedBox(height: 10),
            _SumRow(
              'CeX shifts pending',
              fmtGbp(cexEst!),
              muted: true,
              suffix: 'est.',
            ),
          ],
        ],
      ]),
    );
  }
}

class _SumRow extends StatelessWidget {
  const _SumRow(this.label, this.value, {this.bold = false, this.muted = false, this.suffix});
  final String label;
  final String value;
  final bool bold;
  final bool muted;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final labelColor = (bold || !muted) ? (bold ? Palette.text : Palette.muted) : Palette.muted;
    final valueColor = bold ? Palette.accent : (muted ? Palette.muted : Palette.text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Expanded(child: Text(label, style: TextStyle(
          fontSize: 13,
          color: labelColor,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ))),
        Text(value, style: TextStyle(
          fontSize: bold ? 15 : 13,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
          color: valueColor,
        )),
        if (suffix != null) ...[
          const SizedBox(width: 4),
          Text(suffix!, style: const TextStyle(fontSize: 11, color: Palette.muted)),
        ],
      ]),
    );
  }
}

// ── small nav arrow ───────────────────────────────────────────────────────────

class _NavBtn extends StatelessWidget {
  const _NavBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Icon(icon, size: 20, color: Palette.muted),
      ),
    ),
  );
}
