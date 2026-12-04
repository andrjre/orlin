import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/ui/theme.dart';
import 'package:orlin/ui/food_add.dart';
import 'package:orlin/ui/exams_ui.dart';
import 'package:orlin/ui/note_flags.dart';
import 'package:orlin/ui/habits_page.dart';
import 'package:orlin/main.dart';

const out = '/private/tmp/claude-501/-Users-andre/c9f4f5a4-0a44-4d24-a551-7b940d7c8e4c/scratchpad/shots/f';
void main() {
  testWidgets('full', timeout: const Timeout(Duration(seconds: 240)), (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final errors = <String>[];
    final prev = FlutterError.onError;
    FlutterError.onError = (d) { errors.add('${d.exceptionAsString().split('\n').first} @ ${d.context}'); };
    late AppState s;
    await t.runAsync(() async {
      for (final (fam, path) in [('SF', '/System/Library/Fonts/SFNS.ttf'), ('MaterialIcons', '/opt/homebrew/Cellar/dart/3.12.2/libexec/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf')]) {
        final f = FontLoader(fam)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
        await f.load();
      }
      s = AppState(DataStore.standard(), LiyalsFolders('/private/tmp/claude-501/none'));
      await s.init();
    });
    final th = buildTheme();
    final theme = th.copyWith(textTheme: th.textTheme.apply(fontFamily: 'SF'));
    final key = GlobalKey();
    Future<void> settle([int n = 12]) async { for (var k = 0; k < n; k++) { await t.pump(const Duration(milliseconds: 50)); } }
    await t.runAsync(() async {});
    Future<void> snap(String name) async {
      await settle();
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
        final b = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$name.png').writeAsBytesSync(b!.buffer.asUint8List());
      });
      if (errors.isNotEmpty) { print('ERRORS on $name: ${errors.toSet().join(' | ')}'); errors.clear(); }
    }
    Future<void> shell(int i, {Size size = const Size(1440, 900)}) async {
      t.view.physicalSize = size; t.view.devicePixelRatio = 1;
      await t.pumpWidget(const SizedBox()); // fresh app: no routes left from the last step
      await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: theme,
          home: ListenableBuilder(listenable: s, builder: (_, __) => Shell(key: ValueKey('$i$size'), state: s, initialIndex: i)))));
      await settle();
    }
    BuildContext ctx() => t.element(find.byType(Scaffold).first);
    Future<void> tapText(String txt) async {
      final f = find.text(txt);
      if (f.evaluate().isEmpty) { print('MISSING text $txt'); return; }
      await t.tap(f.first); await settle();
    }

    // Habits: detail page
    print('step habit');
    await shell(1);
    Navigator.of(ctx()).push(MaterialPageRoute<void>(builder: (_) => HabitDetailPage(habit: s.habits['Study']!, state: s)));
    await snap('habit_detail');
    final ed = find.byIcon(Icons.edit_outlined);
    if (ed.evaluate().isNotEmpty) { await t.tap(ed.first); await snap('habit_edit'); await t.sendKeyEvent(LogicalKeyboardKey.escape); await settle(); }
    print('step exercise');
    // Exercise: library
    await shell(3); await tapText('Exercises'); await snap('exercise_lib');
    print('step food');
    // Food: add dialog
    await shell(2); showFoodAdd(ctx(), s, date: s.todayKey, meal: 'lunch'); await settle();
    if (find.byType(TextField).evaluate().isNotEmpty) await t.enterText(find.byType(TextField).last, 'banana');
    await settle(20); await snap('food_add');
    await t.sendKeyEvent(LogicalKeyboardKey.escape); await settle();
    print('step fin');
    // Finances tabs
    await shell(7); await tapText('Spreadsheet'); await snap('fin_sheet');
    await tapText('Stats'); await snap('fin_stats');
    print('step cards');
    // Cards: stats, exam dialog
    await shell(5); await tapText('Stats'); await snap('cards_stats');
    await shell(5); showExamDialog(ctx(), s); await snap('exam_dialog');
    await t.sendKeyEvent(LogicalKeyboardKey.escape); await settle();
    print('step notes');
    // Notes: open a note, preview, flags screen, flag editor
    await shell(4);
    if (find.byIcon(Icons.open_in_full).evaluate().isNotEmpty) { await t.tap(find.byIcon(Icons.open_in_full).first); await snap('notes_flags'); }
    await tapText('Notes');
    final kw = find.textContaining('Processes 1');
    if (kw.evaluate().isNotEmpty) { await t.tap(kw.first); await settle(); }
    await snap('notes_open');
    final eye = find.byIcon(Icons.visibility_outlined);
    if (eye.evaluate().isNotEmpty) { await t.tap(eye.first); await snap('notes_preview'); await t.tap(find.byIcon(Icons.edit_outlined).first); await settle(); }
    final mark = find.byType(FlagMark);
    if (mark.evaluate().isNotEmpty) { await t.tap(mark.first); await snap('flag_editor'); await t.sendKeyEvent(LogicalKeyboardKey.escape); await settle(); }
    print('step cal');
    // Calendar: month
    await shell(6);
    final month = find.text('Month');
    if (month.evaluate().isNotEmpty) { await t.tap(month.first); await snap('cal_month'); }
    print('done');
    FlutterError.onError = prev;
    debugDefaultTargetPlatformOverride = null;
  });
}
