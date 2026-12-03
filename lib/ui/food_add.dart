import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/calories.dart';
import 'theme.dart';

/// Add food to a meal, in the spirit of Nutracheck: your usual foods for that
/// meal are there the moment it opens (tick several, add them in one go), and
/// typing searches your own foods and a bundled UK food list instantly, with
/// branded products from Open Food Facts filling in underneath.
Future<void> showFoodAdd(BuildContext context, AppState state, {required String date, required String meal}) =>
    showDialog<void>(
      context: context,
      builder: (_) => FoodAddDialog(state: state, date: date, meal: meal),
    );

const _meals = [('breakfast', 'Breakfast'), ('lunch', 'Lunch'), ('dinner', 'Dinner'), ('snack', 'Snacks')];

/// Something that can be logged: kcal and macros per one [unit], a usual [qty].
class _Item {
  _Item({
    required this.name,
    required this.kcal,
    required this.unit,
    required this.qty,
    this.p,
    this.c,
    this.f,
    this.image,
    this.product,
    this.servingGrams,
    this.servingName,
    this.count = 0,
  });

  final String name;
  final double kcal;
  final String unit;
  final double qty;
  final double? p, c, f;
  final String? image;
  final OffProduct? product; // product still to fetch nutrition for
  final double? servingGrams;
  final String? servingName;
  final int count; // times logged (your foods)

  String get key => '${name.toLowerCase()}|$unit';

  static _Item fromEntry(FoodEntry e, {int count = 0}) => _Item(
      name: e.name, kcal: e.kcal, unit: e.unit, qty: e.quantity, p: e.protein, c: e.carbs, f: e.fat, count: count);

  static _Item fromProduct(OffProduct x) {
    if (x.perServing) {
      return _Item(name: x.name, kcal: x.kcalPer100g, unit: 'serving', qty: 1,
          p: x.protein, c: x.carbs, f: x.fat, image: x.imageUrl);
    }
    return _Item(
      name: x.name,
      kcal: x.kcalPer100g / 100,
      unit: 'g',
      qty: x.servingGrams ?? 100,
      p: x.protein == null ? null : x.protein! / 100,
      c: x.carbs == null ? null : x.carbs! / 100,
      f: x.fat == null ? null : x.fat! / 100,
      image: x.imageUrl,
      product: x.needsDetails ? x : null,
      servingGrams: x.servingGrams,
      servingName: x.servingName,
    );
  }
}

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
String _portionLabel(String unit, double qty) => switch (unit) {
      'g' || 'ml' => '${_fmt(qty)}$unit',
      'serving' => qty == 1 ? '1 serving' : '${_fmt(qty)} servings',
      _ => '${_fmt(qty)} $unit',
    };

/// The bundled UK food list (CoFID 2021, per 100 g), loaded once.
List<_Item>? _ukFoods;
Future<List<_Item>> _loadUk() async {
  if (_ukFoods != null) return _ukFoods!;
  final raw = jsonDecode(await rootBundle.loadString('assets/foods_uk.json')) as List;
  _ukFoods = [
    for (final r in raw)
      _Item(
        name: r[0] as String,
        kcal: (r[1] as num) / 100,
        p: (r[2] as num) / 100,
        c: (r[3] as num) / 100,
        f: (r[4] as num) / 100,
        unit: 'g',
        qty: 100,
      ),
  ];
  return _ukFoods!;
}

/// All query words must start a word in the name. Higher is better, 0 = no match.
int _score(String name, List<String> words, String q) {
  final n = name.toLowerCase();
  final tokens = n.split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();
  if (!words.every((w) => tokens.any((t) => t.startsWith(w)))) return 0;
  var s = 10;
  if (n.startsWith(q)) s += 20;
  if (tokens.isNotEmpty && tokens.first.startsWith(words.first)) s += 10;
  s -= (tokens.length / 2).floor(); // shorter, plainer names first
  return s.clamp(1, 1000);
}

class FoodAddDialog extends StatefulWidget {
  const FoodAddDialog({super.key, required this.state, required this.date, required this.meal});
  final AppState state;
  final String date;
  final String meal;

  @override
  State<FoodAddDialog> createState() => _FoodAddDialogState();
}

