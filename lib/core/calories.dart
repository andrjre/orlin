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
    this.meal,
    this.protein,
    this.carbs,
    this.fat,
  });

  final String id;
  String date;     // yyyy-mm-dd
  String name;
  double kcal;     // kcal per 1 unit
  double quantity;
  String unit;
  String? meal;    // 'breakfast' | 'lunch' | 'dinner' | 'snack'
  double? protein; // g protein per 1 unit
  double? carbs;   // g carbs per 1 unit
  double? fat;     // g fat per 1 unit

  double get total => kcal * quantity;
  double? get totalProtein => protein != null ? protein! * quantity : null;
  double? get totalCarbs => carbs != null ? carbs! * quantity : null;
  double? get totalFat => fat != null ? fat! * quantity : null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date,
    'name': name,
    'kcal': kcal,
    if (quantity != 1.0) 'qty': quantity,
    if (unit != 'serving') 'unit': unit,
    if (meal != null) 'meal': meal,
    if (protein != null) 'p': protein,
    if (carbs != null) 'c': carbs,
    if (fat != null) 'f': fat,
  };

  factory FoodEntry.fromJson(Map<String, dynamic> j) => FoodEntry(
    id: j['id'] as String,
    date: j['date'] as String,
    name: j['name'] as String,
    kcal: (j['kcal'] as num).toDouble(),
    quantity: (j['qty'] as num?)?.toDouble() ?? 1.0,
    unit: (j['unit'] as String?) ?? 'serving',
    meal: j['meal'] as String?,
    protein: (j['p'] as num?)?.toDouble(),
    carbs: (j['c'] as num?)?.toDouble(),
    fat: (j['f'] as num?)?.toDouble(),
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
    this.protein,
    this.carbs,
    this.fat,
    this.servingGrams,  // grams per 1 item, from OFF serving_size field
    this.servingName,   // item name, e.g. "dipper", "biscuit", "finger"
  });
  final String name;
  final double kcalPer100g;  // kcal/100g, OR total kcal when perServing=true
  final bool isLocal;
  final bool perServing;
  final String? imageUrl;
  final double? protein; // g/100g (or g/serving when perServing=true)
  final double? carbs;
  final double? fat;
  final double? servingGrams;
  final String? servingName;
}

// Parse "N name (Xg)" → grams per single item; falls back to last gram value.
double? _parseServingGrams(String? s) {
  if (s == null || s.isEmpty) return null;
  // Handle "N items (Xg)" — Xg is total for N items, so divide
  final countMatch = RegExp(
    r'^(\d+(?:\.\d+)?)\s+[a-zA-Z].*?(\d+(?:\.\d+)?)\s*g',
    caseSensitive: false,
  ).firstMatch(s.trim());
  if (countMatch != null) {
    final count = double.tryParse(countMatch.group(1)!) ?? 1.0;
    final totalG = double.tryParse(countMatch.group(2)!) ?? 0;
    if (count > 0 && totalG > 0 && totalG < 2000) return totalG / count;
  }
  final matches = RegExp(r'(\d+(?:\.\d+)?)\s*g', caseSensitive: false).allMatches(s);
  if (matches.isEmpty) return null;
  final v = double.tryParse(matches.last.group(1) ?? '');
  return (v != null && v > 0 && v < 2000) ? v : null;
}

// Parse item name from serving_size, e.g. "4 dippers (100g)" → "dipper".
String? _parseServingName(String? s) {
  if (s == null || s.isEmpty) return null;
  final m = RegExp(r'^\d+\s+([a-zA-Z]{3,})', caseSensitive: false).firstMatch(s.trim());
  if (m == null) return null;
  var name = m.group(1)!.toLowerCase();
  const skip = {'serving', 'servings', 'portion', 'portions', 'unit', 'units',
                'piece', 'pieces', 'package', 'pack', 'sachet', 'tablet', 'capsule'};
  if (skip.contains(name)) return null;
  // Simple singularize
  if (name.endsWith('ies') && name.length > 4) return '${name.substring(0, name.length - 3)}y';
  if (name.endsWith('es') && name.length > 4) return name.substring(0, name.length - 2);
  if (name.endsWith('s') && name.length > 3) return name.substring(0, name.length - 1);
  return name;
}

