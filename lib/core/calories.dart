import 'dominos_menu.dart';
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
    this.brand,         // OFF brands field, comma-separated
    this.code,          // barcode
    this.needsDetails = false, // search hit only: fetch nutrition before logging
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
  final String? brand;
  final String? code;
  final bool needsDetails;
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
final _commonFoods = <OffProduct>[
  ...dominosMenu,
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
  OffProduct(name: 'Turkey breast (cooked)',     kcalPer100g: 155, isLocal: true, protein: 36, carbs: 0, fat: 1.2),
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
  OffProduct(name: 'Potato (boiled)',            kcalPer100g: 87,  isLocal: true, protein: 2.1, carbs: 19.4, fat: 0.1,  servingGrams: 150,  servingName: 'potato'),
  OffProduct(name: 'Sweet potato (boiled)',      kcalPer100g: 90,  isLocal: true, protein: 1.4,  carbs: 20,   fat: 0.1,  servingGrams: 200,  servingName: 'sweet potato'),
  // Fruit & veg
  OffProduct(name: 'Banana',                     kcalPer100g: 89,  isLocal: true, protein: 1.1,  carbs: 23,   fat: 0.3,  servingGrams: 120,  servingName: 'banana'),
  OffProduct(name: 'Apple',                      kcalPer100g: 52,  isLocal: true, protein: 0.3, carbs: 12.3, fat: 0.2,  servingGrams: 180,  servingName: 'apple'),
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
  OffProduct(name: 'Corn / sweetcorn',           kcalPer100g: 86,  isLocal: true, protein: 2.8, carbs: 16.4, fat: 1,  servingGrams: 80,   servingName: 'portion'),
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
  OffProduct(name: 'Salted butter',                   kcalPer100g: 717, isLocal: true, protein: 0.9, carbs: 0.1, fat: 81,   servingGrams: 10,  servingName: 'tsp'),
  OffProduct(name: 'Unsalted butter',                 kcalPer100g: 717, isLocal: true, protein: 0.9, carbs: 0.1, fat: 81,   servingGrams: 10,  servingName: 'tsp'),
  OffProduct(name: 'Butter, 1 tsp (5g)',              kcalPer100g: 36,  isLocal: true, perServing: true, protein: 0,   carbs: 0, fat: 4),
  OffProduct(name: 'Butter, 1 tbsp (15g)',            kcalPer100g: 108, isLocal: true, perServing: true, protein: 0.1, carbs: 0, fat: 12),
  OffProduct(name: 'Cheddar, 1 slice (20g)',          kcalPer100g: 81,  isLocal: true, perServing: true, protein: 5,   carbs: 0, fat: 6.6),
  OffProduct(name: 'Cheddar, grated portion (30g)',   kcalPer100g: 121, isLocal: true, perServing: true, protein: 7.5, carbs: 0, fat: 9.9),
  OffProduct(name: 'Milk, splash in coffee (~30ml)',  kcalPer100g: 14,  isLocal: true, perServing: true, protein: 1,   carbs: 1.4, fat: 0.7),
  OffProduct(name: 'Milk, 1 glass (200ml)',           kcalPer100g: 94,  isLocal: true, perServing: true, protein: 4.9, carbs: 6.9, fat: 5.2),
  OffProduct(name: 'Greek yogurt, small pot (150g)',  kcalPer100g: 146, isLocal: true, perServing: true, protein: 15,  carbs: 6,  fat: 7.5),
  OffProduct(name: 'Greek yogurt, large pot (250g)',  kcalPer100g: 243, isLocal: true, perServing: true, protein: 25,  carbs: 10, fat: 12.5),
  // Fruit portions
  OffProduct(name: 'Banana, 1 small (100g)',          kcalPer100g: 89,  isLocal: true, perServing: true, protein: 1.1, carbs: 23, fat: 0.3),
  OffProduct(name: 'Banana, 1 large (140g)',          kcalPer100g: 125, isLocal: true, perServing: true, protein: 1.5, carbs: 32, fat: 0.4),
  OffProduct(name: 'Apple, 1 medium (150g)',          kcalPer100g: 78,  isLocal: true, perServing: true, protein: 0.4, carbs: 18.5, fat: 0.3),
  OffProduct(name: 'Orange, 1 medium (130g)',         kcalPer100g: 61,  isLocal: true, perServing: true, protein: 1.1, carbs: 14, fat: 0.1),
  OffProduct(name: 'Avocado, 1 whole (170g)',         kcalPer100g: 272, isLocal: true, perServing: true, protein: 3.4, carbs: 15, fat: 25),
  OffProduct(name: 'Avocado, half (85g)',             kcalPer100g: 136, isLocal: true, perServing: true, protein: 1.7, carbs: 7.7, fat: 12.5),
  OffProduct(name: 'Strawberries, handful (80g)',     kcalPer100g: 26,  isLocal: true, perServing: true, protein: 0.6, carbs: 6.4, fat: 0.2),
  OffProduct(name: 'Blueberries, handful (80g)',      kcalPer100g: 46,  isLocal: true, perServing: true, protein: 0.6, carbs: 11, fat: 0.2),
  OffProduct(name: 'Grapes, small bunch (100g)',      kcalPer100g: 69,  isLocal: true, perServing: true, protein: 0.6, carbs: 18, fat: 0.2),
  // Veg & carb portions
  OffProduct(name: 'Potato, 1 medium baked (200g)',   kcalPer100g: 174, isLocal: true, perServing: true, protein: 4.1, carbs: 38.9, fat: 0.2),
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
  OffProduct(name: "McDonald's Big Mac",                    kcalPer100g: 508, isLocal: true, perServing: true, protein: 27, carbs: 47, fat: 27),
  OffProduct(name: "McDonald's Quarter Pounder with Cheese",kcalPer100g: 520, isLocal: true, perServing: true, protein: 31, carbs: 40, fat: 26),
  OffProduct(name: "McDonald's Double Quarter Pounder",     kcalPer100g: 740, isLocal: true, perServing: true, protein: 50, carbs: 49, fat: 43),
  OffProduct(name: "McDonald's McChicken Sandwich",         kcalPer100g: 388, isLocal: true, perServing: true, protein: 22, carbs: 46, fat: 12),
  OffProduct(name: "McDonald's Spicy McChicken",            kcalPer100g: 400, isLocal: true, perServing: true, protein: 22, carbs: 47, fat: 14),
  OffProduct(name: "McDonald's McSpicy Burger",             kcalPer100g: 444, isLocal: true, perServing: true, protein: 26, carbs: 43, fat: 21),
  OffProduct(name: "McDonald's Cheeseburger",               kcalPer100g: 301, isLocal: true, perServing: true, protein: 15, carbs: 31, fat: 13),
  OffProduct(name: "McDonald's Double Cheeseburger",        kcalPer100g: 445, isLocal: true, perServing: true, protein: 26, carbs: 34, fat: 24),
  OffProduct(name: "McDonald's Hamburger",                  kcalPer100g: 253, isLocal: true, perServing: true, protein: 13, carbs: 31, fat: 9),
  OffProduct(name: "McDonald's McFlurry Oreo",              kcalPer100g: 340, isLocal: true, perServing: true, protein: 7, carbs: 55, fat: 10),
  OffProduct(name: "McDonald's McFlurry Caramel",           kcalPer100g: 320, isLocal: true, perServing: true, protein: 7, carbs: 51, fat: 9),
  OffProduct(name: "McDonald's Chicken McNuggets x6",       kcalPer100g: 281, isLocal: true, perServing: true, protein: 15, carbs: 25, fat: 12),
  OffProduct(name: "McDonald's Chicken McNuggets x9",       kcalPer100g: 422, isLocal: true, perServing: true, protein: 23, carbs: 37, fat: 18),
  OffProduct(name: "McDonald's Chicken McNuggets x20",      kcalPer100g: 940, isLocal: true, perServing: true, protein: 52, carbs: 83, fat: 40),
  OffProduct(name: "McDonald's Small Fries",                kcalPer100g: 230, isLocal: true, perServing: true, protein: 3, carbs: 30, fat: 11),
  OffProduct(name: "McDonald's Medium Fries",               kcalPer100g: 337, isLocal: true, perServing: true, protein: 4, carbs: 44, fat: 16),
  OffProduct(name: "McDonald's Large Fries",                kcalPer100g: 444, isLocal: true, perServing: true, protein: 5, carbs: 58, fat: 21),
  OffProduct(name: "McDonald's Filet-O-Fish",               kcalPer100g: 329, isLocal: true, perServing: true, protein: 14, carbs: 37, fat: 14),
  OffProduct(name: "McDonald's Egg McMuffin",               kcalPer100g: 285, isLocal: true, perServing: true, protein: 16, carbs: 28, fat: 12),
  OffProduct(name: "McDonald's Sausage McMuffin with Egg",  kcalPer100g: 433, isLocal: true, perServing: true, protein: 22, carbs: 32, fat: 26),
  OffProduct(name: "McDonald's Big Breakfast",              kcalPer100g: 590, isLocal: true, perServing: true, protein: 28, carbs: 47, fat: 33),
  OffProduct(name: "McDonald's Hash Brown",                 kcalPer100g: 150, isLocal: true, perServing: true, protein: 2, carbs: 18, fat: 8),
  OffProduct(name: "McDonald's Apple Pie",                  kcalPer100g: 253, isLocal: true, perServing: true, protein: 3, carbs: 34, fat: 12),
  OffProduct(name: "McDonald's Strawberry Milkshake (medium)",   kcalPer100g: 490, isLocal: true, perServing: true, protein: 12, carbs: 88, fat: 11),
  OffProduct(name: "McDonald's Vanilla Latte (medium)",          kcalPer100g: 170, isLocal: true, perServing: true, protein: 9, carbs: 22, fat: 6),
  OffProduct(name: "McDonald's Chicken Selects x3",         kcalPer100g: 388, isLocal: true, perServing: true, protein: 26, carbs: 30, fat: 20),
  OffProduct(name: "McDonald's Mozzarella Dippers x3",      kcalPer100g: 173, isLocal: true, perServing: true, protein: 7, carbs: 18, fat: 8),
  // ── KFC ───────────────────────────────────────────────────────
  OffProduct(name: 'KFC Original Recipe Chicken (1 pc)',    kcalPer100g: 229, isLocal: true, perServing: true, protein: 22, carbs: 10, fat: 12),
  OffProduct(name: 'KFC Original Recipe Chicken (2 pcs)',   kcalPer100g: 458, isLocal: true, perServing: true, protein: 44, carbs: 20, fat: 24),
  OffProduct(name: 'KFC Original Recipe Chicken (3 pcs)',   kcalPer100g: 687, isLocal: true, perServing: true, protein: 66, carbs: 30, fat: 36),
  OffProduct(name: 'KFC Hot & Spicy Chicken (1 pc)',        kcalPer100g: 250, isLocal: true, perServing: true, protein: 20, carbs: 11, fat: 13),
  OffProduct(name: 'KFC Zinger Burger',                     kcalPer100g: 450, isLocal: true, perServing: true, protein: 27, carbs: 43, fat: 18),
  OffProduct(name: 'KFC Zinger Tower Burger',               kcalPer100g: 620, isLocal: true, perServing: true, protein: 34, carbs: 55, fat: 27),
  OffProduct(name: 'KFC Fillet Burger',                     kcalPer100g: 394, isLocal: true, perServing: true, protein: 22, carbs: 43, fat: 14),
  OffProduct(name: 'KFC Fillet Tower Burger',               kcalPer100g: 554, isLocal: true, perServing: true, protein: 27, carbs: 55, fat: 23),
  OffProduct(name: 'KFC Supercharger Burger',               kcalPer100g: 480, isLocal: true, perServing: true, protein: 27, carbs: 46, fat: 20),
  OffProduct(name: 'KFC Popcorn Chicken (regular)',         kcalPer100g: 276, isLocal: true, perServing: true, protein: 16, carbs: 22, fat: 12),
  OffProduct(name: 'KFC Popcorn Chicken (large)',           kcalPer100g: 455, isLocal: true, perServing: true, protein: 26, carbs: 37, fat: 20),
  OffProduct(name: 'KFC Chicken Strips x2',                 kcalPer100g: 237, isLocal: true, perServing: true, protein: 20, carbs: 14, fat: 11),
  OffProduct(name: 'KFC Chicken Strips x3',                 kcalPer100g: 356, isLocal: true, perServing: true, protein: 30, carbs: 21, fat: 17),
  OffProduct(name: 'KFC Regular Fries',                     kcalPer100g: 260, isLocal: true, perServing: true, protein: 3, carbs: 38, fat: 11),
  OffProduct(name: 'KFC Large Fries',                       kcalPer100g: 390, isLocal: true, perServing: true, protein: 5, carbs: 57, fat: 17),
  OffProduct(name: 'KFC Gravy',                             kcalPer100g: 86,  isLocal: true, perServing: true, protein: 2, carbs: 12, fat: 3),
  OffProduct(name: 'KFC Coleslaw (regular)',                kcalPer100g: 170, isLocal: true, perServing: true, protein: 1, carbs: 22, fat: 9),
  OffProduct(name: 'KFC Corn Cob',                          kcalPer100g: 93,  isLocal: true, perServing: true, protein: 3, carbs: 17, fat: 2),
  OffProduct(name: 'KFC Gravy Fries',                       kcalPer100g: 346, isLocal: true, perServing: true, protein: 5, carbs: 50, fat: 14),
  OffProduct(name: 'KFC Cheese & Bacon Fries',              kcalPer100g: 405, isLocal: true, perServing: true, protein: 10, carbs: 45, fat: 20),
  OffProduct(name: 'KFC Mini Fillet Burger',                kcalPer100g: 285, isLocal: true, perServing: true, protein: 16, carbs: 28, fat: 12),
  OffProduct(name: 'KFC Mini Fillet x2',                    kcalPer100g: 290, isLocal: true, perServing: true, protein: 18, carbs: 26, fat: 12),
  OffProduct(name: 'KFC Wicked Variety Bucket (8 pcs)',     kcalPer100g: 1980,isLocal: true, perServing: true, protein: 110, carbs: 140, fat: 105),
  OffProduct(name: 'KFC Hash Brown',                        kcalPer100g: 100, isLocal: true, perServing: true, protein: 1.8, carbs: 13.3, fat: 4.4),
  // ── Nando's ───────────────────────────────────────────────────
  OffProduct(name: "Nando's 1/4 Chicken",                   kcalPer100g: 221, isLocal: true, perServing: true, protein: 36, carbs: 1, fat: 9),
  OffProduct(name: "Nando's 1/2 Chicken",                   kcalPer100g: 442, isLocal: true, perServing: true, protein: 72, carbs: 2, fat: 18),
  OffProduct(name: "Nando's Whole Chicken",                  kcalPer100g: 884, isLocal: true, perServing: true, protein: 144, carbs: 4, fat: 36),
  OffProduct(name: "Nando's Chicken Burger",                 kcalPer100g: 466, isLocal: true, perServing: true, protein: 34, carbs: 46, fat: 14),
  OffProduct(name: "Nando's Double Chicken Burger",          kcalPer100g: 686, isLocal: true, perServing: true, protein: 59, carbs: 47, fat: 27),
  OffProduct(name: "Nando's Chicken Wrap",                   kcalPer100g: 393, isLocal: true, perServing: true, protein: 30, carbs: 37, fat: 12),
  OffProduct(name: "Nando's Chicken Pitta",                  kcalPer100g: 441, isLocal: true, perServing: true, protein: 36, carbs: 44, fat: 11),
  OffProduct(name: "Nando's Chicken Thigh (1 pc)",           kcalPer100g: 234, isLocal: true, perServing: true, protein: 27, carbs: 3, fat: 13),
  OffProduct(name: "Nando's Chicken Breast Fillet",          kcalPer100g: 174, isLocal: true, perServing: true, protein: 34, carbs: 3, fat: 4),
  OffProduct(name: "Nando's Peri Chips",                     kcalPer100g: 361, isLocal: true, perServing: true, protein: 5, carbs: 52, fat: 15),
  OffProduct(name: "Nando's Peri Chips (large)",             kcalPer100g: 487, isLocal: true, perServing: true, protein: 7, carbs: 70, fat: 20),
  OffProduct(name: "Nando's Macho Peas",                     kcalPer100g: 173, isLocal: true, perServing: true, protein: 10, carbs: 18, fat: 6),
  OffProduct(name: "Nando's Coleslaw",                       kcalPer100g: 192, isLocal: true, perServing: true, protein: 1, carbs: 20, fat: 12),
  OffProduct(name: "Nando's Peri-Peri Rice",                 kcalPer100g: 275, isLocal: true, perServing: true, protein: 7, carbs: 53, fat: 4),
  OffProduct(name: "Nando's Halloumi Sticks",                kcalPer100g: 334, isLocal: true, perServing: true, protein: 15, carbs: 17, fat: 23),
  OffProduct(name: "Nando's Garlic Bread",                   kcalPer100g: 282, isLocal: true, perServing: true, protein: 7, carbs: 40, fat: 11),
  OffProduct(name: "Nando's Supergrain Salad",               kcalPer100g: 313, isLocal: true, perServing: true, protein: 10, carbs: 40, fat: 12),
  OffProduct(name: "Nando's Bottomless Soft Drink",          kcalPer100g: 130, isLocal: true, perServing: true, protein: 0, carbs: 32, fat: 0),
  // ── Greggs ────────────────────────────────────────────────────
  OffProduct(name: 'Greggs Sausage Roll',                    kcalPer100g: 311, isLocal: true, perServing: true, protein: 9, carbs: 28, fat: 18),
  OffProduct(name: 'Greggs Vegan Sausage Roll',              kcalPer100g: 311, isLocal: true, perServing: true, protein: 7, carbs: 32, fat: 17),
  OffProduct(name: 'Greggs Steak Bake',                      kcalPer100g: 408, isLocal: true, perServing: true, protein: 16, carbs: 38, fat: 22),
  OffProduct(name: 'Greggs Chicken Bake',                    kcalPer100g: 430, isLocal: true, perServing: true, protein: 22, carbs: 38, fat: 22),
  OffProduct(name: 'Greggs Cheese & Onion Bake',             kcalPer100g: 388, isLocal: true, perServing: true, protein: 11, carbs: 40, fat: 20),
  OffProduct(name: 'Greggs Sausage, Cheese & Egg Baguette',  kcalPer100g: 442, isLocal: true, perServing: true, protein: 22, carbs: 40, fat: 21),
  OffProduct(name: 'Greggs Bacon & Cheese Wrap',             kcalPer100g: 357, isLocal: true, perServing: true, protein: 18, carbs: 32, fat: 17),
  OffProduct(name: 'Greggs Sausage & Egg Roll',              kcalPer100g: 371, isLocal: true, perServing: true, protein: 18, carbs: 28, fat: 21),
  OffProduct(name: 'Greggs Chicken Caeser & Bacon Baguette', kcalPer100g: 374, isLocal: true, perServing: true, protein: 24, carbs: 37, fat: 12),
  OffProduct(name: 'Greggs Tuna Crunch Baguette',            kcalPer100g: 416, isLocal: true, perServing: true, protein: 20, carbs: 46, fat: 14),
  OffProduct(name: 'Greggs Chicken Club Baguette',           kcalPer100g: 388, isLocal: true, perServing: true, protein: 22, carbs: 43, fat: 13),
  OffProduct(name: 'Greggs Yum Yum',                         kcalPer100g: 329, isLocal: true, perServing: true, protein: 4, carbs: 42, fat: 17),
  OffProduct(name: 'Greggs Custard Cream Doughnut',          kcalPer100g: 288, isLocal: true, perServing: true, protein: 4, carbs: 38, fat: 14),
  OffProduct(name: 'Greggs Iced Doughnut',                   kcalPer100g: 253, isLocal: true, perServing: true, protein: 4, carbs: 37, fat: 11),
  OffProduct(name: 'Greggs Belgian Bun',                     kcalPer100g: 352, isLocal: true, perServing: true, protein: 5, carbs: 57, fat: 12),
  OffProduct(name: 'Greggs Cheese Savoury Baguette',         kcalPer100g: 395, isLocal: true, perServing: true, protein: 15, carbs: 43, fat: 18),
  OffProduct(name: 'Greggs Chicken Tikka Baguette',          kcalPer100g: 332, isLocal: true, perServing: true, protein: 20, carbs: 43, fat: 8),
  OffProduct(name: 'Greggs Latte (medium)',                   kcalPer100g: 134, isLocal: true, perServing: true, protein: 7, carbs: 13, fat: 6),
  OffProduct(name: 'Greggs Sausage Roll x2 meal deal',       kcalPer100g: 622, isLocal: true, perServing: true, protein: 18, carbs: 56, fat: 36),
  // ── Subway ────────────────────────────────────────────────────
  OffProduct(name: 'Subway 6" Italian BMT',                  kcalPer100g: 380, isLocal: true, perServing: true, protein: 22, carbs: 46, fat: 12),
  OffProduct(name: 'Subway Footlong Italian BMT',            kcalPer100g: 760, isLocal: true, perServing: true, protein: 44, carbs: 92, fat: 24),
  OffProduct(name: 'Subway 6" Chicken Teriyaki',             kcalPer100g: 330, isLocal: true, perServing: true, protein: 24, carbs: 46, fat: 5),
  OffProduct(name: 'Subway Footlong Chicken Teriyaki',       kcalPer100g: 660, isLocal: true, perServing: true, protein: 48, carbs: 92, fat: 10),
  OffProduct(name: 'Subway 6" Meatball Marinara',            kcalPer100g: 416, isLocal: true, perServing: true, protein: 20, carbs: 52, fat: 14),
  OffProduct(name: 'Subway Footlong Meatball Marinara',      kcalPer100g: 832, isLocal: true, perServing: true, protein: 40, carbs: 104, fat: 28),
  OffProduct(name: 'Subway 6" Tuna',                         kcalPer100g: 350, isLocal: true, perServing: true, protein: 16, carbs: 43, fat: 13),
  OffProduct(name: 'Subway 6" Steak & Cheese',               kcalPer100g: 365, isLocal: true, perServing: true, protein: 22, carbs: 47, fat: 9),
  OffProduct(name: 'Subway 6" Spicy Italian',                kcalPer100g: 455, isLocal: true, perServing: true, protein: 22, carbs: 44, fat: 22),
  OffProduct(name: 'Subway 6" Turkey Breast',                kcalPer100g: 280, isLocal: true, perServing: true, protein: 20, carbs: 45, fat: 4),
  OffProduct(name: 'Subway 6" Veggie Delite',                kcalPer100g: 230, isLocal: true, perServing: true, protein: 9, carbs: 43, fat: 3),
  OffProduct(name: 'Subway 6" BLT',                          kcalPer100g: 320, isLocal: true, perServing: true, protein: 18, carbs: 43, fat: 8),
  OffProduct(name: 'Subway 6" BBQ Pulled Pork',              kcalPer100g: 395, isLocal: true, perServing: true, protein: 24, carbs: 52, fat: 9),
  OffProduct(name: 'Subway Chicken & Bacon Ranch Melt 6"',   kcalPer100g: 468, isLocal: true, perServing: true, protein: 27, carbs: 47, fat: 17),
  OffProduct(name: 'Subway Cookies x1',                      kcalPer100g: 210, isLocal: true, perServing: true, protein: 2, carbs: 30, fat: 9),
  OffProduct(name: 'Subway Chips',                           kcalPer100g: 230, isLocal: true, perServing: true, protein: 3, carbs: 30, fat: 11),
  // ── Starbucks & Costa ─────────────────────────────────────────
  OffProduct(name: 'Starbucks Latte (tall, whole milk)',     kcalPer100g: 150, isLocal: true, perServing: true, protein: 9, carbs: 15, fat: 6),
  OffProduct(name: 'Starbucks Latte (grande, whole milk)',   kcalPer100g: 220, isLocal: true, perServing: true, protein: 13, carbs: 22, fat: 9),
  OffProduct(name: 'Starbucks Latte (venti, whole milk)',    kcalPer100g: 280, isLocal: true, perServing: true, protein: 17, carbs: 28, fat: 12),
  OffProduct(name: 'Starbucks Cappuccino (grande)',          kcalPer100g: 140, isLocal: true, perServing: true, protein: 10, carbs: 13, fat: 5),
  OffProduct(name: 'Starbucks Flat White (tall)',            kcalPer100g: 170, isLocal: true, perServing: true, protein: 12, carbs: 15, fat: 7),
  OffProduct(name: 'Starbucks Vanilla Latte (grande)',       kcalPer100g: 290, isLocal: true, perServing: true, protein: 10, carbs: 46, fat: 7),
  OffProduct(name: 'Starbucks Caramel Macchiato (grande)',   kcalPer100g: 250, isLocal: true, perServing: true, protein: 10, carbs: 38, fat: 6),
  OffProduct(name: 'Starbucks Frappuccino Caramel (grande)', kcalPer100g: 380, isLocal: true, perServing: true, protein: 5, carbs: 71, fat: 9),
  OffProduct(name: 'Starbucks Frappuccino Mocha (grande)',   kcalPer100g: 400, isLocal: true, perServing: true, protein: 5, carbs: 72, fat: 12),
  OffProduct(name: 'Starbucks Hot Chocolate (grande)',       kcalPer100g: 340, isLocal: true, perServing: true, protein: 11, carbs: 49, fat: 11),
  OffProduct(name: 'Starbucks Caramel Flan',                 kcalPer100g: 420, isLocal: true, perServing: true, protein: 7, carbs: 57, fat: 19),
  OffProduct(name: 'Starbucks Chocolate Cake Pop',           kcalPer100g: 170, isLocal: true, perServing: true, protein: 2, carbs: 23, fat: 8),
  OffProduct(name: 'Costa Latte (medium, whole milk)',       kcalPer100g: 185, isLocal: true, perServing: true, protein: 10, carbs: 20, fat: 7),
  OffProduct(name: 'Costa Latte (large, whole milk)',        kcalPer100g: 234, isLocal: true, perServing: true, protein: 13, carbs: 25, fat: 9),
  OffProduct(name: 'Costa Flat White (medium)',              kcalPer100g: 134, isLocal: true, perServing: true, protein: 8, carbs: 13, fat: 5),
  OffProduct(name: 'Costa Cappuccino (medium)',              kcalPer100g: 130, isLocal: true, perServing: true, protein: 8, carbs: 13, fat: 4),
  OffProduct(name: 'Costa Caramel Latte (medium)',           kcalPer100g: 253, isLocal: true, perServing: true, protein: 8, carbs: 40, fat: 7),
  OffProduct(name: 'Costa Hot Chocolate (medium)',           kcalPer100g: 349, isLocal: true, perServing: true, protein: 11, carbs: 53, fat: 11),
  OffProduct(name: 'Costa Frostino (medium)',                kcalPer100g: 355, isLocal: true, perServing: true, protein: 6, carbs: 57, fat: 13),
  OffProduct(name: 'Costa Toastie Cheese & Ham',             kcalPer100g: 388, isLocal: true, perServing: true, protein: 22, carbs: 38, fat: 17),
  OffProduct(name: 'Costa Blueberry Muffin',                 kcalPer100g: 457, isLocal: true, perServing: true, protein: 7, carbs: 65, fat: 19),
  // ── Jollibee ──────────────────────────────────────────────────
  OffProduct(name: 'Jollibee Chickenjoy (1 piece)',          kcalPer100g: 380, isLocal: true, perServing: true, protein: 22, carbs: 22, fat: 22),
  OffProduct(name: 'Jollibee Chickenjoy (2 pieces)',         kcalPer100g: 760, isLocal: true, perServing: true, protein: 44, carbs: 44, fat: 44),
  OffProduct(name: 'Jollibee Chickenjoy (6 pieces)',         kcalPer100g: 2280,isLocal: true, perServing: true, protein: 132, carbs: 132, fat: 132),
  OffProduct(name: 'Jollibee Jolly Spaghetti',               kcalPer100g: 430, isLocal: true, perServing: true, protein: 16, carbs: 65, fat: 12),
  OffProduct(name: 'Jollibee Yumburger',                     kcalPer100g: 350, isLocal: true, perServing: true, protein: 16, carbs: 40, fat: 14),
  OffProduct(name: 'Jollibee Champ Burger',                  kcalPer100g: 580, isLocal: true, perServing: true, protein: 30, carbs: 52, fat: 27),
  OffProduct(name: 'Jollibee Chicken Sandwich',              kcalPer100g: 420, isLocal: true, perServing: true, protein: 22, carbs: 44, fat: 17),
  OffProduct(name: 'Jollibee Spicy Chicken Sandwich',        kcalPer100g: 440, isLocal: true, perServing: true, protein: 22, carbs: 46, fat: 18),
  OffProduct(name: 'Jollibee Jolly Hotdog',                  kcalPer100g: 345, isLocal: true, perServing: true, protein: 12, carbs: 32, fat: 19),
  OffProduct(name: 'Jollibee Peach Mango Pie',               kcalPer100g: 230, isLocal: true, perServing: true, protein: 3, carbs: 34, fat: 10),
  OffProduct(name: 'Jollibee Regular Fries',                 kcalPer100g: 250, isLocal: true, perServing: true, protein: 3, carbs: 32, fat: 12),
  OffProduct(name: 'Jollibee Large Fries',                   kcalPer100g: 380, isLocal: true, perServing: true, protein: 5, carbs: 49, fat: 18),
  OffProduct(name: 'Jollibee Burger Steak',                  kcalPer100g: 395, isLocal: true, perServing: true, protein: 22, carbs: 38, fat: 18),
  OffProduct(name: 'Jollibee Chicken Rice (1 pc meal)',      kcalPer100g: 630, isLocal: true, perServing: true, protein: 38, carbs: 74, fat: 20),
  // ── Burger King ───────────────────────────────────────────────
  OffProduct(name: 'Burger King Whopper',                    kcalPer100g: 657, isLocal: true, perServing: true, protein: 32, carbs: 46, fat: 38),
  OffProduct(name: 'Burger King Double Whopper',             kcalPer100g: 847, isLocal: true, perServing: true, protein: 48, carbs: 47, fat: 54),
  OffProduct(name: 'Burger King Whopper with Cheese',        kcalPer100g: 710, isLocal: true, perServing: true, protein: 34, carbs: 47, fat: 43),
  OffProduct(name: 'Burger King Chicken Royale',             kcalPer100g: 497, isLocal: true, perServing: true, protein: 26, carbs: 52, fat: 20),
  OffProduct(name: 'Burger King Plant-Based Royale',         kcalPer100g: 467, isLocal: true, perServing: true, protein: 22, carbs: 52, fat: 17),
  OffProduct(name: 'Burger King Cheeseburger',               kcalPer100g: 290, isLocal: true, perServing: true, protein: 15, carbs: 29, fat: 13),
  OffProduct(name: 'Burger King Double Cheeseburger',        kcalPer100g: 465, isLocal: true, perServing: true, protein: 27, carbs: 31, fat: 26),
  OffProduct(name: 'Burger King BBQ Bacon Burger',           kcalPer100g: 560, isLocal: true, perServing: true, protein: 30, carbs: 45, fat: 28),
  OffProduct(name: 'Burger King Medium Fries',               kcalPer100g: 320, isLocal: true, perServing: true, protein: 4, carbs: 43, fat: 14),
  OffProduct(name: 'Burger King Large Fries',                kcalPer100g: 480, isLocal: true, perServing: true, protein: 6, carbs: 65, fat: 21),
  OffProduct(name: 'Burger King Onion Rings (medium)',       kcalPer100g: 320, isLocal: true, perServing: true, protein: 4, carbs: 42, fat: 15),
  OffProduct(name: 'Burger King Mozzarella Sticks x4',       kcalPer100g: 290, isLocal: true, perServing: true, protein: 10, carbs: 30, fat: 14),
  OffProduct(name: 'Burger King Chocolate Sundae',           kcalPer100g: 290, isLocal: true, perServing: true, protein: 5, carbs: 45, fat: 10),
  // ── Five Guys ─────────────────────────────────────────────────
  OffProduct(name: 'Five Guys Little Cheeseburger',          kcalPer100g: 554, isLocal: true, perServing: true, protein: 28, carbs: 41, fat: 31),
  OffProduct(name: 'Five Guys Cheeseburger',                 kcalPer100g: 840, isLocal: true, perServing: true, protein: 46, carbs: 46, fat: 53),
  OffProduct(name: 'Five Guys Little Hamburger',             kcalPer100g: 480, isLocal: true, perServing: true, protein: 24, carbs: 40, fat: 26),
  OffProduct(name: 'Five Guys Hamburger',                    kcalPer100g: 700, isLocal: true, perServing: true, protein: 39, carbs: 45, fat: 41),
  OffProduct(name: 'Five Guys Little Bacon Burger',          kcalPer100g: 560, isLocal: true, perServing: true, protein: 31, carbs: 40, fat: 33),
  OffProduct(name: 'Five Guys Bacon Cheeseburger',           kcalPer100g: 920, isLocal: true, perServing: true, protein: 53, carbs: 46, fat: 60),
  OffProduct(name: 'Five Guys Hot Dog',                      kcalPer100g: 465, isLocal: true, perServing: true, protein: 18, carbs: 37, fat: 28),
  OffProduct(name: 'Five Guys Veggie Sandwich',              kcalPer100g: 440, isLocal: true, perServing: true, protein: 16, carbs: 55, fat: 18),
  OffProduct(name: 'Five Guys Regular Fries',                kcalPer100g: 526, isLocal: true, perServing: true, protein: 8, carbs: 67, fat: 25),
  OffProduct(name: 'Five Guys Large Fries',                  kcalPer100g: 953, isLocal: true, perServing: true, protein: 14, carbs: 121, fat: 45),
  OffProduct(name: 'Five Guys Cajun Fries (regular)',        kcalPer100g: 531, isLocal: true, perServing: true, protein: 8, carbs: 68, fat: 26),
  OffProduct(name: 'Five Guys Milkshake (regular)',          kcalPer100g: 630, isLocal: true, perServing: true, protein: 14, carbs: 100, fat: 20),
  // ── Wagamama ──────────────────────────────────────────────────
  OffProduct(name: 'Wagamama Chicken Katsu Curry',           kcalPer100g: 836, isLocal: true, perServing: true, protein: 43, carbs: 102, fat: 22),
  OffProduct(name: 'Wagamama Ramen (chicken)',               kcalPer100g: 503, isLocal: true, perServing: true, protein: 32, carbs: 67, fat: 11),
  OffProduct(name: 'Wagamama Ramen (prawn)',                 kcalPer100g: 468, isLocal: true, perServing: true, protein: 26, carbs: 66, fat: 9),
  OffProduct(name: 'Wagamama Yaki Udon',                     kcalPer100g: 620, isLocal: true, perServing: true, protein: 24, carbs: 87, fat: 18),
  OffProduct(name: 'Wagamama Gyoza (6 pcs)',                 kcalPer100g: 253, isLocal: true, perServing: true, protein: 11, carbs: 32, fat: 8),
  OffProduct(name: 'Wagamama Pad Thai',                      kcalPer100g: 714, isLocal: true, perServing: true, protein: 28, carbs: 88, fat: 27),
  OffProduct(name: 'Wagamama Firecracker (chicken)',         kcalPer100g: 758, isLocal: true, perServing: true, protein: 38, carbs: 96, fat: 22),
  OffProduct(name: 'Wagamama Chilli Squid',                  kcalPer100g: 420, isLocal: true, perServing: true, protein: 22, carbs: 38, fat: 18),
  OffProduct(name: 'Wagamama Bang Bang Cauliflower',         kcalPer100g: 395, isLocal: true, perServing: true, protein: 7, carbs: 52, fat: 18),
  OffProduct(name: 'Wagamama Rice Side',                     kcalPer100g: 290, isLocal: true, perServing: true, protein: 5, carbs: 63, fat: 1),
  OffProduct(name: 'Wagamama Edamame',                       kcalPer100g: 100, isLocal: true, perServing: true, protein: 10, carbs: 9, fat: 3),
  // ── Pret a Manger ─────────────────────────────────────────────
  OffProduct(name: 'Pret Chicken Avocado Sandwich',          kcalPer100g: 388, isLocal: true, perServing: true, protein: 22, carbs: 32, fat: 20),
  OffProduct(name: 'Pret Tuna Crunch Baguette',              kcalPer100g: 451, isLocal: true, perServing: true, protein: 20, carbs: 46, fat: 18),
  OffProduct(name: 'Pret Egg & Cress Sandwich',              kcalPer100g: 355, isLocal: true, perServing: true, protein: 14, carbs: 39, fat: 16),
  OffProduct(name: 'Pret Almond Croissant',                  kcalPer100g: 433, isLocal: true, perServing: true, protein: 9, carbs: 52, fat: 22),
  OffProduct(name: 'Pret Cheese & Ham Toastie',              kcalPer100g: 371, isLocal: true, perServing: true, protein: 20, carbs: 37, fat: 15),
  OffProduct(name: 'Pret BLT Sandwich',                      kcalPer100g: 395, isLocal: true, perServing: true, protein: 18, carbs: 41, fat: 17),
  OffProduct(name: 'Pret Hummus & Falafel Wrap',             kcalPer100g: 380, isLocal: true, perServing: true, protein: 13, carbs: 52, fat: 14),
  OffProduct(name: 'Pret Mac & Cheese',                      kcalPer100g: 580, isLocal: true, perServing: true, protein: 20, carbs: 66, fat: 26),
  OffProduct(name: 'Pret Porridge (plain)',                   kcalPer100g: 285, isLocal: true, perServing: true, protein: 9, carbs: 49, fat: 7),
  OffProduct(name: 'Pret Bircher Muesli',                    kcalPer100g: 320, isLocal: true, perServing: true, protein: 10, carbs: 52, fat: 9),
  OffProduct(name: 'Pret Chicken Caesar Wrap',               kcalPer100g: 465, isLocal: true, perServing: true, protein: 26, carbs: 46, fat: 18),
  OffProduct(name: 'Pret Dark Chocolate Brownie',            kcalPer100g: 330, isLocal: true, perServing: true, protein: 4, carbs: 43, fat: 16),
  OffProduct(name: 'Pret Latte (oat milk, medium)',          kcalPer100g: 160, isLocal: true, perServing: true, protein: 4, carbs: 23, fat: 6),
  // ── Taco Bell ─────────────────────────────────────────────────
  OffProduct(name: 'Taco Bell Crunchy Taco',                kcalPer100g: 170, isLocal: true, perServing: true, protein: 9, carbs: 15, fat: 9),
  OffProduct(name: 'Taco Bell Soft Taco',                   kcalPer100g: 180, isLocal: true, perServing: true, protein: 9, carbs: 22, fat: 7),
  OffProduct(name: 'Taco Bell Crunchy Taco Supreme',        kcalPer100g: 195, isLocal: true, perServing: true, protein: 9, carbs: 16, fat: 11),
  OffProduct(name: 'Taco Bell Soft Taco Supreme',           kcalPer100g: 210, isLocal: true, perServing: true, protein: 9, carbs: 23, fat: 9),
  OffProduct(name: 'Taco Bell Spicy Potato Soft Taco',      kcalPer100g: 230, isLocal: true, perServing: true, protein: 5, carbs: 33, fat: 9),
  OffProduct(name: 'Taco Bell Chicken Burrito',             kcalPer100g: 490, isLocal: true, perServing: true, protein: 22, carbs: 65, fat: 14),
  OffProduct(name: 'Taco Bell Bean Burrito',                kcalPer100g: 380, isLocal: true, perServing: true, protein: 13, carbs: 57, fat: 9),
  OffProduct(name: 'Taco Bell Beef Burrito Supreme',        kcalPer100g: 440, isLocal: true, perServing: true, protein: 18, carbs: 52, fat: 17),
  OffProduct(name: 'Taco Bell Spicy Beef Burrito',          kcalPer100g: 490, isLocal: true, perServing: true, protein: 22, carbs: 60, fat: 17),
  OffProduct(name: 'Taco Bell Chicken Burrito Supreme',     kcalPer100g: 400, isLocal: true, perServing: true, protein: 22, carbs: 49, fat: 12),
  OffProduct(name: 'Taco Bell Crunch Wrap Supreme',         kcalPer100g: 530, isLocal: true, perServing: true, protein: 22, carbs: 68, fat: 20),
  OffProduct(name: 'Taco Bell Chicken Quesadilla',          kcalPer100g: 520, isLocal: true, perServing: true, protein: 28, carbs: 52, fat: 22),
  OffProduct(name: 'Taco Bell Chalupa Supreme (chicken)',   kcalPer100g: 460, isLocal: true, perServing: true, protein: 22, carbs: 43, fat: 22),
  OffProduct(name: 'Taco Bell Mexican Pizza',               kcalPer100g: 540, isLocal: true, perServing: true, protein: 20, carbs: 55, fat: 27),
  OffProduct(name: 'Taco Bell Nachos BellGrande',           kcalPer100g: 740, isLocal: true, perServing: true, protein: 22, carbs: 86, fat: 38),
  OffProduct(name: 'Taco Bell Nachos',                      kcalPer100g: 380, isLocal: true, perServing: true, protein: 9, carbs: 49, fat: 18),
  OffProduct(name: 'Taco Bell Cheesy Fiesta Potatoes',      kcalPer100g: 220, isLocal: true, perServing: true, protein: 4, carbs: 28, fat: 11),
  OffProduct(name: 'Taco Bell Mexi Fries (regular)',        kcalPer100g: 310, isLocal: true, perServing: true, protein: 4, carbs: 42, fat: 14),
  OffProduct(name: 'Taco Bell Mexi Fries (large)',          kcalPer100g: 480, isLocal: true, perServing: true, protein: 6, carbs: 65, fat: 21),
  OffProduct(name: 'Taco Bell Cinnabon Delights (2)',       kcalPer100g: 170, isLocal: true, perServing: true, protein: 2, carbs: 23, fat: 8),
  OffProduct(name: 'Taco Bell Cinnabon Delights (12)',      kcalPer100g: 930, isLocal: true, perServing: true, protein: 12, carbs: 138, fat: 48),
  OffProduct(name: 'Taco Bell Loaded Potato Griller',       kcalPer100g: 320, isLocal: true, perServing: true, protein: 7, carbs: 42, fat: 14),
  OffProduct(name: 'Taco Bell Cheesy Roll Up',              kcalPer100g: 180, isLocal: true, perServing: true, protein: 6, carbs: 20, fat: 9),
  OffProduct(name: 'Taco Bell Mountain Dew Baja Blast (medium)', kcalPer100g: 290, isLocal: true, perServing: true, protein: 0, carbs: 76, fat: 0),
  // ── Indian takeaway ───────────────────────────────────────────
  OffProduct(name: 'Chicken Tikka Masala (restaurant)',     kcalPer100g: 580, isLocal: true, perServing: true, protein: 40, carbs: 38, fat: 24),
  OffProduct(name: 'Butter Chicken (restaurant)',           kcalPer100g: 490, isLocal: true, perServing: true, protein: 38, carbs: 28, fat: 20),
  OffProduct(name: 'Lamb Rogan Josh (restaurant)',          kcalPer100g: 520, isLocal: true, perServing: true, protein: 35, carbs: 22, fat: 26),
  OffProduct(name: 'Chicken Biryani (restaurant)',          kcalPer100g: 650, isLocal: true, perServing: true, protein: 40, carbs: 72, fat: 18),
  OffProduct(name: 'Pilau Rice (restaurant portion)',       kcalPer100g: 300, isLocal: true, perServing: true, protein: 6, carbs: 60, fat: 6),
  OffProduct(name: 'Plain Naan',                            kcalPer100g: 317, isLocal: true, perServing: true, protein: 7.9, carbs: 49.4, fat: 9.7),
  OffProduct(name: 'Garlic Naan',                           kcalPer100g: 340, isLocal: true, perServing: true, protein: 9, carbs: 58, fat: 12),
  OffProduct(name: 'Onion Bhaji (1 piece)',                 kcalPer100g: 120, isLocal: true, perServing: true, protein: 2, carbs: 12, fat: 7),
  OffProduct(name: 'Samosa (1 piece)',                      kcalPer100g: 155, isLocal: true, perServing: true, protein: 3, carbs: 18, fat: 8),
  OffProduct(name: 'Poppadom (1 piece)',                    kcalPer100g: 50,  isLocal: true, perServing: true, protein: 2, carbs: 6, fat: 2),
  // ── Chinese takeaway ──────────────────────────────────────────
  OffProduct(name: 'Egg Fried Rice (Chinese takeaway)',     kcalPer100g: 450, isLocal: true, perServing: true, protein: 12, carbs: 68, fat: 14),
  OffProduct(name: 'Sweet & Sour Chicken (Chinese)',        kcalPer100g: 580, isLocal: true, perServing: true, protein: 28, carbs: 72, fat: 16),
  OffProduct(name: 'Beef Chow Mein (Chinese takeaway)',     kcalPer100g: 520, isLocal: true, perServing: true, protein: 30, carbs: 58, fat: 18),
  OffProduct(name: 'Spring Rolls (2 pieces)',               kcalPer100g: 200, isLocal: true, perServing: true, protein: 5, carbs: 26, fat: 8),
  OffProduct(name: 'Prawn Crackers (portion)',              kcalPer100g: 180, isLocal: true, perServing: true, protein: 2, carbs: 22, fat: 8),
  OffProduct(name: 'Dim Sum / Dumplings (4 pieces)',        kcalPer100g: 160, isLocal: true, perServing: true, protein: 8, carbs: 20, fat: 5),
  // ── Fish & chips / kebab ──────────────────────────────────────
  OffProduct(name: 'Fish & Chips (chip shop, full)',        kcalPer100g: 950, isLocal: true, perServing: true, protein: 44, carbs: 90, fat: 44),
  OffProduct(name: 'Chip shop chips (regular portion)',     kcalPer100g: 480, isLocal: true, perServing: true, protein: 6, carbs: 62, fat: 22),
  OffProduct(name: 'Battered cod (chip shop)',              kcalPer100g: 420, isLocal: true, perServing: true, protein: 28, carbs: 32, fat: 18),
  OffProduct(name: 'Doner Kebab (full portion)',            kcalPer100g: 820, isLocal: true, perServing: true, protein: 40, carbs: 60, fat: 44),
  OffProduct(name: 'Chicken Shawarma wrap',                 kcalPer100g: 520, isLocal: true, perServing: true, protein: 34, carbs: 50, fat: 18),
  OffProduct(name: 'Lamb Shish Kebab',                      kcalPer100g: 480, isLocal: true, perServing: true, protein: 38, carbs: 20, fat: 22),
  // ── Pizza ─────────────────────────────────────────────────────
  OffProduct(name: 'Pizza Express Margherita (1 slice)',    kcalPer100g: 174, isLocal: true, perServing: true, protein: 8, carbs: 22, fat: 6),
  OffProduct(name: 'Pizza Hut Margherita (1 slice, med)',   kcalPer100g: 200, isLocal: true, perServing: true, protein: 9, carbs: 25, fat: 6),
  // ── Breakfast ─────────────────────────────────────────────────
  OffProduct(name: 'Full English Breakfast',                kcalPer100g: 807, isLocal: true, perServing: true, protein: 40, carbs: 48, fat: 44),
  OffProduct(name: 'Pork sausage (grilled)',                kcalPer100g: 217, isLocal: true, protein: 10.4, carbs: 8, fat: 16),
  OffProduct(name: 'Scrambled eggs (2 eggs)',               kcalPer100g: 200, isLocal: true, perServing: true, protein: 14, carbs: 2, fat: 14),
  OffProduct(name: 'Fried egg (1 egg)',                     kcalPer100g: 90,  isLocal: true, perServing: true, protein: 6, carbs: 0, fat: 7),
  OffProduct(name: 'Corn Flakes (40g serving)',             kcalPer100g: 152, isLocal: true, perServing: true, protein: 3, carbs: 34, fat: 0),
  OffProduct(name: 'Weetabix (2 biscuits)',                 kcalPer100g: 136, isLocal: true, perServing: true, protein: 4, carbs: 27, fat: 1),
  OffProduct(name: 'Porridge made with water (bowl)',       kcalPer100g: 160, isLocal: true, perServing: true, protein: 5, carbs: 28, fat: 3),
  OffProduct(name: 'Granola (45g serving)',                 kcalPer100g: 194, isLocal: true, perServing: true, protein: 4, carbs: 29, fat: 7),
  OffProduct(name: 'Croissant (plain)',                     kcalPer100g: 231, isLocal: true, perServing: true, protein: 5, carbs: 28, fat: 12),
  OffProduct(name: 'Bagel (plain)',                         kcalPer100g: 245, isLocal: true, perServing: true, protein: 9, carbs: 48, fat: 2),
  OffProduct(name: 'Crumpet (1)',                           kcalPer100g: 80,  isLocal: true, perServing: true, protein: 2, carbs: 15, fat: 1),
  // ── Extra proteins ────────────────────────────────────────────
  OffProduct(name: 'Chicken wings (per wing, cooked)',      kcalPer100g: 100, isLocal: true, perServing: true, protein: 8, carbs: 0, fat: 7),
  OffProduct(name: 'Lamb chops (grilled)',                  kcalPer100g: 254, isLocal: true, protein: 25, carbs: 0, fat: 16),
  OffProduct(name: 'Ham (sliced)',                          kcalPer100g: 107, isLocal: true, protein: 17, carbs: 2, fat: 3),
  OffProduct(name: 'Chorizo',                               kcalPer100g: 455, isLocal: true, protein: 22, carbs: 2, fat: 38),
  OffProduct(name: 'Tofu (firm)',                           kcalPer100g: 76,  isLocal: true, protein: 8, carbs: 2, fat: 5),
  OffProduct(name: 'Halloumi',                              kcalPer100g: 321, isLocal: true, protein: 20, carbs: 1, fat: 26),
  OffProduct(name: 'Mozzarella',                            kcalPer100g: 280, isLocal: true, protein: 22, carbs: 2, fat: 20),
  OffProduct(name: 'Feta cheese',                           kcalPer100g: 264, isLocal: true, protein: 14, carbs: 4, fat: 20),
  OffProduct(name: 'Lentils (cooked)',                      kcalPer100g: 116, isLocal: true, protein: 9, carbs: 20, fat: 0),
  OffProduct(name: 'Chickpeas (cooked)',                    kcalPer100g: 164, isLocal: true, protein: 9, carbs: 27, fat: 3),
  OffProduct(name: 'Kidney beans (cooked)',                 kcalPer100g: 127, isLocal: true, protein: 9, carbs: 23, fat: 0),
  OffProduct(name: 'Edamame beans',                        kcalPer100g: 122, isLocal: true, protein: 11, carbs: 8, fat: 5),
  // ── Extra carbs ───────────────────────────────────────────────
  OffProduct(name: 'Pitta bread (1)',                       kcalPer100g: 165, isLocal: true, perServing: true, protein: 6, carbs: 33, fat: 1),
  OffProduct(name: 'Tortilla chips (30g serving)',          kcalPer100g: 155, isLocal: true, perServing: true, protein: 2, carbs: 20, fat: 7),
  OffProduct(name: 'Couscous (cooked)',                     kcalPer100g: 112, isLocal: true, protein: 4, carbs: 23, fat: 0),
  OffProduct(name: 'Quinoa (cooked)',                       kcalPer100g: 120, isLocal: true, protein: 4, carbs: 22, fat: 2),
  OffProduct(name: 'Baked potato (medium)',                 kcalPer100g: 230, isLocal: true, perServing: true, protein: 4.8, carbs: 52.7, fat: 0),
  OffProduct(name: 'Jacket potato with cheese',             kcalPer100g: 420, isLocal: true, perServing: true, protein: 16, carbs: 50, fat: 16),
  // ── Extra veg ─────────────────────────────────────────────────
  OffProduct(name: 'Peas (frozen, cooked)',                 kcalPer100g: 69,  isLocal: true, protein: 5, carbs: 12, fat: 0),
  OffProduct(name: 'Green beans',                          kcalPer100g: 31,  isLocal: true, protein: 2, carbs: 7, fat: 0),
  OffProduct(name: 'Bell pepper',                          kcalPer100g: 31,  isLocal: true, protein: 1, carbs: 7, fat: 0),
  OffProduct(name: 'Cauliflower',                          kcalPer100g: 25,  isLocal: true, protein: 2, carbs: 5, fat: 0),
  OffProduct(name: 'Mushrooms',                            kcalPer100g: 22,  isLocal: true, protein: 3, carbs: 3, fat: 0),
  OffProduct(name: 'Courgette',                            kcalPer100g: 17,  isLocal: true, protein: 1, carbs: 3, fat: 0),
  OffProduct(name: 'Asparagus',                            kcalPer100g: 20,  isLocal: true, protein: 2, carbs: 4, fat: 0),
  OffProduct(name: 'Kale',                                 kcalPer100g: 49,  isLocal: true, protein: 3.2, carbs: 7.2, fat: 0.8),
  OffProduct(name: 'Leek',                                 kcalPer100g: 61,  isLocal: true, protein: 2, carbs: 14, fat: 0),
  OffProduct(name: 'Celery',                               kcalPer100g: 16,  isLocal: true, protein: 1, carbs: 3, fat: 0),
  OffProduct(name: 'Butternut squash (roasted)',           kcalPer100g: 45,  isLocal: true, protein: 1, carbs: 10, fat: 0),
  OffProduct(name: 'Edamame / Frozen peas',                kcalPer100g: 81,  isLocal: true, protein: 5.5, carbs: 9.4, fat: 2.4),
  // ── Extra fruit ───────────────────────────────────────────────
  OffProduct(name: 'Grapes',                               kcalPer100g: 69,  isLocal: true, protein: 1, carbs: 18, fat: 0),
  OffProduct(name: 'Mango',                                kcalPer100g: 60,  isLocal: true, protein: 1, carbs: 15, fat: 0),
  OffProduct(name: 'Pineapple',                            kcalPer100g: 50,  isLocal: true, protein: 1, carbs: 13, fat: 0),
  OffProduct(name: 'Watermelon',                           kcalPer100g: 30,  isLocal: true, protein: 1, carbs: 8, fat: 0),
  OffProduct(name: 'Kiwi',                                 kcalPer100g: 61,  isLocal: true, protein: 1, carbs: 15, fat: 0),
  OffProduct(name: 'Pear',                                 kcalPer100g: 57,  isLocal: true, protein: 0, carbs: 15, fat: 0),
  OffProduct(name: 'Peach',                                kcalPer100g: 39,  isLocal: true, protein: 1, carbs: 10, fat: 0),
  OffProduct(name: 'Cherries',                             kcalPer100g: 50,  isLocal: true, protein: 1, carbs: 12, fat: 0),
  OffProduct(name: 'Pomegranate seeds',                    kcalPer100g: 83,  isLocal: true, protein: 1.8, carbs: 17, fat: 0.9),
  OffProduct(name: 'Lemon',                                kcalPer100g: 29,  isLocal: true, protein: 1, carbs: 9, fat: 0),
  // ── Snacks ────────────────────────────────────────────────────
  OffProduct(name: 'Digestive biscuit (1)',                kcalPer100g: 71,  isLocal: true, perServing: true, protein: 1, carbs: 10, fat: 3),
  OffProduct(name: 'Hobnob (1)',                           kcalPer100g: 93,  isLocal: true, perServing: true, protein: 1, carbs: 13, fat: 4),
  OffProduct(name: 'Rice cake (1 plain)',                  kcalPer100g: 35,  isLocal: true, perServing: true, protein: 1, carbs: 7, fat: 0),
  OffProduct(name: 'Popcorn (plain, 30g serving)',         kcalPer100g: 110, isLocal: true, perServing: true, protein: 3, carbs: 18, fat: 4),
  OffProduct(name: 'Mixed nuts (30g serving)',             kcalPer100g: 180, isLocal: true, perServing: true, protein: 5, carbs: 7, fat: 15),
  OffProduct(name: 'Cashew nuts',                          kcalPer100g: 553, isLocal: true, protein: 18, carbs: 30, fat: 44),
  OffProduct(name: 'Walnuts',                              kcalPer100g: 654, isLocal: true, protein: 15, carbs: 14, fat: 65),
  OffProduct(name: 'Hummus (3 tbsp)',                      kcalPer100g: 100, isLocal: true, perServing: true, protein: 4, carbs: 8, fat: 7),
  // ── Drinks (non-alcoholic) ────────────────────────────────────
  OffProduct(name: 'Orange juice (200ml glass)',           kcalPer100g: 94,  isLocal: true, perServing: true, protein: 1, carbs: 22, fat: 0),
  OffProduct(name: 'Apple juice (200ml glass)',            kcalPer100g: 94,  isLocal: true, perServing: true, protein: 0, carbs: 22, fat: 0),
  OffProduct(name: 'Coca-Cola (330ml can)',                kcalPer100g: 139, isLocal: true, perServing: true, protein: 0, carbs: 35, fat: 0),
  OffProduct(name: 'Diet Coke (330ml can)',                kcalPer100g: 1,   isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 0),
  OffProduct(name: 'Lucozade Energy (380ml bottle)',       kcalPer100g: 266, isLocal: true, perServing: true, protein: 0, carbs: 65, fat: 0),
  OffProduct(name: 'Ribena (250ml carton)',                kcalPer100g: 108, isLocal: true, perServing: true, protein: 0, carbs: 26, fat: 0),
  OffProduct(name: 'Red Bull (250ml can)',                 kcalPer100g: 113, isLocal: true, perServing: true, protein: 1, carbs: 28, fat: 0),
  OffProduct(name: 'Monster Energy (500ml can)',           kcalPer100g: 230, isLocal: true, perServing: true, protein: 1, carbs: 57, fat: 0),
  OffProduct(name: 'Oat milk (200ml)',                     kcalPer100g: 90,  isLocal: true, perServing: true, protein: 2, carbs: 16, fat: 2),
  OffProduct(name: 'Almond milk (200ml)',                  kcalPer100g: 50,  isLocal: true, perServing: true, protein: 1, carbs: 4, fat: 3),
  // ── Alcohol ───────────────────────────────────────────────────
  OffProduct(name: 'Beer — pint (568ml, 4% lager)',        kcalPer100g: 227, isLocal: true, perServing: true, protein: 2, carbs: 17, fat: 0),
  OffProduct(name: 'Beer — bottle (330ml, 4% lager)',      kcalPer100g: 132, isLocal: true, perServing: true, protein: 1, carbs: 10, fat: 0),
  OffProduct(name: 'Wine — glass (175ml white/red)',       kcalPer100g: 133, isLocal: true, perServing: true, protein: 0, carbs: 4, fat: 0),
  OffProduct(name: 'Prosecco (125ml glass)',               kcalPer100g: 86,  isLocal: true, perServing: true, protein: 0, carbs: 2, fat: 0),
  OffProduct(name: 'Vodka shot (25ml)',                    kcalPer100g: 56,  isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 0),
  OffProduct(name: 'Gin & Tonic (25ml gin + 150ml tonic)',kcalPer100g: 108, isLocal: true, perServing: true, protein: 0, carbs: 8, fat: 0),
  OffProduct(name: 'Whisky shot (25ml)',                   kcalPer100g: 56,  isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 0),
  OffProduct(name: 'Guinness (pint)',                      kcalPer100g: 210, isLocal: true, perServing: true, protein: 2, carbs: 18, fat: 0),
  // ── Condiments & sauces ───────────────────────────────────────
  OffProduct(name: 'Tomato ketchup (tbsp)',                kcalPer100g: 15,  isLocal: true, perServing: true, protein: 0, carbs: 4, fat: 0),
  OffProduct(name: 'Mayonnaise (tbsp)',                    kcalPer100g: 94,  isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 10),
  OffProduct(name: 'BBQ sauce (tbsp)',                     kcalPer100g: 29,  isLocal: true, perServing: true, protein: 0, carbs: 7, fat: 0),
  OffProduct(name: 'Hot sauce (tsp)',                      kcalPer100g: 5,   isLocal: true, perServing: true, protein: 0, carbs: 1, fat: 0),
  OffProduct(name: 'Soy sauce (tbsp)',                     kcalPer100g: 9,   isLocal: true, perServing: true, protein: 1, carbs: 1, fat: 0),
  OffProduct(name: 'Ranch dressing (2 tbsp)',              kcalPer100g: 130, isLocal: true, perServing: true, protein: 1, carbs: 2, fat: 13),
  OffProduct(name: 'Olive oil (1 tbsp)',                   kcalPer100g: 119, isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 14),
  // ── Supermarket / ready meals ─────────────────────────────────
  OffProduct(name: 'Heinz Baked Beans (half can)',         kcalPer100g: 148, isLocal: true, perServing: true, protein: 8, carbs: 26.4, fat: 1.1),
  OffProduct(name: 'Heinz Tomato Soup (can)',              kcalPer100g: 190, isLocal: true, perServing: true, protein: 4, carbs: 32, fat: 4),
  OffProduct(name: 'Pot Noodle (standard)',                kcalPer100g: 300, isLocal: true, perServing: true, protein: 9.5, carbs: 52.2, fat: 5.9),
  OffProduct(name: 'Rustlers Burger (microwave)',          kcalPer100g: 395, isLocal: true, perServing: true, protein: 16, carbs: 36, fat: 16),

  // ── More McDonald's ───────────────────────────────────────────
  OffProduct(name: "McDonald's McRib",                     kcalPer100g: 480, isLocal: true, perServing: true, protein: 22, carbs: 48, fat: 19),
  OffProduct(name: "McDonald's Pancakes & Syrup",          kcalPer100g: 423, isLocal: true, perServing: true, protein: 11, carbs: 76, fat: 10),
  OffProduct(name: "McDonald's Sausage & Egg McMuffin",    kcalPer100g: 400, isLocal: true, perServing: true, protein: 19.6, carbs: 28.4, fat: 23.1),
  OffProduct(name: "McDonald's Hot Chocolate (medium)",    kcalPer100g: 282, isLocal: true, perServing: true, protein: 10, carbs: 44, fat: 9),
  OffProduct(name: "McDonald's Latte (medium)",            kcalPer100g: 134, isLocal: true, perServing: true, protein: 6.8, carbs: 16.6, fat: 4.5),

  // ── More KFC ──────────────────────────────────────────────────
  OffProduct(name: 'KFC Tower Burger',                     kcalPer100g: 508, isLocal: true, perServing: true, protein: 30, carbs: 50, fat: 24),
  OffProduct(name: 'KFC Twister Wrap',                     kcalPer100g: 418, isLocal: true, perServing: true, protein: 25, carbs: 42, fat: 16),
  OffProduct(name: 'KFC Corn on the Cob',                  kcalPer100g: 90,  isLocal: true, perServing: true, protein: 3, carbs: 16, fat: 2),
  OffProduct(name: 'KFC Boneless Banquet (box meal)',      kcalPer100g: 1200,isLocal: true, perServing: true, protein: 70, carbs: 110, fat: 50),

  // ── More Greggs ───────────────────────────────────────────────
  OffProduct(name: 'Greggs Festive Bake',                  kcalPer100g: 496, isLocal: true, perServing: true, protein: 15, carbs: 48, fat: 24),
  OffProduct(name: 'Greggs Jam Doughnut',                  kcalPer100g: 253, isLocal: true, perServing: true, protein: 4, carbs: 38, fat: 11),
  OffProduct(name: 'Greggs Chocolate Muffin',              kcalPer100g: 365, isLocal: true, perServing: true, protein: 5, carbs: 52, fat: 18),
  OffProduct(name: 'Greggs Chicken & Bacon Roll',          kcalPer100g: 345, isLocal: true, perServing: true, protein: 20, carbs: 32, fat: 14),

  // ── More Subway ───────────────────────────────────────────────
  OffProduct(name: 'Subway Cookie',                        kcalPer100g: 220, isLocal: true, perServing: true, protein: 2, carbs: 31, fat: 9),

  // ── Popeyes ───────────────────────────────────────────────────
  OffProduct(name: 'Popeyes Classic Chicken Sandwich',     kcalPer100g: 700, isLocal: true, perServing: true, protein: 38, carbs: 59, fat: 29),
  OffProduct(name: 'Popeyes Spicy Chicken Sandwich',       kcalPer100g: 700, isLocal: true, perServing: true, protein: 38, carbs: 60, fat: 29),
  OffProduct(name: 'Popeyes Chicken Tenders (3pc)',        kcalPer100g: 340, isLocal: true, perServing: true, protein: 22, carbs: 24, fat: 14),
  OffProduct(name: 'Popeyes Regular Fries',                kcalPer100g: 290, isLocal: true, perServing: true, protein: 4, carbs: 40, fat: 12),

  // ── Krispy Kreme ──────────────────────────────────────────────
  OffProduct(name: 'Krispy Kreme Original Glazed',         kcalPer100g: 190, isLocal: true, perServing: true, protein: 2, carbs: 24, fat: 9),
  OffProduct(name: 'Krispy Kreme Chocolate Glazed',        kcalPer100g: 240, isLocal: true, perServing: true, protein: 3, carbs: 30, fat: 11),
  OffProduct(name: 'Krispy Kreme Strawberry Sprinkles',    kcalPer100g: 230, isLocal: true, perServing: true, protein: 2, carbs: 30, fat: 10),

  // ── Tim Hortons ───────────────────────────────────────────────
  OffProduct(name: 'Tim Hortons Double Double (medium)',   kcalPer100g: 230, isLocal: true, perServing: true, protein: 6, carbs: 29, fat: 8),
  OffProduct(name: 'Tim Hortons Timbit (1 glazed)',        kcalPer100g: 60,  isLocal: true, perServing: true, protein: 1, carbs: 8, fat: 2),
  OffProduct(name: 'Tim Hortons Chicken Sandwich',         kcalPer100g: 520, isLocal: true, perServing: true, protein: 28, carbs: 54, fat: 17),

  // ── Itsu ──────────────────────────────────────────────────────
  OffProduct(name: 'Itsu Chicken Katsu Curry',             kcalPer100g: 450, isLocal: true, perServing: true, protein: 24, carbs: 60, fat: 11),
  OffProduct(name: 'Itsu Rainbow Roll (8pc)',              kcalPer100g: 290, isLocal: true, perServing: true, protein: 14, carbs: 44, fat: 5),
  OffProduct(name: 'Itsu Miso Soup',                       kcalPer100g: 50,  isLocal: true, perServing: true, protein: 3.7, carbs: 6.1, fat: 1.2),
  OffProduct(name: 'Itsu Edamame',                         kcalPer100g: 100, isLocal: true, perServing: true, protein: 10, carbs: 9, fat: 3),

  // ── Leon ──────────────────────────────────────────────────────
  OffProduct(name: 'Leon Chicken Burger',                  kcalPer100g: 412, isLocal: true, perServing: true, protein: 35, carbs: 36, fat: 13),
  OffProduct(name: 'Leon Falafel Mezze',                   kcalPer100g: 380, isLocal: true, perServing: true, protein: 12, carbs: 48, fat: 16),
  OffProduct(name: 'Leon Chicken & Chorizo Box',           kcalPer100g: 490, isLocal: true, perServing: true, protein: 38, carbs: 42, fat: 18),

  // ── Pizza ─────────────────────────────────────────────────────
  OffProduct(name: "Papa John's Margherita (1 slice, med)",kcalPer100g: 195, isLocal: true, perServing: true, protein: 8, carbs: 26, fat: 6),
  OffProduct(name: "Papa John's Pepperoni (1 slice, med)", kcalPer100g: 225, isLocal: true, perServing: true, protein: 10, carbs: 26, fat: 9),
  OffProduct(name: 'Pizza Express Pollo Pesto',            kcalPer100g: 672, isLocal: true, perServing: true, protein: 40, carbs: 72, fat: 26),
  OffProduct(name: 'Pizza Express Dough Balls (6pc)',      kcalPer100g: 304, isLocal: true, perServing: true, protein: 8, carbs: 50, fat: 10),
  OffProduct(name: 'Zizzi Rustica Chicken',                kcalPer100g: 740, isLocal: true, perServing: true, protein: 40, carbs: 80, fat: 28),

  // ── Sushi / Japanese ──────────────────────────────────────────
  OffProduct(name: 'California Roll (6 pieces)',           kcalPer100g: 250, isLocal: true, perServing: true, protein: 8, carbs: 38, fat: 4),
  OffProduct(name: 'Salmon Nigiri (2 pieces)',             kcalPer100g: 130, isLocal: true, perServing: true, protein: 9, carbs: 20, fat: 2),
  OffProduct(name: 'Tuna Maki Roll (6 pieces)',            kcalPer100g: 180, isLocal: true, perServing: true, protein: 10.3, carbs: 32.1, fat: 1.1),
  OffProduct(name: 'Prawn Tempura Roll (6 pieces)',        kcalPer100g: 290, isLocal: true, perServing: true, protein: 9, carbs: 40, fat: 10),
  OffProduct(name: 'Ramen (chicken broth, bowl)',          kcalPer100g: 503, isLocal: true, perServing: true, protein: 32, carbs: 67, fat: 11),
  OffProduct(name: 'Miso soup (bowl)',                     kcalPer100g: 36,  isLocal: true, perServing: true, protein: 3, carbs: 5, fat: 1),
  OffProduct(name: 'Edamame (100g portion)',               kcalPer100g: 122, isLocal: true, perServing: true, protein: 11, carbs: 8, fat: 5),

  // ── Thai ──────────────────────────────────────────────────────
  OffProduct(name: 'Pad Thai (restaurant portion)',        kcalPer100g: 580, isLocal: true, perServing: true, protein: 28, carbs: 68, fat: 22),
  OffProduct(name: 'Green Curry with Rice (restaurant)',   kcalPer100g: 620, isLocal: true, perServing: true, protein: 28, carbs: 72, fat: 20),
  OffProduct(name: 'Tom Yum Soup (bowl)',                  kcalPer100g: 100, isLocal: true, perServing: true, protein: 8, carbs: 10, fat: 2),
  OffProduct(name: 'Chicken Satay (3 skewers)',            kcalPer100g: 320, isLocal: true, perServing: true, protein: 28, carbs: 12, fat: 16),

  // ── Mexican ───────────────────────────────────────────────────
  OffProduct(name: 'Chicken Fajitas (home, 2 wraps)',      kcalPer100g: 580, isLocal: true, perServing: true, protein: 36, carbs: 60, fat: 20),
  OffProduct(name: 'Beef Burrito (restaurant)',            kcalPer100g: 650, isLocal: true, perServing: true, protein: 32, carbs: 72, fat: 24),
  OffProduct(name: 'Chicken Quesadilla',                   kcalPer100g: 490, isLocal: true, perServing: true, protein: 28, carbs: 52, fat: 22),
  OffProduct(name: 'Guacamole (3 tbsp)',                   kcalPer100g: 100, isLocal: true, perServing: true, protein: 1, carbs: 5, fat: 9),
  OffProduct(name: 'Salsa (3 tbsp)',                       kcalPer100g: 25,  isLocal: true, perServing: true, protein: 1, carbs: 6, fat: 0),
  OffProduct(name: 'Nachos with cheese (portion)',         kcalPer100g: 480, isLocal: true, perServing: true, protein: 12, carbs: 52, fat: 24),

  // ── Middle Eastern ────────────────────────────────────────────
  OffProduct(name: 'Falafel wrap',                         kcalPer100g: 450, isLocal: true, perServing: true, protein: 14, carbs: 54, fat: 18),
  OffProduct(name: 'Shakshuka (2 eggs)',                   kcalPer100g: 320, isLocal: true, perServing: true, protein: 16, carbs: 18, fat: 20),
  OffProduct(name: 'Tzatziki (3 tbsp)',                    kcalPer100g: 60,  isLocal: true, perServing: true, protein: 2, carbs: 3, fat: 4),
  OffProduct(name: 'Tabbouleh salad (portion)',            kcalPer100g: 160, isLocal: true, perServing: true, protein: 4, carbs: 24, fat: 6),

  // ── More Indian takeaway ──────────────────────────────────────
  OffProduct(name: 'Chicken Jalfrezi (restaurant)',        kcalPer100g: 490, isLocal: true, perServing: true, protein: 38, carbs: 24, fat: 22),
  OffProduct(name: 'Lamb Korma (restaurant)',              kcalPer100g: 560, isLocal: true, perServing: true, protein: 32, carbs: 26, fat: 32),
  OffProduct(name: 'Prawn Balti (restaurant)',             kcalPer100g: 420, isLocal: true, perServing: true, protein: 28, carbs: 24, fat: 18),
  OffProduct(name: 'Palak Paneer (restaurant)',            kcalPer100g: 380, isLocal: true, perServing: true, protein: 14, carbs: 22, fat: 24),
  OffProduct(name: 'Dal Makhani (restaurant)',             kcalPer100g: 320, isLocal: true, perServing: true, protein: 14, carbs: 38, fat: 14),
  OffProduct(name: 'Chicken Tikka (starter)',              kcalPer100g: 250, isLocal: true, perServing: true, protein: 28, carbs: 6, fat: 10),
  OffProduct(name: 'Mixed Grill (restaurant)',             kcalPer100g: 680, isLocal: true, perServing: true, protein: 60, carbs: 18, fat: 32),

  // ── More Chinese takeaway ─────────────────────────────────────
  OffProduct(name: 'Kung Pao Chicken (Chinese)',           kcalPer100g: 480, isLocal: true, perServing: true, protein: 32, carbs: 32, fat: 22),
  OffProduct(name: 'Lemon Chicken (Chinese)',              kcalPer100g: 520, isLocal: true, perServing: true, protein: 32.5, carbs: 55.7, fat: 18.6),
  OffProduct(name: 'Prawn Fried Rice (Chinese)',           kcalPer100g: 420, isLocal: true, perServing: true, protein: 16, carbs: 54, fat: 12),
  OffProduct(name: 'Singapore Noodles (Chinese)',          kcalPer100g: 480, isLocal: true, perServing: true, protein: 20, carbs: 58, fat: 16),
  OffProduct(name: 'Crispy Duck with Pancakes',            kcalPer100g: 580, isLocal: true, perServing: true, protein: 32, carbs: 48, fat: 24),
  OffProduct(name: 'Beef & Black Bean (Chinese)',          kcalPer100g: 450, isLocal: true, perServing: true, protein: 28, carbs: 38, fat: 16),
  OffProduct(name: 'Chicken Chow Mein (Chinese)',          kcalPer100g: 490, isLocal: true, perServing: true, protein: 28, carbs: 54, fat: 16),

  // ── Home cooking mains ────────────────────────────────────────
  OffProduct(name: 'Spaghetti Bolognese (home portion)',   kcalPer100g: 620, isLocal: true, perServing: true, protein: 38, carbs: 66, fat: 18),
  OffProduct(name: 'Pasta Carbonara (home portion)',       kcalPer100g: 680, isLocal: true, perServing: true, protein: 28, carbs: 72, fat: 28),
  OffProduct(name: 'Pasta with Pesto (home portion)',      kcalPer100g: 540, isLocal: true, perServing: true, protein: 18, carbs: 68, fat: 20),
  OffProduct(name: 'Mac and Cheese (home portion)',        kcalPer100g: 560, isLocal: true, perServing: true, protein: 22, carbs: 64, fat: 22),
  OffProduct(name: "Shepherd's Pie (home portion)",       kcalPer100g: 520, isLocal: true, perServing: true, protein: 28, carbs: 52, fat: 20),
  OffProduct(name: 'Cottage Pie (home portion)',           kcalPer100g: 500, isLocal: true, perServing: true, protein: 28, carbs: 50, fat: 18),
  OffProduct(name: 'Lasagna (home portion)',               kcalPer100g: 580, isLocal: true, perServing: true, protein: 32, carbs: 56, fat: 24),
  OffProduct(name: 'Chilli con Carne with Rice (home)',    kcalPer100g: 620, isLocal: true, perServing: true, protein: 34, carbs: 68, fat: 16),
  OffProduct(name: 'Beef Stew (home portion)',             kcalPer100g: 450, isLocal: true, perServing: true, protein: 30, carbs: 42, fat: 16),
  OffProduct(name: 'Chicken Casserole (home portion)',     kcalPer100g: 420, isLocal: true, perServing: true, protein: 32, carbs: 38, fat: 14),
  OffProduct(name: 'Roast Chicken Dinner (full plate)',    kcalPer100g: 820, isLocal: true, perServing: true, protein: 60, carbs: 60, fat: 30),
  OffProduct(name: 'Sunday Roast Beef (full plate)',       kcalPer100g: 880, isLocal: true, perServing: true, protein: 64, carbs: 64, fat: 34),
  OffProduct(name: 'Fish Pie (home portion)',              kcalPer100g: 480, isLocal: true, perServing: true, protein: 28, carbs: 44, fat: 20),
  OffProduct(name: 'Chicken & Mushroom Pie',               kcalPer100g: 450, isLocal: true, perServing: true, protein: 24, carbs: 42, fat: 22),
  OffProduct(name: 'Stir Fry Chicken & Veg with Rice',     kcalPer100g: 520, isLocal: true, perServing: true, protein: 32, carbs: 56, fat: 12),
  OffProduct(name: 'Fried Rice (home)',                    kcalPer100g: 380, isLocal: true, perServing: true, protein: 14, carbs: 54, fat: 12),
  OffProduct(name: 'Noodles with Chicken (home)',          kcalPer100g: 420, isLocal: true, perServing: true, protein: 24, carbs: 50, fat: 12),

  // ── Roast dinner sides ────────────────────────────────────────
  OffProduct(name: 'Roast potatoes (3 medium)',            kcalPer100g: 290, isLocal: true, perServing: true, protein: 4, carbs: 44, fat: 12),
  OffProduct(name: 'Mashed potato (portion)',              kcalPer100g: 230, isLocal: true, perServing: true, protein: 4, carbs: 32, fat: 10),
  OffProduct(name: 'Yorkshire pudding (1)',                kcalPer100g: 90,  isLocal: true, perServing: true, protein: 3, carbs: 10, fat: 4),
  OffProduct(name: 'Stuffing ball (1)',                    kcalPer100g: 60,  isLocal: true, perServing: true, protein: 1, carbs: 8, fat: 2),
  OffProduct(name: 'Gravy (3 tbsp)',                       kcalPer100g: 45,  isLocal: true, perServing: true, protein: 1, carbs: 6, fat: 2),

  // ── Sandwiches & wraps (home) ─────────────────────────────────
  OffProduct(name: 'BLT sandwich (homemade)',              kcalPer100g: 380, isLocal: true, perServing: true, protein: 16, carbs: 38, fat: 16),
  OffProduct(name: 'Cheese & Ham toastie',                 kcalPer100g: 380, isLocal: true, perServing: true, protein: 18, carbs: 36, fat: 16),
  OffProduct(name: 'Prawn mayo sandwich',                  kcalPer100g: 320, isLocal: true, perServing: true, protein: 14, carbs: 36, fat: 12),
  OffProduct(name: "Cheese ploughman's sandwich",         kcalPer100g: 420, isLocal: true, perServing: true, protein: 16, carbs: 42, fat: 18),
  OffProduct(name: 'Egg mayo sandwich',                    kcalPer100g: 340, isLocal: true, perServing: true, protein: 12, carbs: 36, fat: 14),
  OffProduct(name: 'Avocado toast (2 slices)',             kcalPer100g: 340, isLocal: true, perServing: true, protein: 8, carbs: 36, fat: 16),
  OffProduct(name: 'Cheese on toast (2 slices)',           kcalPer100g: 320, isLocal: true, perServing: true, protein: 14, carbs: 32, fat: 14),

  // ── More breakfast ────────────────────────────────────────────
  OffProduct(name: "Kellogg's Special K (40g serving)",   kcalPer100g: 152, isLocal: true, perServing: true, protein: 6, carbs: 30, fat: 0),
  OffProduct(name: 'Shreddies (45g serving)',              kcalPer100g: 165, isLocal: true, perServing: true, protein: 5, carbs: 36, fat: 1),
  OffProduct(name: 'Crunchy Nut Cornflakes (40g serving)', kcalPer100g: 160, isLocal: true, perServing: true, protein: 2, carbs: 34, fat: 1),
  OffProduct(name: 'Frosties (40g serving)',               kcalPer100g: 148, isLocal: true, perServing: true, protein: 1, carbs: 35, fat: 0),
  OffProduct(name: 'Cheerios (30g serving)',               kcalPer100g: 113, isLocal: true, perServing: true, protein: 2, carbs: 23, fat: 1),
  OffProduct(name: 'Alpen Muesli (45g serving)',           kcalPer100g: 171, isLocal: true, perServing: true, protein: 4, carbs: 32, fat: 3),
  OffProduct(name: 'Overnight oats (jar, full)',           kcalPer100g: 320, isLocal: true, perServing: true, protein: 10, carbs: 46, fat: 10),
  OffProduct(name: 'Pancakes (2 medium, no topping)',      kcalPer100g: 220, isLocal: true, perServing: true, protein: 6, carbs: 30, fat: 7),
  OffProduct(name: 'French toast (2 slices)',              kcalPer100g: 290, isLocal: true, perServing: true, protein: 9, carbs: 36, fat: 12),

  // ── More proteins ─────────────────────────────────────────────
  OffProduct(name: 'Smoked salmon (100g)',                 kcalPer100g: 142, isLocal: true, protein: 24, carbs: 0, fat: 5),
  OffProduct(name: 'Mackerel (fillet, cooked)',            kcalPer100g: 239, isLocal: true, protein: 19, carbs: 0, fat: 17),
  OffProduct(name: 'Sardines (canned in oil)',             kcalPer100g: 208, isLocal: true, protein: 25, carbs: 0, fat: 14),
  OffProduct(name: 'Sea bass (fillet, cooked)',            kcalPer100g: 124, isLocal: true, protein: 21, carbs: 0, fat: 4),
  OffProduct(name: 'Haddock (fillet, cooked)',             kcalPer100g: 100, isLocal: true, protein: 20, carbs: 0, fat: 1),
  OffProduct(name: 'King prawns (cooked)',                 kcalPer100g: 99,  isLocal: true, protein: 22, carbs: 0, fat: 1),
  OffProduct(name: 'Scallops (cooked)',                    kcalPer100g: 111, isLocal: true, protein: 20, carbs: 2, fat: 2),
  OffProduct(name: 'Duck breast (cooked)',                 kcalPer100g: 201, isLocal: true, protein: 27, carbs: 0, fat: 11),
  OffProduct(name: 'Lamb mince (cooked)',                  kcalPer100g: 282, isLocal: true, protein: 30.5, carbs: 0, fat: 17.8),
  OffProduct(name: 'Pork belly (roasted)',                 kcalPer100g: 395, isLocal: true, protein: 20, carbs: 0, fat: 30),
  OffProduct(name: 'Beef sirloin steak (grilled)',         kcalPer100g: 219, isLocal: true, protein: 27, carbs: 0, fat: 12),
  OffProduct(name: 'Chicken breast (raw)',                 kcalPer100g: 110, isLocal: true, protein: 23, carbs: 0, fat: 2),
  OffProduct(name: 'Tofu (silken)',                        kcalPer100g: 55,  isLocal: true, protein: 6, carbs: 2.4, fat: 2.4),
  OffProduct(name: 'Tempeh',                              kcalPer100g: 192, isLocal: true, protein: 19, carbs: 9, fat: 11),
  OffProduct(name: 'Quorn mince',                          kcalPer100g: 100, isLocal: true, protein: 14, carbs: 4, fat: 3),
  OffProduct(name: 'Quorn fillet',                         kcalPer100g: 103, isLocal: true, protein: 14, carbs: 4, fat: 3),

  // ── More dairy / dairy-free ───────────────────────────────────
  OffProduct(name: 'Double cream (2 tbsp)',                kcalPer100g: 148, isLocal: true, perServing: true, protein: 1, carbs: 1, fat: 15),
  OffProduct(name: 'Single cream (2 tbsp)',                kcalPer100g: 60,  isLocal: true, perServing: true, protein: 0.7, carbs: 1.4, fat: 5.7),
  OffProduct(name: 'Crème fraîche (2 tbsp)',               kcalPer100g: 60,  isLocal: true, perServing: true, protein: 0.4, carbs: 0.9, fat: 6.1),
  OffProduct(name: 'Soured cream (2 tbsp)',                kcalPer100g: 50,  isLocal: true, perServing: true, protein: 0.8, carbs: 1.5, fat: 4.5),
  OffProduct(name: 'Philadelphia cream cheese (30g)',      kcalPer100g: 90,  isLocal: true, perServing: true, protein: 2, carbs: 2, fat: 9),
  OffProduct(name: 'Skyr (170g pot)',                      kcalPer100g: 130, isLocal: true, perServing: true, protein: 20, carbs: 11, fat: 0),
  OffProduct(name: 'Quark (150g pot)',                     kcalPer100g: 90,  isLocal: true, perServing: true, protein: 16, carbs: 7, fat: 0),
  OffProduct(name: 'Ice cream vanilla (2 scoops)',         kcalPer100g: 200, isLocal: true, perServing: true, protein: 3.9, carbs: 25.8, fat: 9),

  // ── Bread / baked ─────────────────────────────────────────────
  OffProduct(name: 'Sourdough bread (slice)',              kcalPer100g: 90,  isLocal: true, perServing: true, protein: 3, carbs: 15, fat: 1),
  OffProduct(name: 'Rye bread (slice)',                    kcalPer100g: 65,  isLocal: true, perServing: true, protein: 2.3, carbs: 12.2, fat: 0.8),
  OffProduct(name: 'Ciabatta (small roll)',                kcalPer100g: 160, isLocal: true, perServing: true, protein: 5, carbs: 32, fat: 2),
  OffProduct(name: 'Focaccia (slice)',                     kcalPer100g: 180, isLocal: true, perServing: true, protein: 3, carbs: 26, fat: 5),
  OffProduct(name: 'Breadsticks (3)',                      kcalPer100g: 75,  isLocal: true, perServing: true, protein: 1.9, carbs: 12.6, fat: 1.9),

  // ── Snacks (more) ─────────────────────────────────────────────
  OffProduct(name: 'Jaffa Cakes (2)',                      kcalPer100g: 90,  isLocal: true, perServing: true, protein: 0.8, carbs: 18.3, fat: 1.5),
  OffProduct(name: 'Bourbon biscuit (1)',                  kcalPer100g: 67,  isLocal: true, perServing: true, protein: 0.8, carbs: 8.4, fat: 3.4),
  OffProduct(name: 'Custard cream (1)',                    kcalPer100g: 60,  isLocal: true, perServing: true, protein: 0.7, carbs: 8.2, fat: 2.7),
  OffProduct(name: 'Rich Tea biscuit (1)',                 kcalPer100g: 36,  isLocal: true, perServing: true, protein: 1, carbs: 11, fat: 2),
  OffProduct(name: 'Oreo (2 cookies)',                     kcalPer100g: 107, isLocal: true, perServing: true, protein: 1, carbs: 17, fat: 4),
  OffProduct(name: 'Flapjack (small)',                     kcalPer100g: 230, isLocal: true, perServing: true, protein: 3, carbs: 32, fat: 11),
  OffProduct(name: 'Nature Valley bar (1)',                kcalPer100g: 180, isLocal: true, perServing: true, protein: 3, carbs: 29, fat: 6),
  OffProduct(name: 'Nakd bar (1)',                         kcalPer100g: 134, isLocal: true, perServing: true, protein: 2.8, carbs: 19.6, fat: 4.9),
  OffProduct(name: 'Protein bar (generic, 50g)',           kcalPer100g: 200, isLocal: true, perServing: true, protein: 16.5, carbs: 20.6, fat: 5.8),
  OffProduct(name: 'Peperami (25g)',                       kcalPer100g: 125, isLocal: true, perServing: true, protein: 6, carbs: 1, fat: 11),
  OffProduct(name: 'Babybel (1 mini)',                     kcalPer100g: 57,  isLocal: true, perServing: true, protein: 4.4, carbs: 0, fat: 4.4),
  OffProduct(name: 'Cheese string (1)',                    kcalPer100g: 60,  isLocal: true, perServing: true, protein: 5.2, carbs: 0, fat: 4.3),

  // ── Chocolate & sweets ────────────────────────────────────────
  OffProduct(name: 'Mars bar',                             kcalPer100g: 230, isLocal: true, perServing: true, protein: 2.6, carbs: 38.9, fat: 7.1),
  OffProduct(name: 'Bounty (1 bar)',                       kcalPer100g: 139, isLocal: true, perServing: true, protein: 1.2, carbs: 20, fat: 6),
  OffProduct(name: 'Crunchie bar',                         kcalPer100g: 171, isLocal: true, perServing: true, protein: 1.2, carbs: 29.2, fat: 5.5),
  OffProduct(name: 'Flake bar',                            kcalPer100g: 170, isLocal: true, perServing: true, protein: 2, carbs: 22.3, fat: 8.1),
  OffProduct(name: 'Wispa bar',                            kcalPer100g: 155, isLocal: true, perServing: true, protein: 2.1, carbs: 18.6, fat: 8),
  // ── Hot drinks ────────────────────────────────────────────────
  OffProduct(name: 'Tea with semi-skimmed milk (mug)',     kcalPer100g: 20,  isLocal: true, perServing: true, protein: 1, carbs: 1, fat: 1),
  OffProduct(name: 'Black coffee (mug)',                   kcalPer100g: 2,   isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 0),
  OffProduct(name: 'Cappuccino (café, medium)',            kcalPer100g: 100, isLocal: true, perServing: true, protein: 6.2, carbs: 10.1, fat: 3.9),
  OffProduct(name: 'Americano (café, medium)',             kcalPer100g: 15,  isLocal: true, perServing: true, protein: 1, carbs: 1, fat: 0),
  OffProduct(name: 'Espresso (single)',                    kcalPer100g: 5,   isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 0),
  OffProduct(name: 'Hot chocolate (mug, made with milk)',  kcalPer100g: 200, isLocal: true, perServing: true, protein: 8.3, carbs: 26.7, fat: 6.7),
  OffProduct(name: 'Matcha latte (medium, oat milk)',      kcalPer100g: 150, isLocal: true, perServing: true, protein: 3, carbs: 24, fat: 5),

  // ── More soft drinks ──────────────────────────────────────────
  OffProduct(name: 'Fanta Orange (330ml can)',             kcalPer100g: 139, isLocal: true, perServing: true, protein: 0, carbs: 35, fat: 0),
  OffProduct(name: 'Sprite / 7UP (330ml can)',             kcalPer100g: 139, isLocal: true, perServing: true, protein: 0, carbs: 36, fat: 0),
  OffProduct(name: 'Irn-Bru (330ml can)',                  kcalPer100g: 136, isLocal: true, perServing: true, protein: 0, carbs: 36, fat: 0),
  OffProduct(name: 'Innocent Smoothie (250ml)',            kcalPer100g: 130, isLocal: true, perServing: true, protein: 1, carbs: 32, fat: 0),
  OffProduct(name: 'Tropicana OJ (250ml)',                 kcalPer100g: 113, isLocal: true, perServing: true, protein: 2, carbs: 26, fat: 0),
  OffProduct(name: 'Coconut water (330ml)',                kcalPer100g: 60,  isLocal: true, perServing: true, protein: 1, carbs: 14, fat: 0),
  OffProduct(name: 'Protein shake (ready-made, 330ml)',    kcalPer100g: 180, isLocal: true, perServing: true, protein: 25, carbs: 10, fat: 4),
  OffProduct(name: 'Coca-Cola (500ml bottle)',             kcalPer100g: 210, isLocal: true, perServing: true, protein: 0, carbs: 53, fat: 0),

  // ── More alcohol ──────────────────────────────────────────────
  OffProduct(name: 'Cider — pint (568ml, Strongbow)',      kcalPer100g: 227, isLocal: true, perServing: true, protein: 0, carbs: 23, fat: 0),
  OffProduct(name: 'WKD Blue (275ml)',                     kcalPer100g: 165, isLocal: true, perServing: true, protein: 0, carbs: 26, fat: 0),
  OffProduct(name: 'Aperol Spritz (glass)',                kcalPer100g: 125, isLocal: true, perServing: true, protein: 0.2, carbs: 11, fat: 0),
  OffProduct(name: 'Mojito (glass)',                       kcalPer100g: 180, isLocal: true, perServing: true, protein: 0, carbs: 20, fat: 0),
  OffProduct(name: "Pimm's & lemonade (glass)",           kcalPer100g: 130, isLocal: true, perServing: true, protein: 0, carbs: 22, fat: 0),
  OffProduct(name: 'Rum & Coke (single)',                  kcalPer100g: 130, isLocal: true, perServing: true, protein: 0, carbs: 18, fat: 0),
  OffProduct(name: 'Baileys (50ml)',                       kcalPer100g: 163, isLocal: true, perServing: true, protein: 1.5, carbs: 10, fat: 6.5),
  OffProduct(name: 'Corona (330ml)',                       kcalPer100g: 148, isLocal: true, perServing: true, protein: 1.2, carbs: 14, fat: 0),
  OffProduct(name: 'Heineken (330ml)',                     kcalPer100g: 139, isLocal: true, perServing: true, protein: 1.4, carbs: 10, fat: 0),
  OffProduct(name: 'Peroni (330ml)',                       kcalPer100g: 136, isLocal: true, perServing: true, protein: 1.3, carbs: 8, fat: 0),
  OffProduct(name: 'Kopparberg Strawberry & Lime (500ml)', kcalPer100g: 260, isLocal: true, perServing: true, protein: 0, carbs: 39, fat: 0),

  // ── More sauces / condiments ──────────────────────────────────
  OffProduct(name: 'Brown sauce / HP (tbsp)',              kcalPer100g: 20,  isLocal: true, perServing: true, protein: 0.2, carbs: 4.6, fat: 0),
  OffProduct(name: 'Mustard (tsp)',                        kcalPer100g: 10,  isLocal: true, perServing: true, protein: 0.5, carbs: 0.4, fat: 0.7),
  OffProduct(name: 'Pesto (2 tbsp)',                       kcalPer100g: 130, isLocal: true, perServing: true, protein: 1.5, carbs: 1, fat: 13),
  OffProduct(name: 'Sriracha (tsp)',                       kcalPer100g: 10,  isLocal: true, perServing: true, protein: 0.1, carbs: 1.9, fat: 0.1),
  OffProduct(name: 'Sweet chilli sauce (tbsp)',            kcalPer100g: 35,  isLocal: true, perServing: true, protein: 0.1, carbs: 8.5, fat: 0),
  OffProduct(name: 'Mango chutney (tbsp)',                 kcalPer100g: 50,  isLocal: true, perServing: true, protein: 0.1, carbs: 12, fat: 0.1),
  OffProduct(name: 'Raita (3 tbsp)',                       kcalPer100g: 50,  isLocal: true, perServing: true, protein: 2.5, carbs: 4, fat: 2.5),
  OffProduct(name: 'Tahini (tbsp)',                        kcalPer100g: 90,  isLocal: true, perServing: true, protein: 2.6, carbs: 3, fat: 8),
  OffProduct(name: 'Cream cheese (tbsp)',                  kcalPer100g: 50,  isLocal: true, perServing: true, protein: 1, carbs: 0.8, fat: 4.8),
  OffProduct(name: 'Jam / marmalade (tbsp)',               kcalPer100g: 50,  isLocal: true, perServing: true, protein: 0.1, carbs: 12.5, fat: 0),
  OffProduct(name: 'Honey (tbsp)',                         kcalPer100g: 64,  isLocal: true, perServing: true, protein: 0, carbs: 17, fat: 0),
  OffProduct(name: 'Nutella (tbsp)',                       kcalPer100g: 100, isLocal: true, perServing: true, protein: 1, carbs: 11, fat: 5.8),

  // ── Cooking oils & fats ───────────────────────────────────────
  OffProduct(name: 'Butter (tbsp / 14g)',                  kcalPer100g: 100, isLocal: true, perServing: true, protein: 0.1, carbs: 0, fat: 11.4),
  OffProduct(name: 'Coconut oil (tbsp)',                   kcalPer100g: 117, isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 13.5),
  OffProduct(name: 'Rapeseed oil (tbsp)',                  kcalPer100g: 124, isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 14),
  OffProduct(name: 'Sesame oil (tsp)',                     kcalPer100g: 40,  isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 4.5),

  // ── Supermarket / cupboard staples ───────────────────────────
  OffProduct(name: 'Chopped tomatoes (can, 400g)',         kcalPer100g: 76,  isLocal: true, perServing: true, protein: 4, carbs: 12, fat: 0.4),
  OffProduct(name: 'Coconut milk (half can, 200ml)',       kcalPer100g: 180, isLocal: true, perServing: true, protein: 1.6, carbs: 3, fat: 18),
  OffProduct(name: 'Instant noodles (1 pack cooked)',      kcalPer100g: 380, isLocal: true, perServing: true, protein: 8, carbs: 52, fat: 15),
  OffProduct(name: 'Heinz Cream of Tomato Soup (can)',     kcalPer100g: 230, isLocal: true, perServing: true, protein: 3.5, carbs: 28, fat: 11.5),
  OffProduct(name: 'Cup-a-Soup (1 sachet)',                kcalPer100g: 60,  isLocal: true, perServing: true, protein: 1, carbs: 10, fat: 2),
  OffProduct(name: 'Microwave rice pouch (250g)',          kcalPer100g: 325, isLocal: true, perServing: true, protein: 7, carbs: 64, fat: 4),
  OffProduct(name: 'Microwave pasta pouch (300g)',         kcalPer100g: 330, isLocal: true, perServing: true, protein: 11, carbs: 60, fat: 4),

  // ── Gym / health supplements ─────────────────────────────────
  OffProduct(name: 'Whey protein (1 scoop, 30g)',          kcalPer100g: 113, isLocal: true, perServing: true, protein: 22, carbs: 3, fat: 1.5),
  OffProduct(name: 'Mass gainer shake (1 serving)',        kcalPer100g: 400, isLocal: true, perServing: true, protein: 25, carbs: 65, fat: 4),
  OffProduct(name: 'Creatine (1 tsp, negligible kcal)',    kcalPer100g: 5,   isLocal: true, perServing: true, protein: 0, carbs: 0, fat: 0),
  OffProduct(name: 'BCAA powder (1 scoop)',                kcalPer100g: 20,  isLocal: true, perServing: true, protein: 5, carbs: 0, fat: 0),

  // ── More vegetables ───────────────────────────────────────────
  OffProduct(name: 'Brussels sprouts',                     kcalPer100g: 43,  isLocal: true, protein: 3, carbs: 7, fat: 0),
  OffProduct(name: 'Parsnip (roasted)',                    kcalPer100g: 100, isLocal: true, protein: 1.6, carbs: 15, fat: 4),
  OffProduct(name: 'Beetroot (cooked)',                    kcalPer100g: 44,  isLocal: true, protein: 1.7, carbs: 10, fat: 0.2),
  OffProduct(name: 'Artichoke (cooked)',                   kcalPer100g: 47,  isLocal: true, protein: 2.3, carbs: 8.9, fat: 0.2),
  OffProduct(name: 'Pak choi',                             kcalPer100g: 13,  isLocal: true, protein: 1, carbs: 2, fat: 0),
  OffProduct(name: 'Spring onion',                         kcalPer100g: 32,  isLocal: true, protein: 1, carbs: 7, fat: 0),
  OffProduct(name: 'Aubergine',                            kcalPer100g: 25,  isLocal: true, protein: 1, carbs: 6, fat: 0),
  OffProduct(name: 'Turnip',                               kcalPer100g: 28,  isLocal: true, protein: 1, carbs: 6, fat: 0),
  OffProduct(name: 'Radish',                               kcalPer100g: 16,  isLocal: true, protein: 1, carbs: 4, fat: 0),
  OffProduct(name: 'Rocket',                               kcalPer100g: 25,  isLocal: true, protein: 3, carbs: 4, fat: 0),
  OffProduct(name: 'Watercress',                           kcalPer100g: 22,  isLocal: true, protein: 3, carbs: 1, fat: 0),
  OffProduct(name: 'Iceberg lettuce',                      kcalPer100g: 14,  isLocal: true, protein: 1, carbs: 2, fat: 0),
  OffProduct(name: 'Red cabbage',                          kcalPer100g: 31,  isLocal: true, protein: 1, carbs: 7, fat: 0),
  OffProduct(name: 'White cabbage',                        kcalPer100g: 27,  isLocal: true, protein: 1, carbs: 6, fat: 0),
  OffProduct(name: 'Tenderstem broccoli',                  kcalPer100g: 35,  isLocal: true, protein: 3, carbs: 5, fat: 0),
  OffProduct(name: 'Baby spinach',                         kcalPer100g: 23,  isLocal: true, protein: 3, carbs: 4, fat: 0),
  OffProduct(name: 'Sugar snap peas',                      kcalPer100g: 42,  isLocal: true, protein: 3, carbs: 7, fat: 0),
  OffProduct(name: 'Mangetout',                            kcalPer100g: 32,  isLocal: true, protein: 3, carbs: 6, fat: 0),
  OffProduct(name: 'Broad beans',                          kcalPer100g: 48,  isLocal: true, protein: 4.5, carbs: 6.2, fat: 0.6),
  OffProduct(name: 'Swede (mashed)',                       kcalPer100g: 56,  isLocal: true, protein: 0.9, carbs: 5, fat: 3.3),
  OffProduct(name: 'Celeriac',                             kcalPer100g: 42,  isLocal: true, protein: 2, carbs: 9, fat: 0),
  OffProduct(name: 'Fennel',                               kcalPer100g: 31,  isLocal: true, protein: 1, carbs: 7, fat: 0),
  OffProduct(name: 'Butterhead lettuce',                   kcalPer100g: 15,  isLocal: true, protein: 1, carbs: 2, fat: 0),

  // ── More fruit ────────────────────────────────────────────────
  OffProduct(name: 'Passion fruit (1)',                    kcalPer100g: 17,  isLocal: true, perServing: true, protein: 0.4, carbs: 3.7, fat: 0.1),
  OffProduct(name: 'Dragon fruit (100g)',                  kcalPer100g: 60,  isLocal: true, protein: 1.2, carbs: 13, fat: 0.4),
  OffProduct(name: 'Lychee',                               kcalPer100g: 66,  isLocal: true, protein: 1, carbs: 17, fat: 0),
  OffProduct(name: 'Papaya (100g)',                        kcalPer100g: 43,  isLocal: true, protein: 0.4, carbs: 9.7, fat: 0.3),
  OffProduct(name: 'Guava',                                kcalPer100g: 68,  isLocal: true, protein: 2.6, carbs: 12.4, fat: 0.9),
  OffProduct(name: 'Plum (1)',                             kcalPer100g: 46,  isLocal: true, perServing: true, protein: 0.7, carbs: 11, fat: 0.3),
  OffProduct(name: 'Nectarine (1)',                        kcalPer100g: 44,  isLocal: true, perServing: true, protein: 1.1, carbs: 10.5, fat: 0.3),
  OffProduct(name: 'Apricot (1)',                          kcalPer100g: 20,  isLocal: true, perServing: true, protein: 0.5, carbs: 4.5, fat: 0.1),
  OffProduct(name: 'Fig (1 fresh)',                        kcalPer100g: 37,  isLocal: true, perServing: true, protein: 0.4, carbs: 8.5, fat: 0.2),
  OffProduct(name: 'Dates (3)',                            kcalPer100g: 90,  isLocal: true, perServing: true, protein: 0.8, carbs: 23, fat: 0.1),
  OffProduct(name: 'Raisins (30g)',                        kcalPer100g: 90,  isLocal: true, perServing: true, protein: 0.9, carbs: 23, fat: 0.1),
  OffProduct(name: 'Dried mango (30g)',                    kcalPer100g: 100, isLocal: true, perServing: true, protein: 0.8, carbs: 24, fat: 0.3),
  OffProduct(name: 'Prunes (3)',                           kcalPer100g: 60,  isLocal: true, perServing: true, protein: 0.6, carbs: 15, fat: 0.1),
  OffProduct(name: 'Cranberries (dried, 30g)',             kcalPer100g: 93,  isLocal: true, perServing: true, protein: 0, carbs: 25, fat: 0.4),
  OffProduct(name: 'Raspberries',                          kcalPer100g: 52,  isLocal: true, protein: 1, carbs: 12, fat: 0),
  OffProduct(name: 'Blackberries',                         kcalPer100g: 43,  isLocal: true, protein: 1, carbs: 10, fat: 0),
  OffProduct(name: 'Blackcurrants',                        kcalPer100g: 28,  isLocal: true, protein: 1, carbs: 15, fat: 0),
  OffProduct(name: 'Melon (honeydew)',                     kcalPer100g: 36,  isLocal: true, protein: 0.5, carbs: 9, fat: 0.1),
  OffProduct(name: 'Cantaloupe melon',                     kcalPer100g: 34,  isLocal: true, protein: 1, carbs: 8, fat: 0),
  OffProduct(name: 'Pomelo',                               kcalPer100g: 38,  isLocal: true, protein: 1, carbs: 10, fat: 0),
  OffProduct(name: 'Tangerine / satsuma (1)',              kcalPer100g: 35,  isLocal: true, perServing: true, protein: 0.6, carbs: 8.5, fat: 0.2),
  OffProduct(name: 'Grapefruit (half)',                    kcalPer100g: 42,  isLocal: true, perServing: true, protein: 0.8, carbs: 10, fat: 0.1),

  // ── More grains / pulses ──────────────────────────────────────
  OffProduct(name: 'Bulgur wheat (cooked)',                kcalPer100g: 83,  isLocal: true, protein: 3.1, carbs: 18.6, fat: 0.2),
  OffProduct(name: 'Barley (cooked)',                      kcalPer100g: 123, isLocal: true, protein: 2.3, carbs: 28, fat: 0.4),
  OffProduct(name: 'Polenta (cooked)',                     kcalPer100g: 71,  isLocal: true, protein: 1.6, carbs: 15, fat: 0.4),
  OffProduct(name: 'Noodles — egg (cooked)',               kcalPer100g: 138, isLocal: true, protein: 4.5, carbs: 25, fat: 2),
  OffProduct(name: 'Noodles — rice (cooked)',              kcalPer100g: 109, isLocal: true, protein: 1.8, carbs: 24, fat: 0.2),
  OffProduct(name: 'Basmati rice (cooked)',                kcalPer100g: 138, isLocal: true, protein: 3, carbs: 30, fat: 0.4),
  OffProduct(name: 'Jasmine rice (cooked)',                kcalPer100g: 130, isLocal: true, protein: 2.7, carbs: 28, fat: 0.3),
  OffProduct(name: 'Black beans (cooked)',                 kcalPer100g: 132, isLocal: true, protein: 8.9, carbs: 23.7, fat: 0.5),
  OffProduct(name: 'Butter beans (cooked)',                kcalPer100g: 103, isLocal: true, protein: 7, carbs: 18, fat: 0.4),
  OffProduct(name: 'Green lentils (cooked)',               kcalPer100g: 116, isLocal: true, protein: 9, carbs: 20, fat: 0.4),
  OffProduct(name: 'Red lentils (cooked)',                 kcalPer100g: 100, isLocal: true, protein: 7.6, carbs: 17.5, fat: 0.4),
  OffProduct(name: 'Split peas (cooked)',                  kcalPer100g: 118, isLocal: true, protein: 8.3, carbs: 21, fat: 0.4),

  // ── More nuts & seeds ─────────────────────────────────────────
  OffProduct(name: 'Pistachios (30g)',                     kcalPer100g: 170, isLocal: true, perServing: true, protein: 6, carbs: 8, fat: 13.5),
  OffProduct(name: 'Macadamia nuts (30g)',                 kcalPer100g: 204, isLocal: true, perServing: true, protein: 2.1, carbs: 3.5, fat: 20.1),
  OffProduct(name: 'Hazelnuts (30g)',                      kcalPer100g: 188, isLocal: true, perServing: true, protein: 4.5, carbs: 5, fat: 18.3),
  OffProduct(name: 'Pumpkin seeds (30g)',                  kcalPer100g: 160, isLocal: true, perServing: true, protein: 8.8, carbs: 3, fat: 13.7),
  OffProduct(name: 'Sunflower seeds (30g)',                kcalPer100g: 174, isLocal: true, perServing: true, protein: 6.2, carbs: 6, fat: 15.5),
  OffProduct(name: 'Flaxseeds / linseeds (tbsp)',          kcalPer100g: 55,  isLocal: true, perServing: true, protein: 1.9, carbs: 3, fat: 4.3),
  OffProduct(name: 'Chia seeds (tbsp)',                    kcalPer100g: 69,  isLocal: true, perServing: true, protein: 2.4, carbs: 6, fat: 4.4),
  OffProduct(name: 'Hemp seeds (3 tbsp)',                  kcalPer100g: 170, isLocal: true, perServing: true, protein: 9.5, carbs: 2.6, fat: 14.6),
  OffProduct(name: 'Almond butter (tbsp)',                 kcalPer100g: 100, isLocal: true, perServing: true, protein: 3.4, carbs: 3, fat: 9),
  OffProduct(name: 'Cashew butter (tbsp)',                 kcalPer100g: 94,  isLocal: true, perServing: true, protein: 2.8, carbs: 4.4, fat: 7.9),
  OffProduct(name: 'Brazil nuts (30g)',                    kcalPer100g: 196, isLocal: true, perServing: true, protein: 4.3, carbs: 3.6, fat: 20),
  OffProduct(name: 'Pecan nuts (30g)',                     kcalPer100g: 207, isLocal: true, perServing: true, protein: 2.8, carbs: 4.2, fat: 21.6),

  // ── More seafood ──────────────────────────────────────────────
  OffProduct(name: 'Crab meat (100g)',                     kcalPer100g: 97,  isLocal: true, protein: 19.4, carbs: 0, fat: 1.5),
  OffProduct(name: 'Mussels (cooked)',                     kcalPer100g: 86,  isLocal: true, protein: 12, carbs: 3.7, fat: 2.2),
  OffProduct(name: 'Clams (cooked)',                       kcalPer100g: 148, isLocal: true, protein: 25.5, carbs: 5, fat: 2),
  OffProduct(name: 'Squid / calamari (fried)',             kcalPer100g: 175, isLocal: true, protein: 18, carbs: 8, fat: 7.5),
  OffProduct(name: 'Lobster (cooked)',                     kcalPer100g: 89,  isLocal: true, protein: 19, carbs: 0, fat: 0.9),
  OffProduct(name: 'Trout (cooked)',                       kcalPer100g: 190, isLocal: true, protein: 26, carbs: 0, fat: 9.5),
  OffProduct(name: 'Tuna steak (grilled)',                 kcalPer100g: 184, isLocal: true, protein: 29.9, carbs: 0, fat: 6.3),
  OffProduct(name: 'Pollock (cooked)',                     kcalPer100g: 92,  isLocal: true, protein: 19.4, carbs: 0, fat: 1.2),
  OffProduct(name: 'Tilapia (cooked)',                     kcalPer100g: 128, isLocal: true, protein: 26, carbs: 0, fat: 2.7),

  // ── Indian breads & extras ────────────────────────────────────
  OffProduct(name: 'Roti / chapati (1)',                   kcalPer100g: 120, isLocal: true, perServing: true, protein: 3.5, carbs: 20, fat: 3),
  OffProduct(name: 'Paratha (1)',                          kcalPer100g: 230, isLocal: true, perServing: true, protein: 4.5, carbs: 30, fat: 10),
  OffProduct(name: 'Puri (1)',                             kcalPer100g: 100, isLocal: true, perServing: true, protein: 2, carbs: 11, fat: 5.5),
  OffProduct(name: 'Dosa (1 plain)',                       kcalPer100g: 160, isLocal: true, perServing: true, protein: 4, carbs: 28, fat: 3.5),
  OffProduct(name: 'Idli (2)',                             kcalPer100g: 100, isLocal: true, perServing: true, protein: 3.5, carbs: 21, fat: 0.4),
  OffProduct(name: 'Aloo Gobi (portion)',                  kcalPer100g: 230, isLocal: true, perServing: true, protein: 5, carbs: 25, fat: 12),
  OffProduct(name: 'Saag Aloo (portion)',                  kcalPer100g: 260, isLocal: true, perServing: true, protein: 5, carbs: 25, fat: 15),
  OffProduct(name: 'Chana Masala (portion)',               kcalPer100g: 290, isLocal: true, perServing: true, protein: 11, carbs: 35, fat: 12),
  OffProduct(name: 'Lamb Vindaloo (restaurant)',           kcalPer100g: 540, isLocal: true, perServing: true, protein: 32, carbs: 15, fat: 39),
  OffProduct(name: 'Fish Curry (restaurant)',              kcalPer100g: 380, isLocal: true, perServing: true, protein: 30, carbs: 12, fat: 24),
  OffProduct(name: 'Bhindi Masala / Okra (portion)',       kcalPer100g: 180, isLocal: true, perServing: true, protein: 4, carbs: 14, fat: 12),
  OffProduct(name: 'Raita (full portion)',                 kcalPer100g: 90,  isLocal: true, perServing: true, protein: 5, carbs: 7, fat: 4),

  // ── Korean ────────────────────────────────────────────────────
  OffProduct(name: 'Bibimbap (bowl)',                      kcalPer100g: 580, isLocal: true, perServing: true, protein: 25, carbs: 80, fat: 17),
  OffProduct(name: 'Korean Fried Chicken (portion)',       kcalPer100g: 520, isLocal: true, perServing: true, protein: 30, carbs: 35, fat: 29),
  OffProduct(name: 'Kimchi (portion)',                     kcalPer100g: 50,  isLocal: true, perServing: true, protein: 2, carbs: 8, fat: 1),
  OffProduct(name: 'Japchae noodles (portion)',            kcalPer100g: 420, isLocal: true, perServing: true, protein: 12, carbs: 65, fat: 12),
  OffProduct(name: 'Bao bun with pork belly (1)',          kcalPer100g: 280, isLocal: true, perServing: true, protein: 10, carbs: 30, fat: 13),

  // ── Greek / Mediterranean ─────────────────────────────────────
  OffProduct(name: 'Moussaka (portion)',                   kcalPer100g: 480, isLocal: true, perServing: true, protein: 24, carbs: 25, fat: 32),
  OffProduct(name: 'Spanakopita (slice)',                  kcalPer100g: 260, isLocal: true, perServing: true, protein: 8, carbs: 20, fat: 17),
  OffProduct(name: 'Greek salad (restaurant)',             kcalPer100g: 230, isLocal: true, perServing: true, protein: 7, carbs: 9, fat: 19),
  OffProduct(name: 'Souvlaki wrap',                        kcalPer100g: 490, isLocal: true, perServing: true, protein: 32.5, carbs: 53.4, fat: 16.3),
  OffProduct(name: 'Kleftiko — lamb (restaurant)',         kcalPer100g: 580, isLocal: true, perServing: true, protein: 45, carbs: 20, fat: 35),

  // ── West African / Caribbean ──────────────────────────────────
  OffProduct(name: 'Jollof rice (portion)',                kcalPer100g: 380, isLocal: true, perServing: true, protein: 7, carbs: 62, fat: 11),
  OffProduct(name: 'Puff puff (3 pieces)',                 kcalPer100g: 260, isLocal: true, perServing: true, protein: 5, carbs: 38, fat: 10),
  OffProduct(name: 'Suya (skewer, 100g)',                  kcalPer100g: 230, isLocal: true, perServing: true, protein: 26, carbs: 5, fat: 12),
  OffProduct(name: 'Egusi soup (portion)',                 kcalPer100g: 420, isLocal: true, perServing: true, protein: 25, carbs: 12, fat: 31),
  OffProduct(name: 'Pounded yam (portion)',                kcalPer100g: 330, isLocal: true, perServing: true, protein: 3.5, carbs: 78, fat: 0.5),
  OffProduct(name: 'Eba / garri (portion)',                kcalPer100g: 290, isLocal: true, perServing: true, protein: 1.5, carbs: 70, fat: 0.5),
  OffProduct(name: 'Jerk chicken (portion)',               kcalPer100g: 360, isLocal: true, perServing: true, protein: 38, carbs: 8, fat: 19),
  OffProduct(name: 'Rice & peas (portion)',                kcalPer100g: 380, isLocal: true, perServing: true, protein: 10, carbs: 62, fat: 10),
  OffProduct(name: 'Plantain (fried, 100g)',               kcalPer100g: 180, isLocal: true, protein: 1.5, carbs: 30, fat: 7),
  OffProduct(name: 'Scotch bonnet pepper (1)',             kcalPer100g: 5,   isLocal: true, perServing: true, protein: 0.2, carbs: 1, fat: 0),

  // ── Desserts ──────────────────────────────────────────────────
  OffProduct(name: 'Tiramisu (portion)',                   kcalPer100g: 290, isLocal: true, perServing: true, protein: 5, carbs: 30, fat: 17),
  OffProduct(name: 'Cheesecake (slice)',                   kcalPer100g: 320, isLocal: true, perServing: true, protein: 5, carbs: 28, fat: 21),
  OffProduct(name: 'Chocolate brownie',                    kcalPer100g: 350, isLocal: true, perServing: true, protein: 4, carbs: 43.9, fat: 17.6),
  OffProduct(name: 'Sticky toffee pudding (portion)',      kcalPer100g: 380, isLocal: true, perServing: true, protein: 4, carbs: 58, fat: 15),
  OffProduct(name: 'Apple crumble (portion)',              kcalPer100g: 290, isLocal: true, perServing: true, protein: 3, carbs: 45, fat: 11),
  OffProduct(name: 'Chocolate lava cake (1)',              kcalPer100g: 340, isLocal: true, perServing: true, protein: 5, carbs: 38, fat: 19),
  OffProduct(name: 'Crème brûlée (portion)',               kcalPer100g: 230, isLocal: true, perServing: true, protein: 4, carbs: 22, fat: 14),
  OffProduct(name: 'Panna cotta (portion)',                kcalPer100g: 200, isLocal: true, perServing: true, protein: 3, carbs: 18, fat: 13),
  OffProduct(name: 'Chocolate mousse (portion)',           kcalPer100g: 180, isLocal: true, perServing: true, protein: 4, carbs: 18, fat: 10),
  OffProduct(name: 'Eton mess (portion)',                  kcalPer100g: 260, isLocal: true, perServing: true, protein: 3, carbs: 30, fat: 14),
  OffProduct(name: 'Ice cream sundae (restaurant)',        kcalPer100g: 430, isLocal: true, perServing: true, protein: 8, carbs: 60, fat: 18),
  OffProduct(name: 'Sorbet (2 scoops)',                    kcalPer100g: 140, isLocal: true, perServing: true, protein: 0.5, carbs: 35, fat: 0),
  OffProduct(name: 'Custard (100ml)',                      kcalPer100g: 100, isLocal: true, perServing: true, protein: 3, carbs: 16, fat: 3),
  OffProduct(name: 'Profiteroles (3)',                     kcalPer100g: 230, isLocal: true, perServing: true, protein: 4, carbs: 18, fat: 16),
  OffProduct(name: 'Baklava (1 piece)',                    kcalPer100g: 150, isLocal: true, perServing: true, protein: 2.5, carbs: 17, fat: 8),
  OffProduct(name: 'Churros (portion)',                    kcalPer100g: 290, isLocal: true, perServing: true, protein: 3.5, carbs: 36, fat: 15),
  OffProduct(name: 'Waffles (2, plain)',                   kcalPer100g: 290, isLocal: true, perServing: true, protein: 8, carbs: 38, fat: 12),
  OffProduct(name: 'Crepe (1, plain)',                     kcalPer100g: 140, isLocal: true, perServing: true, protein: 5, carbs: 18, fat: 5),

  // ── Soups ─────────────────────────────────────────────────────
  OffProduct(name: 'Chicken soup (homemade, bowl)',        kcalPer100g: 180, isLocal: true, perServing: true, protein: 15, carbs: 15, fat: 6),
  OffProduct(name: 'Lentil soup (homemade, bowl)',         kcalPer100g: 210, isLocal: true, perServing: true, protein: 13, carbs: 30, fat: 4),
  OffProduct(name: 'Pho (Vietnamese, bowl)',               kcalPer100g: 420, isLocal: true, perServing: true, protein: 30, carbs: 55, fat: 8),
  OffProduct(name: 'French onion soup (bowl)',             kcalPer100g: 230, isLocal: true, perServing: true, protein: 9, carbs: 25, fat: 10),
  OffProduct(name: 'Minestrone soup (bowl)',               kcalPer100g: 160, isLocal: true, perServing: true, protein: 6, carbs: 25, fat: 4),
  OffProduct(name: 'Cream of mushroom soup (bowl)',        kcalPer100g: 200, isLocal: true, perServing: true, protein: 4, carbs: 15, fat: 14),
  OffProduct(name: 'Pumpkin soup (bowl)',                  kcalPer100g: 160, isLocal: true, perServing: true, protein: 3, carbs: 20, fat: 8),

  // ── Salads ────────────────────────────────────────────────────
  OffProduct(name: 'Caesar salad (restaurant)',            kcalPer100g: 320, isLocal: true, perServing: true, protein: 10, carbs: 15, fat: 25),
  OffProduct(name: 'Niçoise salad (restaurant)',           kcalPer100g: 280, isLocal: true, perServing: true, protein: 20, carbs: 15, fat: 16),
  OffProduct(name: 'Prawn & avocado salad',               kcalPer100g: 260, isLocal: true, perServing: true, protein: 18, carbs: 8, fat: 16),
  OffProduct(name: 'Chicken Caesar wrap',                  kcalPer100g: 420, isLocal: true, perServing: true, protein: 26, carbs: 46, fat: 18),

  // ── Meal prep staples ─────────────────────────────────────────
  OffProduct(name: 'Turkey mince (cooked, 100g)',          kcalPer100g: 160, isLocal: true, protein: 27, carbs: 0, fat: 5.5),
  OffProduct(name: 'Chicken breast (batch cooked, 150g)', kcalPer100g: 248, isLocal: true, perServing: true, protein: 46.5, carbs: 0, fat: 5.4),
  OffProduct(name: 'Hard boiled egg (1)',                  kcalPer100g: 78,  isLocal: true, perServing: true, protein: 6.3, carbs: 0.6, fat: 5.3),
  OffProduct(name: 'Meal prep rice + chicken (400g box)',  kcalPer100g: 480, isLocal: true, perServing: true, protein: 42, carbs: 58, fat: 7),

  // ── Pizza Hut ─────────────────────────────────────────────────
  OffProduct(name: 'Pizza Hut Margherita (medium, 1 slice)',   kcalPer100g: 195, isLocal: true, perServing: true, protein: 9, carbs: 24, fat: 7),
  OffProduct(name: 'Pizza Hut Pepperoni (medium, 1 slice)',    kcalPer100g: 230, isLocal: true, perServing: true, protein: 10, carbs: 25, fat: 9),
  OffProduct(name: 'Pizza Hut BBQ Chicken (medium, 1 slice)',  kcalPer100g: 210, isLocal: true, perServing: true, protein: 11, carbs: 26, fat: 6.5),
  OffProduct(name: 'Pizza Hut Veggie (medium, 1 slice)',       kcalPer100g: 180, isLocal: true, perServing: true, protein: 7.5, carbs: 24, fat: 6),
  OffProduct(name: 'Pizza Hut Stuffed Crust (medium, 1 slice)',     kcalPer100g: 275, isLocal: true, perServing: true, protein: 12, carbs: 30, fat: 11.5),
  OffProduct(name: 'Pizza Hut Margherita (whole medium)',      kcalPer100g: 1560,isLocal: true, perServing: true, protein: 72, carbs: 192, fat: 56),
  OffProduct(name: 'Pizza Hut Dough Balls x6',                 kcalPer100g: 320, isLocal: true, perServing: true, protein: 8, carbs: 50, fat: 10),
  OffProduct(name: 'Pizza Hut Coleslaw',                       kcalPer100g: 180, isLocal: true, perServing: true, protein: 1.3, carbs: 20.6, fat: 10.3),
  OffProduct(name: 'Pizza Hut Cookie Dough',                   kcalPer100g: 560, isLocal: true, perServing: true, protein: 5, carbs: 70, fat: 22),

  // ── Papa John's ───────────────────────────────────────────────
  OffProduct(name: "Papa John's Garden Fresh (large, 1 slice)",    kcalPer100g: 170, isLocal: true, perServing: true, protein: 7, carbs: 24, fat: 5),
  OffProduct(name: "Papa John's Pepperoni (large, 1 slice)",       kcalPer100g: 220, isLocal: true, perServing: true, protein: 9, carbs: 24, fat: 10),
  OffProduct(name: "Papa John's BBQ Chicken Bacon (1 slice)",  kcalPer100g: 230, isLocal: true, perServing: true, protein: 11, carbs: 27, fat: 8.5),
  OffProduct(name: "Papa John's Garlic & Cheese Dips",         kcalPer100g: 90,  isLocal: true, perServing: true, protein: 1.7, carbs: 5.2, fat: 6.9),
  OffProduct(name: "Papa John's Garlic Knots x5",              kcalPer100g: 320, isLocal: true, perServing: true, protein: 6.6, carbs: 49.8, fat: 10.5),
  OffProduct(name: "Papa John's Cinnapie",                     kcalPer100g: 1280,isLocal: true, perServing: true, protein: 14.5, carbs: 188.2, fat: 52.1),

  // ── Shake Shack ───────────────────────────────────────────────
  OffProduct(name: 'Shake Shack ShackBurger',                  kcalPer100g: 530, isLocal: true, perServing: true, protein: 28, carbs: 36, fat: 32),
  OffProduct(name: 'Shake Shack SmokeShack',                   kcalPer100g: 650, isLocal: true, perServing: true, protein: 36, carbs: 36, fat: 40),
  OffProduct(name: "Shake Shack 'Shroom Burger",               kcalPer100g: 480, isLocal: true, perServing: true, protein: 17.7, carbs: 42.5, fat: 26.6),
  OffProduct(name: 'Shake Shack Double ShackBurger',           kcalPer100g: 820, isLocal: true, perServing: true, protein: 48, carbs: 38, fat: 54),
  OffProduct(name: "Shake Shack Chick'n Shack",               kcalPer100g: 530, isLocal: true, perServing: true, protein: 28, carbs: 46, fat: 22),
  OffProduct(name: 'Shake Shack Fries (regular)',               kcalPer100g: 420, isLocal: true, perServing: true, protein: 5, carbs: 50, fat: 22),
  OffProduct(name: 'Shake Shack Cheese Fries',                 kcalPer100g: 580, isLocal: true, perServing: true, protein: 15.7, carbs: 70.5, fat: 26.1),
  OffProduct(name: 'Shake Shack Vanilla Shake',                kcalPer100g: 680, isLocal: true, perServing: true, protein: 15, carbs: 107.8, fat: 21),
  OffProduct(name: 'Shake Shack Chocolate Shake',              kcalPer100g: 710, isLocal: true, perServing: true, protein: 15.9, carbs: 109.7, fat: 23.1),
  OffProduct(name: 'Shake Shack Concrete (Milk & Cookies)',    kcalPer100g: 870, isLocal: true, perServing: true, protein: 15, carbs: 105, fat: 43),

  // ── Tortilla ──────────────────────────────────────────────────
  OffProduct(name: 'Tortilla Chicken Burrito',                 kcalPer100g: 580, isLocal: true, perServing: true, protein: 39.3, carbs: 69.3, fat: 16.2),
  OffProduct(name: 'Tortilla Beef Burrito',                    kcalPer100g: 620, isLocal: true, perServing: true, protein: 33.3, carbs: 73.6, fat: 21.4),
  OffProduct(name: 'Tortilla Veggie Burrito',                  kcalPer100g: 490, isLocal: true, perServing: true, protein: 16, carbs: 68, fat: 14),
  OffProduct(name: 'Tortilla Chicken Burrito Bowl',            kcalPer100g: 480, isLocal: true, perServing: true, protein: 38, carbs: 50, fat: 14),
  OffProduct(name: 'Tortilla Chicken Quesadilla',              kcalPer100g: 520, isLocal: true, perServing: true, protein: 30, carbs: 46, fat: 20),
  OffProduct(name: 'Tortilla Nachos',                          kcalPer100g: 440, isLocal: true, perServing: true, protein: 10, carbs: 46, fat: 20),
  OffProduct(name: 'Tortilla Chicken Taco',                    kcalPer100g: 210, isLocal: true, perServing: true, protein: 14.9, carbs: 20.9, fat: 7.4),

  // ── Byron Burger ──────────────────────────────────────────────
  OffProduct(name: 'Byron Classic Burger',                     kcalPer100g: 580, isLocal: true, perServing: true, protein: 32, carbs: 32, fat: 36),
  OffProduct(name: 'Byron B-Rex Burger',                       kcalPer100g: 1060,isLocal: true, perServing: true, protein: 65.6, carbs: 40.4, fat: 70.7),
  OffProduct(name: 'Byron Courgette & Feta Burger',            kcalPer100g: 490, isLocal: true, perServing: true, protein: 20, carbs: 42, fat: 28),
  OffProduct(name: 'Byron Fries (regular)',                     kcalPer100g: 320, isLocal: true, perServing: true, protein: 4, carbs: 40, fat: 16),
  OffProduct(name: 'Byron Onion Rings',                        kcalPer100g: 310, isLocal: true, perServing: true, protein: 5, carbs: 42, fat: 16),
  OffProduct(name: 'Byron Chicken Burger',                     kcalPer100g: 540, isLocal: true, perServing: true, protein: 33.3, carbs: 42.8, fat: 26.2),

  // ── Chipotle ──────────────────────────────────────────────────
  OffProduct(name: 'Chipotle Chicken Burrito',                 kcalPer100g: 745, isLocal: true, perServing: true, protein: 51.7, carbs: 88, fat: 20.7),
  OffProduct(name: 'Chipotle Steak Burrito',                   kcalPer100g: 795, isLocal: true, perServing: true, protein: 49.5, carbs: 93.5, fat: 24.8),
  OffProduct(name: 'Chipotle Chicken Burrito Bowl',            kcalPer100g: 580, isLocal: true, perServing: true, protein: 42, carbs: 50, fat: 16),
  OffProduct(name: 'Chipotle Chicken Tacos x3',                kcalPer100g: 585, isLocal: true, perServing: true, protein: 41.2, carbs: 64.4, fat: 18),
  OffProduct(name: 'Chipotle Chips & Guacamole',               kcalPer100g: 740, isLocal: true, perServing: true, protein: 9.2, carbs: 92.5, fat: 37),
  OffProduct(name: 'Chipotle Chicken Quesadilla',              kcalPer100g: 710, isLocal: true, perServing: true, protein: 49.3, carbs: 61.6, fat: 29.6),

  // ── Itsu ──────────────────────────────────────────────────────
  OffProduct(name: 'Itsu Chicken Katsu Rice Pot',              kcalPer100g: 441, isLocal: true, perServing: true, protein: 22.6, carbs: 65.1, fat: 10),
  OffProduct(name: 'Itsu Prawn Gyoza x7',                      kcalPer100g: 211, isLocal: true, perServing: true, protein: 10, carbs: 24, fat: 6),
  OffProduct(name: 'Itsu Chicken Ramen',                       kcalPer100g: 406, isLocal: true, perServing: true, protein: 20.9, carbs: 65, fat: 7),
  OffProduct(name: 'Itsu Avocado & Edamame Rice Pot',          kcalPer100g: 395, isLocal: true, perServing: true, protein: 13.3, carbs: 55.7, fat: 13.3),
  OffProduct(name: 'Itsu Salmon Avocado Maki (8 pcs)',         kcalPer100g: 253, isLocal: true, perServing: true, protein: 9, carbs: 40, fat: 6.5),
  OffProduct(name: 'Itsu Chirashi Salmon Poke Bowl',           kcalPer100g: 487, isLocal: true, perServing: true, protein: 27.5, carbs: 63.3, fat: 13.8),

  // ── Leon ──────────────────────────────────────────────────────
  OffProduct(name: 'Leon Smoky BBQ Falafel Wrap',              kcalPer100g: 487, isLocal: true, perServing: true, protein: 15, carbs: 67.4, fat: 17.5),
  OffProduct(name: 'Leon Crispy Chicken Strips & Fries',       kcalPer100g: 736, isLocal: true, perServing: true, protein: 44.2, carbs: 73.6, fat: 29.4),
  OffProduct(name: 'Leon Superfood Salad',                     kcalPer100g: 320, isLocal: true, perServing: true, protein: 12.3, carbs: 34.5, fat: 14.8),
  OffProduct(name: 'Leon Falafel & Hummus Box',                kcalPer100g: 465, isLocal: true, perServing: true, protein: 15.2, carbs: 55.6, fat: 20.2),

  // ── Popeyes ───────────────────────────────────────────────────
  OffProduct(name: 'Popeyes Chicken Leg',                      kcalPer100g: 275, isLocal: true, perServing: true, protein: 20, carbs: 14, fat: 14),
  OffProduct(name: 'Popeyes Chicken Breast',                   kcalPer100g: 440, isLocal: true, perServing: true, protein: 38.5, carbs: 22, fat: 22),
  OffProduct(name: 'Popeyes Chicken Thigh',                    kcalPer100g: 330, isLocal: true, perServing: true, protein: 22, carbs: 12, fat: 18),
  OffProduct(name: 'Popeyes Chicken Tenders x3',               kcalPer100g: 395, isLocal: true, perServing: true, protein: 28, carbs: 30.6, fat: 17.8),
  OffProduct(name: 'Popeyes Cajun Fries (regular)',            kcalPer100g: 290, isLocal: true, perServing: true, protein: 4, carbs: 37, fat: 14),
  OffProduct(name: 'Popeyes Cajun Fries (large)',              kcalPer100g: 440, isLocal: true, perServing: true, protein: 6, carbs: 56, fat: 21),
  OffProduct(name: 'Popeyes Mac & Cheese',                     kcalPer100g: 320, isLocal: true, perServing: true, protein: 9.6, carbs: 38.2, fat: 14.3),
  OffProduct(name: 'Popeyes Coleslaw',                         kcalPer100g: 260, isLocal: true, perServing: true, protein: 1.5, carbs: 29.9, fat: 14.9),
  OffProduct(name: 'Popeyes Mashed Potato & Gravy',            kcalPer100g: 180, isLocal: true, perServing: true, protein: 3, carbs: 30, fat: 6),

  // ── Krispy Kreme ──────────────────────────────────────────────
  OffProduct(name: 'Krispy Kreme Strawberry Glazed',           kcalPer100g: 230, isLocal: true, perServing: true, protein: 2, carbs: 30, fat: 10),
  OffProduct(name: 'Krispy Kreme Chocolate Dream',             kcalPer100g: 285, isLocal: true, perServing: true, protein: 3, carbs: 32, fat: 14),
  OffProduct(name: 'Krispy Kreme Caramel Latte',               kcalPer100g: 280, isLocal: true, perServing: true, protein: 3.6, carbs: 33.8, fat: 14.5),
  OffProduct(name: 'Krispy Kreme Cookies & Kreme',             kcalPer100g: 320, isLocal: true, perServing: true, protein: 3.9, carbs: 38.6, fat: 16.7),
  OffProduct(name: 'Krispy Kreme Dozens x12',                  kcalPer100g: 2880,isLocal: true, perServing: true, protein: 35.6, carbs: 369.2, fat: 140.1),
  OffProduct(name: 'Krispy Kreme Mini Doughnuts x6',           kcalPer100g: 570, isLocal: true, perServing: true, protein: 7, carbs: 85, fat: 28),

  // ── Tim Hortons ───────────────────────────────────────────────
  OffProduct(name: 'Tim Hortons Original Blend Coffee (medium)',    kcalPer100g: 20,  isLocal: true, perServing: true, protein: 1, carbs: 3, fat: 0.5),
  OffProduct(name: 'Tim Hortons French Vanilla (medium)',           kcalPer100g: 290, isLocal: true, perServing: true, protein: 3, carbs: 48, fat: 9.5),
  OffProduct(name: 'Tim Hortons Iced Capp (medium)',           kcalPer100g: 340, isLocal: true, perServing: true, protein: 4, carbs: 48, fat: 15),
  OffProduct(name: 'Tim Hortons Timbiebs (10 pcs)',            kcalPer100g: 320, isLocal: true, perServing: true, protein: 4, carbs: 42, fat: 15),
  OffProduct(name: 'Tim Hortons Honey Cruller',                kcalPer100g: 320, isLocal: true, perServing: true, protein: 4, carbs: 42.8, fat: 14.7),
  OffProduct(name: 'Tim Hortons BELT Sandwich',                kcalPer100g: 530, isLocal: true, perServing: true, protein: 26.2, carbs: 47.2, fat: 26.2),
  OffProduct(name: 'Tim Hortons Chicken Wrap',                 kcalPer100g: 390, isLocal: true, perServing: true, protein: 22, carbs: 46, fat: 14),
  OffProduct(name: 'Tim Hortons Hash Brown',                   kcalPer100g: 100, isLocal: true, perServing: true, protein: 1.8, carbs: 13.3, fat: 4.4),

  // ── Morley's ──────────────────────────────────────────────────
  OffProduct(name: "Morley's Chicken Fillet Burger",           kcalPer100g: 430, isLocal: true, perServing: true, protein: 24, carbs: 36, fat: 16),
  OffProduct(name: "Morley's 2 Piece & Chips",                 kcalPer100g: 820, isLocal: true, perServing: true, protein: 54.1, carbs: 74, fat: 34.2),
  OffProduct(name: "Morley's 3 Piece & Chips",                 kcalPer100g: 1100,isLocal: true, perServing: true, protein: 82.5, carbs: 82.5, fat: 48.9),
  OffProduct(name: "Morley's Chicken Strips x3",               kcalPer100g: 320, isLocal: true, perServing: true, protein: 20, carbs: 24, fat: 12),
  OffProduct(name: "Morley's Wings x6",                        kcalPer100g: 480, isLocal: true, perServing: true, protein: 40, carbs: 20, fat: 28),
  OffProduct(name: "Morley's Chips (regular)",                 kcalPer100g: 350, isLocal: true, perServing: true, protein: 5, carbs: 50, fat: 14),

  // ── Chicken Cottage / TFC / AFC ───────────────────────────────
  OffProduct(name: 'Chicken Cottage Fillet Burger',            kcalPer100g: 420, isLocal: true, perServing: true, protein: 26.4, carbs: 40.8, fat: 16.8),
  OffProduct(name: 'Chicken Cottage 2 Piece Meal & Chips',     kcalPer100g: 850, isLocal: true, perServing: true, protein: 51.5, carbs: 77.3, fat: 37.2),
  OffProduct(name: 'TFC (The Fried Chicken) Bucket 6 pcs',     kcalPer100g: 1380,isLocal: true, perServing: true, protein: 105, carbs: 60, fat: 80),
  OffProduct(name: 'AFC (American Fried Chicken) 2 pcs',       kcalPer100g: 580, isLocal: true, perServing: true, protein: 40, carbs: 25, fat: 35),

  // ── Wingstop ──────────────────────────────────────────────────
  OffProduct(name: 'Wingstop Classic Wings x6',                kcalPer100g: 540, isLocal: true, perServing: true, protein: 47.4, carbs: 23.7, fat: 28.4),
  OffProduct(name: 'Wingstop Classic Wings x10',               kcalPer100g: 900, isLocal: true, perServing: true, protein: 78.6, carbs: 39.3, fat: 47.6),
  OffProduct(name: 'Wingstop Boneless Wings x6',               kcalPer100g: 580, isLocal: true, perServing: true, protein: 41.2, carbs: 44.2, fat: 26.5),
  OffProduct(name: 'Wingstop Chicken Tender Strips x5',        kcalPer100g: 490, isLocal: true, perServing: true, protein: 41.1, carbs: 38.3, fat: 19.2),
  OffProduct(name: 'Wingstop Cajun Fries (regular)',           kcalPer100g: 345, isLocal: true, perServing: true, protein: 5, carbs: 45, fat: 16),
  OffProduct(name: 'Wingstop Cajun Fries (large)',             kcalPer100g: 580, isLocal: true, perServing: true, protein: 8, carbs: 75, fat: 27),
  OffProduct(name: 'Wingstop Voodoo Fries',                    kcalPer100g: 620, isLocal: true, perServing: true, protein: 11.1, carbs: 75.1, fat: 30.6),
  OffProduct(name: 'Wingstop Ranch Dip',                       kcalPer100g: 90,  isLocal: true, perServing: true, protein: 0.7, carbs: 1.3, fat: 9.1),

  // ── Zizzi / Bella Italia / Ask Italian ────────────────────────
  OffProduct(name: 'Zizzi Rustica Pizza (whole)',              kcalPer100g: 1050,isLocal: true, perServing: true, protein: 45, carbs: 130, fat: 38),
  OffProduct(name: 'Zizzi Pasta Pollo Pesto',                  kcalPer100g: 820, isLocal: true, perServing: true, protein: 45.6, carbs: 91.1, fat: 30.4),
  OffProduct(name: 'Zizzi Tiramisu',                           kcalPer100g: 395, isLocal: true, perServing: true, protein: 5, carbs: 42, fat: 22),
  OffProduct(name: 'Bella Italia Spaghetti Bolognese',         kcalPer100g: 740, isLocal: true, perServing: true, protein: 48, carbs: 85.9, fat: 22.7),
  OffProduct(name: 'Bella Italia Lasagne',                     kcalPer100g: 820, isLocal: true, perServing: true, protein: 46.2, carbs: 80.8, fat: 34.6),
  OffProduct(name: 'Ask Italian Pollo Pesto Pasta',            kcalPer100g: 740, isLocal: true, perServing: true, protein: 41, carbs: 84.4, fat: 26.5),

  // ── Harvester / Toby Carvery ──────────────────────────────────
  OffProduct(name: 'Harvester Rotisserie Chicken (half)',      kcalPer100g: 630, isLocal: true, perServing: true, protein: 70, carbs: 2, fat: 38),
  OffProduct(name: 'Harvester Classic Burger',                 kcalPer100g: 680, isLocal: true, perServing: true, protein: 37, carbs: 44.3, fat: 39.4),
  OffProduct(name: 'Toby Carvery Roast Dinner (small carvery)',kcalPer100g: 680, isLocal: true, perServing: true, protein: 35, carbs: 75, fat: 25),
  OffProduct(name: 'Toby Carvery Roast Dinner (regular)',      kcalPer100g: 980, isLocal: true, perServing: true, protein: 50, carbs: 105, fat: 38),
  OffProduct(name: 'Toby Carvery Roast Dinner (large)',        kcalPer100g: 1250,isLocal: true, perServing: true, protein: 65, carbs: 135, fat: 48),
  OffProduct(name: 'Toby Carvery Yorkshire Pudding',           kcalPer100g: 100, isLocal: true, perServing: true, protein: 3, carbs: 10, fat: 4),

  // ── Wetherspoons ──────────────────────────────────────────────
  OffProduct(name: 'Wetherspoons Full English Breakfast',      kcalPer100g: 1200,isLocal: true, perServing: true, protein: 64.2, carbs: 77, fat: 70.6),
  OffProduct(name: 'Wetherspoons Cheese & Tomato Pizza',       kcalPer100g: 820, isLocal: true, perServing: true, protein: 37.3, carbs: 95.8, fat: 31.9),
  OffProduct(name: 'Wetherspoons Burger & Chips',              kcalPer100g: 1050,isLocal: true, perServing: true, protein: 54.2, carbs: 101.6, fat: 47.4),
  OffProduct(name: 'Wetherspoons Fish & Chips',                kcalPer100g: 1100,isLocal: true, perServing: true, protein: 55.3, carbs: 101.9, fat: 52.4),
  OffProduct(name: 'Wetherspoons Club Sandwich',               kcalPer100g: 820, isLocal: true, perServing: true, protein: 49.8, carbs: 73, fat: 36.5),
  OffProduct(name: 'Wetherspoons Curry (chicken)',              kcalPer100g: 980, isLocal: true, perServing: true, protein: 45, carbs: 115, fat: 38),
  OffProduct(name: 'Wetherspoons Pint Carling',                kcalPer100g: 189, isLocal: true, perServing: true, protein: 2, carbs: 16, fat: 0),

  // ── Noodle Box / Chopstix ─────────────────────────────────────
  OffProduct(name: 'Chopstix Chicken Noodle Box (regular)',    kcalPer100g: 580, isLocal: true, perServing: true, protein: 28, carbs: 75, fat: 18),
  OffProduct(name: 'Chopstix Chicken Noodle Box (large)',      kcalPer100g: 820, isLocal: true, perServing: true, protein: 40, carbs: 105, fat: 25),
  OffProduct(name: 'Chopstix Chicken Fried Rice',              kcalPer100g: 620, isLocal: true, perServing: true, protein: 30.8, carbs: 89.5, fat: 15.4),
  OffProduct(name: 'Chopstix Duck Spring Rolls x2',            kcalPer100g: 180, isLocal: true, perServing: true, protein: 6.6, carbs: 19.8, fat: 8.3),
  OffProduct(name: 'Chopstix Prawn Toast x3',                  kcalPer100g: 230, isLocal: true, perServing: true, protein: 10, carbs: 18, fat: 12),

  // ── Caffè Nero ────────────────────────────────────────────────
  OffProduct(name: 'Caffè Nero Latte (medium)',                kcalPer100g: 180, isLocal: true, perServing: true, protein: 10, carbs: 14, fat: 9),
  OffProduct(name: 'Caffè Nero Cappuccino (medium)',           kcalPer100g: 130, isLocal: true, perServing: true, protein: 7, carbs: 10, fat: 7),
  OffProduct(name: 'Caffè Nero Flat White',                    kcalPer100g: 160, isLocal: true, perServing: true, protein: 9.9, carbs: 16.1, fat: 6.2),
  OffProduct(name: 'Caffè Nero Mocha (medium)',                kcalPer100g: 285, isLocal: true, perServing: true, protein: 10, carbs: 36, fat: 11),
  OffProduct(name: 'Caffè Nero Iced Latte (medium)',           kcalPer100g: 170, isLocal: true, perServing: true, protein: 9, carbs: 14, fat: 8),
  OffProduct(name: 'Caffè Nero Almond Croissant',              kcalPer100g: 428, isLocal: true, perServing: true, protein: 9, carbs: 52, fat: 22),
  OffProduct(name: 'Caffè Nero Panini Chicken Melt',           kcalPer100g: 480, isLocal: true, perServing: true, protein: 27.5, carbs: 47.5, fat: 20),

  // ── Morrisons / Asda / Tesco café ────────────────────────────
  OffProduct(name: 'Morrisons Café Full English',              kcalPer100g: 1050,isLocal: true, perServing: true, protein: 55.9, carbs: 67.6, fat: 61.8),
  OffProduct(name: 'Morrisons Café Jacket Potato & Beans',     kcalPer100g: 480, isLocal: true, perServing: true, protein: 18.7, carbs: 87.3, fat: 6.2),
  OffProduct(name: 'Asda Café Full Breakfast',                 kcalPer100g: 980, isLocal: true, perServing: true, protein: 50.3, carbs: 63.6, fat: 58.3),
  OffProduct(name: 'Tesco Meal Deal (sandwich + drink + snack)',kcalPer100g: 580, isLocal: true, perServing: true, protein: 22, carbs: 75, fat: 20),

  // ── Deliveroo / Uber Eats generic ────────────────────────────
  OffProduct(name: 'Kebab Chicken Shish (wrap)',               kcalPer100g: 580, isLocal: true, perServing: true, protein: 40, carbs: 55, fat: 20),
  OffProduct(name: 'Kebab Lamb Doner (large wrap)',            kcalPer100g: 980, isLocal: true, perServing: true, protein: 40, carbs: 80, fat: 55),
  OffProduct(name: 'Kebab Mixed Grill (restaurant)',           kcalPer100g: 1050,isLocal: true, perServing: true, protein: 85, carbs: 30, fat: 65),
  OffProduct(name: 'Shawarma Chicken Wrap',                    kcalPer100g: 540, isLocal: true, perServing: true, protein: 34, carbs: 50, fat: 18),
  OffProduct(name: 'Shawarma Lamb Wrap',                       kcalPer100g: 620, isLocal: true, perServing: true, protein: 35.3, carbs: 63, fat: 25.2),
  OffProduct(name: 'Chinese Takeaway Sweet & Sour Chicken',    kcalPer100g: 680, isLocal: true, perServing: true, protein: 34.2, carbs: 86.9, fat: 21.7),
  OffProduct(name: 'Chinese Takeaway Salt & Pepper Chips',     kcalPer100g: 580, isLocal: true, perServing: true, protein: 7.3, carbs: 80.3, fat: 25.5),
  OffProduct(name: 'Chinese Takeaway Prawn Crackers (bag)',    kcalPer100g: 320, isLocal: true, perServing: true, protein: 1, carbs: 35, fat: 19),
  OffProduct(name: 'Chinese Takeaway Beef Chow Mein',          kcalPer100g: 620, isLocal: true, perServing: true, protein: 36.8, carbs: 70.9, fat: 21),
  OffProduct(name: 'Chinese Takeaway Egg Fried Rice',          kcalPer100g: 480, isLocal: true, perServing: true, protein: 14.5, carbs: 72.7, fat: 14.5),
  OffProduct(name: 'Indian Takeaway Naan Bread',               kcalPer100g: 290, isLocal: true, perServing: true, protein: 7.3, carbs: 45.2, fat: 8.9),
  OffProduct(name: 'Indian Takeaway Garlic Naan',              kcalPer100g: 340, isLocal: true, perServing: true, protein: 9, carbs: 58, fat: 12),
  OffProduct(name: 'Indian Takeaway Saag Aloo',                kcalPer100g: 280, isLocal: true, perServing: true, protein: 6.1, carbs: 36.5, fat: 12.2),
  OffProduct(name: 'Indian Takeaway Dhal Makhani',             kcalPer100g: 310, isLocal: true, perServing: true, protein: 10, carbs: 36, fat: 10),
  OffProduct(name: 'Indian Takeaway Prawn Bhuna',              kcalPer100g: 350, isLocal: true, perServing: true, protein: 26.9, carbs: 22, fat: 17.1),
  OffProduct(name: 'Indian Takeaway Lamb Bhuna',               kcalPer100g: 420, isLocal: true, perServing: true, protein: 28, carbs: 20, fat: 20),
  OffProduct(name: 'Indian Takeaway Onion Bhaji x2',           kcalPer100g: 230, isLocal: true, perServing: true, protein: 4, carbs: 24, fat: 14),
  OffProduct(name: 'Indian Takeaway Samosa x2 (veg)',          kcalPer100g: 260, isLocal: true, perServing: true, protein: 5, carbs: 30, fat: 13),
  OffProduct(name: 'Indian Takeaway Mango Lassi',              kcalPer100g: 180, isLocal: true, perServing: true, protein: 5, carbs: 36, fat: 4),

  // ── Taco Bell full UK menu ─────────────────────────────────────
  OffProduct(name: 'Taco Bell Volcano Burrito',               kcalPer100g: 545, isLocal: true, perServing: true, protein: 22, carbs: 68, fat: 22),
  OffProduct(name: 'Taco Bell Beefy Melt Burrito',            kcalPer100g: 530, isLocal: true, perServing: true, protein: 24, carbs: 68, fat: 22),
  OffProduct(name: 'Taco Bell Cheesy Gordita Crunch (chick)', kcalPer100g: 500, isLocal: true, perServing: true, protein: 25, carbs: 40, fat: 26),
  OffProduct(name: 'Taco Bell Cheesy Gordita Crunch (beef)',  kcalPer100g: 520, isLocal: true, perServing: true, protein: 22, carbs: 40, fat: 29),
  OffProduct(name: 'Taco Bell Grande Nachos Box',             kcalPer100g: 820, isLocal: true, perServing: true, protein: 20.5, carbs: 92.2, fat: 41),
  OffProduct(name: 'Taco Bell Chicken Power Bowl',            kcalPer100g: 480, isLocal: true, perServing: true, protein: 30, carbs: 54, fat: 14),
  OffProduct(name: 'Taco Bell Beef Power Bowl',               kcalPer100g: 520, isLocal: true, perServing: true, protein: 28, carbs: 56, fat: 16),
  OffProduct(name: 'Taco Bell Veggie Burrito',                kcalPer100g: 420, isLocal: true, perServing: true, protein: 12, carbs: 66, fat: 12),
  OffProduct(name: 'Taco Bell Black Bean Burrito',            kcalPer100g: 395, isLocal: true, perServing: true, protein: 14, carbs: 60, fat: 10),
  OffProduct(name: 'Taco Bell Steak Burrito',                 kcalPer100g: 510, isLocal: true, perServing: true, protein: 24, carbs: 64, fat: 16),
  OffProduct(name: 'Taco Bell Ground Beef Taco (crunchy)',    kcalPer100g: 180, isLocal: true, perServing: true, protein: 8, carbs: 13, fat: 10),
  OffProduct(name: 'Taco Bell Shredded Chicken Soft Taco',   kcalPer100g: 200, isLocal: true, perServing: true, protein: 13.8, carbs: 20.7, fat: 6.9),
  OffProduct(name: 'Taco Bell Steak Soft Taco',              kcalPer100g: 200, isLocal: true, perServing: true, protein: 16, carbs: 22, fat: 8),
  OffProduct(name: 'Taco Bell Seasoned Beef Soft Taco',      kcalPer100g: 195, isLocal: true, perServing: true, protein: 10, carbs: 24, fat: 8),
  OffProduct(name: 'Taco Bell Cheesy Bean & Rice Burrito',   kcalPer100g: 420, isLocal: true, perServing: true, protein: 14, carbs: 62, fat: 14),
  OffProduct(name: 'Taco Bell Chicken Chalupa Supreme',      kcalPer100g: 390, isLocal: true, perServing: true, protein: 18.7, carbs: 36.6, fat: 18.7),
  OffProduct(name: 'Taco Bell Beef Chalupa Supreme',         kcalPer100g: 410, isLocal: true, perServing: true, protein: 18, carbs: 44, fat: 22),
  OffProduct(name: 'Taco Bell 7-Layer Burrito',              kcalPer100g: 490, isLocal: true, perServing: true, protein: 14, carbs: 68, fat: 14),
  OffProduct(name: 'Taco Bell Double Steak Grilled Cheese',  kcalPer100g: 710, isLocal: true, perServing: true, protein: 43.2, carbs: 64.8, fat: 30.9),
  OffProduct(name: 'Taco Bell Beef Quesadilla',              kcalPer100g: 530, isLocal: true, perServing: true, protein: 23.9, carbs: 54.9, fat: 23.9),
  OffProduct(name: 'Taco Bell Chicken Loaded Griller',       kcalPer100g: 340, isLocal: true, perServing: true, protein: 16, carbs: 38, fat: 12),
  OffProduct(name: 'Taco Bell Steak Quesadilla',             kcalPer100g: 540, isLocal: true, perServing: true, protein: 25.3, carbs: 52.9, fat: 25.3),
  OffProduct(name: 'Taco Bell Fries (regular)',              kcalPer100g: 310, isLocal: true, perServing: true, protein: 4, carbs: 38, fat: 15),
  OffProduct(name: 'Taco Bell Fries (large)',                kcalPer100g: 480, isLocal: true, perServing: true, protein: 6, carbs: 58, fat: 24),
  OffProduct(name: 'Taco Bell Loaded Fries (nacho)',         kcalPer100g: 620, isLocal: true, perServing: true, protein: 14, carbs: 62, fat: 35),
  OffProduct(name: 'Taco Bell Loaded Fries (spicy)',         kcalPer100g: 590, isLocal: true, perServing: true, protein: 13, carbs: 60, fat: 33),
  OffProduct(name: 'Taco Bell Slider Crunchwrap (beef)',     kcalPer100g: 290, isLocal: true, perServing: true, protein: 10, carbs: 30, fat: 14),
  OffProduct(name: 'Taco Bell Slider Crunchwrap (chicken)',  kcalPer100g: 275, isLocal: true, perServing: true, protein: 12, carbs: 30, fat: 11),
  OffProduct(name: 'Taco Bell Crunchwrap Supreme (beef)',    kcalPer100g: 530, isLocal: true, perServing: true, protein: 16, carbs: 62, fat: 24),
  OffProduct(name: 'Taco Bell Crunchwrap Supreme (chicken)', kcalPer100g: 505, isLocal: true, perServing: true, protein: 20, carbs: 62, fat: 19),
  OffProduct(name: 'Taco Bell Cheesy Double Beef Burrito',   kcalPer100g: 490, isLocal: true, perServing: true, protein: 22, carbs: 60, fat: 22),
  OffProduct(name: 'Taco Bell Chips & Cheese Sauce',         kcalPer100g: 480, isLocal: true, perServing: true, protein: 6.9, carbs: 63.4, fat: 22.1),
  OffProduct(name: 'Taco Bell Chips & Guac',                 kcalPer100g: 510, isLocal: true, perServing: true, protein: 4.9, carbs: 68, fat: 24.3),
  OffProduct(name: 'Taco Bell Nacho Cheese Sauce (pot)',     kcalPer100g: 90,  isLocal: true, perServing: true, protein: 2, carbs: 4, fat: 7.5),
  OffProduct(name: 'Taco Bell Cinnabon Delights x2',         kcalPer100g: 160, isLocal: true, perServing: true, protein: 2, carbs: 23, fat: 8),
  OffProduct(name: 'Taco Bell Cinnabon Delights x4',         kcalPer100g: 320, isLocal: true, perServing: true, protein: 4, carbs: 46, fat: 16),

  // ── Full KFC UK menu ──────────────────────────────────────────
  OffProduct(name: 'KFC Bargain Bucket (8 pcs)',              kcalPer100g: 1840,isLocal: true, perServing: true, protein: 140, carbs: 110, fat: 100),
  OffProduct(name: 'KFC Tower Burger (original)',             kcalPer100g: 554, isLocal: true, perServing: true, protein: 30, carbs: 50, fat: 26),
  OffProduct(name: 'KFC Zinger Twister',                      kcalPer100g: 487, isLocal: true, perServing: true, protein: 22, carbs: 46, fat: 18),
  OffProduct(name: 'KFC Boneless Feast (1 person)',           kcalPer100g: 1420,isLocal: true, perServing: true, protein: 65, carbs: 150, fat: 62),
  OffProduct(name: 'KFC Toasted Twister (BBQ)',               kcalPer100g: 505, isLocal: true, perServing: true, protein: 25, carbs: 55, fat: 20),
  OffProduct(name: 'KFC Mac & Cheese',                        kcalPer100g: 290, isLocal: true, perServing: true, protein: 7.4, carbs: 37.2, fat: 12.4),
  OffProduct(name: 'KFC Supercharger Tower Burger',           kcalPer100g: 683, isLocal: true, perServing: true, protein: 32, carbs: 56, fat: 28),
  OffProduct(name: 'KFC Vegan Burger',                        kcalPer100g: 444, isLocal: true, perServing: true, protein: 20, carbs: 48, fat: 16),
  OffProduct(name: 'KFC Original Fillet (no bun)',            kcalPer100g: 285, isLocal: true, perServing: true, protein: 29, carbs: 13, fat: 13),
  OffProduct(name: 'KFC Gravy Fries (large)',                 kcalPer100g: 496, isLocal: true, perServing: true, protein: 7, carbs: 65, fat: 22),
  OffProduct(name: 'KFC BBQ Beans',                           kcalPer100g: 134, isLocal: true, perServing: true, protein: 5.5, carbs: 24.9, fat: 1.4),
  OffProduct(name: 'KFC Krushems (Lotus Biscoff)',            kcalPer100g: 468, isLocal: true, perServing: true, protein: 9, carbs: 68, fat: 17),
  OffProduct(name: 'KFC Krushems (Oreo)',                     kcalPer100g: 428, isLocal: true, perServing: true, protein: 9, carbs: 62, fat: 15),

  // ── Full McDonald's UK menu ───────────────────────────────────
  OffProduct(name: "McDonald's McPlant Burger",               kcalPer100g: 395, isLocal: true, perServing: true, protein: 21.9, carbs: 38.8, fat: 16.9),
  OffProduct(name: "McDonald's Spicy McCrispy",               kcalPer100g: 476, isLocal: true, perServing: true, protein: 28, carbs: 46, fat: 22),
  OffProduct(name: "McDonald's Chicken McShare Box x9",       kcalPer100g: 455, isLocal: true, perServing: true, protein: 23, carbs: 37, fat: 18),
  OffProduct(name: "McDonald's McFlurry Smarties",            kcalPer100g: 334, isLocal: true, perServing: true, protein: 7, carbs: 56, fat: 10),
  OffProduct(name: "McDonald's McFlurry Crunchie",            kcalPer100g: 320, isLocal: true, perServing: true, protein: 6.2, carbs: 51.7, fat: 9.8),
  OffProduct(name: "McDonald's Strawberry Sundae",            kcalPer100g: 253, isLocal: true, perServing: true, protein: 4, carbs: 40, fat: 6),
  OffProduct(name: "McDonald's Hot Fudge Sundae",             kcalPer100g: 282, isLocal: true, perServing: true, protein: 4, carbs: 44, fat: 8),
  OffProduct(name: "McDonald's Soft Serve (cone)",            kcalPer100g: 136, isLocal: true, perServing: true, protein: 3.5, carbs: 22, fat: 3.8),
  OffProduct(name: "McDonald's Hotcakes with Syrup & Butter", kcalPer100g: 580, isLocal: true, perServing: true, protein: 14.6, carbs: 100.6, fat: 13.2),
  OffProduct(name: "McDonald's Fruit & Fibre Porridge",       kcalPer100g: 327, isLocal: true, perServing: true, protein: 8.3, carbs: 57.9, fat: 6.9),
  OffProduct(name: "McDonald's Blueberry Muffin",             kcalPer100g: 383, isLocal: true, perServing: true, protein: 6, carbs: 56, fat: 16),
  OffProduct(name: "McDonald's Chocolate Muffin",             kcalPer100g: 437, isLocal: true, perServing: true, protein: 6, carbs: 60, fat: 18),
  OffProduct(name: "McDonald's Cadbury McFlurry",             kcalPer100g: 348, isLocal: true, perServing: true, protein: 7, carbs: 54, fat: 10),
  OffProduct(name: "McDonald's Large Milkshake (chocolate)",  kcalPer100g: 710, isLocal: true, perServing: true, protein: 17, carbs: 120, fat: 17),
  OffProduct(name: "McDonald's Large Milkshake (vanilla)",    kcalPer100g: 680, isLocal: true, perServing: true, protein: 17, carbs: 113, fat: 17),

  // ── Full Nando's UK menu ──────────────────────────────────────
  OffProduct(name: "Nando's Chicken Livers",                  kcalPer100g: 290, isLocal: true, perServing: true, protein: 32, carbs: 4.6, fat: 16),
  OffProduct(name: "Nando's Hummus & Pitta",                  kcalPer100g: 380, isLocal: true, perServing: true, protein: 13, carbs: 46.8, fat: 15.6),
  OffProduct(name: "Nando's Spicy Mixed Olives",              kcalPer100g: 73,  isLocal: true, perServing: true, protein: 0.4, carbs: 1.6, fat: 7.2),
  OffProduct(name: "Nando's Chicken Thigh Strips",            kcalPer100g: 376, isLocal: true, perServing: true, protein: 48.4, carbs: 3.7, fat: 18.6),
  OffProduct(name: "Nando's Veggie Burger (Great Imitator)",  kcalPer100g: 420, isLocal: true, perServing: true, protein: 20, carbs: 45, fat: 16),
  OffProduct(name: "Nando's Chicken Pittas (2)",              kcalPer100g: 686, isLocal: true, perServing: true, protein: 55, carbs: 70, fat: 18),
  OffProduct(name: "Nando's Sweet Potato Mash",               kcalPer100g: 286, isLocal: true, perServing: true, protein: 4.4, carbs: 47.2, fat: 8.8),
  OffProduct(name: "Nando's Spiced Rice",                     kcalPer100g: 322, isLocal: true, perServing: true, protein: 5.3, carbs: 63.3, fat: 5.3),
  OffProduct(name: "Nando's Corn on the Cob",                 kcalPer100g: 100, isLocal: true, perServing: true, protein: 3, carbs: 16, fat: 2),
  OffProduct(name: "Nando's Portuguese Rice",                 kcalPer100g: 275, isLocal: true, perServing: true, protein: 4.7, carbs: 58.8, fat: 2.4),
  OffProduct(name: "Nando's Pineapple & Mint Frozen Yoghurt", kcalPer100g: 207, isLocal: true, perServing: true, protein: 5.1, carbs: 40.9, fat: 2.6),
  OffProduct(name: "Nando's Chocolate Mousse Cake",           kcalPer100g: 424, isLocal: true, perServing: true, protein: 5.9, carbs: 47.1, fat: 23.6),

  // ── Full Greggs UK menu ───────────────────────────────────────
  OffProduct(name: 'Greggs Cheese & Onion Pasty',             kcalPer100g: 430, isLocal: true, perServing: true, protein: 12.1, carbs: 46.2, fat: 21.9),
  OffProduct(name: 'Greggs Sausage, Bean & Cheese Melt',      kcalPer100g: 466, isLocal: true, perServing: true, protein: 16.9, carbs: 50.7, fat: 21.7),
  OffProduct(name: 'Greggs Chicken & Mushroom Slice',         kcalPer100g: 388, isLocal: true, perServing: true, protein: 16, carbs: 36, fat: 18),
  OffProduct(name: 'Greggs Egg & Bacon Roll',                 kcalPer100g: 316, isLocal: true, perServing: true, protein: 18, carbs: 28, fat: 18),
  OffProduct(name: 'Greggs Cheese & Onion Roll',              kcalPer100g: 338, isLocal: true, perServing: true, protein: 10, carbs: 36, fat: 16),
  OffProduct(name: 'Greggs Treble Chocolate Muffin',          kcalPer100g: 476, isLocal: true, perServing: true, protein: 5, carbs: 56, fat: 20),
  OffProduct(name: 'Greggs Chocolate Eclair',                 kcalPer100g: 290, isLocal: true, perServing: true, protein: 3, carbs: 32, fat: 14),
  OffProduct(name: 'Greggs Chicken Tikka Wrap',               kcalPer100g: 361, isLocal: true, perServing: true, protein: 21.2, carbs: 42.5, fat: 11.8),
  OffProduct(name: 'Greggs Smoky Bacon & Cheese Flatbread',   kcalPer100g: 425, isLocal: true, perServing: true, protein: 23.1, carbs: 41.6, fat: 18.5),
  OffProduct(name: 'Greggs Chicken & Stuffing Baguette',      kcalPer100g: 408, isLocal: true, perServing: true, protein: 24, carbs: 46, fat: 10),
  OffProduct(name: 'Greggs Prawn Marie Rose Sandwich',        kcalPer100g: 337, isLocal: true, perServing: true, protein: 12, carbs: 36, fat: 12),
  OffProduct(name: 'Greggs Hot Coffee (medium)',              kcalPer100g: 93,  isLocal: true, perServing: true, protein: 5, carbs: 7, fat: 5),
  OffProduct(name: 'Greggs Oat Cookies (2)',                  kcalPer100g: 192, isLocal: true, perServing: true, protein: 2.6, carbs: 26, fat: 8.6),

  // ── Full Subway UK menu ───────────────────────────────────────
  OffProduct(name: 'Subway 6" Chicken & Bacon Ranch',         kcalPer100g: 468, isLocal: true, perServing: true, protein: 28, carbs: 46, fat: 16),
  OffProduct(name: 'Subway 6" Honey Mustard Chicken',         kcalPer100g: 310, isLocal: true, perServing: true, protein: 22, carbs: 46, fat: 5),
  OffProduct(name: 'Subway 6" Veggie Patty',                  kcalPer100g: 395, isLocal: true, perServing: true, protein: 18.7, carbs: 53.8, fat: 11.7),
  OffProduct(name: 'Subway 6" Steak & Cheese (toasted)',      kcalPer100g: 365, isLocal: true, perServing: true, protein: 24, carbs: 42, fat: 10),
  OffProduct(name: 'Subway 6" Pizza Sub',                     kcalPer100g: 416, isLocal: true, perServing: true, protein: 20.6, carbs: 52.6, fat: 13.7),
  OffProduct(name: 'Subway Meatball Marinara Footlong',       kcalPer100g: 832, isLocal: true, perServing: true, protein: 40, carbs: 104, fat: 28),
  OffProduct(name: 'Subway Protein Bowl (chicken teriyaki)',  kcalPer100g: 320, isLocal: true, perServing: true, protein: 36, carbs: 25, fat: 8),
  OffProduct(name: 'Subway Chocolate Chip Cookie',            kcalPer100g: 210, isLocal: true, perServing: true, protein: 2, carbs: 30, fat: 10),
  OffProduct(name: 'Subway Double Chocolate Chip Cookie',     kcalPer100g: 220, isLocal: true, perServing: true, protein: 2.7, carbs: 28.4, fat: 10.6),
  OffProduct(name: 'Subway Hash Browns x3',                   kcalPer100g: 165, isLocal: true, perServing: true, protein: 2.5, carbs: 22.2, fat: 7.4),
  OffProduct(name: 'Subway Egg & Cheese (6")',                kcalPer100g: 320, isLocal: true, perServing: true, protein: 17, carbs: 41, fat: 10),


  // ── Full Burger King UK menu ──────────────────────────────────
  OffProduct(name: 'Burger King Bacon King',                  kcalPer100g: 1150,isLocal: true, perServing: true, protein: 58.3, carbs: 58.3, fat: 76),
  OffProduct(name: 'Burger King Smoky BBQ Crispy Chicken',    kcalPer100g: 601, isLocal: true, perServing: true, protein: 28, carbs: 56, fat: 24),
  OffProduct(name: 'Burger King Crispy Chicken Burger',       kcalPer100g: 497, isLocal: true, perServing: true, protein: 24, carbs: 50, fat: 18),
  OffProduct(name: 'Burger King Plant-Based Whopper',         kcalPer100g: 630, isLocal: true, perServing: true, protein: 29.1, carbs: 68.8, fat: 26.5),
  OffProduct(name: 'Burger King XL Bacon Cheeseburger',       kcalPer100g: 713, isLocal: true, perServing: true, protein: 38, carbs: 44, fat: 42),
  OffProduct(name: 'Burger King Triple Whopper',              kcalPer100g: 1160,isLocal: true, perServing: true, protein: 66, carbs: 50, fat: 70),
  OffProduct(name: 'Burger King Chilli Cheese Bites (9 pcs)', kcalPer100g: 338, isLocal: true, perServing: true, protein: 10, carbs: 32, fat: 19),
  OffProduct(name: 'Burger King Chocolate Brownie Sundae',    kcalPer100g: 357, isLocal: true, perServing: true, protein: 5.9, carbs: 56.7, fat: 11.8),
  OffProduct(name: 'Burger King Large Onion Rings',           kcalPer100g: 464, isLocal: true, perServing: true, protein: 5, carbs: 54, fat: 20),
  OffProduct(name: 'Burger King Fanta Orange (medium)',       kcalPer100g: 165, isLocal: true, perServing: true, protein: 0, carbs: 41, fat: 0),

  // ── Pizza Hut full UK menu ────────────────────────────────────
  OffProduct(name: 'Pizza Hut Chicken Supreme (medium, 1 slice)',   kcalPer100g: 215, isLocal: true, perServing: true, protein: 12, carbs: 25, fat: 7.5),
  OffProduct(name: 'Pizza Hut Mighty Meaty (medium, 1 slice)',      kcalPer100g: 240, isLocal: true, perServing: true, protein: 12, carbs: 24, fat: 11),
  OffProduct(name: 'Pizza Hut Hawaiian (medium, 1 slice)',          kcalPer100g: 200, isLocal: true, perServing: true, protein: 10, carbs: 25, fat: 7),
  OffProduct(name: 'Pizza Hut Veggie Supreme (medium, 1 slice)',    kcalPer100g: 185, isLocal: true, perServing: true, protein: 8, carbs: 25, fat: 6),
  OffProduct(name: 'Pizza Hut Hot & Spicy (medium, 1 slice)',       kcalPer100g: 230, isLocal: true, perServing: true, protein: 11, carbs: 25, fat: 10),
  OffProduct(name: 'Pizza Hut Margherita (whole large)',      kcalPer100g: 2240,isLocal: true, perServing: true, protein: 100, carbs: 280, fat: 80),
  OffProduct(name: 'Pizza Hut Chips (portion)',               kcalPer100g: 290, isLocal: true, perServing: true, protein: 4, carbs: 40, fat: 13),
  OffProduct(name: 'Pizza Hut Loaded Wedges',                 kcalPer100g: 395, isLocal: true, perServing: true, protein: 7.3, carbs: 53.3, fat: 17),
  OffProduct(name: 'Pizza Hut Chicken Wings x5',              kcalPer100g: 380, isLocal: true, perServing: true, protein: 36.9, carbs: 10.6, fat: 21.1),
  OffProduct(name: 'Pizza Hut Lava Cake',                     kcalPer100g: 350, isLocal: true, perServing: true, protein: 4, carbs: 47.7, fat: 15.9),
  OffProduct(name: 'Pizza Hut Ice Cream Factory (1 scoop)',   kcalPer100g: 130, isLocal: true, perServing: true, protein: 2, carbs: 16, fat: 6.5),

  // ── Pret full menu ────────────────────────────────────────────
  OffProduct(name: 'Pret Mature Cheddar & Pickle Baguette',   kcalPer100g: 466, isLocal: true, perServing: true, protein: 20, carbs: 48, fat: 16),
  OffProduct(name: 'Pret No Bread Protein Pot (tuna)',        kcalPer100g: 288, isLocal: true, perServing: true, protein: 30, carbs: 8, fat: 15),
  OffProduct(name: 'Pret No Bread Egg Protein Pot',           kcalPer100g: 234, isLocal: true, perServing: true, protein: 20, carbs: 2, fat: 14),
  OffProduct(name: 'Pret Chicken Pesto Pasta',                kcalPer100g: 487, isLocal: true, perServing: true, protein: 22, carbs: 54, fat: 18),
  OffProduct(name: 'Pret Spicy Tuna Protein Pot',             kcalPer100g: 253, isLocal: true, perServing: true, protein: 25.6, carbs: 5.7, fat: 14.2),
  OffProduct(name: 'Pret Falafel & Hummus Wrap',              kcalPer100g: 487, isLocal: true, perServing: true, protein: 16.4, carbs: 65.6, fat: 17.7),
  OffProduct(name: 'Pret Vegan Coconut Chicken Noodle Soup',  kcalPer100g: 290, isLocal: true, perServing: true, protein: 12, carbs: 36, fat: 8),
  OffProduct(name: 'Pret Chicken Soup',                       kcalPer100g: 230, isLocal: true, perServing: true, protein: 17.7, carbs: 22.7, fat: 7.6),
  OffProduct(name: 'Pret Raspberry & Oat Yoghurt',            kcalPer100g: 269, isLocal: true, perServing: true, protein: 10.1, carbs: 40.2, fat: 7.5),
  OffProduct(name: 'Pret Pain au Chocolat',                   kcalPer100g: 374, isLocal: true, perServing: true, protein: 5.9, carbs: 45, fat: 18.9),
  OffProduct(name: 'Pret Raspberry & Vanilla Cake',           kcalPer100g: 453, isLocal: true, perServing: true, protein: 5.1, carbs: 56.3, fat: 23),

  // ── Full Wagamama menu ────────────────────────────────────────
  OffProduct(name: 'Wagamama Chilli Beef Ramen',              kcalPer100g: 621, isLocal: true, perServing: true, protein: 36, carbs: 68, fat: 18),
  OffProduct(name: 'Wagamama Yasai Katsu Curry (veg)',        kcalPer100g: 762, isLocal: true, perServing: true, protein: 15, carbs: 110, fat: 28),
  OffProduct(name: 'Wagamama Tofu Katsu Curry',               kcalPer100g: 714, isLocal: true, perServing: true, protein: 22.9, carbs: 114.4, fat: 18.3),
  OffProduct(name: 'Wagamama Duck Ramen',                     kcalPer100g: 583, isLocal: true, perServing: true, protein: 32, carbs: 68, fat: 20),
  OffProduct(name: 'Wagamama Prawn Katsu Curry',              kcalPer100g: 820, isLocal: true, perServing: true, protein: 34.1, carbs: 121.7, fat: 21.9),
  OffProduct(name: 'Wagamama Wok-Fried Greens',               kcalPer100g: 160, isLocal: true, perServing: true, protein: 5.7, carbs: 13.7, fat: 9.1),
  OffProduct(name: 'Wagamama Mochi Ice Cream (1 piece)',      kcalPer100g: 90,  isLocal: true, perServing: true, protein: 1.2, carbs: 15, fat: 3),
  OffProduct(name: 'Wagamama Chicken Itame',                  kcalPer100g: 580, isLocal: true, perServing: true, protein: 30, carbs: 72, fat: 14),
  OffProduct(name: 'Wagamama Mixed Tempura',                  kcalPer100g: 395, isLocal: true, perServing: true, protein: 14.9, carbs: 44.7, fat: 17.4),

  // ── Itsu full menu ────────────────────────────────────────────
  OffProduct(name: 'Itsu Chicken Katsu Bento Box',            kcalPer100g: 580, isLocal: true, perServing: true, protein: 33, carbs: 80.2, fat: 14.1),
  OffProduct(name: 'Itsu Rainbow Roll (8 pcs)',               kcalPer100g: 318, isLocal: true, perServing: true, protein: 12, carbs: 48, fat: 9),
  OffProduct(name: 'Itsu Dragon Roll (8 pcs)',                kcalPer100g: 348, isLocal: true, perServing: true, protein: 11, carbs: 50, fat: 11),
  OffProduct(name: 'Itsu Chicken Gyoza x6',                   kcalPer100g: 230, isLocal: true, perServing: true, protein: 11.7, carbs: 29.3, fat: 7.3),
  OffProduct(name: 'Itsu Veggie Gyoza x6',                    kcalPer100g: 195, isLocal: true, perServing: true, protein: 7.2, carbs: 28.7, fat: 5.7),
  OffProduct(name: 'Itsu Avocado & Brown Rice Sushi',         kcalPer100g: 288, isLocal: true, perServing: true, protein: 6, carbs: 44, fat: 8),
  OffProduct(name: 'Itsu Chicken Ramen Noodle Soup',          kcalPer100g: 395, isLocal: true, perServing: true, protein: 18.9, carbs: 67.6, fat: 5.4),
  OffProduct(name: 'Itsu Prawn Noodle Soup',                  kcalPer100g: 338, isLocal: true, perServing: true, protein: 15.2, carbs: 60.8, fat: 3.8),

  // ── Leon full menu ────────────────────────────────────────────
  OffProduct(name: 'Leon Original Chicken Burger',            kcalPer100g: 418, isLocal: true, perServing: true, protein: 35, carbs: 36, fat: 13),
  OffProduct(name: 'Leon Original Leon Fries',                kcalPer100g: 285, isLocal: true, perServing: true, protein: 4, carbs: 46, fat: 12),
  OffProduct(name: 'Leon Sweet Potato Fries',                 kcalPer100g: 253, isLocal: true, perServing: true, protein: 2.5, carbs: 41.9, fat: 8.4),
  OffProduct(name: 'Leon Coconut & Mango Cake',               kcalPer100g: 395, isLocal: true, perServing: true, protein: 5, carbs: 54.7, fat: 17.4),
  OffProduct(name: 'Leon Chicken & Avocado Wrap',             kcalPer100g: 465, isLocal: true, perServing: true, protein: 32.6, carbs: 41.9, fat: 18.6),

  // ── Full Popeyes UK menu ──────────────────────────────────────
  OffProduct(name: 'Popeyes Classic Chicken Sandwich (spicy)',kcalPer100g: 700, isLocal: true, perServing: true, protein: 28, carbs: 50, fat: 42),
  OffProduct(name: 'Popeyes Deluxe Chicken Sandwich',         kcalPer100g: 740, isLocal: true, perServing: true, protein: 40, carbs: 60, fat: 30),
  OffProduct(name: 'Popeyes Chicken Wing x1',                 kcalPer100g: 165, isLocal: true, perServing: true, protein: 12, carbs: 8, fat: 10),
  OffProduct(name: 'Popeyes Chicken Wing x6',                 kcalPer100g: 990, isLocal: true, perServing: true, protein: 72, carbs: 48, fat: 60),
  OffProduct(name: 'Popeyes 3-piece Tenders',                 kcalPer100g: 395, isLocal: true, perServing: true, protein: 28, carbs: 30.6, fat: 17.8),
  OffProduct(name: 'Popeyes 5-piece Tenders',                 kcalPer100g: 665, isLocal: true, perServing: true, protein: 46.8, carbs: 52.1, fat: 29.9),
  OffProduct(name: 'Popeyes Red Beans & Rice',                kcalPer100g: 230, isLocal: true, perServing: true, protein: 8, carbs: 40, fat: 4),
  OffProduct(name: 'Popeyes Biscuit',                         kcalPer100g: 280, isLocal: true, perServing: true, protein: 5.8, carbs: 37.9, fat: 11.7),
  OffProduct(name: 'Popeyes Large Cajun Fries',               kcalPer100g: 440, isLocal: true, perServing: true, protein: 5, carbs: 60, fat: 20),

  // ── Full Five Guys UK menu ────────────────────────────────────
  OffProduct(name: 'Five Guys Little Bacon Cheeseburger',     kcalPer100g: 626, isLocal: true, perServing: true, protein: 32, carbs: 41, fat: 36),
  OffProduct(name: 'Five Guys Grilled Cheese',                kcalPer100g: 430, isLocal: true, perServing: true, protein: 12.8, carbs: 48.6, fat: 20.5),
  OffProduct(name: 'Five Guys Cheese Dog',                    kcalPer100g: 580, isLocal: true, perServing: true, protein: 22, carbs: 38, fat: 32),
  OffProduct(name: 'Five Guys Bacon Dog',                     kcalPer100g: 554, isLocal: true, perServing: true, protein: 22, carbs: 36, fat: 32),
  OffProduct(name: 'Five Guys Cajun Fries (large)',           kcalPer100g: 963, isLocal: true, perServing: true, protein: 15, carbs: 131, fat: 41),
  OffProduct(name: 'Five Guys Chocolate Milkshake (large)',   kcalPer100g: 920, isLocal: true, perServing: true, protein: 16, carbs: 100, fat: 48),
  OffProduct(name: 'Five Guys Strawberry Shake (large)',      kcalPer100g: 870, isLocal: true, perServing: true, protein: 15, carbs: 100, fat: 43),

  // ── Chipotle full menu ────────────────────────────────────────
  OffProduct(name: 'Chipotle Barbacoa Burrito',               kcalPer100g: 820, isLocal: true, perServing: true, protein: 51.6, carbs: 92.3, fat: 27.2),
  OffProduct(name: 'Chipotle Carnitas Burrito',               kcalPer100g: 795, isLocal: true, perServing: true, protein: 48, carbs: 90.7, fat: 26.7),
  OffProduct(name: 'Chipotle Sofritas Burrito (vegan)',        kcalPer100g: 695, isLocal: true, perServing: true, protein: 23, carbs: 100, fat: 22),
  OffProduct(name: 'Chipotle Steak Bowl',                     kcalPer100g: 620, isLocal: true, perServing: true, protein: 45.8, carbs: 60.3, fat: 21.7),
  OffProduct(name: 'Chipotle Barbacoa Tacos x3',              kcalPer100g: 600, isLocal: true, perServing: true, protein: 38.4, carbs: 68.5, fat: 19.2),
  OffProduct(name: 'Chipotle Guacamole (side)',               kcalPer100g: 230, isLocal: true, perServing: true, protein: 3, carbs: 12, fat: 20),
  OffProduct(name: 'Chipotle Tortilla Chips',                 kcalPer100g: 570, isLocal: true, perServing: true, protein: 6.7, carbs: 83.3, fat: 23.3),
  OffProduct(name: 'Chipotle Lifestyle Bowl (Paleo)',         kcalPer100g: 595, isLocal: true, perServing: true, protein: 48, carbs: 25, fat: 33),

  // ── Tortilla full menu ────────────────────────────────────────
  OffProduct(name: 'Tortilla Steak Burrito',                  kcalPer100g: 680, isLocal: true, perServing: true, protein: 38.5, carbs: 79.5, fat: 23.1),
  OffProduct(name: 'Tortilla Pork Burrito',                   kcalPer100g: 650, isLocal: true, perServing: true, protein: 36.7, carbs: 78.6, fat: 21),
  OffProduct(name: 'Tortilla Falafel Burrito',                kcalPer100g: 560, isLocal: true, perServing: true, protein: 17.3, carbs: 83.9, fat: 17.3),
  OffProduct(name: 'Tortilla Steak Taco',                     kcalPer100g: 230, isLocal: true, perServing: true, protein: 17.9, carbs: 21.2, fat: 8.2),
  OffProduct(name: 'Tortilla Pork Taco',                      kcalPer100g: 220, isLocal: true, perServing: true, protein: 14.9, carbs: 21.5, fat: 8.3),

  // ── Shake Shack full menu ─────────────────────────────────────
  OffProduct(name: 'Shake Shack Smoke Stack Burger',          kcalPer100g: 710, isLocal: true, perServing: true, protein: 40, carbs: 36, fat: 46),
  OffProduct(name: 'Shake Shack Black Truffle Burger',        kcalPer100g: 690, isLocal: true, perServing: true, protein: 35.5, carbs: 45.7, fat: 40.6),
  OffProduct(name: 'Shake Shack Veggie Shack',                kcalPer100g: 490, isLocal: true, perServing: true, protein: 20, carbs: 48, fat: 30),
  OffProduct(name: "Shake Shack Chick'n Bites",              kcalPer100g: 480, isLocal: true, perServing: true, protein: 34.1, carbs: 37.2, fat: 21.7),
  OffProduct(name: 'Shake Shack Lemonade (medium)',           kcalPer100g: 230, isLocal: true, perServing: true, protein: 0, carbs: 57, fat: 0),
  OffProduct(name: 'Shake Shack Salted Caramel Shake',        kcalPer100g: 740, isLocal: true, perServing: true, protein: 15.2, carbs: 121.8, fat: 21.3),

  // ── Jollibee full menu ────────────────────────────────────────
  OffProduct(name: 'Jollibee Spicy Chickenjoy (1 piece)',     kcalPer100g: 395, isLocal: true, perServing: true, protein: 26, carbs: 14, fat: 26),
  OffProduct(name: 'Jollibee Spicy Chickenjoy (2 pieces)',    kcalPer100g: 790, isLocal: true, perServing: true, protein: 52, carbs: 28, fat: 52),
  OffProduct(name: 'Jollibee Chicken Sandwich (spicy)',       kcalPer100g: 455, isLocal: true, perServing: true, protein: 25, carbs: 42, fat: 21),
  OffProduct(name: 'Jollibee Double Yumburger',               kcalPer100g: 580, isLocal: true, perServing: true, protein: 28.7, carbs: 57.5, fat: 26.1),
  OffProduct(name: 'Jollibee Cheese Yumburger',               kcalPer100g: 395, isLocal: true, perServing: true, protein: 18, carbs: 42, fat: 16),
  OffProduct(name: 'Jollibee Palabok Fiesta',                 kcalPer100g: 580, isLocal: true, perServing: true, protein: 23.6, carbs: 88.3, fat: 14.7),
  OffProduct(name: 'Jollibee Mango Peach Sundae',             kcalPer100g: 180, isLocal: true, perServing: true, protein: 2.6, carbs: 30.9, fat: 5.1),
  OffProduct(name: 'Jollibee Crisscut Fries',                 kcalPer100g: 320, isLocal: true, perServing: true, protein: 4, carbs: 44, fat: 16),
  OffProduct(name: 'Jollibee Sundae Cone',                    kcalPer100g: 160, isLocal: true, perServing: true, protein: 2.4, carbs: 26.7, fat: 4.8),
  OffProduct(name: 'Jollibee Family Box (8 pcs chicken)',     kcalPer100g: 3040,isLocal: true, perServing: true, protein: 210, carbs: 110, fat: 200),

  // ── Krispy Kreme full menu ────────────────────────────────────
  OffProduct(name: 'Krispy Kreme Lemon Glazed',               kcalPer100g: 210, isLocal: true, perServing: true, protein: 2, carbs: 26, fat: 10),
  OffProduct(name: 'Krispy Kreme Raspberry Filled',           kcalPer100g: 260, isLocal: true, perServing: true, protein: 2.5, carbs: 34.7, fat: 12.4),
  OffProduct(name: 'Krispy Kreme Custard Filled',             kcalPer100g: 275, isLocal: true, perServing: true, protein: 3.7, carbs: 34.5, fat: 13.6),
  OffProduct(name: 'Krispy Kreme Maple Iced',                 kcalPer100g: 250, isLocal: true, perServing: true, protein: 2, carbs: 30, fat: 11),
  OffProduct(name: 'Krispy Kreme Speculoos',                  kcalPer100g: 330, isLocal: true, perServing: true, protein: 4.3, carbs: 39.8, fat: 17.1),
  OffProduct(name: 'Krispy Kreme Birthday Cake',              kcalPer100g: 345, isLocal: true, perServing: true, protein: 3.2, carbs: 47.5, fat: 15.8),
  OffProduct(name: 'Krispy Kreme Oreo Double Stuf',           kcalPer100g: 380, isLocal: true, perServing: true, protein: 4.3, carbs: 45.7, fat: 20),
  OffProduct(name: 'Krispy Kreme Hot Chocolate (medium)',     kcalPer100g: 290, isLocal: true, perServing: true, protein: 9, carbs: 40, fat: 10),

  // ── Tim Hortons full menu ─────────────────────────────────────
  OffProduct(name: 'Tim Hortons Timbiebs x10',                kcalPer100g: 320, isLocal: true, perServing: true, protein: 3.9, carbs: 49.6, fat: 11.8),
  OffProduct(name: 'Tim Hortons Apple Fritter',               kcalPer100g: 280, isLocal: true, perServing: true, protein: 2.5, carbs: 40.7, fat: 11.9),
  OffProduct(name: 'Tim Hortons Chocolate Dip',               kcalPer100g: 290, isLocal: true, perServing: true, protein: 3.5, carbs: 42.4, fat: 11.8),
  OffProduct(name: 'Tim Hortons Old Fashioned Plain',         kcalPer100g: 260, isLocal: true, perServing: true, protein: 3.5, carbs: 32.6, fat: 12.8),
  OffProduct(name: 'Tim Hortons Sour Cream Glazed',           kcalPer100g: 310, isLocal: true, perServing: true, protein: 3.5, carbs: 37.3, fat: 16.3),
  OffProduct(name: 'Tim Hortons Chili (bowl)',                kcalPer100g: 290, isLocal: true, perServing: true, protein: 19, carbs: 28, fat: 11),
  OffProduct(name: 'Tim Hortons Grilled Cheese',              kcalPer100g: 365, isLocal: true, perServing: true, protein: 14, carbs: 32, fat: 16),
  OffProduct(name: 'Tim Hortons Egg & Cheese Bagel',          kcalPer100g: 395, isLocal: true, perServing: true, protein: 16, carbs: 44, fat: 12),
  OffProduct(name: 'Tim Hortons Caramel Walnut Cinnamon Roll',kcalPer100g: 410, isLocal: true, perServing: true, protein: 7, carbs: 59.8, fat: 15.8),

  // ── Starbucks full menu ───────────────────────────────────────
  OffProduct(name: 'Starbucks Iced Latte (grande)',           kcalPer100g: 160, isLocal: true, perServing: true, protein: 9, carbs: 14, fat: 7),
  OffProduct(name: 'Starbucks Iced Caramel Macchiato (venti)',kcalPer100g: 320, isLocal: true, perServing: true, protein: 10, carbs: 45, fat: 11),
  OffProduct(name: 'Starbucks Cold Brew (grande)',            kcalPer100g: 5,   isLocal: true, perServing: true, protein: 0.6, carbs: 0.6, fat: 0),
  OffProduct(name: 'Starbucks Pumpkin Spice Latte (grande)',  kcalPer100g: 380, isLocal: true, perServing: true, protein: 13, carbs: 50, fat: 14),
  OffProduct(name: 'Starbucks Matcha Latte (grande)',         kcalPer100g: 240, isLocal: true, perServing: true, protein: 12, carbs: 34, fat: 7),
  OffProduct(name: 'Starbucks Chai Latte (grande)',           kcalPer100g: 240, isLocal: true, perServing: true, protein: 8, carbs: 45, fat: 4.5),
  OffProduct(name: 'Starbucks Mocha (grande)',                kcalPer100g: 290, isLocal: true, perServing: true, protein: 13, carbs: 36, fat: 11),
  OffProduct(name: 'Starbucks Lemonade (grande)',             kcalPer100g: 130, isLocal: true, perServing: true, protein: 0, carbs: 32, fat: 0),
  OffProduct(name: 'Starbucks Pink Drink (grande)',           kcalPer100g: 139, isLocal: true, perServing: true, protein: 1, carbs: 26, fat: 3.5),
  OffProduct(name: 'Starbucks Dragon Drink (grande)',         kcalPer100g: 130, isLocal: true, perServing: true, protein: 1, carbs: 27, fat: 2),
  OffProduct(name: 'Starbucks Chestnut Praline Latte (grande)',    kcalPer100g: 380, isLocal: true, perServing: true, protein: 12, carbs: 52, fat: 13),
  OffProduct(name: 'Starbucks Lemon Loaf',                    kcalPer100g: 490, isLocal: true, perServing: true, protein: 6.1, carbs: 72.8, fat: 19.4),
  OffProduct(name: 'Starbucks Blueberry Muffin',              kcalPer100g: 376, isLocal: true, perServing: true, protein: 5, carbs: 60, fat: 14),
  OffProduct(name: 'Starbucks Birthday Cake Pop',             kcalPer100g: 170, isLocal: true, perServing: true, protein: 2, carbs: 23, fat: 8),
  OffProduct(name: 'Starbucks Cheese & Marmite Toastie',      kcalPer100g: 383, isLocal: true, perServing: true, protein: 17.4, carbs: 44.8, fat: 14.9),

  // ── Costa full menu ───────────────────────────────────────────
  OffProduct(name: 'Costa Iced Latte (medium)',               kcalPer100g: 155, isLocal: true, perServing: true, protein: 9, carbs: 13, fat: 7),
  OffProduct(name: 'Costa Oat Latte (medium)',                kcalPer100g: 170, isLocal: true, perServing: true, protein: 3, carbs: 22, fat: 7.5),
  OffProduct(name: 'Costa Vanilla Iced Coffee (medium)',      kcalPer100g: 230, isLocal: true, perServing: true, protein: 7, carbs: 35, fat: 6),
  OffProduct(name: 'Costa Pumpkin Spice Latte (medium)',      kcalPer100g: 348, isLocal: true, perServing: true, protein: 11, carbs: 45, fat: 13),
  OffProduct(name: 'Costa Chai Latte (medium)',               kcalPer100g: 253, isLocal: true, perServing: true, protein: 8, carbs: 45, fat: 4.5),
  OffProduct(name: 'Costa Chocolate Fudge Cake',              kcalPer100g: 470, isLocal: true, perServing: true, protein: 5, carbs: 60, fat: 20),
  OffProduct(name: 'Costa Carrot Cake',                       kcalPer100g: 455, isLocal: true, perServing: true, protein: 4, carbs: 56, fat: 18),
  OffProduct(name: 'Costa Panini Tuna Melt',                  kcalPer100g: 465, isLocal: true, perServing: true, protein: 26.6, carbs: 47.8, fat: 18.6),
  OffProduct(name: 'Costa Toastie Chicken & Pesto',           kcalPer100g: 395, isLocal: true, perServing: true, protein: 20, carbs: 36, fat: 14),
  OffProduct(name: 'Costa Protein Pot (egg & chicken)',       kcalPer100g: 275, isLocal: true, perServing: true, protein: 25, carbs: 6, fat: 17),
  OffProduct(name: 'Costa Porridge (original)',               kcalPer100g: 285, isLocal: true, perServing: true, protein: 11, carbs: 40, fat: 8),

  // ── Caffè Nero full menu ──────────────────────────────────────
  OffProduct(name: 'Caffè Nero Iced Mocha (medium)',          kcalPer100g: 290, isLocal: true, perServing: true, protein: 9, carbs: 40, fat: 10),
  OffProduct(name: 'Caffè Nero Oat Latte (medium)',           kcalPer100g: 165, isLocal: true, perServing: true, protein: 3, carbs: 22, fat: 7),
  OffProduct(name: 'Caffè Nero Chai Latte (medium)',          kcalPer100g: 253, isLocal: true, perServing: true, protein: 8, carbs: 45, fat: 4.5),
  OffProduct(name: 'Caffè Nero Frostino Chocolate (medium)',  kcalPer100g: 395, isLocal: true, perServing: true, protein: 6, carbs: 70, fat: 10),
  OffProduct(name: 'Caffè Nero Ciabatta Ham & Cheese',        kcalPer100g: 413, isLocal: true, perServing: true, protein: 23.6, carbs: 42.5, fat: 16.5),
  OffProduct(name: 'Caffè Nero Chocolate Fudge Brownie',      kcalPer100g: 388, isLocal: true, perServing: true, protein: 4, carbs: 52, fat: 20),
  OffProduct(name: 'Caffè Nero Blueberry Muffin',             kcalPer100g: 455, isLocal: true, perServing: true, protein: 5, carbs: 60, fat: 18),
  OffProduct(name: 'Caffè Nero Honey & Almond Flapjack',      kcalPer100g: 418, isLocal: true, perServing: true, protein: 5, carbs: 48, fat: 18),

  // ── Wingstop full menu ────────────────────────────────────────
  OffProduct(name: 'Wingstop Classic Wings x8',               kcalPer100g: 720, isLocal: true, perServing: true, protein: 62.8, carbs: 32, fat: 37.9),
  OffProduct(name: 'Wingstop Classic Wings x15',              kcalPer100g: 1350,isLocal: true, perServing: true, protein: 118.4, carbs: 59.2, fat: 71.1),
  OffProduct(name: 'Wingstop Boneless Wings x8',              kcalPer100g: 780, isLocal: true, perServing: true, protein: 55.1, carbs: 59.5, fat: 35.7),
  OffProduct(name: 'Wingstop Boneless Wings x15',             kcalPer100g: 1460,isLocal: true, perServing: true, protein: 103.8, carbs: 111.2, fat: 66.7),
  OffProduct(name: 'Wingstop Louisiana Rub Wings x6',         kcalPer100g: 505, isLocal: true, perServing: true, protein: 40, carbs: 22, fat: 24),
  OffProduct(name: 'Wingstop Lemon Pepper Wings x6',          kcalPer100g: 540, isLocal: true, perServing: true, protein: 45.6, carbs: 22.8, fat: 29.6),
  OffProduct(name: 'Wingstop Korean Q Wings x6',              kcalPer100g: 525, isLocal: true, perServing: true, protein: 38, carbs: 26, fat: 24),
  OffProduct(name: 'Wingstop Cheese Sauce',                   kcalPer100g: 100, isLocal: true, perServing: true, protein: 3.1, carbs: 4.6, fat: 7.7),

  // ── Papa John's full menu ─────────────────────────────────────
  OffProduct(name: "Papa John's The Works (large, 1 slice)",       kcalPer100g: 250, isLocal: true, perServing: true, protein: 11, carbs: 26, fat: 11),
  OffProduct(name: "Papa John's Chicken & Bacon (large, 1 slice)", kcalPer100g: 230, isLocal: true, perServing: true, protein: 12, carbs: 25, fat: 9),
  OffProduct(name: "Papa John's Margherita (whole medium)",   kcalPer100g: 1480,isLocal: true, perServing: true, protein: 64, carbs: 184, fat: 52),
  OffProduct(name: "Papa John's Epic Stuffed Crust (1 slice)",kcalPer100g: 300, isLocal: true, perServing: true, protein: 13, carbs: 32, fat: 13),
  OffProduct(name: "Papa John's Jalapeño Popper Dip",         kcalPer100g: 90,  isLocal: true, perServing: true, protein: 1.7, carbs: 5.2, fat: 6.9),
  OffProduct(name: "Papa John's Chicken Poppers x10",         kcalPer100g: 455, isLocal: true, perServing: true, protein: 36.3, carbs: 33, fat: 19.8),

  // ── Byron full menu ───────────────────────────────────────────
  OffProduct(name: 'Byron Skinny Burger',                     kcalPer100g: 365, isLocal: true, perServing: true, protein: 21.6, carbs: 24.9, fat: 19.9),
  OffProduct(name: 'Byron Smoky Burger',                      kcalPer100g: 680, isLocal: true, perServing: true, protein: 36, carbs: 32, fat: 40),
  OffProduct(name: 'Byron Chopped Cheese',                    kcalPer100g: 740, isLocal: true, perServing: true, protein: 39.2, carbs: 44.8, fat: 44.8),
  OffProduct(name: 'Byron Loaded Fries',                      kcalPer100g: 580, isLocal: true, perServing: true, protein: 13.2, carbs: 66.2, fat: 29.1),
  OffProduct(name: 'Byron Sweet Potato Fries',                kcalPer100g: 345, isLocal: true, perServing: true, protein: 4, carbs: 46, fat: 14),
  OffProduct(name: 'Byron Soft Drink (pint)',                 kcalPer100g: 180, isLocal: true, perServing: true, protein: 0, carbs: 45, fat: 0),

  // ── Morley's full menu ────────────────────────────────────────
  OffProduct(name: "Morley's 1 Piece Chicken & Chips",        kcalPer100g: 630, isLocal: true, perServing: true, protein: 35.5, carbs: 62.1, fat: 26.6),
  OffProduct(name: "Morley's 4 Piece Chicken",                kcalPer100g: 1160,isLocal: true, perServing: true, protein: 107.1, carbs: 35.7, fat: 65.4),
  OffProduct(name: "Morley's Spicy Wings x5",                 kcalPer100g: 540, isLocal: true, perServing: true, protein: 43.3, carbs: 22.9, fat: 30.6),
  OffProduct(name: "Morley's Chicken Wrap (plain)",           kcalPer100g: 390, isLocal: true, perServing: true, protein: 22, carbs: 40, fat: 16),
  OffProduct(name: "Morley's Chicken Wrap (spicy)",           kcalPer100g: 405, isLocal: true, perServing: true, protein: 22, carbs: 42, fat: 17),
  OffProduct(name: "Morley's Chicken Nuggets x6",             kcalPer100g: 320, isLocal: true, perServing: true, protein: 20.3, carbs: 25.4, fat: 15.2),
  OffProduct(name: "Morley's Large Chips",                    kcalPer100g: 480, isLocal: true, perServing: true, protein: 6.2, carbs: 64, fat: 22.2),
  OffProduct(name: "Morley's Corn on the Cob",                kcalPer100g: 90,  isLocal: true, perServing: true, protein: 3, carbs: 16, fat: 2),

  // ── Noodle Box / Asian chains ─────────────────────────────────
  OffProduct(name: 'Chopstix Beef Noodle Box (regular)',      kcalPer100g: 620, isLocal: true, perServing: true, protein: 28, carbs: 78, fat: 20),
  OffProduct(name: 'Chopstix Sweet & Sour Chicken Box',       kcalPer100g: 680, isLocal: true, perServing: true, protein: 33, carbs: 89.9, fat: 21),
  OffProduct(name: 'Chopstix Chicken Chow Mein (regular)',    kcalPer100g: 580, isLocal: true, perServing: true, protein: 26, carbs: 76, fat: 17),
  OffProduct(name: 'Chopstix Sesame Prawn Toast x4',          kcalPer100g: 290, isLocal: true, perServing: true, protein: 13, carbs: 24, fat: 16),
  OffProduct(name: 'Chopstix Chicken Katsu Rice Box',         kcalPer100g: 680, isLocal: true, perServing: true, protein: 35.1, carbs: 99, fat: 16),
];

