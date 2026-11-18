import 'dart:convert';
import 'dart:io';

class FoodEntry {
  FoodEntry({
    required this.id,
    required this.date,
    required this.name,
    required this.kcal,
    this.quantity = 1.0,
    this.unit = 'serving',
  });

  final String id;
  String date;     // yyyy-mm-dd
  String name;
  double kcal;     // kcal per 1 unit/serving
  double quantity;
  String unit;

  double get total => kcal * quantity;

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date,
    'name': name,
    'kcal': kcal,
    if (quantity != 1.0) 'qty': quantity,
    if (unit != 'serving') 'unit': unit,
  };

  factory FoodEntry.fromJson(Map<String, dynamic> j) => FoodEntry(
    id: j['id'] as String,
    date: j['date'] as String,
    name: j['name'] as String,
    kcal: (j['kcal'] as num).toDouble(),
    quantity: (j['qty'] as num?)?.toDouble() ?? 1.0,
    unit: (j['unit'] as String?) ?? 'serving',
  );
}

// Search result (local common foods + Open Food Facts)
class OffProduct {
  const OffProduct({
    required this.name,
    required this.kcalPer100g,
    this.isLocal = false,
    this.perServing = false,  // true = kcalPer100g is total kcal for 1 item/serving
    this.imageUrl,
  });
  final String name;
  final double kcalPer100g;  // kcal/100g, OR total kcal when perServing=true
  final bool isLocal;
  final bool perServing;
  final String? imageUrl;
}

