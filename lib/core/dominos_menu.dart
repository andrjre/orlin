import 'calories.dart';

/// Domino's UK pizzas in every size, as a slice and as a whole pizza.
///
/// Figures are Domino's UK nutrition as listed on CalorieKing (Classic crust,
/// standard mozzarella), Dec 2026. Each pizza has one or more measured sizes;
/// other sizes come from the same pizza's kcal per gram and Domino's slice sizes
/// (small 6 slices, medium 8, large 10; a small slice weighs about 0.91 of a
/// medium one and a large slice about 1.10). Pizzas marked `est` had no Classic
/// crust figures and are estimated from similar pizzas.
/// Stuffed crust and thin crust are a fixed change per slice, from the Meateor
/// and Pepperoni Passion pages.

class _Ref {
  const _Ref(this.grams, this.kcal, this.p, this.c, this.f);
  final double grams, kcal, p, c, f; // a measured portion
}

class _Pizza {
  const _Pizza(this.name, this.refs, {this.est = false, this.aka = const []});
  final String name;
  final Map<String, _Ref> refs; // size -> one slice
  final bool est;
  final List<String> aka; // other names people search for
}

const _slices = {'small': 6, 'medium': 8, 'large': 10};
const _sliceWeight = {'small': 0.907, 'medium': 1.0, 'large': 1.10}; // vs a medium slice

// Per slice. Where a source gave 3 slices or a whole pizza it is divided here.
_Ref _per(double n, double g, double k, double p, double c, double f) => _Ref(g / n, k / n, p / n, c / n, f / n);
// Estimated pizza: kcal and macros per 100 g, with a 72 g medium slice.
Map<String, _Ref> _est(double k, double p, double c, double f) => {'medium': _Ref(72, k * .72, p * .72, c * .72, f * .72)};

final _pizzas = <_Pizza>[
  _Pizza('Meateor', {
    'small': _per(6, 388, 1248, 48.4, 127.9, 54.3),
    'medium': _per(3, 217, 699, 31.5, 73.8, 30.2),
    'large': _per(3, 235, 726, 26.8, 64.6, 39),
  }),
  _Pizza('Mighty Meaty', {
    'medium': _per(3, 225, 611, 27.9, 63.9, 26.1),
    'large': _per(3, 257, 677, 33.9, 70.6, 27.5),
  }),
  _Pizza('Margherita', {'large': _per(1, 68, 195, 9.1, 22.8, 7)}, aka: ['Original Cheese & Tomato']),
  _Pizza('Pepperoni Passion', {'medium': _per(1, 66, 218, 9, 20.7, 10.7)}, aka: ['Pepperoni']),
  _Pizza('American Hot', {'large': _per(3, 199, 567, 21.7, 62.9, 24.5)}),
  _Pizza('Meatilicious', {'large': _per(3, 228, 652, 34.2, 69.3, 25.3)}),
  _Pizza('The Meatfielder', {'medium': _per(1, 69, 218, 8.8, 21.2, 10.5)}),
  _Pizza('Mexican Hot', {'large': _per(3, 245, 660, 30.7, 69.9, 27.7)}),
  _Pizza('Mixed Grill', {'large': _per(1, 83, 214, 10.2, 23.5, 8.4)}),
  _Pizza('The Cheeseburger', {'medium': _per(1, 76, 189, 7.3, 22.4, 7.4)}),
  _Pizza('Scrummy', {'medium': _per(1, 72, 221, 10, 21.6, 10.1)}, aka: ['Meat Extreme']),
  _Pizza('Tuna Supreme', _est(233, 12.1, 29.8, 6.8)), // per 100 g measured, slice size assumed
  _Pizza('Texas BBQ', _est(255, 11.5, 30, 9.8), est: true),
  _Pizza('Chicken Feast', _est(245, 12.5, 29, 8.8), est: true),
  _Pizza('Ham & Pineapple', _est(240, 11, 30.5, 8.2), est: true, aka: ['Hawaiian']),
  _Pizza('Tandoori Hot', _est(245, 12, 29.5, 8.7), est: true),
  _Pizza('Americano', _est(290, 12.5, 28, 14), est: true, aka: ['BBQ Americano']),
  _Pizza('New Yorker', _est(290, 13, 28, 14), est: true),
  _Pizza('Vegi Supreme', _est(225, 9, 29.5, 7.8), est: true, aka: ['Veggie Supreme']),
  _Pizza('Farmhouse', _est(240, 10.5, 30, 8.5), est: true),
  _Pizza('Vegi Volcano', _est(230, 9, 29.5, 8.5), est: true, aka: ['Veggie Volcano']),
  _Pizza('Hot & Spicy', _est(245, 10.5, 30, 9), est: true),
  _Pizza('Sizzler', _est(265, 12, 29, 11), est: true),
  _Pizza('Veg-A-Roma', _est(225, 8.5, 30, 7.5), est: true),
];

