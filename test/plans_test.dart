import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/exercise_page.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

// Plans: the workout card's Plans button lists the built-in plans; using one
// replaces your workouts (still editable) and the old ones can be brought back.
void main() {
  testWidgets('a plan replaces the workouts and stays editable; the old ones come back', (t) async {
    {
      // Real letters even without SHOTS: the test font's square letters overflow the card's fixed columns.
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final tmp = Directory.systemTemp.createTempSync('orlin_plans');
    addTearDown(() => tmp.deleteSync(recursive: true));
    late AppState s;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
    });
    t.view.physicalSize = const Size(1300, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => ExercisePage(state: s))))));
    await t.pump();
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/plans_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    // The plan's files are written for real, so the tap runs outside the test's fake clock.
    Future<void> follow(String button) async {
      await t.runAsync(() async {
        await t.tap(find.text(button));
        await Future.delayed(const Duration(milliseconds: 400));
      });
      await settle();
    }

    expect(find.text('Routines'), findsNothing);
    expect(find.text('Plans'), findsOneWidget);
    await shot('card');

    await t.tap(find.text('Plans'));
    await settle();
    expect(find.text('GYM'), findsOneWidget);
    expect(find.text('HOME'), findsOneWidget);
    expect(find.text('Bring back my previous workouts'), findsNothing);
    await t.tap(find.text('Gym upper / lower, 4 days'));
    await settle();
    await shot('dialog');
    await t.runAsync(() async {
      await t.tap(find.text('Use this plan'));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await settle();
    await follow('Use it');
    expect(s.settings.rotaRoutine, 'Gym upper / lower, 4 days');
    expect(find.text('Use this plan'), findsNothing);
    expect(find.byTooltip('Edit workouts'), findsOneWidget); // a plan in use is edited like your own
    await shot('in_use');

    await t.tap(find.text('Plans'));
    await settle();
    await follow('Bring back my previous workouts');
    expect(s.settings.rotaRoutine, isNull);
    expect(s.rota.first.title, 'Upper A');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
