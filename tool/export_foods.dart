// Writes web/foods_chains.json: the Mac app's built-in food list (chains, portions,
// Domino's sizes) for the phone page, so both search the same foods.
// Run after changing lib/core/calories.dart or dominos_menu.dart:
//   dart run tool/export_foods.dart
import 'dart:convert';
import 'dart:io';

import 'package:orlin/core/calories.dart';

void main() {
  double r(double? x) => ((x ?? 0) * 10).roundToDouble() / 10;
  final seen = <String>{};
  final rows = [
    for (final f in commonFoodsMap.values)
      if (seen.add(f.name))
        // [name, kcal, protein, carbs, fat, per]: per 'serving' (one item) or 100 (per 100 g)
        [f.name, r(f.kcalPer100g), r(f.protein), r(f.carbs), r(f.fat), f.perServing ? 'serving' : 100],
  ];
  File('web/foods_chains.json').writeAsStringSync(jsonEncode(rows));
  stdout.writeln('${rows.length} foods -> web/foods_chains.json');
}