// Name → OffProduct lookup for macro backfill (lowercase keys)
final commonFoodsMap = {
  for (final f in _commonFoods) f.name.toLowerCase(): f,
  // Foods renamed in Dec 2026, so older log entries still find their macros.
  for (final MapEntry(:key, :value) in _oldFoodNames.entries)
    if (_commonFoods.where((f) => f.name.toLowerCase() == value).firstOrNull case final f?) key: f,
};

const _oldFoodNames = {
  "mcdonald's strawberry milkshake (m)": "mcdonald's strawberry milkshake (medium)",
  "mcdonald's vanilla latte (m)": "mcdonald's vanilla latte (medium)",
  "papa john's chicken & bacon (1 slice l)": "papa john's chicken & bacon (large, 1 slice)",
  "papa john's garden fresh (1 slice l)": "papa john's garden fresh (large, 1 slice)",
  "papa john's garden fresh (1 slice, l)": "papa john's garden fresh (large, 1 slice)",
  "papa john's pepperoni (1 slice, l)": "papa john's pepperoni (large, 1 slice)",
  "papa john's the works (1 slice l)": "papa john's the works (large, 1 slice)",
  'pizza hut bbq chicken (1 slice, medium)': 'pizza hut bbq chicken (medium, 1 slice)',
  'pizza hut chicken supreme (1 slice m)': 'pizza hut chicken supreme (medium, 1 slice)',
  'pizza hut hawaiian (1 slice m)': 'pizza hut hawaiian (medium, 1 slice)',
  'pizza hut hot & spicy (1 slice m)': 'pizza hut hot & spicy (medium, 1 slice)',
  'pizza hut margherita (1 slice, medium)': 'pizza hut margherita (medium, 1 slice)',
  'pizza hut mighty meaty (1 slice m)': 'pizza hut mighty meaty (medium, 1 slice)',
  'pizza hut pepperoni (1 slice, medium)': 'pizza hut pepperoni (medium, 1 slice)',
  'pizza hut stuffed crust (1 slice, m)': 'pizza hut stuffed crust (medium, 1 slice)',
  'pizza hut veggie (1 slice, medium)': 'pizza hut veggie (medium, 1 slice)',
  'pizza hut veggie supreme (1 slice m)': 'pizza hut veggie supreme (medium, 1 slice)',
  'starbucks chestnut praline latte (g)': 'starbucks chestnut praline latte (grande)',
  'taco bell mountain dew baja blast (m)': 'taco bell mountain dew baja blast (medium)',
  'tim hortons double double (m)': 'tim hortons double double (medium)',
  'tim hortons french vanilla (m)': 'tim hortons french vanilla (medium)',
  'tim hortons original blend coffee (m)': 'tim hortons original blend coffee (medium)',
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

/// Barcode forms to try: as typed, then 14-digit codes with a leading 0 as
/// 13-digit EAN, and 12-digit UPC-A with a 0 added (Open Food Facts stores EAN-13).
List<String> barcodeCandidates(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.isEmpty) return const [];
  return {
    d,
    if (d.length == 14 && d.startsWith('0')) d.substring(1),
    if (d.length == 12) '0$d',
    // EAN-8 (supermarket own brands) padded to 13 digits by some scanners:
    // 0000001760224 is EAN-8 01760224. And the other way round.
    if (d.length == 13 && d.startsWith('00000')) d.substring(5),
    if (d.length == 8) '00000$d',
  }.toList();
}

