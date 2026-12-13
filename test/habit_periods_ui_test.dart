import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/models.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/habits_page.dart';
import 'package:orlin/ui/theme.dart';
import 'package:orlin/ui/today_page.dart';
import 'package:orlin/ui/week_review.dart';

const shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('a weekly habit: edit to 3 a week, card and week review show "n/3 this week"', (t) async {
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final tmp = Directory.systemTemp.createTempSync('orlin_periods_ui');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final today = dayOnly(DateTime.now());
    final monday = today.subtract(Duration(days: today.weekday - 1));
    String wd(int i) => ymd(monday.add(Duration(days: i)));
    late AppState s;
    await t.runAsync(() async {
      final d = Directory('${tmp.path}/data')..createSync(recursive: true);
      // Old-style habits (no period): migrated on load.
      File('${d.path}/habits.json').writeAsStringSync(jsonEncode([
        {'name': 'Brush Teeth', 'quit': false, 'unit': '', 'goal': 2, 'emoji': '', 'entries': {wd(0): {'v': 1}, wd(0 + (today.weekday > 1 ? 1 : 0)): {'v': 2}}},
        {'name': 'Workout', 'quit': false, 'unit': '', 'goal': 1, 'emoji': '', 'entries': {wd(0): {'v': 1}}},
      ]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
    });
    expect(s.habits['Workout']!.period, HabitPeriod.day);
    expect(File('${tmp.path}/data/habits.before-periods.json').existsSync(), isTrue);

    t.view.physicalSize = const Size(1280, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var review = false;
    late StateSetter flip;
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => StatefulBuilder(builder: (c, set) {
          flip = set;
          return review
              ? WeekReview(state: s, onBack: () {})
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Wrap(spacing: 12, children: [
                    for (final h in s.habits.values) HabitCard(habit: h, state: s),
                  ]),
                );
        }))))));
    await t.pump();
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/periods_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    // Edit Workout: Week, 3 times.
    await t.runAsync(() async {
      showEditHabitDialog(t.element(find.byType(Wrap)), s, s.habits['Workout']!);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    await t.tap(find.text('Weekly'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Goal on those days'), findsOneWidget); // 1 = a tick
    await t.enterText(find.widgetWithText(TextField, 'Days a week'), '3');
    await t.pump();
    await shot('1_edit');
    await t.runAsync(() async {
      await t.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    final w = s.habits['Workout']!;
    expect(w.period, HabitPeriod.week);
    expect(w.target, 3);
    final saved = jsonDecode(File('${tmp.path}/data/habits.json').readAsStringSync()) as List;
    expect(saved.firstWhere((j) => j['name'] == 'Workout')['period'], 'week');

    expect(find.text('1 / 3 this week'), findsOneWidget); // habit card
    await shot('2_cards');

    flip(() => review = true);
    await t.pumpAndSettle();
    expect(find.text('1 / 3 this week'), findsOneWidget); // week review row, no dots
    await shot('3_review');

    // A minutes habit made weekly keeps its daily goal and adds days a week.
    await t.runAsync(() async {
      s.habits['Study'] = Habit(name: 'Study', unit: 'min', goal: 60);
      showEditHabitDialog(t.element(find.byType(WeekReview)), s, s.habits['Study']!);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Goal'), findsOneWidget);
    await t.tap(find.text('Weekly'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Goal on those days'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Days a week'), '4');
    await t.pump();
    await shot('4_edit_minutes');
    await t.runAsync(() async {
      await t.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    expect(find.text('Enter a goal above 0.'), findsNothing);
    final st = s.habits['Study']!;
    expect((st.period, st.target, st.goal, st.unit), (HabitPeriod.week, 4, 60.0, 'min'));

    showDialog<void>(context: t.element(find.byType(WeekReview)), builder: (_) => NewHabitDialog(state: s));
    await t.pumpAndSettle();
    await t.tap(find.text('Weekly'));
    await t.tap(find.text('Minutes'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Days a week'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Minutes a day'), findsOneWidget);
    await shot('5_new');
  });
}
