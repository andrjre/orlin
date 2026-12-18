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

  /// Everyday portions for a per-gram food: the pack serving first (products),
  /// then the matching rule from assets/portions.json. Empty for foods logged
  /// in their own units.
  late final List<(String, double)> portions = unit != 'g' && unit != 'ml'
      ? const []
      : [
          if (servingGrams != null && servingGrams! > 0) (servingName ?? 'serving', servingGrams!),
          ...portionsFor(name).where((p) => servingGrams == null || p.$2 != servingGrams),
        ];

  /// What a list row shows: "1 medium potato (175g)" when there is a portion.
  (String, double) get shown => portions.isNotEmpty && product == null
      ? ('1 ${portions.first.$1} (${_fmt(portions.first.$2)}$unit)', kcal * portions.first.$2)
      : product != null && servingGrams != null && servingGrams! > 0
          ? ('1 ${servingName ?? 'serving'} (${_fmt(servingGrams!)}$unit)', kcal * servingGrams!)
          : (product != null ? 'per 100g' : _portionLabel(unit, qty), product != null ? kcal * 100 : kcal * qty);

  static _Item fromEntry(FoodEntry e, {int count = 0}) => _Item(
      name: e.name, kcal: e.kcal, unit: e.unit, qty: e.quantity, p: e.protein, c: e.carbs, f: e.fat, count: count);

  static _Item fromProduct(OffProduct x) {
    if (x.perServing) {
      return _Item(name: x.name, kcal: x.kcalPer100g, unit: x.servingName ?? 'serving', qty: 1,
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

/// Typical UK portions (assets/portions.json): [label, words, not-words, [[portion, grams], ...]].
List<(List<String>, List<String>, List<(String, double)>)> _portionRules = [];
Future<void> _loadPortions() async {
  if (_portionRules.isNotEmpty) return;
  final raw = jsonDecode(await rootBundle.loadString('assets/portions.json')) as List;
  _portionRules = [
    for (final r in raw)
      if ((r[1] as List).isNotEmpty)
        (
          [for (final w in r[1] as List) w as String],
          [for (final w in r[2] as List) w as String],
          [for (final p in r[3] as List) ((p as List)[0] as String, ((p)[1] as num).toDouble())],
        ),
  ];
}

/// Portions for a food name: the first rule whose words are all words in the
/// name (plural -s/-es either way) and none of its not-words are.
List<(String, double)> portionsFor(String name) {
  final tokens = name.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();
  bool has(String w) => tokens.any((t) => t == w || t == '${w}s' || t == '${w}es' || w == '${t}s' || w == '${t}es');
  for (final (words, not, ps) in _portionRules) {
    if (words.every(has) && !not.any(has)) return ps;
  }
  return const [];
}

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
/// How well [name] fits the search: 0 = no fit. Names with every word typed score
/// 1000+; names missing one word (a typo, a size or a word the list doesn't use) score
/// below that and are only shown when nothing has every word ([_bestOnly]).
int _score(String name, List<String> words, String q) {
  final n = name.toLowerCase().replaceAll(RegExp(r"['’]"), '');
  final tokens = foodTokens(n);
  final hits = words.where((w) => tokens.any((t) => foodWordMatch(w, t))).length;
  if (hits == 0 || hits < words.length - 1) return 0;
  var s = hits == words.length ? 1010 : 10 + hits;
  if (n.startsWith(q)) s += 20;
  if (tokens.isNotEmpty && tokens.first.startsWith(words.first)) s += 10;
  s -= (tokens.length / 2).floor(); // shorter, plainer names first
  return s.clamp(1, 2000);
}

/// What people type for a place or size, turned into the words the food list uses.
const _aliases = {
  'maccies': 'mcdonalds', 'maccys': 'mcdonalds', 'mcds': 'mcdonalds',
  'macdonalds': 'mcdonalds', 'dominoes': 'dominos', 'spoons': 'wetherspoons',
  'lg': 'large', 'lrg': 'large', 'sml': 'small',
};
String _searchAliases(String q) =>
    q.split(RegExp(r'\s+')).map((w) => _aliases[w] ?? w).join(' ');

/// Keeps only full matches when there are any, else the near misses.
List<T> _bestOnly<T>(List<T> xs, int Function(T) score) =>
    xs.any((x) => score(x) >= 1000) ? xs.where((x) => score(x) >= 1000).toList() : xs;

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
  int _unitIdx = -1; // index into _picked.portions, -1 = grams
  bool _fetching = false;
  String? _added; // last added, shown briefly
  bool _barcode = false;
  final _barcodeCtrl = TextEditingController();
  // Manual entry: a food typed from its label; it joins "Your foods" once logged.
  bool _manual = false;
  String? _manualBarcode; // set when a scanned barcode wasn't found
  final _mName = TextEditingController(), _mKcal = TextEditingController(), _mP = TextEditingController(),
      _mC = TextEditingController(), _mF = TextEditingController(), _mUnit = TextEditingController(text: 'serving'),
      _mQty = TextEditingController(text: '1');
  String? _problem;

  @override
  void initState() {
    super.initState();
    Future.wait([_loadUk(), _loadPortions()]).then((v) {
      if (mounted) setState(() => _uk = v.first as List<_Item>);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _qty.dispose();
    _barcodeCtrl.dispose();
    for (final c in [_mName, _mKcal, _mP, _mC, _mF, _mUnit, _mQty]) {
      c.dispose();
    }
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
    final q = _searchAliases(_search.text.trim().toLowerCase().replaceAll(RegExp(r"['’]"), ''));
    final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    List<_Item> rank(Iterable<_Item> xs, int max) {
      final scored = [
        for (final x in xs)
          if (_score(x.name, words, q) case final s when s > 0) (x, s),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      return [for (final s in _bestOnly(scored, (s) => s.$2).take(max)) s.$1];
    }

    // Foods you've logged come first, most-logged first (any word starting with what
    // you typed counts), so a food you eat often is there after a letter or two.
    final mine = <String, _Item>{};
    for (final x in [..._yours(), ..._favourites, for (final c in widget.state.customFoods) _Item.fromProduct(c)]) {
      mine.putIfAbsent(x.key, () => x);
    }
    final yours = _bestOnly(mine.values.where((x) => _score(x.name, words, q) > 0).toList(),
        (x) => _score(x.name, words, q))
      ..sort((a, b) {
        final c = b.count.compareTo(a.count);
        return c != 0 ? c : _score(b.name, words, q).compareTo(_score(a.name, words, q));
      });
    if (yours.length > 8) yours.removeRange(8, yours.length);
    final seen = {for (final y in yours) y.name.toLowerCase()};
    final common = [for (final c in searchLocal(q)) _Item.fromProduct(c)];
    final uk = rank([...common, ..._uk], 12).where((x) => seen.add(x.name.toLowerCase())).toList();
    // Products naming every word you typed first; otherwise Open Food Facts' order.
    final products = _products.where((x) => seen.add(x.name.toLowerCase())).toList();
    final all = {for (final x in products) if (_score(x.name, words, q) >= 1000) x};
    products.sort((a, b) => (all.contains(a) ? 0 : 1) - (all.contains(b) ? 0 : 1));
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
    final hasPortions = item.portions.isNotEmpty;
    _qty.text = hasPortions ? '1' : _fmt(item.qty);
    setState(() {
      _unitIdx = hasPortions ? 0 : -1;
      _picked = item;
      _problem = null;
    });
  }

  Future<void> _addPicked() async {
    final x = _picked!;
    final q = double.tryParse(_qty.text.replaceAll(',', '.'));
    if (q == null || q <= 0) return;
    await widget.state.addFoodEntries([_entry(_inUnit(x), q, 0)]);
    setState(() {
      _added = x.name;
      _picked = null;
      _search.clear();
      _products = [];
    });
    _searchFocus.requestFocus();
  }

  /// The picked food expressed in the chosen portion (kcal and macros per portion).
  _Item _inUnit(_Item x) {
    if (_unitIdx < 0 || _unitIdx >= x.portions.length) return x;
    final (label, g) = x.portions[_unitIdx];
    return _Item(name: x.name, kcal: x.kcal * g, unit: label, qty: 1,
        p: x.p == null ? null : x.p! * g, c: x.c == null ? null : x.c! * g, f: x.f == null ? null : x.f! * g);
  }

  Future<void> _addManual() async {
    double? n(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));
    final name = _mName.text.trim(), kcal = n(_mKcal), qty = n(_mQty) ?? 1;
    if (name.isEmpty || kcal == null || kcal < 0 || qty <= 0) return;
    final unit = _mUnit.text.trim().isEmpty ? 'serving' : _mUnit.text.trim();
    await widget.state.addFoodEntries([
      _entry(_Item(name: name, kcal: kcal, unit: unit, qty: qty, p: n(_mP), c: n(_mC), f: n(_mF)), qty, 0),
    ]);
    // Typed in after a barcode wasn't found: remember it, so the next scan finds this food.
    final code = _manualBarcode;
    if (code != null) {
      await widget.state.saveCustomFood(OffProduct(
        name: name, kcalPer100g: kcal, perServing: true, servingName: unit,
        protein: n(_mP), carbs: n(_mC), fat: n(_mF), code: code,
      ));
      _manualBarcode = null;
    }
    for (final c in [_mName, _mKcal, _mP, _mC, _mF]) {
      c.clear();
    }
    _mUnit.text = 'serving';
    _mQty.text = '1';
    setState(() {
      _added = name;
      _manual = false;
    });
    _searchFocus.requestFocus();
  }

  Widget _manualForm() {
    InputDecoration d(String l, [String? suffix]) => InputDecoration(labelText: l, suffixText: suffix);
    final num = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    Widget field(TextEditingController c, String l, [String? suffix]) => Expanded(
          child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: c, inputFormatters: num, decoration: d(l, suffix), onSubmitted: (_) => _addManual()),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: _mName, autofocus: true, decoration: d('Name'), onSubmitted: (_) => _addManual()),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: _mUnit, decoration: d('Portion'))),
          const SizedBox(width: 10),
          field(_mKcal, 'Calories', 'kcal'),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          field(_mP, 'Protein', 'g'),
          const SizedBox(width: 10),
          field(_mC, 'Carbs', 'g'),
          const SizedBox(width: 10),
          field(_mF, 'Fat', 'g'),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          SizedBox(width: 120, child: TextField(cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor, controller: _mQty, inputFormatters: num, decoration: d('How many'),
              onSubmitted: (_) => _addManual())),
          const Spacer(),
          TextButton(onPressed: () => setState(() => _manual = false), child: const Text('Back')),
          const SizedBox(width: 8),
          FilledButton(onPressed: _addManual, child: Text('Add to ${_meals.firstWhere((m) => m.$1 == _meal).$2}')),
        ]),
      ]),
    );
  }

  Future<void> _lookupBarcode() async {
    final code = _barcodeCtrl.text.trim();
    if (code.isEmpty) return;
    // Your own foods first: products you typed in after a scan wasn't found.
    final cands = barcodeCandidates(code);
    final mine = widget.state.customFoods.where((f) => f.code != null && cands.contains(f.code)).firstOrNull;
    if (mine != null) {
      setState(() => _barcode = false);
      await _pick(_Item.fromProduct(mine));
      return;
    }
    setState(() {
      _fetching = true;
      _problem = null;
    });
    final r = await lookupBarcode(code);
    if (!mounted) return;
    setState(() => _fetching = false);
    if (r.product == null) {
      // Not found: type it in from the pack once, remembered under this barcode.
      setState(() {
        _problem = r.problem?.startsWith("Couldn't reach") == true
            ? r.problem
            : 'Not in Open Food Facts. Type it in from the pack once; scanning it again will find it.';
        if (r.problem?.startsWith("Couldn't reach") != true) {
          _barcode = false;
          _manual = true;
          _manualBarcode = cands.last.length == 8 ? cands.last : cands.first;
        }
      });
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
              if (_manual) {
                setState(() => _manual = false);
              } else if (_picked != null) {
                setState(() => _picked = null);
              } else {
                Navigator.pop(context);
              }
            },
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _header(),
            const Divider(height: 1, color: Palette.line),
            Expanded(child: Align(alignment: Alignment.topCenter,
                child: _manual ? _manualForm() : _picked != null ? _portion() : _list())),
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
                    cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
                    controller: _barcodeCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.qr_code_scanner, size: 18), hintText: 'Barcode'),
                    onSubmitted: (_) => _lookupBarcode(),
                  )
                : TextField(
                    cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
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
            tooltip: 'Enter manually',
            icon: Icon(Icons.edit_note, size: 22, color: _manual ? Palette.accent : Palette.muted),
            onPressed: () => setState(() {
              _manual = !_manual;
              _picked = null;
              if (_manual && _search.text.trim().isNotEmpty) _mName.text = _search.text.trim();
            }),
          ),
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
      // No "usual" list: an empty search shows only your favourites (if any).
      final favs = _favourites;
      final pool = favs;
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 10), shrinkWrap: true, children: [
            if (favs.isNotEmpty) ...[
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
      // Not there (not every product is in Open Food Facts): add it once from the pack.
      if (!_loadingProducts) ...[
        const SizedBox(height: 8),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() {
            _mName.text = tidyFoodName(_search.text.trim());
            _manual = true;
            _picked = null;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(children: [
              const Icon(Icons.add, size: 18, color: Palette.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Add “${_search.text.trim()}” yourself',
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: Palette.accent)),
              ),
            ]),
          ),
        ),
      ],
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
                Text(x.shown.$1, style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ]),
            ),
            Text('${x.shown.$2.round()} kcal', style: const TextStyle(fontSize: 13, color: Palette.muted)),
          ]),
        ),
      ),
    );
  }

  Widget _portion() {
    final base = _picked!;
    final x = _inUnit(base);
    final q = double.tryParse(_qty.text.replaceAll(',', '.')) ?? 0;
    String m(double? v) => v == null ? '–' : '${_fmt(v * q)}g';
    final inGrams = _unitIdx < 0 && (base.unit == 'g' || base.unit == 'ml');
    final chips = <(String, double)>[
      if (inGrams) ...[('50', 50), ('100', 100), ('150', 150), ('200', 200)] else ...[('½', 0.5), ('1', 1), ('1½', 1.5), ('2', 2), ('3', 3)],
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (base.image != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(base.image!, width: 56, height: 56, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(width: 56, height: 56)),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(child: Text(base.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
        ]),
        if (base.portions.isNotEmpty) ...[
          const SizedBox(height: 16),
          // Unit: a portion (default) or grams.
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < base.portions.length; i++)
              ChoiceChip(
                label: Text('${base.portions[i].$1} (${_fmt(base.portions[i].$2)}${base.unit})', style: const TextStyle(fontSize: 12)),
                selected: _unitIdx == i,
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  _unitIdx = i;
                  _qty.text = '1';
                }),
              ),
            ChoiceChip(
              label: Text(base.unit == 'ml' ? 'ml' : 'grams', style: const TextStyle(fontSize: 12)),
              selected: _unitIdx < 0,
              showCheckmark: false,
              onSelected: (_) => setState(() {
                _unitIdx = -1;
                _qty.text = _fmt(base.portions.first.$2);
              }),
            ),
          ]),
        ],
        const SizedBox(height: 18),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          SizedBox(
            width: 120,
            child: TextField(
              cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
              controller: _qty,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _addPicked(),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              // The unit is shown by the selected chip above; only grams/servings need a suffix here.
              decoration: InputDecoration(suffixText: inGrams ? base.unit : x.unit == 'serving' ? 'servings' : null),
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
              label: Text(inGrams ? '$label${base.unit}' : label, style: const TextStyle(fontSize: 12)),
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