/// Looks a barcode up on Open Food Facts. [problem] says why nothing came
/// back, in words to show the user.
Future<({OffProduct? product, String? problem})> lookupBarcode(String barcode) async {
  final codes = barcodeCandidates(barcode);
  if (codes.isEmpty) return (product: null, problem: 'Type the numbers under the barcode.');
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 8);
  String? foundName;
  try {
    for (final code in codes) {
      final uri = Uri.https('world.openfoodfacts.org', '/api/v2/product/$code',
          {'fields': 'product_name,nutriments,image_thumb_url,serving_size'});
      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'OrlinApp/1.0 - open source personal productivity app');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (data['status'] != 1) continue;
      final p = data['product'] as Map<String, dynamic>?;
      if (p == null) continue;
      final name = (p['product_name'] as String?)?.trim() ?? '';
      if (name.isNotEmpty) foundName = name;
      final nut = p['nutriments'] as Map<String, dynamic>?;
      if (nut == null || name.isEmpty) continue;
      // Some products only list energy in kJ.
      final kj = (nut['energy-kj_100g'] as num?)?.toDouble() ?? (nut['energy_100g'] as num?)?.toDouble();
      final k = (nut['energy-kcal_100g'] as num?)?.toDouble() ??
          (nut['energy-kcal'] as num?)?.toDouble() ??
          (kj != null ? kj / 4.184 : null);
      if (k == null || k <= 0) continue;
      return (
        product: OffProduct(
          name: name, kcalPer100g: k, imageUrl: p['image_thumb_url'] as String?,
          protein: (nut['proteins_100g'] as num?)?.toDouble(),
          carbs: (nut['carbohydrates_100g'] as num?)?.toDouble(),
          fat: (nut['fat_100g'] as num?)?.toDouble(),
          servingGrams: _parseServingGrams(p['serving_size'] as String?),
        ),
        problem: null,
      );
    }
    return (
      product: null,
      problem: foundName != null
          ? '"$foundName" is in Open Food Facts but has no calories listed. Add it manually from the pack.'
          : 'Not in Open Food Facts. Add it manually from the pack; it\'ll be in your recent foods after.',
    );
  } catch (_) {
    return (product: null, problem: 'Couldn\'t reach Open Food Facts. Check your connection and try again.');
  } finally {
    client.close();
  }
}