// Common whole foods (kcal per 100g), shown instantly before API results
const _commonFoods = <OffProduct>[
  // Meat & fish                                                     kcal   P     C     F
  OffProduct(name: 'Chicken breast (cooked)',    kcalPer100g: 165, isLocal: true, protein: 31,   carbs: 0,    fat: 3.6),
  OffProduct(name: 'Chicken thigh (cooked)',     kcalPer100g: 209, isLocal: true, protein: 26,   carbs: 0,    fat: 12),
  OffProduct(name: 'Chicken drumstick (cooked)', kcalPer100g: 185, isLocal: true, protein: 22,   carbs: 0,    fat: 10),
  OffProduct(name: 'Beef mince (lean, cooked)',  kcalPer100g: 215, isLocal: true, protein: 26,   carbs: 0,    fat: 12),
  OffProduct(name: 'Beef steak (grilled)',       kcalPer100g: 207, isLocal: true, protein: 27,   carbs: 0,    fat: 10),
  OffProduct(name: 'Salmon (cooked)',            kcalPer100g: 208, isLocal: true, protein: 25,   carbs: 0,    fat: 12),
  OffProduct(name: 'Tuna (canned in water)',     kcalPer100g: 116, isLocal: true, protein: 26,   carbs: 0,    fat: 1),
  OffProduct(name: 'Cod (cooked)',               kcalPer100g: 105, isLocal: true, protein: 23,   carbs: 0,    fat: 1),
  OffProduct(name: 'Pork chop (grilled)',        kcalPer100g: 185, isLocal: true, protein: 25,   carbs: 0,    fat: 10),
  OffProduct(name: 'Bacon (grilled)',            kcalPer100g: 215, isLocal: true, protein: 25,   carbs: 0,    fat: 12),
  OffProduct(name: 'Turkey breast (cooked)',     kcalPer100g: 155, isLocal: true, protein: 30,   carbs: 0,    fat: 1),
  OffProduct(name: 'Prawns (cooked)',            kcalPer100g: 99,  isLocal: true, protein: 20,   carbs: 0,    fat: 1),
  OffProduct(name: 'Smoked salmon',              kcalPer100g: 170, isLocal: true, protein: 24,   carbs: 0,    fat: 8.1),
  // Eggs & dairy
  OffProduct(name: 'Egg (whole)',                kcalPer100g: 155, isLocal: true, protein: 12.6, carbs: 1.1,  fat: 9.5),
  OffProduct(name: 'Egg white',                  kcalPer100g: 52,  isLocal: true, protein: 11,   carbs: 1,    fat: 0),
  OffProduct(name: 'Full fat milk',              kcalPer100g: 61,  isLocal: true, protein: 3.4,  carbs: 4.8,  fat: 3.6),
  OffProduct(name: 'Semi-skimmed milk',          kcalPer100g: 46,  isLocal: true, protein: 3.6,  carbs: 4.8,  fat: 1.6),
  OffProduct(name: 'Whole milk',                 kcalPer100g: 61,  isLocal: true, protein: 3.4,  carbs: 4.8,  fat: 3.6),
  OffProduct(name: 'Greek yogurt (full fat)',    kcalPer100g: 97,  isLocal: true, protein: 10,   carbs: 4,    fat: 5),
  OffProduct(name: 'Greek yogurt (0%)',          kcalPer100g: 57,  isLocal: true, protein: 10,   carbs: 4,    fat: 0),
  OffProduct(name: 'Cheddar cheese',             kcalPer100g: 403, isLocal: true, protein: 25,   carbs: 0.1,  fat: 33),
  OffProduct(name: 'Cottage cheese',             kcalPer100g: 98,  isLocal: true, protein: 11,   carbs: 4,    fat: 4),
  OffProduct(name: 'Butter',                     kcalPer100g: 717, isLocal: true, protein: 0.5,  carbs: 0,    fat: 81),
  OffProduct(name: 'Cream cheese',               kcalPer100g: 342, isLocal: true, protein: 5,    carbs: 4,    fat: 33),
  // Carbs & grains
  OffProduct(name: 'White rice (cooked)',        kcalPer100g: 130, isLocal: true, protein: 2.7,  carbs: 28,   fat: 0.3,  servingGrams: 180,  servingName: 'portion'),
  OffProduct(name: 'Brown rice (cooked)',        kcalPer100g: 123, isLocal: true, protein: 2.7,  carbs: 25,   fat: 0.9,  servingGrams: 180,  servingName: 'portion'),
  OffProduct(name: 'Pasta (cooked)',             kcalPer100g: 131, isLocal: true, protein: 5,    carbs: 25,   fat: 1.1,  servingGrams: 180,  servingName: 'portion'),
  OffProduct(name: 'Oats (dry)',                 kcalPer100g: 389, isLocal: true, protein: 17,   carbs: 66,   fat: 7,    servingGrams: 50,   servingName: 'portion'),
  OffProduct(name: 'White bread',                kcalPer100g: 265, isLocal: true, protein: 8,    carbs: 49,   fat: 2.5,  servingGrams: 40,   servingName: 'slice'),
  OffProduct(name: 'Wholemeal bread',            kcalPer100g: 247, isLocal: true, protein: 9,    carbs: 42,   fat: 2.5,  servingGrams: 40,   servingName: 'slice'),
  OffProduct(name: 'Tortilla wrap',              kcalPer100g: 290, isLocal: true, protein: 8,    carbs: 55,   fat: 5,    servingGrams: 60,   servingName: 'wrap'),
  OffProduct(name: 'Potato (boiled)',            kcalPer100g: 87,  isLocal: true, protein: 1.8,  carbs: 17,   fat: 0.1,  servingGrams: 150,  servingName: 'potato'),
  OffProduct(name: 'Sweet potato (boiled)',      kcalPer100g: 90,  isLocal: true, protein: 1.4,  carbs: 20,   fat: 0.1,  servingGrams: 200,  servingName: 'sweet potato'),
  // Fruit & veg
  OffProduct(name: 'Banana',                     kcalPer100g: 89,  isLocal: true, protein: 1.1,  carbs: 23,   fat: 0.3,  servingGrams: 120,  servingName: 'banana'),
  OffProduct(name: 'Apple',                      kcalPer100g: 52,  isLocal: true, protein: 0.3,  carbs: 14,   fat: 0.2,  servingGrams: 180,  servingName: 'apple'),
  OffProduct(name: 'Orange',                     kcalPer100g: 47,  isLocal: true, protein: 0.9,  carbs: 12,   fat: 0.1,  servingGrams: 130,  servingName: 'orange'),
  OffProduct(name: 'Strawberries',               kcalPer100g: 32,  isLocal: true, protein: 0.7,  carbs: 8,    fat: 0.3,  servingGrams: 80,   servingName: 'handful'),
  OffProduct(name: 'Blueberries',                kcalPer100g: 57,  isLocal: true, protein: 0.7,  carbs: 14,   fat: 0.3,  servingGrams: 80,   servingName: 'handful'),
  OffProduct(name: 'Broccoli',                   kcalPer100g: 34,  isLocal: true, protein: 2.8,  carbs: 7,    fat: 0.4,  servingGrams: 80,   servingName: 'portion'),
  OffProduct(name: 'Spinach',                    kcalPer100g: 23,  isLocal: true, protein: 2.9,  carbs: 3.6,  fat: 0.4,  servingGrams: 30,   servingName: 'handful'),
  OffProduct(name: 'Mixed salad leaves',         kcalPer100g: 17,  isLocal: true, protein: 1.5,  carbs: 2,    fat: 0.3,  servingGrams: 50,   servingName: 'handful'),
  OffProduct(name: 'Tomato',                     kcalPer100g: 18,  isLocal: true, protein: 0.9,  carbs: 3.9,  fat: 0.2,  servingGrams: 120,  servingName: 'tomato'),
  OffProduct(name: 'Avocado',                    kcalPer100g: 160, isLocal: true, protein: 2,    carbs: 9,    fat: 15,   servingGrams: 170,  servingName: 'avocado'),
  OffProduct(name: 'Onion',                      kcalPer100g: 40,  isLocal: true, protein: 1.1,  carbs: 9,    fat: 0.1,  servingGrams: 110,  servingName: 'onion'),
  OffProduct(name: 'Carrot',                     kcalPer100g: 41,  isLocal: true, protein: 0.9,  carbs: 10,   fat: 0.2,  servingGrams: 80,   servingName: 'carrot'),
  OffProduct(name: 'Cucumber',                   kcalPer100g: 16,  isLocal: true, protein: 0.6,  carbs: 3,    fat: 0.1,  servingGrams: 50,   servingName: '5 slices'),
  OffProduct(name: 'Corn / sweetcorn',           kcalPer100g: 86,  isLocal: true, protein: 3.2,  carbs: 19,   fat: 1.2,  servingGrams: 80,   servingName: 'portion'),
  // Nuts, fats & extras
  OffProduct(name: 'Almonds',                    kcalPer100g: 579, isLocal: true, protein: 21,   carbs: 22,   fat: 50,   servingGrams: 25,   servingName: 'handful'),
  OffProduct(name: 'Peanut butter',              kcalPer100g: 588, isLocal: true, protein: 25,   carbs: 20,   fat: 50,   servingGrams: 15,   servingName: 'tbsp'),
  OffProduct(name: 'Olive oil',                  kcalPer100g: 884, isLocal: true, protein: 0,    carbs: 0,    fat: 100,  servingGrams: 15,   servingName: 'tbsp'),
  OffProduct(name: 'Dark chocolate (70%)',       kcalPer100g: 546, isLocal: true, protein: 7,    carbs: 46,   fat: 42,   servingGrams: 25,   servingName: 'square'),
  OffProduct(name: 'Protein shake (whey)',       kcalPer100g: 390, isLocal: true, protein: 75,   carbs: 10,   fat: 5,    servingGrams: 30,   servingName: 'scoop'),

  // ── Natural portions (macros are per serving) ───────────────────────────
  // Bagels                                                          kcal   P     C     F
  OffProduct(name: 'Bagel, plain (1 medium)',         kcalPer100g: 253, isLocal: true, perServing: true, protein: 10,  carbs: 50, fat: 1.5),
  OffProduct(name: 'Bagel, plain (1 large)',          kcalPer100g: 345, isLocal: true, perServing: true, protein: 13,  carbs: 68, fat: 2),
  OffProduct(name: 'Bagel, sesame (1 medium)',        kcalPer100g: 260, isLocal: true, perServing: true, protein: 10,  carbs: 51, fat: 2),
  OffProduct(name: 'Bagel, everything (1 medium)',    kcalPer100g: 257, isLocal: true, perServing: true, protein: 10,  carbs: 50, fat: 2),
  OffProduct(name: 'Bagel, cinnamon raisin (1)',      kcalPer100g: 275, isLocal: true, perServing: true, protein: 9,   carbs: 56, fat: 1.5),
  // Smoked salmon
  OffProduct(name: 'Smoked salmon, 1 slice (~30g)',   kcalPer100g: 51,  isLocal: true, perServing: true, protein: 7.2, carbs: 0,  fat: 2.4),
  OffProduct(name: 'Smoked salmon, 1 portion (~50g)', kcalPer100g: 85,  isLocal: true, perServing: true, protein: 12,  carbs: 0,  fat: 4.1),
  OffProduct(name: 'Smoked salmon, 1 pack (100g)',    kcalPer100g: 170, isLocal: true, perServing: true, protein: 24,  carbs: 0,  fat: 8.1),
  // Cream cheese
  OffProduct(name: 'Cream cheese, 1 tsp (~5g)',       kcalPer100g: 17,  isLocal: true, perServing: true, protein: 0.3, carbs: 0.2, fat: 1.7),
  OffProduct(name: 'Cream cheese, 1 tbsp (~15g)',     kcalPer100g: 51,  isLocal: true, perServing: true, protein: 0.8, carbs: 0.6, fat: 5),
  OffProduct(name: 'Cream cheese, spread on bagel (~30g)', kcalPer100g: 102, isLocal: true, perServing: true, protein: 1.5, carbs: 1.2, fat: 10),
  // Bread slices
  OffProduct(name: 'White bread, 1 slice (40g)',      kcalPer100g: 106, isLocal: true, perServing: true, protein: 3.2, carbs: 20, fat: 1),
  OffProduct(name: 'Wholemeal bread, 1 slice (40g)',  kcalPer100g: 99,  isLocal: true, perServing: true, protein: 3.6, carbs: 17, fat: 1),
  OffProduct(name: 'Sourdough, 1 slice (50g)',        kcalPer100g: 134, isLocal: true, perServing: true, protein: 4.5, carbs: 26, fat: 0.8),
  OffProduct(name: 'Toast, 1 slice (40g)',            kcalPer100g: 108, isLocal: true, perServing: true, protein: 3.2, carbs: 20, fat: 1),
  OffProduct(name: 'Pitta bread (1 whole)',           kcalPer100g: 165, isLocal: true, perServing: true, protein: 6,   carbs: 33, fat: 1),
  OffProduct(name: 'Tortilla wrap (1 large)',         kcalPer100g: 180, isLocal: true, perServing: true, protein: 5,   carbs: 33, fat: 4),
  OffProduct(name: 'Tortilla wrap (1 small)',         kcalPer100g: 130, isLocal: true, perServing: true, protein: 3.5, carbs: 24, fat: 3),
  OffProduct(name: 'Naan bread (1 portion)',          kcalPer100g: 317, isLocal: true, perServing: true, protein: 11,  carbs: 56, fat: 7),
  // Eggs
  OffProduct(name: 'Egg, 1 small (45g)',              kcalPer100g: 70,  isLocal: true, perServing: true, protein: 5.7, carbs: 0.5, fat: 4.3),
  OffProduct(name: 'Egg, 1 medium (58g)',             kcalPer100g: 90,  isLocal: true, perServing: true, protein: 7.3, carbs: 0.6, fat: 5.5),
  OffProduct(name: 'Egg, 1 large (68g)',              kcalPer100g: 105, isLocal: true, perServing: true, protein: 8.6, carbs: 0.7, fat: 6.5),
  OffProduct(name: 'Egg, 2 large scrambled',          kcalPer100g: 210, isLocal: true, perServing: true, protein: 17,  carbs: 1.4, fat: 13),
  // Chicken & meat portions
  OffProduct(name: 'Chicken breast, 1 small (120g)',  kcalPer100g: 198, isLocal: true, perServing: true, protein: 37,  carbs: 0, fat: 4.3),
  OffProduct(name: 'Chicken breast, 1 medium (165g)', kcalPer100g: 272, isLocal: true, perServing: true, protein: 51,  carbs: 0, fat: 5.9),
  OffProduct(name: 'Chicken breast, 1 large (200g)',  kcalPer100g: 330, isLocal: true, perServing: true, protein: 62,  carbs: 0, fat: 7.2),
  OffProduct(name: 'Chicken thigh, 1 piece (120g)',   kcalPer100g: 251, isLocal: true, perServing: true, protein: 31,  carbs: 0, fat: 14),
  OffProduct(name: 'Beef steak, 1 portion (200g)',    kcalPer100g: 414, isLocal: true, perServing: true, protein: 54,  carbs: 0, fat: 20),
  OffProduct(name: 'Pork chop, 1 piece (150g)',       kcalPer100g: 278, isLocal: true, perServing: true, protein: 38,  carbs: 0, fat: 15),
  OffProduct(name: 'Bacon, 2 rashers (50g)',          kcalPer100g: 108, isLocal: true, perServing: true, protein: 12.5,carbs: 0, fat: 6),
  OffProduct(name: 'Pork sausage, 1 (60g)',           kcalPer100g: 176, isLocal: true, perServing: true, protein: 8.5, carbs: 4, fat: 13),
  OffProduct(name: 'Ham, 2 slices (50g)',             kcalPer100g: 54,  isLocal: true, perServing: true, protein: 8,   carbs: 1, fat: 2),
  // Fish portions
  OffProduct(name: 'Salmon fillet (1 medium, 150g)',  kcalPer100g: 312, isLocal: true, perServing: true, protein: 37,  carbs: 0, fat: 18),
  OffProduct(name: 'Cod fillet (1, 150g)',            kcalPer100g: 158, isLocal: true, perServing: true, protein: 34,  carbs: 0, fat: 1.5),
  OffProduct(name: 'Tuna, 1 tin drained (112g)',      kcalPer100g: 130, isLocal: true, perServing: true, protein: 29,  carbs: 0, fat: 1.1),
  OffProduct(name: 'Prawn portion (100g)',            kcalPer100g: 99,  isLocal: true, perServing: true, protein: 20,  carbs: 0, fat: 1),
  // Dairy portions
  OffProduct(name: 'Butter',                          kcalPer100g: 717, isLocal: true, protein: 0.9, carbs: 0.1, fat: 81,   servingGrams: 10,  servingName: 'tsp'),
  OffProduct(name: 'Salted butter',                   kcalPer100g: 717, isLocal: true, protein: 0.9, carbs: 0.1, fat: 81,   servingGrams: 10,  servingName: 'tsp'),
  OffProduct(name: 'Unsalted butter',                 kcalPer100g: 717, isLocal: true, protein: 0.9, carbs: 0.1, fat: 81,   servingGrams: 10,  servingName: 'tsp'),
  OffProduct(name: 'Butter, 1 tsp (5g)',              kcalPer100g: 36,  isLocal: true, perServing: true, protein: 0,   carbs: 0, fat: 4),
  OffProduct(name: 'Butter, 1 tbsp (15g)',            kcalPer100g: 108, isLocal: true, perServing: true, protein: 0.1, carbs: 0, fat: 12),
  OffProduct(name: 'Cheddar, 1 slice (20g)',          kcalPer100g: 81,  isLocal: true, perServing: true, protein: 5,   carbs: 0, fat: 6.6),
  OffProduct(name: 'Cheddar, grated portion (30g)',   kcalPer100g: 121, isLocal: true, perServing: true, protein: 7.5, carbs: 0, fat: 9.9),
  OffProduct(name: 'Milk, splash in coffee (~30ml)',  kcalPer100g: 14,  isLocal: true, perServing: true, protein: 1,   carbs: 1.4, fat: 0.7),
  OffProduct(name: 'Milk, 1 glass (200ml)',           kcalPer100g: 94,  isLocal: true, perServing: true, protein: 6.8, carbs: 9.6, fat: 7.2),
  OffProduct(name: 'Greek yogurt, small pot (150g)',  kcalPer100g: 146, isLocal: true, perServing: true, protein: 15,  carbs: 6,  fat: 7.5),
  OffProduct(name: 'Greek yogurt, large pot (250g)',  kcalPer100g: 243, isLocal: true, perServing: true, protein: 25,  carbs: 10, fat: 12.5),
  // Fruit portions
  OffProduct(name: 'Banana, 1 small (100g)',          kcalPer100g: 89,  isLocal: true, perServing: true, protein: 1.1, carbs: 23, fat: 0.3),
  OffProduct(name: 'Banana, 1 large (140g)',          kcalPer100g: 125, isLocal: true, perServing: true, protein: 1.5, carbs: 32, fat: 0.4),
  OffProduct(name: 'Apple, 1 medium (150g)',          kcalPer100g: 78,  isLocal: true, perServing: true, protein: 0.5, carbs: 21, fat: 0.3),
  OffProduct(name: 'Orange, 1 medium (130g)',         kcalPer100g: 61,  isLocal: true, perServing: true, protein: 1.2, carbs: 16, fat: 0.1),
  OffProduct(name: 'Avocado, 1 whole (170g)',         kcalPer100g: 272, isLocal: true, perServing: true, protein: 3.4, carbs: 15, fat: 25),
  OffProduct(name: 'Avocado, half (85g)',             kcalPer100g: 136, isLocal: true, perServing: true, protein: 1.7, carbs: 7.7, fat: 12.5),
  OffProduct(name: 'Strawberries, handful (80g)',     kcalPer100g: 26,  isLocal: true, perServing: true, protein: 0.6, carbs: 6.4, fat: 0.2),
  OffProduct(name: 'Blueberries, handful (80g)',      kcalPer100g: 46,  isLocal: true, perServing: true, protein: 0.6, carbs: 11, fat: 0.2),
  OffProduct(name: 'Grapes, small bunch (100g)',      kcalPer100g: 69,  isLocal: true, perServing: true, protein: 0.6, carbs: 18, fat: 0.2),
  // Veg & carb portions
  OffProduct(name: 'Potato, 1 medium baked (200g)',   kcalPer100g: 174, isLocal: true, perServing: true, protein: 3.6, carbs: 34, fat: 0.2),
  OffProduct(name: 'Sweet potato, 1 medium (200g)',   kcalPer100g: 180, isLocal: true, perServing: true, protein: 2.8, carbs: 40, fat: 0.2),
  OffProduct(name: 'Rice, 1 portion cooked (180g)',   kcalPer100g: 234, isLocal: true, perServing: true, protein: 4.9, carbs: 50, fat: 0.5),
  OffProduct(name: 'Pasta, 1 portion cooked (180g)',  kcalPer100g: 236, isLocal: true, perServing: true, protein: 9,   carbs: 45, fat: 2),
  OffProduct(name: 'Broccoli, 1 portion (80g)',       kcalPer100g: 27,  isLocal: true, perServing: true, protein: 2.2, carbs: 5.6, fat: 0.3),
  OffProduct(name: 'Spinach, handful raw (30g)',      kcalPer100g: 7,   isLocal: true, perServing: true, protein: 0.9, carbs: 1.1, fat: 0.1),
  OffProduct(name: 'Tomato, 1 medium (120g)',         kcalPer100g: 22,  isLocal: true, perServing: true, protein: 1.1, carbs: 4.7, fat: 0.2),
  OffProduct(name: 'Cucumber, 5 slices (50g)',        kcalPer100g: 8,   isLocal: true, perServing: true, protein: 0.3, carbs: 1.5, fat: 0.1),
  OffProduct(name: 'Carrot, 1 medium (80g)',          kcalPer100g: 33,  isLocal: true, perServing: true, protein: 0.7, carbs: 8,  fat: 0.2),
  // Nuts & spreads
  OffProduct(name: 'Almonds, small handful (25g)',    kcalPer100g: 145, isLocal: true, perServing: true, protein: 5.3, carbs: 5.5, fat: 12.5),
  OffProduct(name: 'Peanut butter, 1 tbsp (15g)',     kcalPer100g: 88,  isLocal: true, perServing: true, protein: 3.7, carbs: 3,  fat: 7.5),
  OffProduct(name: 'Peanut butter, 2 tbsp (30g)',     kcalPer100g: 176, isLocal: true, perServing: true, protein: 7.5, carbs: 6,  fat: 15),
  OffProduct(name: 'Olive oil, 1 tsp (5ml)',          kcalPer100g: 44,  isLocal: true, perServing: true, protein: 0,   carbs: 0,  fat: 5),
  OffProduct(name: 'Olive oil, 1 tbsp (15ml)',        kcalPer100g: 133, isLocal: true, perServing: true, protein: 0,   carbs: 0,  fat: 15),
  OffProduct(name: 'Honey, 1 tsp (7g)',               kcalPer100g: 21,  isLocal: true, perServing: true, protein: 0,   carbs: 5.8, fat: 0),
  OffProduct(name: 'Honey, 1 tbsp (21g)',             kcalPer100g: 64,  isLocal: true, perServing: true, protein: 0.1, carbs: 17, fat: 0),

  // ── McDonald's ────────────────────────────────────────────────
  OffProduct(name: "McDonald's Big Mac",                    kcalPer100g: 508, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Quarter Pounder with Cheese",kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Double Quarter Pounder",     kcalPer100g: 740, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McChicken Sandwich",         kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Spicy McChicken",            kcalPer100g: 400, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McSpicy Burger",             kcalPer100g: 444, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Cheeseburger",               kcalPer100g: 301, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Double Cheeseburger",        kcalPer100g: 445, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Hamburger",                  kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McFlurry Oreo",              kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McFlurry Caramel",           kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Chicken McNuggets x6",       kcalPer100g: 281, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Chicken McNuggets x9",       kcalPer100g: 422, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Chicken McNuggets x20",      kcalPer100g: 940, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Small Fries",                kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Medium Fries",               kcalPer100g: 337, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Large Fries",                kcalPer100g: 444, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Filet-O-Fish",               kcalPer100g: 329, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Egg McMuffin",               kcalPer100g: 285, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Sausage McMuffin with Egg",  kcalPer100g: 433, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Big Breakfast",              kcalPer100g: 590, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Hash Brown",                 kcalPer100g: 150, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Apple Pie",                  kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Strawberry Milkshake (M)",   kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Vanilla Latte (M)",          kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Chicken Selects x3",         kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Mozzarella Dippers x3",      kcalPer100g: 173, isLocal: true, perServing: true),
  // ── KFC ───────────────────────────────────────────────────────
  OffProduct(name: 'KFC Original Recipe Chicken (1 pc)',    kcalPer100g: 229, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Original Recipe Chicken (2 pcs)',   kcalPer100g: 458, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Original Recipe Chicken (3 pcs)',   kcalPer100g: 687, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Hot & Spicy Chicken (1 pc)',        kcalPer100g: 250, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Zinger Burger',                     kcalPer100g: 450, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Zinger Tower Burger',               kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Fillet Burger',                     kcalPer100g: 394, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Fillet Tower Burger',               kcalPer100g: 554, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Supercharger Burger',               kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Popcorn Chicken (regular)',         kcalPer100g: 276, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Popcorn Chicken (large)',           kcalPer100g: 455, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Chicken Strips x2',                 kcalPer100g: 237, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Chicken Strips x3',                 kcalPer100g: 356, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Regular Fries',                     kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Large Fries',                       kcalPer100g: 390, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Gravy',                             kcalPer100g: 86,  isLocal: true, perServing: true),
  OffProduct(name: 'KFC Coleslaw (regular)',                kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Corn Cob',                          kcalPer100g: 93,  isLocal: true, perServing: true),
  OffProduct(name: 'KFC Gravy Fries',                       kcalPer100g: 346, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Cheese & Bacon Fries',              kcalPer100g: 405, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Mini Fillet Burger',                kcalPer100g: 285, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Mini Fillet x2',                    kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Wicked Variety Bucket (8 pcs)',     kcalPer100g: 1980,isLocal: true, perServing: true),
  OffProduct(name: 'KFC Hash Brown',                        kcalPer100g: 100, isLocal: true, perServing: true),
  // ── Nando's ───────────────────────────────────────────────────
  OffProduct(name: "Nando's 1/4 Chicken",                   kcalPer100g: 221, isLocal: true, perServing: true),
  OffProduct(name: "Nando's 1/2 Chicken",                   kcalPer100g: 442, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Whole Chicken",                  kcalPer100g: 884, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chicken Burger",                 kcalPer100g: 466, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Double Chicken Burger",          kcalPer100g: 686, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chicken Wrap",                   kcalPer100g: 393, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chicken Pitta",                  kcalPer100g: 441, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chicken Thigh (1 pc)",           kcalPer100g: 234, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chicken Breast Fillet",          kcalPer100g: 174, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Peri Chips",                     kcalPer100g: 361, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Peri Chips (large)",             kcalPer100g: 487, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Macho Peas",                     kcalPer100g: 173, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Coleslaw",                       kcalPer100g: 192, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Peri-Peri Rice",                 kcalPer100g: 275, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Halloumi Sticks",                kcalPer100g: 334, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Garlic Bread",                   kcalPer100g: 282, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Supergrain Salad",               kcalPer100g: 313, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Bottomless Soft Drink",          kcalPer100g: 130, isLocal: true, perServing: true),
  // ── Greggs ────────────────────────────────────────────────────
  OffProduct(name: 'Greggs Sausage Roll',                    kcalPer100g: 311, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Vegan Sausage Roll',              kcalPer100g: 311, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Steak Bake',                      kcalPer100g: 408, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken Bake',                    kcalPer100g: 430, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Cheese & Onion Bake',             kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Sausage, Cheese & Egg Baguette',  kcalPer100g: 442, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Bacon & Cheese Wrap',             kcalPer100g: 357, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Sausage & Egg Roll',              kcalPer100g: 371, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken Caeser & Bacon Baguette', kcalPer100g: 374, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Tuna Crunch Baguette',            kcalPer100g: 416, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken Club Baguette',           kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Yum Yum',                         kcalPer100g: 329, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Custard Cream Doughnut',          kcalPer100g: 288, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Iced Doughnut',                   kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Belgian Bun',                     kcalPer100g: 352, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Cheese Savoury Baguette',         kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken Tikka Baguette',          kcalPer100g: 332, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Latte (medium)',                   kcalPer100g: 134, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Sausage Roll x2 meal deal',       kcalPer100g: 622, isLocal: true, perServing: true),
  // ── Subway ────────────────────────────────────────────────────
  OffProduct(name: 'Subway 6" Italian BMT',                  kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Footlong Italian BMT',            kcalPer100g: 760, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Chicken Teriyaki',             kcalPer100g: 330, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Footlong Chicken Teriyaki',       kcalPer100g: 660, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Meatball Marinara',            kcalPer100g: 416, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Footlong Meatball Marinara',      kcalPer100g: 832, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Tuna',                         kcalPer100g: 350, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Steak & Cheese',               kcalPer100g: 365, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Spicy Italian',                kcalPer100g: 455, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Turkey Breast',                kcalPer100g: 280, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Veggie Delite',                kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" BLT',                          kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" BBQ Pulled Pork',              kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Chicken & Bacon Ranch Melt 6"',   kcalPer100g: 468, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Cookies x1',                      kcalPer100g: 210, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Chips',                           kcalPer100g: 230, isLocal: true, perServing: true),
  // ── Domino's ──────────────────────────────────────────────────
  OffProduct(name: "Domino's Margherita (1 slice, medium)",  kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Pepperoni (1 slice, medium)",   kcalPer100g: 210, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Chicken Feast (1 slice, M)",    kcalPer100g: 195, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Texas BBQ (1 slice, M)",        kcalPer100g: 205, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Mighty Meaty (1 slice, M)",     kcalPer100g: 225, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Veggie Supreme (1 slice, M)",   kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Margherita (whole medium)",     kcalPer100g: 1440,isLocal: true, perServing: true),
  OffProduct(name: "Domino's Pepperoni (whole medium)",      kcalPer100g: 1680,isLocal: true, perServing: true),
  OffProduct(name: "Domino's Garlic Bread",                  kcalPer100g: 282, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Chicken Kickers x8",            kcalPer100g: 349, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Wedges (regular)",              kcalPer100g: 349, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Cookie Dough",                  kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Stuffed Crust (1 slice, M)",    kcalPer100g: 260, isLocal: true, perServing: true),
  // ── Starbucks & Costa ─────────────────────────────────────────
  OffProduct(name: 'Starbucks Latte (tall, whole milk)',     kcalPer100g: 150, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Latte (grande, whole milk)',   kcalPer100g: 220, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Latte (venti, whole milk)',    kcalPer100g: 280, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Cappuccino (grande)',          kcalPer100g: 140, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Flat White (tall)',            kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Vanilla Latte (grande)',       kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Caramel Macchiato (grande)',   kcalPer100g: 250, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Frappuccino Caramel (grande)', kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Frappuccino Mocha (grande)',   kcalPer100g: 400, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Hot Chocolate (grande)',       kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Caramel Flan',                 kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Chocolate Cake Pop',           kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Latte (medium, whole milk)',       kcalPer100g: 185, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Latte (large, whole milk)',        kcalPer100g: 234, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Flat White (medium)',              kcalPer100g: 134, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Cappuccino (medium)',              kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Caramel Latte (medium)',           kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Hot Chocolate (medium)',           kcalPer100g: 349, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Frostino (medium)',                kcalPer100g: 355, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Toastie Cheese & Ham',             kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Blueberry Muffin',                 kcalPer100g: 457, isLocal: true, perServing: true),
  // ── Jollibee ──────────────────────────────────────────────────
  OffProduct(name: 'Jollibee Chickenjoy (1 piece)',          kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Chickenjoy (2 pieces)',         kcalPer100g: 760, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Chickenjoy (6 pieces)',         kcalPer100g: 2280,isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Jolly Spaghetti',               kcalPer100g: 430, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Yumburger',                     kcalPer100g: 350, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Champ Burger',                  kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Chicken Sandwich',              kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Spicy Chicken Sandwich',        kcalPer100g: 440, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Jolly Hotdog',                  kcalPer100g: 345, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Peach Mango Pie',               kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Regular Fries',                 kcalPer100g: 250, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Large Fries',                   kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Burger Steak',                  kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Chicken Rice (1 pc meal)',      kcalPer100g: 630, isLocal: true, perServing: true),
  // ── Burger King ───────────────────────────────────────────────
  OffProduct(name: 'Burger King Whopper',                    kcalPer100g: 657, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Double Whopper',             kcalPer100g: 847, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Whopper with Cheese',        kcalPer100g: 710, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Chicken Royale',             kcalPer100g: 497, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Plant-Based Royale',         kcalPer100g: 467, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Cheeseburger',               kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Double Cheeseburger',        kcalPer100g: 465, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King BBQ Bacon Burger',           kcalPer100g: 560, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Medium Fries',               kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Large Fries',                kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Onion Rings (medium)',       kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Mozzarella Sticks x4',       kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Chocolate Sundae',           kcalPer100g: 290, isLocal: true, perServing: true),
  // ── Five Guys ─────────────────────────────────────────────────
  OffProduct(name: 'Five Guys Little Cheeseburger',          kcalPer100g: 554, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Cheeseburger',                 kcalPer100g: 840, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Little Hamburger',             kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Hamburger',                    kcalPer100g: 700, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Little Bacon Burger',          kcalPer100g: 560, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Bacon Cheeseburger',           kcalPer100g: 920, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Hot Dog',                      kcalPer100g: 465, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Veggie Sandwich',              kcalPer100g: 440, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Regular Fries',                kcalPer100g: 526, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Large Fries',                  kcalPer100g: 953, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Cajun Fries (regular)',        kcalPer100g: 531, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Milkshake (regular)',          kcalPer100g: 630, isLocal: true, perServing: true),
  // ── Wagamama ──────────────────────────────────────────────────
  OffProduct(name: 'Wagamama Chicken Katsu Curry',           kcalPer100g: 836, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Ramen (chicken)',               kcalPer100g: 503, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Ramen (prawn)',                 kcalPer100g: 468, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Yaki Udon',                     kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Gyoza (6 pcs)',                 kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Pad Thai',                      kcalPer100g: 714, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Firecracker (chicken)',         kcalPer100g: 758, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Chilli Squid',                  kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Bang Bang Cauliflower',         kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Rice Side',                     kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Edamame',                       kcalPer100g: 100, isLocal: true, perServing: true),
  // ── Pret a Manger ─────────────────────────────────────────────
  OffProduct(name: 'Pret Chicken Avocado Sandwich',          kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Tuna Crunch Baguette',              kcalPer100g: 451, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Egg & Cress Sandwich',              kcalPer100g: 355, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Almond Croissant',                  kcalPer100g: 433, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Cheese & Ham Toastie',              kcalPer100g: 371, isLocal: true, perServing: true),
  OffProduct(name: 'Pret BLT Sandwich',                      kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Hummus & Falafel Wrap',             kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Mac & Cheese',                      kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Porridge (plain)',                   kcalPer100g: 285, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Bircher Muesli',                    kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Chicken Caesar Wrap',               kcalPer100g: 465, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Dark Chocolate Brownie',            kcalPer100g: 330, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Latte (oat milk, medium)',          kcalPer100g: 160, isLocal: true, perServing: true),
  // ── Taco Bell ─────────────────────────────────────────────────
  OffProduct(name: 'Taco Bell Crunchy Taco',                kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Soft Taco',                   kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Crunchy Taco Supreme',        kcalPer100g: 195, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Soft Taco Supreme',           kcalPer100g: 210, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Spicy Potato Soft Taco',      kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chicken Burrito',             kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Bean Burrito',                kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Beef Burrito Supreme',        kcalPer100g: 440, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Spicy Beef Burrito',          kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chicken Burrito Supreme',     kcalPer100g: 400, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Crunch Wrap Supreme',         kcalPer100g: 530, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chicken Quesadilla',          kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chalupa Supreme (chicken)',   kcalPer100g: 460, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Mexican Pizza',               kcalPer100g: 540, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Nachos BellGrande',           kcalPer100g: 740, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Nachos',                      kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cheesy Fiesta Potatoes',      kcalPer100g: 220, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Mexi Fries (regular)',        kcalPer100g: 310, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Mexi Fries (large)',          kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cinnabon Delights (2)',       kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cinnabon Delights (12)',      kcalPer100g: 930, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Loaded Potato Griller',       kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cheesy Roll Up',              kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Mountain Dew Baja Blast (M)', kcalPer100g: 290, isLocal: true, perServing: true),
  // ── Indian takeaway ───────────────────────────────────────────
  OffProduct(name: 'Chicken Tikka Masala (restaurant)',     kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Butter Chicken (restaurant)',           kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Lamb Rogan Josh (restaurant)',          kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Biryani (restaurant)',          kcalPer100g: 650, isLocal: true, perServing: true),
  OffProduct(name: 'Pilau Rice (restaurant portion)',       kcalPer100g: 300, isLocal: true, perServing: true),
  OffProduct(name: 'Plain Naan',                            kcalPer100g: 317, isLocal: true, perServing: true),
  OffProduct(name: 'Garlic Naan',                           kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Onion Bhaji (1 piece)',                 kcalPer100g: 120, isLocal: true, perServing: true),
  OffProduct(name: 'Samosa (1 piece)',                      kcalPer100g: 155, isLocal: true, perServing: true),
  OffProduct(name: 'Poppadom (1 piece)',                    kcalPer100g: 50,  isLocal: true, perServing: true),
  // ── Chinese takeaway ──────────────────────────────────────────
  OffProduct(name: 'Egg Fried Rice (Chinese takeaway)',     kcalPer100g: 450, isLocal: true, perServing: true),
  OffProduct(name: 'Sweet & Sour Chicken (Chinese)',        kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Beef Chow Mein (Chinese takeaway)',     kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Spring Rolls (2 pieces)',               kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Prawn Crackers (portion)',              kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Dim Sum / Dumplings (4 pieces)',        kcalPer100g: 160, isLocal: true, perServing: true),
  // ── Fish & chips / kebab ──────────────────────────────────────
  OffProduct(name: 'Fish & Chips (chip shop, full)',        kcalPer100g: 950, isLocal: true, perServing: true),
  OffProduct(name: 'Chip shop chips (regular portion)',     kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Battered cod (chip shop)',              kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Doner Kebab (full portion)',            kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Shawarma wrap',                 kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Lamb Shish Kebab',                      kcalPer100g: 480, isLocal: true, perServing: true),
  // ── Pizza ─────────────────────────────────────────────────────
  OffProduct(name: 'Pizza Express Margherita (1 slice)',    kcalPer100g: 174, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Margherita (1 slice, med)',   kcalPer100g: 200, isLocal: true, perServing: true),
  // ── Breakfast ─────────────────────────────────────────────────
  OffProduct(name: 'Full English Breakfast',                kcalPer100g: 807, isLocal: true, perServing: true),
  OffProduct(name: 'McDonald\'s Egg McMuffin',              kcalPer100g: 286, isLocal: true, perServing: true),
  OffProduct(name: 'McDonald\'s Hash Brown',                kcalPer100g: 150, isLocal: true, perServing: true),
  OffProduct(name: 'Pork sausage (grilled)',                kcalPer100g: 217, isLocal: true),
  OffProduct(name: 'Scrambled eggs (2 eggs)',               kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Fried egg (1 egg)',                     kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Corn Flakes (40g serving)',             kcalPer100g: 152, isLocal: true, perServing: true),
  OffProduct(name: 'Weetabix (2 biscuits)',                 kcalPer100g: 136, isLocal: true, perServing: true),
  OffProduct(name: 'Porridge made with water (bowl)',       kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Granola (45g serving)',                 kcalPer100g: 194, isLocal: true, perServing: true),
  OffProduct(name: 'Croissant (plain)',                     kcalPer100g: 231, isLocal: true, perServing: true),
  OffProduct(name: 'Bagel (plain)',                         kcalPer100g: 245, isLocal: true, perServing: true),
  OffProduct(name: 'Crumpet (1)',                           kcalPer100g: 80,  isLocal: true, perServing: true),
  // ── Extra proteins ────────────────────────────────────────────
  OffProduct(name: 'Chicken wings (per wing, cooked)',      kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Lamb chops (grilled)',                  kcalPer100g: 254, isLocal: true),
  OffProduct(name: 'Ham (sliced)',                          kcalPer100g: 107, isLocal: true),
  OffProduct(name: 'Chorizo',                               kcalPer100g: 455, isLocal: true),
  OffProduct(name: 'Tofu (firm)',                           kcalPer100g: 76,  isLocal: true),
  OffProduct(name: 'Halloumi',                              kcalPer100g: 321, isLocal: true),
  OffProduct(name: 'Mozzarella',                            kcalPer100g: 280, isLocal: true),
  OffProduct(name: 'Feta cheese',                           kcalPer100g: 264, isLocal: true),
  OffProduct(name: 'Lentils (cooked)',                      kcalPer100g: 116, isLocal: true),
  OffProduct(name: 'Chickpeas (cooked)',                    kcalPer100g: 164, isLocal: true),
  OffProduct(name: 'Kidney beans (cooked)',                 kcalPer100g: 127, isLocal: true),
  OffProduct(name: 'Edamame beans',                        kcalPer100g: 122, isLocal: true),
  // ── Extra carbs ───────────────────────────────────────────────
  OffProduct(name: 'Pitta bread (1)',                       kcalPer100g: 165, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla chips (30g serving)',          kcalPer100g: 155, isLocal: true, perServing: true),
  OffProduct(name: 'Couscous (cooked)',                     kcalPer100g: 112, isLocal: true),
  OffProduct(name: 'Quinoa (cooked)',                       kcalPer100g: 120, isLocal: true),
  OffProduct(name: 'Baked potato (medium)',                 kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Jacket potato with cheese',             kcalPer100g: 420, isLocal: true, perServing: true),
  // ── Extra veg ─────────────────────────────────────────────────
  OffProduct(name: 'Peas (frozen, cooked)',                 kcalPer100g: 69,  isLocal: true),
  OffProduct(name: 'Green beans',                          kcalPer100g: 31,  isLocal: true),
  OffProduct(name: 'Bell pepper',                          kcalPer100g: 31,  isLocal: true),
  OffProduct(name: 'Cauliflower',                          kcalPer100g: 25,  isLocal: true),
  OffProduct(name: 'Mushrooms',                            kcalPer100g: 22,  isLocal: true),
  OffProduct(name: 'Courgette',                            kcalPer100g: 17,  isLocal: true),
  OffProduct(name: 'Asparagus',                            kcalPer100g: 20,  isLocal: true),
  OffProduct(name: 'Kale',                                 kcalPer100g: 49,  isLocal: true),
  OffProduct(name: 'Leek',                                 kcalPer100g: 61,  isLocal: true),
  OffProduct(name: 'Celery',                               kcalPer100g: 16,  isLocal: true),
  OffProduct(name: 'Butternut squash (roasted)',           kcalPer100g: 45,  isLocal: true),
  OffProduct(name: 'Edamame / Frozen peas',                kcalPer100g: 81,  isLocal: true),
  // ── Extra fruit ───────────────────────────────────────────────
  OffProduct(name: 'Grapes',                               kcalPer100g: 69,  isLocal: true),
  OffProduct(name: 'Mango',                                kcalPer100g: 60,  isLocal: true),
  OffProduct(name: 'Pineapple',                            kcalPer100g: 50,  isLocal: true),
  OffProduct(name: 'Watermelon',                           kcalPer100g: 30,  isLocal: true),
  OffProduct(name: 'Kiwi',                                 kcalPer100g: 61,  isLocal: true),
  OffProduct(name: 'Pear',                                 kcalPer100g: 57,  isLocal: true),
  OffProduct(name: 'Peach',                                kcalPer100g: 39,  isLocal: true),
  OffProduct(name: 'Cherries',                             kcalPer100g: 50,  isLocal: true),
  OffProduct(name: 'Pomegranate seeds',                    kcalPer100g: 83,  isLocal: true),
  OffProduct(name: 'Lemon',                                kcalPer100g: 29,  isLocal: true),
  // ── Snacks ────────────────────────────────────────────────────
  OffProduct(name: 'Digestive biscuit (1)',                kcalPer100g: 71,  isLocal: true, perServing: true),
  OffProduct(name: 'Hobnob (1)',                           kcalPer100g: 93,  isLocal: true, perServing: true),
  OffProduct(name: 'Rice cake (1 plain)',                  kcalPer100g: 35,  isLocal: true, perServing: true),
  OffProduct(name: 'Popcorn (plain, 30g serving)',         kcalPer100g: 110, isLocal: true, perServing: true),
  OffProduct(name: 'Mixed nuts (30g serving)',             kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Cashew nuts',                          kcalPer100g: 553, isLocal: true),
  OffProduct(name: 'Walnuts',                              kcalPer100g: 654, isLocal: true),
  OffProduct(name: 'Hummus (3 tbsp)',                      kcalPer100g: 100, isLocal: true, perServing: true),
  // ── Drinks (non-alcoholic) ────────────────────────────────────
  OffProduct(name: 'Orange juice (200ml glass)',           kcalPer100g: 94,  isLocal: true, perServing: true),
  OffProduct(name: 'Apple juice (200ml glass)',            kcalPer100g: 94,  isLocal: true, perServing: true),
  OffProduct(name: 'Coca-Cola (330ml can)',                kcalPer100g: 139, isLocal: true, perServing: true),
  OffProduct(name: 'Diet Coke (330ml can)',                kcalPer100g: 1,   isLocal: true, perServing: true),
  OffProduct(name: 'Lucozade Energy (380ml bottle)',       kcalPer100g: 266, isLocal: true, perServing: true),
  OffProduct(name: 'Ribena (250ml carton)',                kcalPer100g: 108, isLocal: true, perServing: true),
  OffProduct(name: 'Red Bull (250ml can)',                 kcalPer100g: 113, isLocal: true, perServing: true),
  OffProduct(name: 'Monster Energy (500ml can)',           kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Oat milk (200ml)',                     kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Almond milk (200ml)',                  kcalPer100g: 50,  isLocal: true, perServing: true),
  // ── Alcohol ───────────────────────────────────────────────────
  OffProduct(name: 'Beer — pint (568ml, 4% lager)',        kcalPer100g: 227, isLocal: true, perServing: true),
  OffProduct(name: 'Beer — bottle (330ml, 4% lager)',      kcalPer100g: 132, isLocal: true, perServing: true),
  OffProduct(name: 'Wine — glass (175ml white/red)',       kcalPer100g: 133, isLocal: true, perServing: true),
  OffProduct(name: 'Prosecco (125ml glass)',               kcalPer100g: 86,  isLocal: true, perServing: true),
  OffProduct(name: 'Vodka shot (25ml)',                    kcalPer100g: 56,  isLocal: true, perServing: true),
  OffProduct(name: 'Gin & Tonic (25ml gin + 150ml tonic)',kcalPer100g: 108, isLocal: true, perServing: true),
  OffProduct(name: 'Whisky shot (25ml)',                   kcalPer100g: 56,  isLocal: true, perServing: true),
  OffProduct(name: 'Guinness (pint)',                      kcalPer100g: 210, isLocal: true, perServing: true),
  // ── Condiments & sauces ───────────────────────────────────────
  OffProduct(name: 'Tomato ketchup (tbsp)',                kcalPer100g: 15,  isLocal: true, perServing: true),
  OffProduct(name: 'Mayonnaise (tbsp)',                    kcalPer100g: 94,  isLocal: true, perServing: true),
  OffProduct(name: 'BBQ sauce (tbsp)',                     kcalPer100g: 29,  isLocal: true, perServing: true),
  OffProduct(name: 'Hot sauce (tsp)',                      kcalPer100g: 5,   isLocal: true, perServing: true),
  OffProduct(name: 'Soy sauce (tbsp)',                     kcalPer100g: 9,   isLocal: true, perServing: true),
  OffProduct(name: 'Ranch dressing (2 tbsp)',              kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Olive oil (1 tbsp)',                   kcalPer100g: 119, isLocal: true, perServing: true),
  // ── Supermarket / ready meals ─────────────────────────────────
  OffProduct(name: 'Heinz Baked Beans (half can)',         kcalPer100g: 148, isLocal: true, perServing: true),
  OffProduct(name: 'Heinz Tomato Soup (can)',              kcalPer100g: 190, isLocal: true, perServing: true),
  OffProduct(name: 'Pot Noodle (standard)',                kcalPer100g: 300, isLocal: true, perServing: true),
  OffProduct(name: 'Rustlers Burger (microwave)',          kcalPer100g: 395, isLocal: true, perServing: true),

  // ── More McDonald's ───────────────────────────────────────────
  OffProduct(name: "McDonald's McSpicy Burger",            kcalPer100g: 476, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McRib",                     kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Strawberry Milkshake (medium)", kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Apple Pie",                 kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Pancakes & Syrup",          kcalPer100g: 423, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Sausage & Egg McMuffin",    kcalPer100g: 400, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Hot Chocolate (medium)",    kcalPer100g: 282, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Latte (medium)",            kcalPer100g: 134, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Small Fries",               kcalPer100g: 230, isLocal: true, perServing: true),

  // ── More KFC ──────────────────────────────────────────────────
  OffProduct(name: 'KFC Tower Burger',                     kcalPer100g: 508, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Supercharger Burger',              kcalPer100g: 544, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Twister Wrap',                     kcalPer100g: 418, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Mini Fillet Burger',               kcalPer100g: 255, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Corn on the Cob',                  kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'KFC Coleslaw (regular)',               kcalPer100g: 134, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Boneless Banquet (box meal)',      kcalPer100g: 1200,isLocal: true, perServing: true),

  // ── More Greggs ───────────────────────────────────────────────
  OffProduct(name: 'Greggs Festive Bake',                  kcalPer100g: 496, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Cheese & Onion Bake',           kcalPer100g: 403, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Jam Doughnut',                  kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chocolate Muffin',              kcalPer100g: 365, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Belgian Bun',                   kcalPer100g: 316, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken & Bacon Roll',          kcalPer100g: 345, isLocal: true, perServing: true),

  // ── More Subway ───────────────────────────────────────────────
  OffProduct(name: 'Subway 6" Steak & Cheese',             kcalPer100g: 360, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Veggie Delite',              kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" BLT',                        kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Footlong Meatball Marinara',    kcalPer100g: 832, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Cookie',                        kcalPer100g: 220, isLocal: true, perServing: true),

  // ── Popeyes ───────────────────────────────────────────────────
  OffProduct(name: 'Popeyes Classic Chicken Sandwich',     kcalPer100g: 700, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Spicy Chicken Sandwich',       kcalPer100g: 700, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Chicken Tenders (3pc)',        kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Regular Fries',                kcalPer100g: 290, isLocal: true, perServing: true),

  // ── Krispy Kreme ──────────────────────────────────────────────
  OffProduct(name: 'Krispy Kreme Original Glazed',         kcalPer100g: 190, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Chocolate Glazed',        kcalPer100g: 240, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Strawberry Sprinkles',    kcalPer100g: 230, isLocal: true, perServing: true),

  // ── Tim Hortons ───────────────────────────────────────────────
  OffProduct(name: 'Tim Hortons Double Double (medium)',   kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Timbit (1 glazed)',        kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Chicken Sandwich',         kcalPer100g: 520, isLocal: true, perServing: true),

  // ── Itsu ──────────────────────────────────────────────────────
  OffProduct(name: 'Itsu Chicken Katsu Curry',             kcalPer100g: 450, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Rainbow Roll (8pc)',              kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Miso Soup',                       kcalPer100g: 50,  isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Edamame',                         kcalPer100g: 100, isLocal: true, perServing: true),

  // ── Leon ──────────────────────────────────────────────────────
  OffProduct(name: 'Leon Chicken Burger',                  kcalPer100g: 412, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Falafel Mezze',                   kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Chicken & Chorizo Box',           kcalPer100g: 490, isLocal: true, perServing: true),

  // ── Pizza ─────────────────────────────────────────────────────
  OffProduct(name: "Papa John's Margherita (1 slice, med)",kcalPer100g: 195, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Pepperoni (1 slice, med)", kcalPer100g: 225, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Express Pollo Pesto',            kcalPer100g: 672, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Express Dough Balls (6pc)',      kcalPer100g: 304, isLocal: true, perServing: true),
  OffProduct(name: 'Zizzi Rustica Chicken',                kcalPer100g: 740, isLocal: true, perServing: true),

  // ── Sushi / Japanese ──────────────────────────────────────────
  OffProduct(name: 'California Roll (6 pieces)',           kcalPer100g: 250, isLocal: true, perServing: true),
  OffProduct(name: 'Salmon Nigiri (2 pieces)',             kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Tuna Maki Roll (6 pieces)',            kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Prawn Tempura Roll (6 pieces)',        kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Ramen (chicken broth, bowl)',          kcalPer100g: 503, isLocal: true, perServing: true),
  OffProduct(name: 'Miso soup (bowl)',                     kcalPer100g: 36,  isLocal: true, perServing: true),
  OffProduct(name: 'Edamame (100g portion)',               kcalPer100g: 122, isLocal: true, perServing: true),

  // ── Thai ──────────────────────────────────────────────────────
  OffProduct(name: 'Pad Thai (restaurant portion)',        kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Green Curry with Rice (restaurant)',   kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Tom Yum Soup (bowl)',                  kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Satay (3 skewers)',            kcalPer100g: 320, isLocal: true, perServing: true),

  // ── Mexican ───────────────────────────────────────────────────
  OffProduct(name: 'Chicken Fajitas (home, 2 wraps)',      kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Beef Burrito (restaurant)',            kcalPer100g: 650, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Quesadilla',                   kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Guacamole (3 tbsp)',                   kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Salsa (3 tbsp)',                       kcalPer100g: 25,  isLocal: true, perServing: true),
  OffProduct(name: 'Nachos with cheese (portion)',         kcalPer100g: 480, isLocal: true, perServing: true),

  // ── Middle Eastern ────────────────────────────────────────────
  OffProduct(name: 'Falafel wrap',                         kcalPer100g: 450, isLocal: true, perServing: true),
  OffProduct(name: 'Shakshuka (2 eggs)',                   kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Tzatziki (3 tbsp)',                    kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Tabbouleh salad (portion)',            kcalPer100g: 160, isLocal: true, perServing: true),

  // ── More Indian takeaway ──────────────────────────────────────
  OffProduct(name: 'Chicken Jalfrezi (restaurant)',        kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Lamb Korma (restaurant)',              kcalPer100g: 560, isLocal: true, perServing: true),
  OffProduct(name: 'Prawn Balti (restaurant)',             kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Palak Paneer (restaurant)',            kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Dal Makhani (restaurant)',             kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Tikka (starter)',              kcalPer100g: 250, isLocal: true, perServing: true),
  OffProduct(name: 'Mixed Grill (restaurant)',             kcalPer100g: 680, isLocal: true, perServing: true),

  // ── More Chinese takeaway ─────────────────────────────────────
  OffProduct(name: 'Kung Pao Chicken (Chinese)',           kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Lemon Chicken (Chinese)',              kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Prawn Fried Rice (Chinese)',           kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Singapore Noodles (Chinese)',          kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Crispy Duck with Pancakes',            kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Beef & Black Bean (Chinese)',          kcalPer100g: 450, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Chow Mein (Chinese)',          kcalPer100g: 490, isLocal: true, perServing: true),

  // ── Home cooking mains ────────────────────────────────────────
  OffProduct(name: 'Spaghetti Bolognese (home portion)',   kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Pasta Carbonara (home portion)',       kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: 'Pasta with Pesto (home portion)',      kcalPer100g: 540, isLocal: true, perServing: true),
  OffProduct(name: 'Mac and Cheese (home portion)',        kcalPer100g: 560, isLocal: true, perServing: true),
  OffProduct(name: 'Shepherd\'s Pie (home portion)',       kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Cottage Pie (home portion)',           kcalPer100g: 500, isLocal: true, perServing: true),
  OffProduct(name: 'Lasagna (home portion)',               kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Chilli con Carne with Rice (home)',    kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Beef Stew (home portion)',             kcalPer100g: 450, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Casserole (home portion)',     kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Roast Chicken Dinner (full plate)',    kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Sunday Roast Beef (full plate)',       kcalPer100g: 880, isLocal: true, perServing: true),
  OffProduct(name: 'Fish Pie (home portion)',              kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken & Mushroom Pie',               kcalPer100g: 450, isLocal: true, perServing: true),
  OffProduct(name: 'Stir Fry Chicken & Veg with Rice',     kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Fried Rice (home)',                    kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Noodles with Chicken (home)',          kcalPer100g: 420, isLocal: true, perServing: true),

  // ── Roast dinner sides ────────────────────────────────────────
  OffProduct(name: 'Roast potatoes (3 medium)',            kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Mashed potato (portion)',              kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Yorkshire pudding (1)',                kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Stuffing ball (1)',                    kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Gravy (3 tbsp)',                       kcalPer100g: 45,  isLocal: true, perServing: true),

  // ── Sandwiches & wraps (home) ─────────────────────────────────
  OffProduct(name: 'BLT sandwich (homemade)',              kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Cheese & Ham toastie',                 kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Prawn mayo sandwich',                  kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Cheese ploughman\'s sandwich',         kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Egg mayo sandwich',                    kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Avocado toast (2 slices)',             kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Cheese on toast (2 slices)',           kcalPer100g: 320, isLocal: true, perServing: true),

  // ── More breakfast ────────────────────────────────────────────
  OffProduct(name: 'Kellogg\'s Special K (40g serving)',   kcalPer100g: 152, isLocal: true, perServing: true),
  OffProduct(name: 'Shreddies (45g serving)',              kcalPer100g: 165, isLocal: true, perServing: true),
  OffProduct(name: 'Crunchy Nut Cornflakes (40g serving)', kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Frosties (40g serving)',               kcalPer100g: 148, isLocal: true, perServing: true),
  OffProduct(name: 'Cheerios (30g serving)',               kcalPer100g: 113, isLocal: true, perServing: true),
  OffProduct(name: 'Alpen Muesli (45g serving)',           kcalPer100g: 171, isLocal: true, perServing: true),
  OffProduct(name: 'Overnight oats (jar, full)',           kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Pancakes (2 medium, no topping)',      kcalPer100g: 220, isLocal: true, perServing: true),
  OffProduct(name: 'French toast (2 slices)',              kcalPer100g: 290, isLocal: true, perServing: true),

  // ── More proteins ─────────────────────────────────────────────
  OffProduct(name: 'Smoked salmon (100g)',                 kcalPer100g: 142, isLocal: true),
  OffProduct(name: 'Mackerel (fillet, cooked)',            kcalPer100g: 239, isLocal: true),
  OffProduct(name: 'Sardines (canned in oil)',             kcalPer100g: 208, isLocal: true),
  OffProduct(name: 'Sea bass (fillet, cooked)',            kcalPer100g: 124, isLocal: true),
  OffProduct(name: 'Haddock (fillet, cooked)',             kcalPer100g: 100, isLocal: true),
  OffProduct(name: 'King prawns (cooked)',                 kcalPer100g: 99,  isLocal: true),
  OffProduct(name: 'Scallops (cooked)',                    kcalPer100g: 111, isLocal: true),
  OffProduct(name: 'Duck breast (cooked)',                 kcalPer100g: 201, isLocal: true),
  OffProduct(name: 'Lamb mince (cooked)',                  kcalPer100g: 282, isLocal: true),
  OffProduct(name: 'Pork belly (roasted)',                 kcalPer100g: 395, isLocal: true),
  OffProduct(name: 'Beef sirloin steak (grilled)',         kcalPer100g: 219, isLocal: true),
  OffProduct(name: 'Chicken breast (raw)',                 kcalPer100g: 110, isLocal: true),
  OffProduct(name: 'Tofu (silken)',                        kcalPer100g: 55,  isLocal: true),
  OffProduct(name: 'Tempeh',                              kcalPer100g: 192, isLocal: true),
  OffProduct(name: 'Quorn mince',                          kcalPer100g: 100, isLocal: true),
  OffProduct(name: 'Quorn fillet',                         kcalPer100g: 103, isLocal: true),

  // ── More dairy / dairy-free ───────────────────────────────────
  OffProduct(name: 'Double cream (2 tbsp)',                kcalPer100g: 148, isLocal: true, perServing: true),
  OffProduct(name: 'Single cream (2 tbsp)',                kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Crème fraîche (2 tbsp)',               kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Soured cream (2 tbsp)',                kcalPer100g: 50,  isLocal: true, perServing: true),
  OffProduct(name: 'Philadelphia cream cheese (30g)',      kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Skyr (170g pot)',                      kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Quark (150g pot)',                     kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Ice cream vanilla (2 scoops)',         kcalPer100g: 200, isLocal: true, perServing: true),

  // ── Bread / baked ─────────────────────────────────────────────
  OffProduct(name: 'Sourdough bread (slice)',              kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Rye bread (slice)',                    kcalPer100g: 65,  isLocal: true, perServing: true),
  OffProduct(name: 'Ciabatta (small roll)',                kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Focaccia (slice)',                     kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Breadsticks (3)',                      kcalPer100g: 75,  isLocal: true, perServing: true),

  // ── Snacks (more) ─────────────────────────────────────────────
  OffProduct(name: 'Jaffa Cakes (2)',                      kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Bourbon biscuit (1)',                  kcalPer100g: 67,  isLocal: true, perServing: true),
  OffProduct(name: 'Custard cream (1)',                    kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Rich Tea biscuit (1)',                 kcalPer100g: 36,  isLocal: true, perServing: true),
  OffProduct(name: 'Oreo (2 cookies)',                     kcalPer100g: 107, isLocal: true, perServing: true),
  OffProduct(name: 'Flapjack (small)',                     kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Nature Valley bar (1)',                kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Nakd bar (1)',                         kcalPer100g: 134, isLocal: true, perServing: true),
  OffProduct(name: 'Protein bar (generic, 50g)',           kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Peperami (25g)',                       kcalPer100g: 125, isLocal: true, perServing: true),
  OffProduct(name: 'Babybel (1 mini)',                     kcalPer100g: 57,  isLocal: true, perServing: true),
  OffProduct(name: 'Cheese string (1)',                    kcalPer100g: 60,  isLocal: true, perServing: true),

  // ── Chocolate & sweets ────────────────────────────────────────
  OffProduct(name: 'Mars bar',                             kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Bounty (1 bar)',                       kcalPer100g: 139, isLocal: true, perServing: true),
  OffProduct(name: 'Crunchie bar',                         kcalPer100g: 171, isLocal: true, perServing: true),
  OffProduct(name: 'Flake bar',                            kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Wispa bar',                            kcalPer100g: 155, isLocal: true, perServing: true),
  // ── Hot drinks ────────────────────────────────────────────────
  OffProduct(name: 'Tea with semi-skimmed milk (mug)',     kcalPer100g: 20,  isLocal: true, perServing: true),
  OffProduct(name: 'Black coffee (mug)',                   kcalPer100g: 2,   isLocal: true, perServing: true),
  OffProduct(name: 'Cappuccino (café, medium)',            kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Americano (café, medium)',             kcalPer100g: 15,  isLocal: true, perServing: true),
  OffProduct(name: 'Espresso (single)',                    kcalPer100g: 5,   isLocal: true, perServing: true),
  OffProduct(name: 'Hot chocolate (mug, made with milk)',  kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Matcha latte (medium, oat milk)',      kcalPer100g: 150, isLocal: true, perServing: true),

  // ── More soft drinks ──────────────────────────────────────────
  OffProduct(name: 'Fanta Orange (330ml can)',             kcalPer100g: 139, isLocal: true, perServing: true),
  OffProduct(name: 'Sprite / 7UP (330ml can)',             kcalPer100g: 139, isLocal: true, perServing: true),
  OffProduct(name: 'Irn-Bru (330ml can)',                  kcalPer100g: 136, isLocal: true, perServing: true),
  OffProduct(name: 'Innocent Smoothie (250ml)',            kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Tropicana OJ (250ml)',                 kcalPer100g: 113, isLocal: true, perServing: true),
  OffProduct(name: 'Coconut water (330ml)',                kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Protein shake (ready-made, 330ml)',    kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Coca-Cola (500ml bottle)',             kcalPer100g: 210, isLocal: true, perServing: true),

  // ── More alcohol ──────────────────────────────────────────────
  OffProduct(name: 'Cider — pint (568ml, Strongbow)',      kcalPer100g: 227, isLocal: true, perServing: true),
  OffProduct(name: 'WKD Blue (275ml)',                     kcalPer100g: 165, isLocal: true, perServing: true),
  OffProduct(name: 'Aperol Spritz (glass)',                kcalPer100g: 125, isLocal: true, perServing: true),
  OffProduct(name: 'Mojito (glass)',                       kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Pimm\'s & lemonade (glass)',           kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Rum & Coke (single)',                  kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Baileys (50ml)',                       kcalPer100g: 163, isLocal: true, perServing: true),
  OffProduct(name: 'Guinness (pint)',                      kcalPer100g: 210, isLocal: true, perServing: true),
  OffProduct(name: 'Corona (330ml)',                       kcalPer100g: 148, isLocal: true, perServing: true),
  OffProduct(name: 'Heineken (330ml)',                     kcalPer100g: 139, isLocal: true, perServing: true),
  OffProduct(name: 'Peroni (330ml)',                       kcalPer100g: 136, isLocal: true, perServing: true),
  OffProduct(name: 'Kopparberg Strawberry & Lime (500ml)', kcalPer100g: 260, isLocal: true, perServing: true),

  // ── More sauces / condiments ──────────────────────────────────
  OffProduct(name: 'Brown sauce / HP (tbsp)',              kcalPer100g: 20,  isLocal: true, perServing: true),
  OffProduct(name: 'Mustard (tsp)',                        kcalPer100g: 10,  isLocal: true, perServing: true),
  OffProduct(name: 'Pesto (2 tbsp)',                       kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Sriracha (tsp)',                       kcalPer100g: 10,  isLocal: true, perServing: true),
  OffProduct(name: 'Sweet chilli sauce (tbsp)',            kcalPer100g: 35,  isLocal: true, perServing: true),
  OffProduct(name: 'Mango chutney (tbsp)',                 kcalPer100g: 50,  isLocal: true, perServing: true),
  OffProduct(name: 'Raita (3 tbsp)',                       kcalPer100g: 50,  isLocal: true, perServing: true),
  OffProduct(name: 'Tahini (tbsp)',                        kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Cream cheese (tbsp)',                  kcalPer100g: 50,  isLocal: true, perServing: true),
  OffProduct(name: 'Jam / marmalade (tbsp)',               kcalPer100g: 50,  isLocal: true, perServing: true),
  OffProduct(name: 'Honey (tbsp)',                         kcalPer100g: 64,  isLocal: true, perServing: true),
  OffProduct(name: 'Nutella (tbsp)',                       kcalPer100g: 100, isLocal: true, perServing: true),

  // ── Cooking oils & fats ───────────────────────────────────────
  OffProduct(name: 'Butter (tbsp / 14g)',                  kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Coconut oil (tbsp)',                   kcalPer100g: 117, isLocal: true, perServing: true),
  OffProduct(name: 'Rapeseed oil (tbsp)',                  kcalPer100g: 124, isLocal: true, perServing: true),
  OffProduct(name: 'Sesame oil (tsp)',                     kcalPer100g: 40,  isLocal: true, perServing: true),

  // ── Supermarket / cupboard staples ───────────────────────────
  OffProduct(name: 'Chopped tomatoes (can, 400g)',         kcalPer100g: 76,  isLocal: true, perServing: true),
  OffProduct(name: 'Coconut milk (half can, 200ml)',       kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Instant noodles (1 pack cooked)',      kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Heinz Cream of Tomato Soup (can)',     kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Cup-a-Soup (1 sachet)',                kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Microwave rice pouch (250g)',          kcalPer100g: 325, isLocal: true, perServing: true),
  OffProduct(name: 'Microwave pasta pouch (300g)',         kcalPer100g: 330, isLocal: true, perServing: true),

  // ── Gym / health supplements ─────────────────────────────────
  OffProduct(name: 'Whey protein (1 scoop, 30g)',          kcalPer100g: 113, isLocal: true, perServing: true),
  OffProduct(name: 'Mass gainer shake (1 serving)',        kcalPer100g: 400, isLocal: true, perServing: true),
  OffProduct(name: 'Creatine (1 tsp, negligible kcal)',    kcalPer100g: 5,   isLocal: true, perServing: true),
  OffProduct(name: 'BCAA powder (1 scoop)',                kcalPer100g: 20,  isLocal: true, perServing: true),

  // ── More vegetables ───────────────────────────────────────────
  OffProduct(name: 'Brussels sprouts',                     kcalPer100g: 43,  isLocal: true),
  OffProduct(name: 'Parsnip (roasted)',                    kcalPer100g: 100, isLocal: true),
  OffProduct(name: 'Beetroot (cooked)',                    kcalPer100g: 44,  isLocal: true),
  OffProduct(name: 'Artichoke (cooked)',                   kcalPer100g: 47,  isLocal: true),
  OffProduct(name: 'Pak choi',                             kcalPer100g: 13,  isLocal: true),
  OffProduct(name: 'Spring onion',                         kcalPer100g: 32,  isLocal: true),
  OffProduct(name: 'Aubergine',                            kcalPer100g: 25,  isLocal: true),
  OffProduct(name: 'Turnip',                               kcalPer100g: 28,  isLocal: true),
  OffProduct(name: 'Radish',                               kcalPer100g: 16,  isLocal: true),
  OffProduct(name: 'Rocket',                               kcalPer100g: 25,  isLocal: true),
  OffProduct(name: 'Watercress',                           kcalPer100g: 22,  isLocal: true),
  OffProduct(name: 'Iceberg lettuce',                      kcalPer100g: 14,  isLocal: true),
  OffProduct(name: 'Red cabbage',                          kcalPer100g: 31,  isLocal: true),
  OffProduct(name: 'White cabbage',                        kcalPer100g: 27,  isLocal: true),
  OffProduct(name: 'Tenderstem broccoli',                  kcalPer100g: 35,  isLocal: true),
  OffProduct(name: 'Baby spinach',                         kcalPer100g: 23,  isLocal: true),
  OffProduct(name: 'Sugar snap peas',                      kcalPer100g: 42,  isLocal: true),
  OffProduct(name: 'Mangetout',                            kcalPer100g: 32,  isLocal: true),
  OffProduct(name: 'Broad beans',                          kcalPer100g: 48,  isLocal: true),
  OffProduct(name: 'Swede (mashed)',                       kcalPer100g: 56,  isLocal: true),
  OffProduct(name: 'Celeriac',                             kcalPer100g: 42,  isLocal: true),
  OffProduct(name: 'Fennel',                               kcalPer100g: 31,  isLocal: true),
  OffProduct(name: 'Butterhead lettuce',                   kcalPer100g: 15,  isLocal: true),

  // ── More fruit ────────────────────────────────────────────────
  OffProduct(name: 'Passion fruit (1)',                    kcalPer100g: 17,  isLocal: true, perServing: true),
  OffProduct(name: 'Dragon fruit (100g)',                  kcalPer100g: 60,  isLocal: true),
  OffProduct(name: 'Lychee',                               kcalPer100g: 66,  isLocal: true),
  OffProduct(name: 'Papaya (100g)',                        kcalPer100g: 43,  isLocal: true),
  OffProduct(name: 'Guava',                                kcalPer100g: 68,  isLocal: true),
  OffProduct(name: 'Plum (1)',                             kcalPer100g: 46,  isLocal: true, perServing: true),
  OffProduct(name: 'Nectarine (1)',                        kcalPer100g: 44,  isLocal: true, perServing: true),
  OffProduct(name: 'Apricot (1)',                          kcalPer100g: 20,  isLocal: true, perServing: true),
  OffProduct(name: 'Fig (1 fresh)',                        kcalPer100g: 37,  isLocal: true, perServing: true),
  OffProduct(name: 'Dates (3)',                            kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Raisins (30g)',                        kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Dried mango (30g)',                    kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Prunes (3)',                           kcalPer100g: 60,  isLocal: true, perServing: true),
  OffProduct(name: 'Cranberries (dried, 30g)',             kcalPer100g: 93,  isLocal: true, perServing: true),
  OffProduct(name: 'Raspberries',                          kcalPer100g: 52,  isLocal: true),
  OffProduct(name: 'Blackberries',                         kcalPer100g: 43,  isLocal: true),
  OffProduct(name: 'Blackcurrants',                        kcalPer100g: 28,  isLocal: true),
  OffProduct(name: 'Melon (honeydew)',                     kcalPer100g: 36,  isLocal: true),
  OffProduct(name: 'Cantaloupe melon',                     kcalPer100g: 34,  isLocal: true),
  OffProduct(name: 'Pomelo',                               kcalPer100g: 38,  isLocal: true),
  OffProduct(name: 'Tangerine / satsuma (1)',              kcalPer100g: 35,  isLocal: true, perServing: true),
  OffProduct(name: 'Grapefruit (half)',                    kcalPer100g: 42,  isLocal: true, perServing: true),

  // ── More grains / pulses ──────────────────────────────────────
  OffProduct(name: 'Bulgur wheat (cooked)',                kcalPer100g: 83,  isLocal: true),
  OffProduct(name: 'Barley (cooked)',                      kcalPer100g: 123, isLocal: true),
  OffProduct(name: 'Polenta (cooked)',                     kcalPer100g: 71,  isLocal: true),
  OffProduct(name: 'Noodles — egg (cooked)',               kcalPer100g: 138, isLocal: true),
  OffProduct(name: 'Noodles — rice (cooked)',              kcalPer100g: 109, isLocal: true),
  OffProduct(name: 'Basmati rice (cooked)',                kcalPer100g: 138, isLocal: true),
  OffProduct(name: 'Jasmine rice (cooked)',                kcalPer100g: 130, isLocal: true),
  OffProduct(name: 'Black beans (cooked)',                 kcalPer100g: 132, isLocal: true),
  OffProduct(name: 'Butter beans (cooked)',                kcalPer100g: 103, isLocal: true),
  OffProduct(name: 'Green lentils (cooked)',               kcalPer100g: 116, isLocal: true),
  OffProduct(name: 'Red lentils (cooked)',                 kcalPer100g: 100, isLocal: true),
  OffProduct(name: 'Split peas (cooked)',                  kcalPer100g: 118, isLocal: true),

  // ── More nuts & seeds ─────────────────────────────────────────
  OffProduct(name: 'Pistachios (30g)',                     kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Macadamia nuts (30g)',                 kcalPer100g: 204, isLocal: true, perServing: true),
  OffProduct(name: 'Hazelnuts (30g)',                      kcalPer100g: 188, isLocal: true, perServing: true),
  OffProduct(name: 'Pumpkin seeds (30g)',                  kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Sunflower seeds (30g)',                kcalPer100g: 174, isLocal: true, perServing: true),
  OffProduct(name: 'Flaxseeds / linseeds (tbsp)',          kcalPer100g: 55,  isLocal: true, perServing: true),
  OffProduct(name: 'Chia seeds (tbsp)',                    kcalPer100g: 69,  isLocal: true, perServing: true),
  OffProduct(name: 'Hemp seeds (3 tbsp)',                  kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Almond butter (tbsp)',                 kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Cashew butter (tbsp)',                 kcalPer100g: 94,  isLocal: true, perServing: true),
  OffProduct(name: 'Brazil nuts (30g)',                    kcalPer100g: 196, isLocal: true, perServing: true),
  OffProduct(name: 'Pecan nuts (30g)',                     kcalPer100g: 207, isLocal: true, perServing: true),

  // ── More seafood ──────────────────────────────────────────────
  OffProduct(name: 'Crab meat (100g)',                     kcalPer100g: 97,  isLocal: true),
  OffProduct(name: 'Mussels (cooked)',                     kcalPer100g: 86,  isLocal: true),
  OffProduct(name: 'Clams (cooked)',                       kcalPer100g: 148, isLocal: true),
  OffProduct(name: 'Squid / calamari (fried)',             kcalPer100g: 175, isLocal: true),
  OffProduct(name: 'Lobster (cooked)',                     kcalPer100g: 89,  isLocal: true),
  OffProduct(name: 'Trout (cooked)',                       kcalPer100g: 190, isLocal: true),
  OffProduct(name: 'Tuna steak (grilled)',                 kcalPer100g: 184, isLocal: true),
  OffProduct(name: 'Pollock (cooked)',                     kcalPer100g: 92,  isLocal: true),
  OffProduct(name: 'Tilapia (cooked)',                     kcalPer100g: 128, isLocal: true),

  // ── Indian breads & extras ────────────────────────────────────
  OffProduct(name: 'Roti / chapati (1)',                   kcalPer100g: 120, isLocal: true, perServing: true),
  OffProduct(name: 'Paratha (1)',                          kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Puri (1)',                             kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Dosa (1 plain)',                       kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Idli (2)',                             kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Aloo Gobi (portion)',                  kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Saag Aloo (portion)',                  kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Chana Masala (portion)',               kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Lamb Vindaloo (restaurant)',           kcalPer100g: 540, isLocal: true, perServing: true),
  OffProduct(name: 'Fish Curry (restaurant)',              kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Bhindi Masala / Okra (portion)',       kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Raita (full portion)',                 kcalPer100g: 90,  isLocal: true, perServing: true),

  // ── Korean ────────────────────────────────────────────────────
  OffProduct(name: 'Bibimbap (bowl)',                      kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Korean Fried Chicken (portion)',       kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Kimchi (portion)',                     kcalPer100g: 50,  isLocal: true, perServing: true),
  OffProduct(name: 'Japchae noodles (portion)',            kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Bao bun with pork belly (1)',          kcalPer100g: 280, isLocal: true, perServing: true),

  // ── Greek / Mediterranean ─────────────────────────────────────
  OffProduct(name: 'Moussaka (portion)',                   kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Spanakopita (slice)',                  kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Greek salad (restaurant)',             kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Souvlaki wrap',                        kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Kleftiko — lamb (restaurant)',         kcalPer100g: 580, isLocal: true, perServing: true),

  // ── West African / Caribbean ──────────────────────────────────
  OffProduct(name: 'Jollof rice (portion)',                kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Puff puff (3 pieces)',                 kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Suya (skewer, 100g)',                  kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Egusi soup (portion)',                 kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Pounded yam (portion)',                kcalPer100g: 330, isLocal: true, perServing: true),
  OffProduct(name: 'Eba / garri (portion)',                kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Jerk chicken (portion)',               kcalPer100g: 360, isLocal: true, perServing: true),
  OffProduct(name: 'Rice & peas (portion)',                kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Plantain (fried, 100g)',               kcalPer100g: 180, isLocal: true),
  OffProduct(name: 'Scotch bonnet pepper (1)',             kcalPer100g: 5,   isLocal: true, perServing: true),

  // ── Desserts ──────────────────────────────────────────────────
  OffProduct(name: 'Tiramisu (portion)',                   kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Cheesecake (slice)',                   kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Chocolate brownie',                    kcalPer100g: 350, isLocal: true, perServing: true),
  OffProduct(name: 'Sticky toffee pudding (portion)',      kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Apple crumble (portion)',              kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Chocolate lava cake (1)',              kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Crème brûlée (portion)',               kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Panna cotta (portion)',                kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Chocolate mousse (portion)',           kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Eton mess (portion)',                  kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Ice cream sundae (restaurant)',        kcalPer100g: 430, isLocal: true, perServing: true),
  OffProduct(name: 'Sorbet (2 scoops)',                    kcalPer100g: 140, isLocal: true, perServing: true),
  OffProduct(name: 'Custard (100ml)',                      kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: 'Profiteroles (3)',                     kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Baklava (1 piece)',                    kcalPer100g: 150, isLocal: true, perServing: true),
  OffProduct(name: 'Churros (portion)',                    kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Waffles (2, plain)',                   kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Crepe (1, plain)',                     kcalPer100g: 140, isLocal: true, perServing: true),

  // ── Soups ─────────────────────────────────────────────────────
  OffProduct(name: 'Chicken soup (homemade, bowl)',        kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Lentil soup (homemade, bowl)',         kcalPer100g: 210, isLocal: true, perServing: true),
  OffProduct(name: 'Pho (Vietnamese, bowl)',               kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'French onion soup (bowl)',             kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Minestrone soup (bowl)',               kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Cream of mushroom soup (bowl)',        kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Pumpkin soup (bowl)',                  kcalPer100g: 160, isLocal: true, perServing: true),

  // ── Salads ────────────────────────────────────────────────────
  OffProduct(name: 'Caesar salad (restaurant)',            kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Niçoise salad (restaurant)',           kcalPer100g: 280, isLocal: true, perServing: true),
  OffProduct(name: 'Prawn & avocado salad',               kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Caesar wrap',                  kcalPer100g: 420, isLocal: true, perServing: true),

  // ── Meal prep staples ─────────────────────────────────────────
  OffProduct(name: 'Turkey mince (cooked, 100g)',          kcalPer100g: 160, isLocal: true),
  OffProduct(name: 'Chicken breast (batch cooked, 150g)', kcalPer100g: 248, isLocal: true, perServing: true),
  OffProduct(name: 'Hard boiled egg (1)',                  kcalPer100g: 78,  isLocal: true, perServing: true),
  OffProduct(name: 'Meal prep rice + chicken (400g box)',  kcalPer100g: 480, isLocal: true, perServing: true),

  // ── Pizza Hut ─────────────────────────────────────────────────
  OffProduct(name: 'Pizza Hut Margherita (1 slice, medium)',   kcalPer100g: 195, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Pepperoni (1 slice, medium)',    kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut BBQ Chicken (1 slice, medium)',  kcalPer100g: 210, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Veggie (1 slice, medium)',       kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Stuffed Crust (1 slice, M)',     kcalPer100g: 275, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Margherita (whole medium)',      kcalPer100g: 1560,isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Dough Balls x6',                 kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Coleslaw',                       kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Cookie Dough',                   kcalPer100g: 560, isLocal: true, perServing: true),

  // ── Papa John's ───────────────────────────────────────────────
  OffProduct(name: "Papa John's Garden Fresh (1 slice, L)",    kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Pepperoni (1 slice, L)",       kcalPer100g: 220, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's BBQ Chicken Bacon (1 slice)",  kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Garlic & Cheese Dips",         kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Garlic Knots x5",              kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Cinnapie",                     kcalPer100g: 1280,isLocal: true, perServing: true),

  // ── Shake Shack ───────────────────────────────────────────────
  OffProduct(name: 'Shake Shack ShackBurger',                  kcalPer100g: 530, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack SmokeShack',                   kcalPer100g: 650, isLocal: true, perServing: true),
  OffProduct(name: "Shake Shack 'Shroom Burger",               kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Double ShackBurger',           kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Chick\'n Shack',               kcalPer100g: 530, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Fries (regular)',               kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Cheese Fries',                 kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Vanilla Shake',                kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Chocolate Shake',              kcalPer100g: 710, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Concrete (Milk & Cookies)',    kcalPer100g: 870, isLocal: true, perServing: true),

  // ── Tortilla ──────────────────────────────────────────────────
  OffProduct(name: 'Tortilla Chicken Burrito',                 kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Beef Burrito',                    kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Veggie Burrito',                  kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Chicken Burrito Bowl',            kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Chicken Quesadilla',              kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Nachos',                          kcalPer100g: 440, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Chicken Taco',                    kcalPer100g: 210, isLocal: true, perServing: true),

  // ── Byron Burger ──────────────────────────────────────────────
  OffProduct(name: 'Byron Classic Burger',                     kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Byron B-Rex Burger',                       kcalPer100g: 1060,isLocal: true, perServing: true),
  OffProduct(name: 'Byron Courgette & Feta Burger',            kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Fries (regular)',                     kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Onion Rings',                        kcalPer100g: 310, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Chicken Burger',                     kcalPer100g: 540, isLocal: true, perServing: true),

  // ── Chipotle ──────────────────────────────────────────────────
  OffProduct(name: 'Chipotle Chicken Burrito',                 kcalPer100g: 745, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Steak Burrito',                   kcalPer100g: 795, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Chicken Burrito Bowl',            kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Chicken Tacos x3',                kcalPer100g: 585, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Chips & Guacamole',               kcalPer100g: 740, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Chicken Quesadilla',              kcalPer100g: 710, isLocal: true, perServing: true),

  // ── Itsu ──────────────────────────────────────────────────────
  OffProduct(name: 'Itsu Chicken Katsu Rice Pot',              kcalPer100g: 441, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Prawn Gyoza x7',                      kcalPer100g: 211, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Chicken Ramen',                       kcalPer100g: 406, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Avocado & Edamame Rice Pot',          kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Salmon Avocado Maki (8 pcs)',         kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Chirashi Salmon Poke Bowl',           kcalPer100g: 487, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Edamame',                             kcalPer100g: 100, isLocal: true, perServing: true),

  // ── Leon ──────────────────────────────────────────────────────
  OffProduct(name: 'Leon Chicken Burger',                      kcalPer100g: 418, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Smoky BBQ Falafel Wrap',              kcalPer100g: 487, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Crispy Chicken Strips & Fries',       kcalPer100g: 736, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Superfood Salad',                     kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Chicken & Chorizo Box',               kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Falafel & Hummus Box',                kcalPer100g: 465, isLocal: true, perServing: true),

  // ── Popeyes ───────────────────────────────────────────────────
  OffProduct(name: 'Popeyes Classic Chicken Sandwich',         kcalPer100g: 700, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Spicy Chicken Sandwich',           kcalPer100g: 700, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Chicken Leg',                      kcalPer100g: 275, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Chicken Breast',                   kcalPer100g: 440, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Chicken Thigh',                    kcalPer100g: 330, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Chicken Tenders x3',               kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Cajun Fries (regular)',            kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Cajun Fries (large)',              kcalPer100g: 440, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Mac & Cheese',                     kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Coleslaw',                         kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Mashed Potato & Gravy',            kcalPer100g: 180, isLocal: true, perServing: true),

  // ── Krispy Kreme ──────────────────────────────────────────────
  OffProduct(name: 'Krispy Kreme Original Glazed',             kcalPer100g: 190, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Chocolate Glazed',            kcalPer100g: 240, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Strawberry Glazed',           kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Chocolate Dream',             kcalPer100g: 285, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Caramel Latte',               kcalPer100g: 280, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Cookies & Kreme',             kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Dozens x12',                  kcalPer100g: 2880,isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Mini Doughnuts x6',           kcalPer100g: 570, isLocal: true, perServing: true),

  // ── Tim Hortons ───────────────────────────────────────────────
  OffProduct(name: 'Tim Hortons Original Blend Coffee (M)',    kcalPer100g: 20,  isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Double Double (M)',            kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons French Vanilla (M)',           kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Iced Capp (medium)',           kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Timbiebs (10 pcs)',            kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Honey Cruller',                kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons BELT Sandwich',                kcalPer100g: 530, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Chicken Sandwich',             kcalPer100g: 470, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Chicken Wrap',                 kcalPer100g: 390, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Hash Brown',                   kcalPer100g: 100, isLocal: true, perServing: true),

  // ── Morley's ──────────────────────────────────────────────────
  OffProduct(name: "Morley's Chicken Fillet Burger",           kcalPer100g: 430, isLocal: true, perServing: true),
  OffProduct(name: "Morley's 2 Piece & Chips",                 kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: "Morley's 3 Piece & Chips",                 kcalPer100g: 1100,isLocal: true, perServing: true),
  OffProduct(name: "Morley's Chicken Strips x3",               kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: "Morley's Wings x6",                        kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: "Morley's Chips (regular)",                 kcalPer100g: 350, isLocal: true, perServing: true),

  // ── Chicken Cottage / TFC / AFC ───────────────────────────────
  OffProduct(name: 'Chicken Cottage Fillet Burger',            kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Chicken Cottage 2 Piece Meal & Chips',     kcalPer100g: 850, isLocal: true, perServing: true),
  OffProduct(name: 'TFC (The Fried Chicken) Bucket 6 pcs',     kcalPer100g: 1380,isLocal: true, perServing: true),
  OffProduct(name: 'AFC (American Fried Chicken) 2 pcs',       kcalPer100g: 580, isLocal: true, perServing: true),

  // ── Wingstop ──────────────────────────────────────────────────
  OffProduct(name: 'Wingstop Classic Wings x6',                kcalPer100g: 540, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Classic Wings x10',               kcalPer100g: 900, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Boneless Wings x6',               kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Chicken Tender Strips x5',        kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Cajun Fries (regular)',           kcalPer100g: 345, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Cajun Fries (large)',             kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Voodoo Fries',                    kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Ranch Dip',                       kcalPer100g: 90,  isLocal: true, perServing: true),

  // ── Zizzi / Bella Italia / Ask Italian ────────────────────────
  OffProduct(name: 'Zizzi Rustica Pizza (whole)',              kcalPer100g: 1050,isLocal: true, perServing: true),
  OffProduct(name: 'Zizzi Pasta Pollo Pesto',                  kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Zizzi Tiramisu',                           kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Bella Italia Spaghetti Bolognese',         kcalPer100g: 740, isLocal: true, perServing: true),
  OffProduct(name: 'Bella Italia Lasagne',                     kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Ask Italian Pollo Pesto Pasta',            kcalPer100g: 740, isLocal: true, perServing: true),

  // ── Harvester / Toby Carvery ──────────────────────────────────
  OffProduct(name: 'Harvester Rotisserie Chicken (half)',      kcalPer100g: 630, isLocal: true, perServing: true),
  OffProduct(name: 'Harvester Classic Burger',                 kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: 'Toby Carvery Roast Dinner (small carvery)',kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: 'Toby Carvery Roast Dinner (regular)',      kcalPer100g: 980, isLocal: true, perServing: true),
  OffProduct(name: 'Toby Carvery Roast Dinner (large)',        kcalPer100g: 1250,isLocal: true, perServing: true),
  OffProduct(name: 'Toby Carvery Yorkshire Pudding',           kcalPer100g: 100, isLocal: true, perServing: true),

  // ── Wetherspoons ──────────────────────────────────────────────
  OffProduct(name: 'Wetherspoons Full English Breakfast',      kcalPer100g: 1200,isLocal: true, perServing: true),
  OffProduct(name: 'Wetherspoons Cheese & Tomato Pizza',       kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Wetherspoons Burger & Chips',              kcalPer100g: 1050,isLocal: true, perServing: true),
  OffProduct(name: 'Wetherspoons Fish & Chips',                kcalPer100g: 1100,isLocal: true, perServing: true),
  OffProduct(name: 'Wetherspoons Club Sandwich',               kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Wetherspoons Curry (chicken)',              kcalPer100g: 980, isLocal: true, perServing: true),
  OffProduct(name: 'Wetherspoons Pint Carling',                kcalPer100g: 189, isLocal: true, perServing: true),

  // ── Noodle Box / Chopstix ─────────────────────────────────────
  OffProduct(name: 'Chopstix Chicken Noodle Box (regular)',    kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Chopstix Chicken Noodle Box (large)',      kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Chopstix Chicken Fried Rice',              kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Chopstix Duck Spring Rolls x2',            kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Chopstix Prawn Toast x3',                  kcalPer100g: 230, isLocal: true, perServing: true),

  // ── Caffè Nero ────────────────────────────────────────────────
  OffProduct(name: 'Caffè Nero Latte (medium)',                kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Cappuccino (medium)',           kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Flat White',                    kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Mocha (medium)',                kcalPer100g: 285, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Iced Latte (medium)',           kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Almond Croissant',              kcalPer100g: 428, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Panini Chicken Melt',           kcalPer100g: 480, isLocal: true, perServing: true),

  // ── Morrisons / Asda / Tesco café ────────────────────────────
  OffProduct(name: 'Morrisons Café Full English',              kcalPer100g: 1050,isLocal: true, perServing: true),
  OffProduct(name: 'Morrisons Café Jacket Potato & Beans',     kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Asda Café Full Breakfast',                 kcalPer100g: 980, isLocal: true, perServing: true),
  OffProduct(name: 'Tesco Meal Deal (sandwich + drink + snack)',kcalPer100g: 580, isLocal: true, perServing: true),

  // ── Deliveroo / Uber Eats generic ────────────────────────────
  OffProduct(name: 'Kebab Chicken Shish (wrap)',               kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Kebab Lamb Doner (large wrap)',            kcalPer100g: 980, isLocal: true, perServing: true),
  OffProduct(name: 'Kebab Mixed Grill (restaurant)',           kcalPer100g: 1050,isLocal: true, perServing: true),
  OffProduct(name: 'Shawarma Chicken Wrap',                    kcalPer100g: 540, isLocal: true, perServing: true),
  OffProduct(name: 'Shawarma Lamb Wrap',                       kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Chinese Takeaway Sweet & Sour Chicken',    kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: 'Chinese Takeaway Salt & Pepper Chips',     kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Chinese Takeaway Prawn Crackers (bag)',    kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Chinese Takeaway Beef Chow Mein',          kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Chinese Takeaway Egg Fried Rice',          kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Naan Bread',               kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Garlic Naan',              kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Saag Aloo',                kcalPer100g: 280, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Dhal Makhani',             kcalPer100g: 310, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Prawn Bhuna',              kcalPer100g: 350, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Lamb Bhuna',               kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Onion Bhaji x2',           kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Samosa x2 (veg)',          kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Indian Takeaway Mango Lassi',              kcalPer100g: 180, isLocal: true, perServing: true),

  // ── Taco Bell full UK menu ─────────────────────────────────────
  OffProduct(name: 'Taco Bell Volcano Burrito',               kcalPer100g: 545, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Beefy Melt Burrito',            kcalPer100g: 530, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cheesy Gordita Crunch (chick)', kcalPer100g: 500, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cheesy Gordita Crunch (beef)',  kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Grande Nachos Box',             kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chicken Power Bowl',            kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Beef Power Bowl',               kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Veggie Burrito',                kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Black Bean Burrito',            kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Steak Burrito',                 kcalPer100g: 510, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Ground Beef Taco (crunchy)',    kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Shredded Chicken Soft Taco',   kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Steak Soft Taco',              kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Seasoned Beef Soft Taco',      kcalPer100g: 195, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cheesy Bean & Rice Burrito',   kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chicken Chalupa Supreme',      kcalPer100g: 390, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Beef Chalupa Supreme',         kcalPer100g: 410, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell 7-Layer Burrito',              kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Double Steak Grilled Cheese',  kcalPer100g: 710, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Beef Quesadilla',              kcalPer100g: 530, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chicken Loaded Griller',       kcalPer100g: 340, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Steak Quesadilla',             kcalPer100g: 540, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Fries (regular)',              kcalPer100g: 310, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Fries (large)',                kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Loaded Fries (nacho)',         kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Loaded Fries (spicy)',         kcalPer100g: 590, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Slider Crunchwrap (beef)',     kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Slider Crunchwrap (chicken)',  kcalPer100g: 275, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Crunchwrap Supreme (beef)',    kcalPer100g: 530, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Crunchwrap Supreme (chicken)', kcalPer100g: 505, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cheesy Double Beef Burrito',   kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chips & Cheese Sauce',         kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Chips & Guac',                 kcalPer100g: 510, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Nacho Cheese Sauce (pot)',     kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cinnabon Delights x2',         kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Cinnabon Delights x4',         kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Mexi Fries (regular)',         kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Taco Bell Mexi Fries (large)',           kcalPer100g: 450, isLocal: true, perServing: true),

  // ── Full KFC UK menu ──────────────────────────────────────────
  OffProduct(name: 'KFC Bargain Bucket (8 pcs)',              kcalPer100g: 1840,isLocal: true, perServing: true),
  OffProduct(name: 'KFC Tower Burger (original)',             kcalPer100g: 554, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Twister Wrap',                        kcalPer100g: 428, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Zinger Twister',                      kcalPer100g: 487, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Boneless Feast (1 person)',           kcalPer100g: 1420,isLocal: true, perServing: true),
  OffProduct(name: 'KFC Toasted Twister (BBQ)',               kcalPer100g: 505, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Mac & Cheese',                        kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Supercharger Tower Burger',           kcalPer100g: 683, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Vegan Burger',                        kcalPer100g: 444, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Original Fillet (no bun)',            kcalPer100g: 285, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Gravy Fries (large)',                 kcalPer100g: 496, isLocal: true, perServing: true),
  OffProduct(name: 'KFC BBQ Beans',                           kcalPer100g: 134, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Krushems (Lotus Biscoff)',            kcalPer100g: 468, isLocal: true, perServing: true),
  OffProduct(name: 'KFC Krushems (Oreo)',                     kcalPer100g: 428, isLocal: true, perServing: true),

  // ── Full McDonald's UK menu ───────────────────────────────────
  OffProduct(name: "McDonald's McPlant Burger",               kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Spicy McCrispy",               kcalPer100g: 476, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McRib",                        kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Chicken McShare Box x9",       kcalPer100g: 455, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McFlurry Smarties",            kcalPer100g: 334, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's McFlurry Crunchie",            kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Strawberry Sundae",            kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Hot Fudge Sundae",             kcalPer100g: 282, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Soft Serve (cone)",            kcalPer100g: 136, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Pancakes & Syrup",             kcalPer100g: 442, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Hotcakes with Syrup & Butter", kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Fruit & Fibre Porridge",       kcalPer100g: 327, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Blueberry Muffin",             kcalPer100g: 383, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Chocolate Muffin",             kcalPer100g: 437, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Cadbury McFlurry",             kcalPer100g: 348, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Large Milkshake (chocolate)",  kcalPer100g: 710, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Large Milkshake (vanilla)",    kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: "McDonald's Hot Chocolate (medium)",       kcalPer100g: 234, isLocal: true, perServing: true),

  // ── Full Nando's UK menu ──────────────────────────────────────
  OffProduct(name: "Nando's Chicken Livers",                  kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Hummus & Pitta",                  kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Spicy Mixed Olives",              kcalPer100g: 73,  isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chicken Thigh Strips",            kcalPer100g: 376, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Veggie Burger (Great Imitator)",  kcalPer100g: 420, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chicken Pittas (2)",              kcalPer100g: 686, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Sweet Potato Mash",               kcalPer100g: 286, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Spiced Rice",                     kcalPer100g: 322, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Corn on the Cob",                 kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Portuguese Rice",                 kcalPer100g: 275, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Pineapple & Mint Frozen Yoghurt", kcalPer100g: 207, isLocal: true, perServing: true),
  OffProduct(name: "Nando's Chocolate Mousse Cake",           kcalPer100g: 424, isLocal: true, perServing: true),

  // ── Full Greggs UK menu ───────────────────────────────────────
  OffProduct(name: 'Greggs Cheese & Onion Pasty',             kcalPer100g: 430, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Sausage, Bean & Cheese Melt',      kcalPer100g: 466, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken & Mushroom Slice',         kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Egg & Bacon Roll',                 kcalPer100g: 316, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Cheese & Onion Roll',              kcalPer100g: 338, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Festive Bake',                     kcalPer100g: 466, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Treble Chocolate Muffin',          kcalPer100g: 476, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chocolate Eclair',                 kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Jam Doughnut',                     kcalPer100g: 234, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken Tikka Wrap',               kcalPer100g: 361, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Smoky Bacon & Cheese Flatbread',   kcalPer100g: 425, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Chicken & Stuffing Baguette',      kcalPer100g: 408, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Prawn Marie Rose Sandwich',        kcalPer100g: 337, isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Hot Coffee (medium)',              kcalPer100g: 93,  isLocal: true, perServing: true),
  OffProduct(name: 'Greggs Oat Cookies (2)',                  kcalPer100g: 192, isLocal: true, perServing: true),

  // ── Full Subway UK menu ───────────────────────────────────────
  OffProduct(name: 'Subway 6" Chicken & Bacon Ranch',         kcalPer100g: 468, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Honey Mustard Chicken',         kcalPer100g: 310, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Veggie Patty',                  kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Steak & Cheese (toasted)',      kcalPer100g: 365, isLocal: true, perServing: true),
  OffProduct(name: 'Subway 6" Pizza Sub',                     kcalPer100g: 416, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Meatball Marinara Footlong',       kcalPer100g: 832, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Protein Bowl (chicken teriyaki)',  kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Chocolate Chip Cookie',            kcalPer100g: 210, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Double Chocolate Chip Cookie',     kcalPer100g: 220, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Hash Browns x3',                   kcalPer100g: 165, isLocal: true, perServing: true),
  OffProduct(name: 'Subway Egg & Cheese (6")',                kcalPer100g: 320, isLocal: true, perServing: true),

  // ── Full Domino's UK menu ─────────────────────────────────────
  OffProduct(name: "Domino's BBQ Americano (1 slice M)",      kcalPer100g: 215, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Meateor (1 slice M)",            kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Farmhouse (1 slice M)",          kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: "Domino's New Yorker (1 slice L)",         kcalPer100g: 285, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Texas BBQ (whole medium)",       kcalPer100g: 1640,isLocal: true, perServing: true),
  OffProduct(name: "Domino's Mighty Meaty (whole medium)",    kcalPer100g: 1800,isLocal: true, perServing: true),
  OffProduct(name: "Domino's Cheesy Garlic Bread",            kcalPer100g: 352, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Chicken Strippers x5",           kcalPer100g: 348, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Loaded Cheesy Dip",              kcalPer100g: 100, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Stuffed Crust Cheese (whole M)", kcalPer100g: 2100,isLocal: true, perServing: true),
  OffProduct(name: "Domino's Ben & Jerry's Cookie Dough",     kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: "Domino's Potato Wedges",                  kcalPer100g: 349, isLocal: true, perServing: true),

  // ── Full Burger King UK menu ──────────────────────────────────
  OffProduct(name: 'Burger King Bacon King',                  kcalPer100g: 1150,isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Smoky BBQ Crispy Chicken',    kcalPer100g: 601, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Crispy Chicken Burger',       kcalPer100g: 497, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Plant-Based Whopper',         kcalPer100g: 630, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King XL Bacon Cheeseburger',       kcalPer100g: 713, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Triple Whopper',              kcalPer100g: 1160,isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Chilli Cheese Bites (9 pcs)', kcalPer100g: 338, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Chocolate Brownie Sundae',    kcalPer100g: 357, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Large Onion Rings',           kcalPer100g: 464, isLocal: true, perServing: true),
  OffProduct(name: 'Burger King Fanta Orange (medium)',       kcalPer100g: 165, isLocal: true, perServing: true),

  // ── Pizza Hut full UK menu ────────────────────────────────────
  OffProduct(name: 'Pizza Hut Chicken Supreme (1 slice M)',   kcalPer100g: 215, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Mighty Meaty (1 slice M)',      kcalPer100g: 240, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Hawaiian (1 slice M)',          kcalPer100g: 200, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Veggie Supreme (1 slice M)',    kcalPer100g: 185, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Hot & Spicy (1 slice M)',       kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Margherita (whole large)',      kcalPer100g: 2240,isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Chips (portion)',               kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Loaded Wedges',                 kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Chicken Wings x5',              kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Lava Cake',                     kcalPer100g: 350, isLocal: true, perServing: true),
  OffProduct(name: 'Pizza Hut Ice Cream Factory (1 scoop)',   kcalPer100g: 130, isLocal: true, perServing: true),

  // ── Pret full menu ────────────────────────────────────────────
  OffProduct(name: 'Pret Mature Cheddar & Pickle Baguette',   kcalPer100g: 466, isLocal: true, perServing: true),
  OffProduct(name: 'Pret No Bread Protein Pot (tuna)',        kcalPer100g: 288, isLocal: true, perServing: true),
  OffProduct(name: 'Pret No Bread Egg Protein Pot',           kcalPer100g: 234, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Chicken Pesto Pasta',                kcalPer100g: 487, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Spicy Tuna Protein Pot',             kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Falafel & Hummus Wrap',              kcalPer100g: 487, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Vegan Coconut Chicken Noodle Soup',  kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Chicken Soup',                       kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Raspberry & Oat Yoghurt',            kcalPer100g: 269, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Pain au Chocolat',                   kcalPer100g: 374, isLocal: true, perServing: true),
  OffProduct(name: 'Pret Raspberry & Vanilla Cake',           kcalPer100g: 453, isLocal: true, perServing: true),

  // ── Full Wagamama menu ────────────────────────────────────────
  OffProduct(name: 'Wagamama Chilli Beef Ramen',              kcalPer100g: 621, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Yasai Katsu Curry (veg)',        kcalPer100g: 762, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Tofu Katsu Curry',               kcalPer100g: 714, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Duck Ramen',                     kcalPer100g: 583, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Prawn Katsu Curry',              kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Wok-Fried Greens',               kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Mochi Ice Cream (1 piece)',      kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Chicken Itame',                  kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Wagamama Mixed Tempura',                  kcalPer100g: 395, isLocal: true, perServing: true),

  // ── Itsu full menu ────────────────────────────────────────────
  OffProduct(name: 'Itsu Chicken Katsu Bento Box',            kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Rainbow Roll (8 pcs)',               kcalPer100g: 318, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Dragon Roll (8 pcs)',                kcalPer100g: 348, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Chicken Gyoza x6',                   kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Veggie Gyoza x6',                    kcalPer100g: 195, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Miso Soup',                          kcalPer100g: 35,  isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Avocado & Brown Rice Sushi',         kcalPer100g: 288, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Chicken Ramen Noodle Soup',          kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Itsu Prawn Noodle Soup',                  kcalPer100g: 338, isLocal: true, perServing: true),

  // ── Leon full menu ────────────────────────────────────────────
  OffProduct(name: 'Leon Original Chicken Burger',            kcalPer100g: 418, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Chicken & Chorizo Box',              kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Smoky BBQ Falafel Wrap',             kcalPer100g: 487, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Crispy Chicken Strips & Fries',      kcalPer100g: 736, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Original Leon Fries',                kcalPer100g: 285, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Sweet Potato Fries',                 kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Coconut & Mango Cake',               kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Leon Chicken & Avocado Wrap',             kcalPer100g: 465, isLocal: true, perServing: true),

  // ── Full Popeyes UK menu ──────────────────────────────────────
  OffProduct(name: 'Popeyes Classic Chicken Sandwich (spicy)',kcalPer100g: 700, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Deluxe Chicken Sandwich',         kcalPer100g: 740, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Chicken Wing x1',                 kcalPer100g: 165, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Chicken Wing x6',                 kcalPer100g: 990, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes 3-piece Tenders',                 kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes 5-piece Tenders',                 kcalPer100g: 665, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Red Beans & Rice',                kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Biscuit',                         kcalPer100g: 280, isLocal: true, perServing: true),
  OffProduct(name: 'Popeyes Large Cajun Fries',               kcalPer100g: 440, isLocal: true, perServing: true),

  // ── Full Five Guys UK menu ────────────────────────────────────
  OffProduct(name: 'Five Guys Little Bacon Cheeseburger',     kcalPer100g: 626, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Bacon Cheeseburger',            kcalPer100g: 920, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Veggie Sandwich',               kcalPer100g: 440, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Grilled Cheese',                kcalPer100g: 430, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Cheese Dog',                    kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Bacon Dog',                     kcalPer100g: 554, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Cajun Fries (large)',           kcalPer100g: 963, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Chocolate Milkshake (large)',   kcalPer100g: 920, isLocal: true, perServing: true),
  OffProduct(name: 'Five Guys Strawberry Shake (large)',      kcalPer100g: 870, isLocal: true, perServing: true),

  // ── Chipotle full menu ────────────────────────────────────────
  OffProduct(name: 'Chipotle Barbacoa Burrito',               kcalPer100g: 820, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Carnitas Burrito',               kcalPer100g: 795, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Sofritas Burrito (vegan)',        kcalPer100g: 695, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Steak Bowl',                     kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Chicken Tacos x3',               kcalPer100g: 585, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Barbacoa Tacos x3',              kcalPer100g: 600, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Guacamole (side)',               kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Tortilla Chips',                 kcalPer100g: 570, isLocal: true, perServing: true),
  OffProduct(name: 'Chipotle Lifestyle Bowl (Paleo)',         kcalPer100g: 595, isLocal: true, perServing: true),

  // ── Tortilla full menu ────────────────────────────────────────
  OffProduct(name: 'Tortilla Steak Burrito',                  kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Pork Burrito',                   kcalPer100g: 650, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Falafel Burrito',                kcalPer100g: 560, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Chicken Quesadilla',             kcalPer100g: 520, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Steak Taco',                     kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Tortilla Pork Taco',                      kcalPer100g: 220, isLocal: true, perServing: true),

  // ── Shake Shack full menu ─────────────────────────────────────
  OffProduct(name: 'Shake Shack Smoke Stack Burger',          kcalPer100g: 710, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Black Truffle Burger',        kcalPer100g: 690, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Veggie Shack',                kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Chick\'n Bites',              kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Lemonade (medium)',           kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Shake Shack Salted Caramel Shake',        kcalPer100g: 740, isLocal: true, perServing: true),

  // ── Jollibee full menu ────────────────────────────────────────
  OffProduct(name: 'Jollibee Spicy Chickenjoy (1 piece)',     kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Spicy Chickenjoy (2 pieces)',    kcalPer100g: 790, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Chicken Sandwich (spicy)',       kcalPer100g: 455, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Double Yumburger',               kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Cheese Yumburger',               kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Palabok Fiesta',                 kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Mango Peach Sundae',             kcalPer100g: 180, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Crisscut Fries',                 kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Sundae Cone',                    kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Jollibee Family Box (8 pcs chicken)',     kcalPer100g: 3040,isLocal: true, perServing: true),

  // ── Krispy Kreme full menu ────────────────────────────────────
  OffProduct(name: 'Krispy Kreme Lemon Glazed',               kcalPer100g: 210, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Raspberry Filled',           kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Custard Filled',             kcalPer100g: 275, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Maple Iced',                 kcalPer100g: 250, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Speculoos',                  kcalPer100g: 330, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Birthday Cake',              kcalPer100g: 345, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Oreo Double Stuf',           kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Krispy Kreme Hot Chocolate (medium)',     kcalPer100g: 290, isLocal: true, perServing: true),

  // ── Tim Hortons full menu ─────────────────────────────────────
  OffProduct(name: 'Tim Hortons Timbiebs x10',                kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Apple Fritter',               kcalPer100g: 280, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Chocolate Dip',               kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Old Fashioned Plain',         kcalPer100g: 260, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Sour Cream Glazed',           kcalPer100g: 310, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Chili (bowl)',                kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Grilled Cheese',              kcalPer100g: 365, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Egg & Cheese Bagel',          kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Tim Hortons Caramel Walnut Cinnamon Roll',kcalPer100g: 410, isLocal: true, perServing: true),

  // ── Starbucks full menu ───────────────────────────────────────
  OffProduct(name: 'Starbucks Iced Latte (grande)',           kcalPer100g: 160, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Iced Caramel Macchiato (venti)',kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Cold Brew (grande)',            kcalPer100g: 5,   isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Pumpkin Spice Latte (grande)',  kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Matcha Latte (grande)',         kcalPer100g: 240, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Chai Latte (grande)',           kcalPer100g: 240, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Mocha (grande)',                kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Lemonade (grande)',             kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Pink Drink (grande)',           kcalPer100g: 139, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Dragon Drink (grande)',         kcalPer100g: 130, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Chestnut Praline Latte (G)',    kcalPer100g: 380, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Lemon Loaf',                    kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Blueberry Muffin',              kcalPer100g: 376, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Birthday Cake Pop',             kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Starbucks Cheese & Marmite Toastie',      kcalPer100g: 383, isLocal: true, perServing: true),

  // ── Costa full menu ───────────────────────────────────────────
  OffProduct(name: 'Costa Iced Latte (medium)',               kcalPer100g: 155, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Oat Latte (medium)',                kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Vanilla Iced Coffee (medium)',      kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Pumpkin Spice Latte (medium)',      kcalPer100g: 348, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Chai Latte (medium)',               kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Chocolate Fudge Cake',              kcalPer100g: 470, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Carrot Cake',                       kcalPer100g: 455, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Panini Tuna Melt',                  kcalPer100g: 465, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Toastie Chicken & Pesto',           kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Protein Pot (egg & chicken)',       kcalPer100g: 275, isLocal: true, perServing: true),
  OffProduct(name: 'Costa Porridge (original)',               kcalPer100g: 285, isLocal: true, perServing: true),

  // ── Caffè Nero full menu ──────────────────────────────────────
  OffProduct(name: 'Caffè Nero Iced Mocha (medium)',          kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Oat Latte (medium)',           kcalPer100g: 165, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Chai Latte (medium)',          kcalPer100g: 253, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Frostino Chocolate (medium)',  kcalPer100g: 395, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Ciabatta Ham & Cheese',        kcalPer100g: 413, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Chocolate Fudge Brownie',      kcalPer100g: 388, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Blueberry Muffin',             kcalPer100g: 455, isLocal: true, perServing: true),
  OffProduct(name: 'Caffè Nero Honey & Almond Flapjack',      kcalPer100g: 418, isLocal: true, perServing: true),

  // ── Wingstop full menu ────────────────────────────────────────
  OffProduct(name: 'Wingstop Classic Wings x8',               kcalPer100g: 720, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Classic Wings x15',              kcalPer100g: 1350,isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Boneless Wings x8',              kcalPer100g: 780, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Boneless Wings x15',             kcalPer100g: 1460,isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Louisiana Rub Wings x6',         kcalPer100g: 505, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Lemon Pepper Wings x6',          kcalPer100g: 540, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Korean Q Wings x6',              kcalPer100g: 525, isLocal: true, perServing: true),
  OffProduct(name: 'Wingstop Cheese Sauce',                   kcalPer100g: 100, isLocal: true, perServing: true),

  // ── Papa John's full menu ─────────────────────────────────────
  OffProduct(name: "Papa John's The Works (1 slice L)",       kcalPer100g: 250, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Chicken & Bacon (1 slice L)", kcalPer100g: 230, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Garden Fresh (1 slice L)",    kcalPer100g: 170, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Margherita (whole medium)",   kcalPer100g: 1480,isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Epic Stuffed Crust (1 slice)",kcalPer100g: 300, isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Jalapeño Popper Dip",         kcalPer100g: 90,  isLocal: true, perServing: true),
  OffProduct(name: "Papa John's Chicken Poppers x10",         kcalPer100g: 455, isLocal: true, perServing: true),

  // ── Byron full menu ───────────────────────────────────────────
  OffProduct(name: 'Byron Skinny Burger',                     kcalPer100g: 365, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Smoky Burger',                      kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Chopped Cheese',                    kcalPer100g: 740, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Loaded Fries',                      kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Sweet Potato Fries',                kcalPer100g: 345, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Courgette & Feta Burger',           kcalPer100g: 490, isLocal: true, perServing: true),
  OffProduct(name: 'Byron Soft Drink (pint)',                 kcalPer100g: 180, isLocal: true, perServing: true),

  // ── Morley's full menu ────────────────────────────────────────
  OffProduct(name: "Morley's 1 Piece Chicken & Chips",        kcalPer100g: 630, isLocal: true, perServing: true),
  OffProduct(name: "Morley's 4 Piece Chicken",                kcalPer100g: 1160,isLocal: true, perServing: true),
  OffProduct(name: "Morley's Spicy Wings x5",                 kcalPer100g: 540, isLocal: true, perServing: true),
  OffProduct(name: "Morley's Chicken Wrap (plain)",           kcalPer100g: 390, isLocal: true, perServing: true),
  OffProduct(name: "Morley's Chicken Wrap (spicy)",           kcalPer100g: 405, isLocal: true, perServing: true),
  OffProduct(name: "Morley's Chicken Nuggets x6",             kcalPer100g: 320, isLocal: true, perServing: true),
  OffProduct(name: "Morley's Large Chips",                    kcalPer100g: 480, isLocal: true, perServing: true),
  OffProduct(name: "Morley's Corn on the Cob",                kcalPer100g: 90,  isLocal: true, perServing: true),

  // ── Noodle Box / Asian chains ─────────────────────────────────
  OffProduct(name: 'Chopstix Beef Noodle Box (regular)',      kcalPer100g: 620, isLocal: true, perServing: true),
  OffProduct(name: 'Chopstix Sweet & Sour Chicken Box',       kcalPer100g: 680, isLocal: true, perServing: true),
  OffProduct(name: 'Chopstix Chicken Chow Mein (regular)',    kcalPer100g: 580, isLocal: true, perServing: true),
  OffProduct(name: 'Chopstix Sesame Prawn Toast x4',          kcalPer100g: 290, isLocal: true, perServing: true),
  OffProduct(name: 'Chopstix Chicken Katsu Rice Box',         kcalPer100g: 680, isLocal: true, perServing: true),
];

// Name → OffProduct lookup for macro backfill (lowercase keys)
final commonFoodsMap = {
  for (final f in _commonFoods) f.name.toLowerCase(): f,
};

const unitGramsMap = {
  'g': 1.0, 'oz': 28.35, 'ml': 1.0,
  'tsp': 5.0, 'tbsp': 15.0, 'cup': 240.0,
};


class HealthSettings {
  HealthSettings({this.kcalGoal, this.proteinTarget, this.fatTarget});
  int? kcalGoal;
  int? proteinTarget;
  int? fatTarget;

  Map<String, dynamic> toJson() => {
    if (kcalGoal != null)      'kcal': kcalGoal,
    if (proteinTarget != null) 'protein': proteinTarget,
    if (fatTarget != null)     'fat': fatTarget,
  };

  factory HealthSettings.fromJson(Map<String, dynamic> j) => HealthSettings(
    kcalGoal:       (j['kcal']    as num?)?.toInt(),
    proteinTarget:  (j['protein'] as num?)?.toInt(),
    fatTarget:      (j['fat']     as num?)?.toInt(),
  );
}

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

Future<OffProduct?> lookupBarcode(String barcode) async {
  if (barcode.trim().isEmpty) return null;
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 8);
  try {
    final uri = Uri.https('world.openfoodfacts.org',
        '/api/v2/product/${barcode.trim()}',
        {'fields': 'product_name,nutriments,image_thumb_url,serving_size'});
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', 'OrlinApp/1.0 - open source personal productivity app');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    if (data['status'] != 1) return null;
    final p = data['product'] as Map<String, dynamic>?;
    if (p == null) return null;
    final name = (p['product_name'] as String?)?.trim() ?? '';
    if (name.isEmpty) return null;
    final nut = p['nutriments'] as Map<String, dynamic>?;
    if (nut == null) return null;
    final k = (nut['energy-kcal_100g'] as num?)?.toDouble() ??
              (nut['energy-kcal'] as num?)?.toDouble();
    if (k == null || k <= 0) return null;
    final img = p['image_thumb_url'] as String?;
    return OffProduct(
      name: name, kcalPer100g: k, imageUrl: img,
      protein: (nut['proteins_100g'] as num?)?.toDouble(),
      carbs: (nut['carbohydrates_100g'] as num?)?.toDouble(),
      fat: (nut['fat_100g'] as num?)?.toDouble(),
      servingGrams: _parseServingGrams(p['serving_size'] as String?),
    );
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

List<OffProduct> searchLocal(String query) {
  final q = query.toLowerCase().trim();
  if (q.isEmpty) return [];
  final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  List<String> _tokens(String name) =>
      name.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();

  // Count how many query words prefix-match a token in the food name.
  int _matchCount(OffProduct f) {
    final name = f.name.toLowerCase();
    if (name.contains(q)) return words.length + 1; // exact phrase bonus
    final tokens = _tokens(name);
    return words.where((w) => tokens.any((t) => t.startsWith(w))).length;
  }

  // Require all words to match; if nothing found, fall back to any single word.
  final threshold = words.length > 1 ? words.length : 1;
  var results = _commonFoods.where((f) => _matchCount(f) >= threshold).toList();
  if (results.isEmpty && words.length > 1) {
    results = _commonFoods.where((f) => _matchCount(f) >= 1).toList();
  }

  results.sort((a, b) {
    final ma = _matchCount(a);
    final mb = _matchCount(b);
    if (ma != mb) return mb - ma; // more matched words first
    final an = a.name.toLowerCase();
    final bn = b.name.toLowerCase();
    if (an.startsWith(q) && !bn.startsWith(q)) return -1;
    if (bn.startsWith(q) && !an.startsWith(q)) return 1;
    final at = _tokens(an); final bt = _tokens(bn);
    final aFirst = at.isNotEmpty && at[0].startsWith(words[0]) ? 0 : 1;
    final bFirst = bt.isNotEmpty && bt[0].startsWith(words[0]) ? 0 : 1;
    if (aFirst != bFirst) return aFirst - bFirst;
    return an.compareTo(bn);
  });
  return results;
}

Future<List<OffProduct>> searchFood(String query, {String? brand}) async {
  if (query.trim().isEmpty) return [];
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 8);
  try {
    final params = <String, String>{
      'search_terms': query.trim(),
      'json': '1',
      'page_size': '100',
      'fields': 'product_name,nutriments,image_front_display_url,image_front_small_url,languages_tags,brands,serving_size',
      'sort_by': 'unique_scans_n',
      'lc': 'en',
    };
    if (brand != null) params['brands'] = brand;
    final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', params);
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', 'OrlinApp/1.0 - open source personal productivity app');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    final products = (data['products'] as List?) ?? [];
    final out = <OffProduct>[];
    for (final p in products) {
      final name = (p['product_name'] as String?)?.trim() ?? '';
      if (name.isEmpty) continue;
      // Skip names containing non-Latin characters (Cyrillic, Arabic, CJK etc.)
      if (name.runes.any((r) => r > 0x024F)) continue;
      final nut = p['nutriments'] as Map<String, dynamic>?;
      if (nut == null) continue;
      final k = (nut['energy-kcal_100g'] as num?)?.toDouble() ??
                (nut['energy-kcal'] as num?)?.toDouble();
      if (k == null || k <= 0) continue;
      final img = (p['image_front_display_url'] as String?)?.isNotEmpty == true
          ? p['image_front_display_url'] as String
          : (p['image_front_small_url'] as String?)?.isNotEmpty == true
              ? p['image_front_small_url'] as String
              : null;
      final servingRaw = p['serving_size'] as String?;
      out.add(OffProduct(
        name: name, kcalPer100g: k, imageUrl: img,
        protein: (nut['proteins_100g'] as num?)?.toDouble(),
        carbs: (nut['carbohydrates_100g'] as num?)?.toDouble(),
        fat: (nut['fat_100g'] as num?)?.toDouble(),
        servingGrams: _parseServingGrams(servingRaw),
        servingName: _parseServingName(servingRaw),
      ));
    }
    return out;
  } catch (_) {
    return [];
  } finally {
    client.close();
  }
}