class _FoodAddDialogState extends State<FoodAddDialog> {
  late String _meal = widget.meal;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _qty = TextEditingController();
  final Set<String> _ticked = {};
  List<_Item> _uk = [];
  List<_Item> _products = [];
  bool _loadingProducts = false;
  Timer? _debounce;
  int _searchSeq = 0;
  _Item? _picked; // portion step
  bool _fetching = false;
  String? _added; // last added, shown briefly
  bool _barcode = false;
  final _barcodeCtrl = TextEditingController();
  String? _problem;

  @override
  void initState() {
    super.initState();
    _loadUk().then((v) {
      if (mounted) setState(() => _uk = v);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _qty.dispose();
    _barcodeCtrl.dispose();
    super.dispose();
  }

  // ── your foods ──────────────────────────────────────────────────────────

  /// Every food you've logged, newest version of each, with how often.
  /// [meal] counts only that meal (the Fast Track list).
  List<_Item> _yours({String? meal}) {
    final latest = <String, FoodEntry>{};
    final count = <String, int>{};
    for (final e in widget.state.foodLog) {
      if (meal != null && e.meal != meal) continue;
      final k = '${e.name.toLowerCase()}|${e.unit}';
      count[k] = (count[k] ?? 0) + 1;
      final cur = latest[k];
      if (cur == null || e.date.compareTo(cur.date) >= 0) latest[k] = e;
    }
    final out = [for (final e in latest.entries) _Item.fromEntry(e.value, count: count[e.key]!)];
    out.sort((a, b) => b.count.compareTo(a.count));
    return out;
  }

  List<_Item> get _favourites => [for (final f in widget.state.favouriteFoods) _Item.fromEntry(f)];

  // ── search ──────────────────────────────────────────────────────────────

  void _onType(String v) {
    setState(() {});
    _debounce?.cancel();
    final q = v.trim();
    if (q.length < 3) {
      setState(() => _products = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _searchProducts(q));
  }

  Future<void> _searchProducts(String q) async {
    final seq = ++_searchSeq;
    setState(() => _loadingProducts = true);
    List<OffProduct> found = [];
    try {
      found = await searchFood(q);
    } catch (_) {}
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _loadingProducts = false;
      _products = [for (final p in found.where((p) => !p.isLocal).take(25)) _Item.fromProduct(p)];
    });
  }

  ({List<_Item> yours, List<_Item> uk, List<_Item> products}) _results() {
    final q = _search.text.trim().toLowerCase();
    final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    List<_Item> rank(Iterable<_Item> xs, int max) {
      final scored = [
        for (final x in xs)
          if (_score(x.name, words, q) case final s when s > 0) (x, s),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      return [for (final s in scored.take(max)) s.$1];
    }

    final yours = rank([..._yours(), ..._favourites, for (final c in widget.state.customFoods) _Item.fromProduct(c)], 8);
    final seen = {for (final y in yours) y.name.toLowerCase()};
    final common = [for (final c in searchLocal(q)) _Item.fromProduct(c)];
    final uk = rank([...common, ..._uk], 12).where((x) => seen.add(x.name.toLowerCase())).toList();
    final products = _products.where((x) => seen.add(x.name.toLowerCase())).toList();
    return (yours: yours, uk: uk, products: products);
  }

  // ── logging ─────────────────────────────────────────────────────────────

  FoodEntry _entry(_Item x, double qty, int i) => FoodEntry(
        id: '${DateTime.now().millisecondsSinceEpoch}_$i',
        date: widget.date,
        name: x.name,
        kcal: x.kcal,
        quantity: qty,
        unit: x.unit,
        meal: _meal,
        protein: x.p,
        carbs: x.c,
        fat: x.f,
      );

  Future<void> _addTicked(List<_Item> pool) async {
    final items = pool.where((x) => _ticked.contains(x.key)).toList();
    if (items.isEmpty) return;
    await widget.state.addFoodEntries([for (var i = 0; i < items.length; i++) _entry(items[i], items[i].qty, i)]);
    setState(() {
      _added = items.length == 1 ? items.first.name : '${items.length} foods';
      _ticked.clear();
    });
  }

  Future<void> _pick(_Item x) async {
    var item = x;
    if (x.product != null) {
      setState(() => _fetching = true);
      final full = await productDetails(x.product!);
      if (!mounted) return;
      setState(() => _fetching = false);
      if (full == null) {
        setState(() => _problem = 'No nutrition for ${x.name}.');
        return;
      }
      item = _Item.fromProduct(full);
    }
    _qty.text = _fmt(item.qty);
    setState(() {
      _picked = item;
      _problem = null;
    });
  }

  Future<void> _addPicked() async {
    final x = _picked!;
    final q = double.tryParse(_qty.text.replaceAll(',', '.'));
    if (q == null || q <= 0) return;
    await widget.state.addFoodEntries([_entry(x, q, 0)]);
    setState(() {
      _added = x.name;
      _picked = null;
      _search.clear();
      _products = [];
    });
    _searchFocus.requestFocus();
  }

  Future<void> _lookupBarcode() async {
    final code = _barcodeCtrl.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _fetching = true;
      _problem = null;
    });
    final r = await lookupBarcode(code);
    if (!mounted) return;
    setState(() => _fetching = false);
    if (r.product == null) {
      setState(() => _problem = r.problem ?? 'Not found.');
      return;
    }
    setState(() => _barcode = false);
    await _pick(_Item.fromProduct(r.product!));
  }