/// Words of a food name for matching: lower case, apostrophes dropped
/// ("McDonald's" -> "mcdonalds").
/// Domino's and Papa John's pizzas don't say "pizza" ("Domino's Pepperoni Passion (large, 1 slice)"),
/// so a chain name sold by the slice also matches "pizza" ("dominos pizza", "papa johns pepperoni pizza").
List<String> foodTokens(String name) {
  final t = name.toLowerCase().replaceAll(RegExp(r"['’]"), '')
      .split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();
  final chain = t.isNotEmpty && (t[0] == 'dominos' || (t[0] == 'papa' && t.length > 1 && t[1] == 'johns'));
  if (chain && (t.contains('slice') || t.contains('slices')) && !t.contains('pizza')) t.add('pizza');
  return t;
}

/// Whether typed word [w] matches name word [t]: [t] starts with it, or (5+ letters)
/// it is one letter off [t] or the start of [t] ("cheeseburgher", "mascapone").
bool foodWordMatch(String w, String t) {
  if (t.startsWith(w)) return true;
  if (w.length < 5) return false;
  for (var n = w.length - 1; n <= w.length + 1; n++) {
    if (n > t.length) break;
    if (_within1(w, t.substring(0, n))) return true;
  }
  return false;
}

/// Edit distance between [a] and [b] is at most 1.
bool _within1(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0, j = 0, edits = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) { i++; j++; continue; }
    if (++edits > 1) return false;
    if (a.length > b.length) { i++; } else if (b.length > a.length) { j++; } else { i++; j++; }
  }
  return edits + (a.length - i) + (b.length - j) <= 1;
}

