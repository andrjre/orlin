// The built-in food list (chains, sizes, macros) and how the add-food search uses it.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/calories.dart';
import 'package:orlin/core/dominos_menu.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/food_add.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

void main() {
  final all = commonFoodsMap.values.toSet().toList();

  test('every built-in food has macros that add up to its calories', () {
    final drinksWithAlcohol = RegExp(
        r'beer|lager|cider|wine|prosecco|champagne|spritz|mojito|pimm|rum|vodka|gin|whisk|baileys|wkd|corona|heineken|peroni|kopparberg|cocktail|pint|shot|jager|tequila|margarita|stella|guinness|cosmopolitan|sangria|bellini|pornstar|espresso martini',
        caseSensitive: false);
    final off = <String>[];
    for (final f in all) {
      expect(f.protein, isNotNull, reason: '${f.name} has no protein');
      expect(f.carbs, isNotNull, reason: '${f.name} has no carbs');
      expect(f.fat, isNotNull, reason: '${f.name} has no fat');
      if (drinksWithAlcohol.hasMatch(f.name) || f.kcalPer100g < 40) continue;
      final sum = 4 * f.protein! + 4 * f.carbs! + 9 * f.fat!;
      if ((sum - f.kcalPer100g).abs() / f.kcalPer100g > 0.25) off.add('${f.name}: ${f.kcalPer100g} vs $sum');
    }
    expect(off.length, lessThan(all.length ~/ 40), reason: off.join('\n'));
  });

  test('no food is listed twice', () {
    final names = <String>{};
    final dupes = [for (final f in all) if (!names.add(f.name.toLowerCase())) f.name];
    expect(dupes, isEmpty);
  });

  test("Domino's has every pizza in small, medium and large, slice and whole", () {
    for (final size in ['small', 'medium', 'large']) {
      final slice = dominosMenu.firstWhere((f) => f.name == "Domino's Meateor ($size, 1 slice)");
      final n = {'small': 6, 'medium': 8, 'large': 10}[size]!;
      final whole = dominosMenu.firstWhere((f) => f.name == "Domino's Meateor ($size, whole, $n slices)");
      expect(whole.kcalPer100g, closeTo(slice.kcalPer100g * n, n.toDouble()));
    }
    // Measured: a large Meateor slice is 242 kcal (726 for three).
    expect(dominosMenu.firstWhere((f) => f.name == "Domino's Meateor (large, 1 slice)").kcalPer100g, 242);
    expect(dominosMenu.where((f) => f.name.contains('stuffed crust (large')).length, greaterThan(20));
  });

  test('Domino\'s and Papa John\'s pizzas match "pizza", sides don\'t', () {
    expect(foodTokens("Domino's Pepperoni Passion / Pepperoni (large, 1 slice)"), contains('pizza'));
    expect(foodTokens("Domino's Meateor (large, whole, 10 slices)"), contains('pizza'));
    expect(foodTokens("Papa John's Pepperoni (1 slice, med)"), contains('pizza'));
    expect(foodTokens("Domino's Chicken Kickers x7"), isNot(contains('pizza')));
    expect(foodTokens('White bread, 1 slice (40g)'), isNot(contains('pizza')));
    expect(foodTokens("Domino's Garlic Pizza Bread (per 100g)").where((t) => t == 'pizza').length, 1);
  });

  test('old food names still give old log entries their macros', () {
    expect(commonFoodsMap["domino's meateor (1 slice m)"], isNull); // the old guess is gone…
    expect(commonFoodsMap["papa john's garden fresh (1 slice l)"]?.name, "Papa John's Garden Fresh (large, 1 slice)");
  });

  testWidgets('"dominoes meateor large" finds the large Meateor', (t) async {
    await t.runAsync(() async {
      final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
      for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
        await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
      }
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    final tmp = Directory.systemTemp.createTempSync('orlin_food');
    addTearDown(() => tmp.deleteSync(recursive: true));
    late AppState s;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      File('${tmp.path}/data/habits.json').writeAsStringSync('[]');
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
    });
    t.view.physicalSize = const Size(1100, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: FoodAddDialog(state: s, date: '2026-12-16', meal: 'dinner')))));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
        await t.pump(const Duration(milliseconds: 400));
      }
    }
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final png = await (await b.toImage(pixelRatio: 1)).toByteData(format: ui.ImageByteFormat.png);
        File('$shots/food_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await settle();
    await t.enterText(find.byType(TextField).first, 'dominoes meateor large');
    await settle();
    expect(find.textContaining("Domino's Meateor (large, 1 slice)"), findsOneWidget);
    expect(find.textContaining('whole, 10 slices'), findsWidgets);
    await shot('meateor');

    // A word the list doesn't know no longer empties the results.
    await t.enterText(find.byType(TextField).first, 'dominos meateor extra');
    await settle();
    expect(find.textContaining("Domino's Meateor"), findsWidgets);

    await t.enterText(find.byType(TextField).first, 'maccies big mac');
    await settle();
    expect(find.textContaining("McDonald's Big Mac"), findsWidgets);
    await shot('maccies');
    await t.pumpWidget(const SizedBox());
  });
}