// Common whole foods (kcal per 100g), shown instantly before API results
const _commonFoods = <OffProduct>[
  // Meat & fish
  OffProduct(name: 'Chicken breast (cooked)',    kcalPer100g: 165, isLocal: true),
  OffProduct(name: 'Chicken thigh (cooked)',     kcalPer100g: 209, isLocal: true),
  OffProduct(name: 'Chicken drumstick (cooked)', kcalPer100g: 185, isLocal: true),
  OffProduct(name: 'Beef mince (lean, cooked)',  kcalPer100g: 215, isLocal: true),
  OffProduct(name: 'Beef steak (grilled)',       kcalPer100g: 207, isLocal: true),
  OffProduct(name: 'Salmon (cooked)',            kcalPer100g: 208, isLocal: true),
  OffProduct(name: 'Tuna (canned in water)',     kcalPer100g: 116, isLocal: true),
  OffProduct(name: 'Cod (cooked)',               kcalPer100g: 105, isLocal: true),
  OffProduct(name: 'Pork chop (grilled)',        kcalPer100g: 185, isLocal: true),
  OffProduct(name: 'Bacon (grilled)',            kcalPer100g: 215, isLocal: true),
  OffProduct(name: 'Turkey breast (cooked)',     kcalPer100g: 155, isLocal: true),
  OffProduct(name: 'Prawns (cooked)',            kcalPer100g: 99,  isLocal: true),
  // Eggs & dairy
  OffProduct(name: 'Egg (whole)',                kcalPer100g: 155, isLocal: true),
  OffProduct(name: 'Egg white',                  kcalPer100g: 52,  isLocal: true),
  OffProduct(name: 'Full fat milk',              kcalPer100g: 61,  isLocal: true),
  OffProduct(name: 'Semi-skimmed milk',          kcalPer100g: 46,  isLocal: true),
  OffProduct(name: 'Greek yogurt (full fat)',    kcalPer100g: 97,  isLocal: true),
  OffProduct(name: 'Greek yogurt (0%)',          kcalPer100g: 57,  isLocal: true),
  OffProduct(name: 'Cheddar cheese',             kcalPer100g: 403, isLocal: true),
  OffProduct(name: 'Cottage cheese',             kcalPer100g: 98,  isLocal: true),
  OffProduct(name: 'Butter',                     kcalPer100g: 717, isLocal: true),
  // Carbs & grains
  OffProduct(name: 'White rice (cooked)',        kcalPer100g: 130, isLocal: true),
  OffProduct(name: 'Brown rice (cooked)',        kcalPer100g: 123, isLocal: true),
  OffProduct(name: 'Pasta (cooked)',             kcalPer100g: 131, isLocal: true),
  OffProduct(name: 'Oats (dry)',                 kcalPer100g: 389, isLocal: true),
  OffProduct(name: 'White bread',                kcalPer100g: 265, isLocal: true),
  OffProduct(name: 'Wholemeal bread',            kcalPer100g: 247, isLocal: true),
  OffProduct(name: 'Tortilla wrap',              kcalPer100g: 290, isLocal: true),
  OffProduct(name: 'Potato (boiled)',            kcalPer100g: 87,  isLocal: true),
  OffProduct(name: 'Sweet potato (boiled)',      kcalPer100g: 90,  isLocal: true),
  // Fruit & veg
  OffProduct(name: 'Banana',                     kcalPer100g: 89,  isLocal: true),
  OffProduct(name: 'Apple',                      kcalPer100g: 52,  isLocal: true),
  OffProduct(name: 'Orange',                     kcalPer100g: 47,  isLocal: true),
  OffProduct(name: 'Strawberries',               kcalPer100g: 32,  isLocal: true),
  OffProduct(name: 'Blueberries',                kcalPer100g: 57,  isLocal: true),
  OffProduct(name: 'Broccoli',                   kcalPer100g: 34,  isLocal: true),
  OffProduct(name: 'Spinach',                    kcalPer100g: 23,  isLocal: true),
  OffProduct(name: 'Mixed salad leaves',         kcalPer100g: 17,  isLocal: true),
  OffProduct(name: 'Tomato',                     kcalPer100g: 18,  isLocal: true),
  OffProduct(name: 'Avocado',                    kcalPer100g: 160, isLocal: true),
  OffProduct(name: 'Onion',                      kcalPer100g: 40,  isLocal: true),
  OffProduct(name: 'Carrot',                     kcalPer100g: 41,  isLocal: true),
  OffProduct(name: 'Cucumber',                   kcalPer100g: 16,  isLocal: true),
  OffProduct(name: 'Corn / sweetcorn',           kcalPer100g: 86,  isLocal: true),
  // Nuts, fats & extras
  OffProduct(name: 'Almonds',                    kcalPer100g: 579, isLocal: true),
  OffProduct(name: 'Peanut butter',              kcalPer100g: 588, isLocal: true),
  OffProduct(name: 'Olive oil',                  kcalPer100g: 884, isLocal: true),
  OffProduct(name: 'Dark chocolate (70%)',       kcalPer100g: 546, isLocal: true),
  OffProduct(name: 'Protein shake (whey)',       kcalPer100g: 390, isLocal: true),
  // ── McDonald's ────────────────────────────────────────────────
  OffProduct(name: "McDonald's Big Mac",          kcalPer100g: 508, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Quarter Pounder with Cheese", kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McChicken Sandwich", kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Cheeseburger",    kcalPer100g: 301, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Double Cheeseburger", kcalPer100g: 445, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McFlurry Oreo",   kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Chicken McNuggets x6", kcalPer100g: 281, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Chicken McNuggets x9", kcalPer100g: 422, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Medium Fries",    kcalPer100g: 337, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Large Fries",     kcalPer100g: 444, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Filet-O-Fish",    kcalPer100g: 329, isLocal: true, perServing: true),
  // ── KFC ───────────────────────────────────────────────────────
  OffProduct(name: 'KFC Original Recipe Chicken (1 piece)', kcalPer100g: 229, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Zinger Burger',          kcalPer100g: 450, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Fillet Burger',          kcalPer100g: 394, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Popcorn Chicken (regular)', kcalPer100g: 276, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Regular Fries',          kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Gravy',                  kcalPer100g: 86,  isLocal: true, perServing: true),
  // ── Nando's ───────────────────────────────────────────────────
  OffProduct(name: "Nando's 1/4 Chicken",        kcalPer100g: 221, isLocal: true, perServing: true),
  OffProduct(name: "Nando's 1/2 Chicken",        kcalPer100g: 442, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chicken Burger",     kcalPer100g: 466, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Peri Chips",         kcalPer100g: 361, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Coleslaw",           kcalPer100g: 192, isLocal: true, perServing: true),
  // ── Greggs ────────────────────────────────────────────────────
  OffProduct(name: 'Greggs Sausage Roll',        kcalPer100g: 311, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Steak Bake',          kcalPer100g: 408, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken Bake',        kcalPer100g: 430, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Vegan Sausage Roll',  kcalPer100g: 311, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Yum Yum',             kcalPer100g: 329, isLocal: true, perServing: true),
  // ── Subway ────────────────────────────────────────────────────
  OffProduct(name: 'Subway 6" Italian BMT',      kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Chicken Teriyaki', kcalPer100g: 330, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Meatball Marinara',kcalPer100g: 416, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Tuna',             kcalPer100g: 350, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Footlong Italian BMT',kcalPer100g: 760, isLocal: true, perServing: true),
  // ── Domino's ──────────────────────────────────────────────────
  OffProduct(name: "Domino's Margherita (1 slice, medium)", kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Pepperoni (1 slice, medium)",  kcalPer100g: 210, isLocal: true, perServing: true),
  // ── Starbucks & Costa ─────────────────────────────────────────
  OffProduct(name: 'Starbucks Latte (tall, whole milk)',    kcalPer100g: 150, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Latte (grande, whole milk)',  kcalPer100g: 220, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Frappuccino (grande)',        kcalPer100g: 310, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Latte (medium, whole milk)',      kcalPer100g: 185, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Flat White (medium)',             kcalPer100g: 134, isLocal: true, perServing: true),
  // ── Jollibee ──────────────────────────────────────────────────
  OffProduct(name: 'Jollibee Chickenjoy (1 piece)',         kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Jolly Spaghetti',              kcalPer100g: 430, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Yumburger',                    kcalPer100g: 350, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Jolly Hotdog',                 kcalPer100g: 345, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Peach Mango Pie',              kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Regular Fries',                kcalPer100g: 250, isLocal: true, perServing: true),
];

class SavedMeal {
  SavedMeal({required this.id, required this.name, required this.items});
  final String id;
  String name;
  final List<FoodEntry> items;
  int get totalKcal => items.fold(0, (s, e) => (s + e.total).round());

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'items': [for (final i in items) i.toJson()],
  };

  factory SavedMeal.fromJson(Map<String, dynamic> j) => SavedMeal(
    id: j['id'] as String,
    name: j['name'] as String,
    items: [for (final i in j['items'] as List) FoodEntry.fromJson(i as Map<String, dynamic>)],
  );
}

List<OffProduct> searchLocal(String query) {
  final q = query.toLowerCase().trim();
  if (q.isEmpty) return [];
  return _commonFoods
      .where((f) => f.name.toLowerCase().contains(q))
      .toList();
}

Future<List<OffProduct>> searchFood(String query) async {
  if (query.trim().isEmpty) return [];
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 8);
  try {
    final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
      'search_terms': query.trim(),
      'json': '1',
      'page_size': '50',
      'fields': 'product_name,nutriments,image_thumb_url,languages_tags',
      'sort_by': 'unique_scans_n',
      'lc': 'en',
    });
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', 'OrlinApp/1.0 - open source personal productivity app');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    final products = (data['products'] as List?) ?? [];
    final out = <OffProduct>[];
    for (final p in products) {
      final langs = (p['languages_tags'] as List?)?.cast<String>() ?? [];
      // Skip products with no English language tag if they have any language tag
      if (langs.isNotEmpty && !langs.contains('en:english')) continue;
      final name = (p['product_name'] as String?)?.trim() ?? '';
      if (name.isEmpty) continue;
      final nut = p['nutriments'] as Map<String, dynamic>?;
      if (nut == null) continue;
      final k = (nut['energy-kcal_100g'] as num?)?.toDouble() ??
                (nut['energy-kcal'] as num?)?.toDouble();
      if (k == null || k <= 0) continue;
      final img = p['image_thumb_url'] as String?;
      out.add(OffProduct(name: name, kcalPer100g: k, imageUrl: img));
    }
    return out;
  } catch (_) {
    return [];
  } finally {
    client.close();
  }
}