List<OffProduct> searchLocal(String query) {
  final q = query.toLowerCase().replaceAll(RegExp(r"['’]"), '').trim();
  if (q.isEmpty) return [];
  final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  List<String> _tokens(String name) => foodTokens(name);

  // Count how many query words match a word in the food name (start of it, or a typo away).
  int _matchCount(OffProduct f) {
    final name = f.name.toLowerCase().replaceAll(RegExp(r"['’]"), '');
    if (name.contains(q)) return words.length + 1; // exact phrase bonus
    final tokens = _tokens(name);
    return words.where((w) => tokens.any((t) => foodWordMatch(w, t))).length;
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

final _searchCache = <String, List<OffProduct>>{};
final _productCache = <String, OffProduct?>{};
const _ua = 'OrlinApp/1.0 - open source personal productivity app';

/// Food search. Uses Open Food Facts' search service (search.openfoodfacts.org),
/// which is fast and indexes brands, then fetches nutrition for the top hits
/// from the product API. Falls back to the old /cgi/search.pl, which often
/// answers 503. [brand] is an OFF brand tag ("waitrose", "sainsbury-s"):
/// that brand's products come first. UK products come before others.
Future<List<OffProduct>> searchFood(String query, {String? brand}) async {
  final q = query.trim();
  if (q.isEmpty) return [];
  final key = '${q.toLowerCase()}|${brand ?? ''}';
  final cached = _searchCache[key];
  if (cached != null) return cached;

  final tag = brand == null ? null : brand.replaceAll("'", '-').replaceAll(' ', '-').toLowerCase();
  final terms = q.replaceAll(RegExp(r'[":()\[\]{}^~*?\\/!+-]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (terms.isEmpty) return [];
  // Typos: words of 5+ letters match one letter off ("mascapone"); filler words dropped.
  const filler = {'and', 'with', 'the', 'of', 'in', '&'};
  final words = terms.toLowerCase().split(' ').where((w) => !filler.contains(w)).toList();
  final fuzzy = (words.isEmpty ? [terms] : words).map((w) => w.length >= 5 ? '$w~1' : w).join(' ');
  final codes = <String>[];
  final hitByCode = <String, OffProduct?>{};
  var ok = false;
  Future<void> add(String lucene) async {
    final hits = await _saSearch(lucene);
    if (hits == null) return;
    ok = true;
    for (final (c, p) in hits) {
      if (!codes.contains(c)) { codes.add(c); hitByCode[c] = p; }
    }
  }
  if (tag != null) await add('$fuzzy (brands:"xx:$tag" OR brands:"$tag")');
  await add(fuzzy);
  if (ok && codes.length < 5) {
    // Every word must match by default; loosen to any word when that finds little.
    await add(fuzzy.split(' ').join(' OR '));
  }
  List<OffProduct> out;
  if (ok) {
    out = [for (final c in codes) if (hitByCode[c] != null) hitByCode[c]!];
  } else {
    out = await _offSearch(q) ?? [];
    if (out.isEmpty) return out; // don't cache a failure
    if (tag != null) {
      String norm(String x) => x.toLowerCase().replaceAll(RegExp(r'^xx:'), '').replaceAll(RegExp(r'[^a-z0-9]'), '');
      final want = norm(tag);
      bool isBrand(OffProduct p) => (p.brand ?? '').split(',').any((b) => norm(b).contains(want));
      out = [...out.where(isBrand), ...out.where((p) => !isBrand(p))];
    }
  }
  _searchCache[key] = out;
  return out;
}

/// search.openfoodfacts.org hits in relevance order, UK products first.
/// Each hit is a light product (name, brand, photo, kcal from the Nutri-Score
/// data when present); full nutrition comes from [productDetails].
/// Null when the service fails.
Future<List<(String, OffProduct?)>?> _saSearch(String lucene) async {
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 6);
  try {
    // UK products only: mixing in other countries made results feel foreign and scrappy.
    final uri = Uri.https('search.openfoodfacts.org', '/search', {
      'q': '($lucene) countries:"en:united-kingdom"', 'page_size': '60',
      'fields': 'code,countries,product_name,product_name_en,brands,images,nutriscore_data,serving_size,lang',
    });
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', _ua);
    final res = await req.close().timeout(const Duration(seconds: 8));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) return null;
    final hits = ((jsonDecode(body) as Map<String, dynamic>)['hits'] as List?) ?? [];
    bool uk(dynamic h) => ((h['countries'] as List?) ?? const []).contains('en:united-kingdom');
    // Only UK products with known calories, each name once.
    final seen = <String>{};
    return [
      for (final h in hits)
        if (uk(h))
          if (_lightProduct(h as Map<String, dynamic>) case final p? when p.kcalPer100g > 0 && seen.add(p.name.toLowerCase()))
            (h['code'] as String, p),
    ];
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

OffProduct? _lightProduct(Map<String, dynamic> h) {
  final code = h['code'] as String;
  var name = ((h['product_name'] as String?) ?? '').trim();
  if (name.isEmpty) name = ((h['product_name_en'] as String?) ?? '').trim();
  if (name.isEmpty || name.runes.any((r) => r > 0x024F)) return null;
  final brandList = [
    for (final b in (h['brands'] as List?) ?? const []) _prettyBrand((b as String).replaceFirst(RegExp(r'^xx:'), '')),
  ];
  final brands = brandList.isEmpty ? null : brandList.join(', ');
  name = tidyFoodName(_withBrand(name, brands));
  double? kj, prot;
  final comps = (h['nutriscore_data'] as Map?)?['components'] as Map?;
  for (final side in const ['negative', 'positive']) {
    for (final c in (comps?[side] as List?) ?? const []) {
      if (c['id'] == 'energy') kj = (c['value'] as num?)?.toDouble();
      if (c['id'] == 'proteins') prot = (c['value'] as num?)?.toDouble();
    }
  }
  String? img;
  final front = ((h['images'] as Map?)?['selected'] as Map?)?['front'] as Map?;
  if (front != null && front.isNotEmpty) {
    final lang = front.containsKey('en') ? 'en' : front.keys.first as String;
    final rev = (front[lang] as Map?)?['rev'];
    if (rev != null) img = '${_imageBase(code)}/front_$lang.$rev.200.jpg';
  }
  final servingRaw = h['serving_size'] as String?;
  return OffProduct(
    name: name, kcalPer100g: kj == null ? 0 : kj / 4.184, imageUrl: img, brand: brands,
    protein: prot, code: code, needsDetails: true,
    servingGrams: _parseServingGrams(servingRaw), servingName: _parseServingName(servingRaw),
  );
}

/// Product names as people write them: "Milbona CHEESE SINGLES" -> "Milbona Cheese
/// Singles", repeated words ("Creamfields Creamfields Singles") once, spaces tidied.
String tidyFoodName(String n) {
  final words = n.trim().split(RegExp(r'\s+'));
  final out = <String>[];
  for (var w in words) {
    if (w.length >= 3 && w == w.toUpperCase() && RegExp(r'[A-Z]{3}').hasMatch(w) && !const {'BBQ', 'UHT', 'XL'}.contains(w)) {
      w = w[0] + w.substring(1).toLowerCase();
    }
    // Title case, so "hovis soft white bread" reads like "Hovis Granary".
    if (w == w.toLowerCase() && w.isNotEmpty && RegExp(r'^[a-z]').hasMatch(w) &&
        (out.isEmpty || !const {'and', 'with', 'of', 'in', 'or', 'a', 'the', 'for'}.contains(w))) {
      w = w[0].toUpperCase() + w.substring(1);
    }
    if (out.isNotEmpty && out.last.toLowerCase() == w.toLowerCase()) continue;
    out.add(w);
  }
  return out.join(' ');
}

/// "sainsbury-s" -> "Sainsbury's", "walkers" -> "Walkers"; leaves "M&S Food" alone.
String _prettyBrand(String b) {
  if (b != b.toLowerCase()) return b;
  return b.replaceAll(RegExp(r'-s$'), "'s").replaceAll('-s-', "'s ").replaceAll('-', ' ')
      .split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
}

String _imageBase(String code) {
  final path = code.length > 8
      ? RegExp(r'^(...)(...)(...)(.*)$').firstMatch(code.padLeft(13, '0'))!.groups([1, 2, 3, 4]).join('/')
      : code;
  return 'https://images.openfoodfacts.org/images/products/$path';
}

String _withBrand(String name, String? brands) {
  final first = brands?.split(',').first.trim() ?? '';
  if (first.isEmpty || first.contains(':') || name.toLowerCase().contains(first.toLowerCase())) return name;
  return '$first $name';
}

/// Full nutrition for a search hit. Returns the hit unchanged when it already
/// has it, and null when it can't be loaded (OFF rate-limits product reads).
Future<OffProduct?> productDetails(OffProduct p) async {
  if (!p.needsDetails || p.code == null) return p;
  final full = await _productByCode(p.code!);
  if (full == null) return null;
  return OffProduct(
    name: p.name, kcalPer100g: full.kcalPer100g, imageUrl: full.imageUrl ?? p.imageUrl,
    brand: full.brand ?? p.brand, code: p.code,
    protein: full.protein, carbs: full.carbs, fat: full.fat,
    servingGrams: full.servingGrams ?? p.servingGrams, servingName: full.servingName ?? p.servingName,
  );
}

/// Full product (with nutrition) by barcode, or null if it has no kcal.
Future<OffProduct?> _productByCode(String code) async {
  if (_productCache.containsKey(code)) return _productCache[code];
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 6);
  try {
    final uri = Uri.https('world.openfoodfacts.org', '/api/v2/product/$code.json', {
      'fields': 'product_name,product_name_en,nutriments,image_front_display_url,image_front_small_url,brands,serving_size',
    });
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', _ua);
    final res = await req.close().timeout(const Duration(seconds: 8));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) return null; // not cached: may work next time
    final p = (jsonDecode(body) as Map<String, dynamic>)['product'] as Map<String, dynamic>?;
    if (p != null && ((p['product_name'] as String?) ?? '').trim().isEmpty) {
      p['product_name'] = p['product_name_en'];
    }
    final list = p == null ? <OffProduct>[] : _parseProducts([p]);
    final r = list.isEmpty ? null : list.first;
    _productCache[code] = r;
    return r;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

Future<List<OffProduct>?> _offSearch(String query) async {
  final params = <String, String>{
    'search_terms': query,
    'json': '1',
    'page_size': '100',
    'fields': 'product_name,nutriments,image_front_display_url,image_front_small_url,languages_tags,brands,serving_size',
    'sort_by': 'unique_scans_n',
    'lc': 'en',
  };
  final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', params);
  for (var attempt = 0; attempt < 2; attempt++) {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'OrlinApp/1.0 - open source personal productivity app');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        if (attempt == 0) { await Future<void>.delayed(const Duration(seconds: 2)); continue; }
        return null;
      }
      final data = jsonDecode(body) as Map<String, dynamic>;
      return _parseProducts((data['products'] as List?) ?? []);
    } catch (_) {
      if (attempt == 0) { await Future<void>.delayed(const Duration(seconds: 2)); continue; }
      return null;
    } finally {
      client.close();
    }
  }
  return null;
}

List<OffProduct> _parseProducts(List products) {
  final out = <OffProduct>[];
  for (final p in products) {
    var name = (p['product_name'] as String?)?.trim() ?? '';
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
    final brands = (p['brands'] as String?)?.trim();
    name = _withBrand(name, brands);
    final servingRaw = p['serving_size'] as String?;
    out.add(OffProduct(
      name: name, kcalPer100g: k, imageUrl: img, brand: brands,
      protein: (nut['proteins_100g'] as num?)?.toDouble(),
      carbs: (nut['carbohydrates_100g'] as num?)?.toDouble(),
      fat: (nut['fat_100g'] as num?)?.toDouble(),
      servingGrams: _parseServingGrams(servingRaw),
      servingName: _parseServingName(servingRaw),
    ));
  }
  return out;
}