// Change to one slice for other crusts (kcal, protein, carbs, fat).
const _stuffed = {'medium': (30.0, 1.0, 1.5, 2.0), 'large': (46.0, 3.0, 4.0, 2.3)};
const _thin = {'medium': (-40.0, -1.0, -8.0, -0.5), 'large': (-53.0, -1.0, -10.0, -1.0)};

_Ref _slice(_Pizza z, String size) {
  final own = z.refs[size];
  if (own != null) return own;
  // Nearest measured size, scaled by slice weight; density stays the pizza's own.
  final from = z.refs.containsKey('medium') ? 'medium' : z.refs.keys.first;
  final r = z.refs[from]!;
  final m = _sliceWeight[size]! / _sliceWeight[from]!;
  return _Ref(r.grams * m, r.kcal * m, r.p * m, r.c * m, r.f * m);
}

double _r1(double x) => (x * 10).roundToDouble() / 10;

OffProduct _food(String name, double k, double p, double c, double f) => OffProduct(
    name: name, kcalPer100g: k.roundToDouble(), isLocal: true, perServing: true,
    protein: _r1(p), carbs: _r1(c), fat: _r1(f));

List<OffProduct> _build() {
  final out = <OffProduct>[];
  for (final z in _pizzas) {
    final tag = z.aka.isEmpty ? '' : ' / ${z.aka.join(' / ')}';
    for (final size in const ['large', 'medium', 'small']) {
      final s = _slice(z, size);
      final n = _slices[size]!;
      out.add(_food("Domino's ${z.name}$tag ($size, 1 slice)", s.kcal, s.p, s.c, s.f));
      out.add(_food("Domino's ${z.name}$tag ($size, whole, $n slices)", s.kcal * n, s.p * n, s.c * n, s.f * n));
      for (final (crust, adj) in [('stuffed crust', _stuffed[size]), ('thin crust', _thin[size])]) {
        if (adj == null) continue;
        out.add(_food("Domino's ${z.name}$tag $crust ($size, 1 slice)",
            s.kcal + adj.$1, s.p + adj.$2, s.c + adj.$3, s.f + adj.$4));
      }
    }
  }
  // Sides and desserts (CalorieKing, Domino's UK; per 100 g where no portion is listed).
  out.addAll([
    // Kickers: CalorieKing's kcal per gram with FDDB's 25 g piece (CalorieKing's own
    // "7 kickers, 88 g" is too light for 7 pieces).
    _food("Domino's Chicken Kickers (1 piece)", 52, 5.3, 3.8, 1.7),
    _food("Domino's Chicken Kickers x7", 364, 36.8, 26.8, 12.1),
    _food("Domino's Chicken Kickers x14", 728, 73.6, 53.6, 24.2),
    _food("Domino's Chick 'n' Mix (serves 2)", 386, 32.9, 23.6, 17.9),
    _food("Domino's Chicken Strippers x5", 348, 26.6, 29.6, 13.6),
    _food("Domino's Cheesy Garlic Bread", 352, 8, 42, 16),
    _food("Domino's Potato Wedges (regular)", 349, 5, 52, 14),
    _food("Domino's Cookie Dough", 580, 7, 75, 27),
    _food("Domino's Ben & Jerry's Cookie Dough (tub)", 580, 8, 80, 25),
    _food("Domino's Loaded Cheesy Dip", 100, 3, 4, 8),
  ]);
  for (final (name, k, p, c, f) in const [
    ("Domino's Chicken Wings (per 100g)", 204.0, 16.8, 4.3, 13.3),
    ("Domino's Frank's Red Hot Wings (per 100g)", 189.0, 15.5, 4.3, 12.2),
    ("Domino's Garlic Pizza Bread (per 100g)", 323.0, 12.5, 47.0, 9.4),
    ("Domino's Garlic Dippers (per 100g)", 317.0, 10.2, 46.0, 10.2),
    ("Domino's Nachos (per 100g)", 306.0, 11.9, 25.5, 17.4),
    ("Domino's Coleslaw (per 100g)", 145.0, 0.9, 6.3, 12.9),
  ]) {
    out.add(OffProduct(name: name, kcalPer100g: k, isLocal: true, protein: p, carbs: c, fat: f));
  }
  return out;
}

final dominosMenu = _build();