  // ── UI ──────────────────────────────────────────────────────────────────

  double get _mealKcal => widget.state.foodLog
      .where((e) => e.date == widget.date && e.meal == _meal)
      .fold(0.0, (s, e) => s + e.total);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        // Fixed height so the window doesn't jump between list and portion steps.
        constraints: const BoxConstraints(maxWidth: 620, minHeight: 640, maxHeight: 640),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (_picked != null) {
                setState(() => _picked = null);
              } else {
                Navigator.pop(context);
              }
            },
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _header(),
            const Divider(height: 1, color: Palette.line),
            Expanded(child: Align(alignment: Alignment.topCenter, child: _picked != null ? _portion() : _list())),
            if (_added != null || _problem != null) _footerNote(),
          ]),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 18, 14, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          for (final (k, label) in _meals)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: PageTab(label: label, selected: _meal == k, onTap: () => setState(() {
                _meal = k;
                _ticked.clear();
              })),
            ),
          const Spacer(),
          Text('${_mealKcal.round()} kcal', style: const TextStyle(fontSize: 13, color: Palette.muted)),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Done',
            icon: const Icon(Icons.close, size: 18),
            color: Palette.muted,
            onPressed: () => Navigator.pop(context),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: _barcode
                ? TextField(
                    controller: _barcodeCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.qr_code_scanner, size: 18), hintText: 'Barcode'),
                    onSubmitted: (_) => _lookupBarcode(),
                  )
                : TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    autofocus: true,
                    onChanged: _onType,
                    onSubmitted: (_) {
                      final r = _results();
                      final first = [...r.yours, ...r.uk, ...r.products].firstOrNull;
                      if (first != null) _pick(first);
                    },
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search, size: 18),
                      hintText: 'Search foods',
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 16),
                              onPressed: () => setState(() {
                                _search.clear();
                                _products = [];
                              }),
                            ),
                    ),
                  ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: _barcode ? 'Search' : 'Barcode',
            icon: Icon(_barcode ? Icons.search : Icons.qr_code_scanner, size: 20),
            color: Palette.muted,
            onPressed: () => setState(() {
              _barcode = !_barcode;
              _problem = null;
            }),
          ),
        ]),
      ]),
    );
  }

  Widget _list() {
    if (_fetching) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    final typing = _search.text.trim().isNotEmpty && !_barcode;
    if (!typing) {
      final frequent = _yours(meal: _meal).take(20).toList();
      final favs = _favourites.where((f) => !frequent.any((x) => x.key == f.key)).toList();
      final pool = [...frequent, ...favs];
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 10), shrinkWrap: true, children: [
            if (frequent.isNotEmpty) ...[
              _label('USUAL FOR ${_meals.firstWhere((m) => m.$1 == _meal).$2.toUpperCase()}'),
              for (final x in frequent) _row(x, tick: true),
            ],
            if (favs.isNotEmpty) ...[
              const SizedBox(height: 10),
              _label('FAVOURITES'),
              for (final x in favs) _row(x, tick: true),
            ],
          ]),
        ),
        if (_ticked.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 16),
            child: Row(children: [
              TextButton(onPressed: () => setState(_ticked.clear), child: const Text('Clear')),
              const Spacer(),
              FilledButton(
                onPressed: () => _addTicked(pool),
                child: Text('Add ${_ticked.length}  ·  '
                    '${pool.where((x) => _ticked.contains(x.key)).fold(0.0, (s, x) => s + x.kcal * x.qty).round()} kcal'),
              ),
            ]),
          ),
      ]);
    }
    final r = _results();
    return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 14), shrinkWrap: true, children: [
      if (r.yours.isNotEmpty) ...[_label('YOUR FOODS'), for (final x in r.yours) _row(x)],
      if (r.uk.isNotEmpty) ...[const SizedBox(height: 10), _label('UK FOODS'), for (final x in r.uk) _row(x)],
      const SizedBox(height: 10),
      Row(children: [
        _label('PRODUCTS'),
        if (_loadingProducts)
          const Padding(
            padding: EdgeInsets.only(left: 8, bottom: 6),
            child: SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5)),
          ),
      ]),
      for (final x in r.products) _row(x),
    ]);
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
        child: Text(t, style: Txt.label),
      );

  Widget _row(_Item x, {bool tick = false}) {
    final on = _ticked.contains(x.key);
    return HoverBuilder(
      builder: (context, hover) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _pick(x),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: on ? Palette.accent.withValues(alpha: 0.08) : hover ? Palette.panel : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            if (tick)
              InkWell(
                onTap: () => setState(() => on ? _ticked.remove(x.key) : _ticked.add(x.key)),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Icon(on ? Icons.check_circle : Icons.radio_button_unchecked,
                      size: 20, color: on ? Palette.accent : Palette.muted),
                ),
              )
            else if (x.image != null)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(x.image!, width: 34, height: 34, fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox(width: 34, height: 34)),
                ),
              ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 2),
                Text(
                  x.product != null ? 'per 100g' : _portionLabel(x.unit, x.qty),
                  style: const TextStyle(fontSize: 11, color: Palette.muted),
                ),
              ]),
            ),
            Text(
              x.product != null ? '${(x.kcal * 100).round()} kcal' : '${(x.kcal * x.qty).round()} kcal',
              style: const TextStyle(fontSize: 13, color: Palette.muted),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _portion() {
    final x = _picked!;
    final q = double.tryParse(_qty.text.replaceAll(',', '.')) ?? 0;
    String m(double? v) => v == null ? '–' : '${_fmt(v * q)}g';
    final chips = <(String, double)>[
      if (x.unit == 'g' && x.servingGrams != null)
        ('1 ${x.servingName ?? 'serving'} (${_fmt(x.servingGrams!)}g)', x.servingGrams!),
      if (x.unit == 'g') ...[('50g', 50), ('100g', 100), ('150g', 150), ('200g', 200)],
      if (x.unit != 'g' && x.unit != 'ml') ...[('½', 0.5), ('1', 1), ('2', 2)],
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (x.image != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(x.image!, width: 56, height: 56, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(width: 56, height: 56)),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(child: Text(x.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 18),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          SizedBox(
            width: 120,
            child: TextField(
              controller: _qty,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _addPicked(),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              decoration: InputDecoration(suffixText: x.unit == 'serving' ? 'servings' : x.unit),
            ),
          ),
          const Spacer(),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${(x.kcal * q).round()}',
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, height: 1)),
            const Text('kcal', style: TextStyle(fontSize: 12, color: Palette.muted)),
          ]),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (label, v) in chips)
            ChoiceChip(
              label: Text(label, style: const TextStyle(fontSize: 12)),
              selected: q == v,
              showCheckmark: false,
              onSelected: (_) => setState(() => _qty.text = _fmt(v)),
            ),
        ]),
        const SizedBox(height: 14),
        Text('P ${m(x.p)}   C ${m(x.c)}   F ${m(x.f)}', style: const TextStyle(fontSize: 12, color: Palette.muted)),
        const SizedBox(height: 20),
        Row(children: [
          TextButton(onPressed: () => setState(() => _picked = null), child: const Text('Back')),
          const Spacer(),
          FilledButton(
            onPressed: q > 0 ? _addPicked : null,
            child: Text('Add to ${_meals.firstWhere((m) => m.$1 == _meal).$2}'),
          ),
        ]),
      ]),
    );
  }

  Widget _footerNote() => Container(
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.line))),
        child: Text(
          _problem ?? 'Added $_added',
          style: TextStyle(fontSize: 12, color: _problem != null ? Palette.warn : Palette.accent),
        ),
      );
}
