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
import 'package:orlin/ui/goals_ui.dart';
import 'package:orlin/ui/revision_ui.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('tracked goals show their progress; the editor makes a tracked goal', (t) async {
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final tmp = Directory.systemTemp.createTempSync('orlin_goals');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final today = dayOnly(DateTime.now());
    String day(int n) => ymd(today.subtract(Duration(days: n)));
    final monday = today.subtract(Duration(days: today.weekday - 1));
    late AppState s;
    await t.runAsync(() async {
      final d = Directory('${tmp.path}/data')..createSync(recursive: true);
      File('${d.path}/habits.json').writeAsStringSync(jsonEncode([
        {'name': 'Study', 'quit': false, 'unit': 'min', 'goal': 60, 'emoji': '', 'entries': {ymd(monday): {'v': 90}}},
      ]));
      File('${d.path}/gym.json').writeAsStringSync(jsonEncode([
        {'id': 'a', 'date': ymd(monday), 'title': 'Upper A', 'source': 'app', 'exercises': []},
      ]));
      File('${d.path}/weight.json').writeAsStringSync(jsonEncode([{'date': day(1), 'kg': 79.5}]));
      File('${d.path}/goals.json').writeAsStringSync(jsonEncode([
        {'id': '1', 'title': 'Gym 3x a week', 'target': 3, 'current': 0, 'createdAt': '${day(20)}T09:00:00.000',
         'track': 'workouts', 'period': 'week'},
        {'id': '2', 'title': 'Study 10 hours a week', 'target': 10, 'current': 0, 'createdAt': '${day(20)}T09:00:00.000',
         'track': 'study', 'period': 'week'},
        {'id': '3', 'title': 'Get to 75 kg', 'target': 75, 'current': 0, 'createdAt': '${day(30)}T09:00:00.000',
         'track': 'weight', 'startKg': 82},
        {'id': '4', 'title': 'Read 12 books', 'target': 12, 'current': 4, 'metric': 'books',
         'createdAt': '${day(40)}T09:00:00.000'},
      ]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
    });
    t.view.physicalSize = const Size(900, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => Padding(
          padding: const EdgeInsets.all(24),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: GoalsSection(state: s)),
            const SizedBox(width: 24),
            SizedBox(width: 340, child: TodayGoalsCard(state: s)),
          ]),
        ))))));
    await t.pump();
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/goals_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    expect(find.textContaining('1 / 3 workouts this week'), findsWidgets);
    expect(find.textContaining('1.5 / 10 h this week'), findsWidgets);
    expect(find.textContaining('79.5 kg, aiming for 75 kg'), findsWidgets);
    await shot('1_list');

    await t.tap(find.text('New goal'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Title'), 'Profit');
    await t.tap(find.text('By hand').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Liyals profit').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Each month'));
    await t.pump();
    await t.enterText(find.widgetWithText(TextField, 'Target £'), '300');
    await t.pump();
    await shot('2_editor');
    await t.runAsync(() async {
      await t.tap(find.text('Save'));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    final g = s.goals.firstWhere((g) => g.title == 'Profit');
    expect((g.track, g.period, g.target), ('profit', 'month', 300.0));
    expect(find.textContaining('£0 / £300 this month'), findsWidgets);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });

  testWidgets('Revise today lists notes for a coming exam and opens them', (t) async {
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final tmp = Directory.systemTemp.createTempSync('orlin_rev');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final today = dayOnly(DateTime.now());
    late AppState s;
    final ids = <String>[];
    await t.runAsync(() async {
      final d = Directory('${tmp.path}/data')..createSync(recursive: true);
      File('${d.path}/habits.json').writeAsStringSync(jsonEncode([]));
      File('${d.path}/exams.json').writeAsStringSync(jsonEncode([
        {'id': 'x', 'name': 'Operating Systems', 'date': ymd(today.add(const Duration(days: 6)))},
      ]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      for (final title in ['Processes', 'Threads', 'Scheduling', 'Memory', 'Deadlock', 'File systems']) {
        final n = await s.createNote(folder: 'University/Operating Systems');
        n.title = title;
        await s.saveNote(n);
        ids.add(n.id);
      }
    });
    t.view.physicalSize = const Size(420, 360);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => Padding(
          padding: const EdgeInsets.all(20), child: SingleChildScrollView(child: RevisionCard(state: s))))))));
    await t.pump();
    // 6 notes, 3 learning days: 2 a day.
    expect(find.text('not studied yet'), findsNWidgets(2));
    expect(find.text('6 notes, 6 not studied yet'), findsOneWidget);
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/revise.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await t.tap(find.byWidgetPredicate((w) => w is WordText && w.data == 'Deadlock'));
    expect(s.openNoteRequest, ids[4]);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
