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

const shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('a habit with parts is a closed checklist; the chevron opens it and a part ticks on its own', (t) async {
    // The Mac's own font: Flutter's blocky test font is wider and makes a right-column line
    // that fits in the app overflow by 16 px (it does so before this change too).
    {
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final tmp = Directory.systemTemp.createTempSync('orlin_parts_ui');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final today = ymd(dayOnly(DateTime.now()));
    late AppState s;
    await t.runAsync(() async {
      final d = Directory('${tmp.path}/data')..createSync(recursive: true);
      File('${d.path}/habits.json').writeAsStringSync(jsonEncode([
        {'name': 'Dental Hygiene', 'quit': false, 'unit': '', 'goal': 3, 'emoji': '🪥', 'period': 'day', 'target': 1,
          'parts': ['Brush Teeth', 'Brush Tongue', 'Mouthwash'],
          'history': [{'until': '2026-01-01', 'unit': '', 'goal': 1}],
          'entries': {today: {'v': 1, 'p': ['Brush Teeth']}}},
        {'name': 'Read', 'quit': false, 'unit': 'min', 'goal': 10, 'emoji': '📚', 'period': 'day', 'target': 1,
          'entries': {today: {'v': 4}}},
        {'name': 'Workout', 'quit': false, 'unit': '', 'goal': 1, 'emoji': '💪', 'period': 'week', 'target': 3,
          'entries': {today: {'v': 1}}},
        {'name': 'Study', 'quit': false, 'unit': 'min', 'goal': 600, 'emoji': '💻', 'period': 'week', 'target': 600,
          'entries': {today: {'v': 45}}},
        {'name': 'Post an item', 'quit': false, 'unit': '', 'goal': 2, 'emoji': '🧢', 'period': 'day', 'target': 1,
          'entries': {}},
      ]));
      File('${d.path}/settings.json').writeAsStringSync(
          jsonEncode({'pinned': ['Dental Hygiene', 'Read', 'Workout', 'Study', 'Post an item']}));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
    });
    t.view.physicalSize = const Size(1100, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('root'),
                // Rebuilt on every change, like the app's shell (main.dart) does.
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: ListenableBuilder(
            listenable: s, builder: (_, __) => TodayPage(state: s))))));
    await t.pump(const Duration(milliseconds: 500));
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/parts_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    expect(find.byWidgetPredicate((w) => w is WordText && w.data == '1 of 3'), findsOneWidget);
    expect(find.text('Brush Tongue'), findsNothing); // closed
    await shot('1_closed');

    await t.tap(find.byTooltip('Show parts'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Brush Tongue'), findsOneWidget);
    await shot('2_open');

    await t.runAsync(() async {
      await t.tap(find.text('Mouthwash'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(s.habits['Dental Hygiene']!.entries[today]!.parts.toSet(), {'Brush Teeth', 'Mouthwash'});
    expect(find.byWidgetPredicate((w) => w is WordText && w.data == '2 of 3'), findsOneWidget);
    await shot('3_ticked');

    // Daily and weekly habits under their own titles.
    expect(find.text('DAILY'), findsOneWidget);
    expect(find.text('WEEKLY'), findsOneWidget);
    // Weekly tiles: days for a tick habit, the week's total for an amount habit.
    expect(find.byWidgetPredicate((w) => w is WordText && w.data == '1 / 3 this week'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is WordText && w.data == '45 / 600 min this week'), findsOneWidget);

    // Post an item (2 a day) made weekly, 7 a week: no hidden-goal error, the week's total is the goal.
    await t.runAsync(() async {
      showEditHabitDialog(t.element(find.byType(TodayPage)), s, s.habits['Post an item']!);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Weekly'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.enterText(find.widgetWithText(TextField, 'Per week'), '7');
    await t.pump();
    await shot('4_post_weekly');
    await t.runAsync(() async {
      await t.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Enter a goal above 0.'), findsNothing);
    final post = s.habits['Post an item']!;
    expect((post.period, post.target, post.goal), (HabitPeriod.week, 7, 7.0));
    // It moved under WEEKLY: below that title.
    expect(t.getTopLeft(find.byWidgetPredicate((w) => w is WordText && w.data == 'Post an item')).dy, greaterThan(t.getTopLeft(find.text('WEEKLY')).dy));
    await shot('5_today_weekly');
    await t.pumpWidget(const SizedBox()); // stop the page's timers
  });
}
