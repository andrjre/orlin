import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/core/tasks.dart';
import 'package:orlin/ui/theme.dart';
import 'package:orlin/ui/today_page.dart';

const shots = String.fromEnvironment('SHOTS');

// Tasks can have parts, like habits: ticked one by one, the last one finishes the task.
void main() {
  test('task parts: saved, kept by title, the last one ticks the task, unticking reopens', () async {
    final tmp = Directory.systemTemp.createTempSync('orlin_task_parts');
    addTearDown(() => tmp.deleteSync(recursive: true));
    Directory('${tmp.path}/data').createSync(recursive: true);
    final s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
    await s.init();
    await s.addTask('Essay');
    final t = s.tasks.single;
    await s.setTaskParts(t, ['Outline', ' ', 'Draft', 'Edit']);
    expect(t.parts.map((p) => p.title), ['Outline', 'Draft', 'Edit']);
    expect(await s.toggleTaskPart(t, 0), isFalse);
    expect(t.partsDone, 1);
    // Renaming one part keeps the ticks of the others.
    await s.setTaskParts(t, ['Outline', 'First draft', 'Edit']);
    expect([for (final p in t.parts) p.done], [true, false, false]);
    expect(await s.toggleTaskPart(t, 1), isFalse);
    expect(await s.toggleTaskPart(t, 2), isTrue); // all done: the caller ticks the task
    await s.toggleTask(t);
    expect(t.done, isTrue);
    expect(await s.toggleTaskPart(t, 2), isFalse);
    expect(t.done, isFalse); // unticking a part reopens it
    // Ticking the whole task ticks every part.
    await s.toggleTask(t);
    expect(t.parts.every((p) => p.done), isTrue);
    final j = jsonDecode(File('${tmp.path}/data/tasks.json').readAsStringSync()) as List;
    expect(j.single['parts'], [{'t': 'Outline', 'd': true}, {'t': 'First draft', 'd': true}, {'t': 'Edit', 'd': true}]);
    expect(Task.fromJson({'id': 'x', 'title': 'a', 'created': '2026-01-01'}).parts, isEmpty);
    s.dispose();
  });

  testWidgets('Today: a task with parts shows "1 of 3" and opens into a checklist', (t) async {
    await t.runAsync(() async {
      final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
      for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
        await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
      }
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    final tmp = Directory.systemTemp.createTempSync('orlin_task_parts_ui');
    addTearDown(() => tmp.deleteSync(recursive: true));
    late AppState s;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      await s.addTask('Essay');
      await s.addTask('Call the bank');
      final e = s.tasks.firstWhere((x) => x.title == 'Essay');
      await s.setTaskParts(e, ['Outline', 'Draft', 'Edit']);
      await s.toggleTaskPart(e, 0);
    });
    t.view.physicalSize = const Size(1300, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => TodayPage(state: s))))));
    await t.pump(const Duration(milliseconds: 500));
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/task_parts_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.text('Draft'), findsNothing);
    await shot('closed');
    await t.tap(find.byTooltip('Show parts').last);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Draft'), findsOneWidget);
    await shot('open');
    await t.runAsync(() async {
      await t.tap(find.text('Draft'));
      await Future.delayed(const Duration(milliseconds: 100));
    });
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('2 of 3'), findsOneWidget);
    await shot('ticked');
    await t.tap(find.byTooltip('Edit task').last);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('PARTS'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Edit'), findsOneWidget);
    await shot('edit');
    await t.tap(find.text('Cancel'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
