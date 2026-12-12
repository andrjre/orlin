import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/notes_page.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('new notes go in the folder you are in; right-click moves a note', (t) async {
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final tmp = Directory.systemTemp.createTempSync('orlin_folders');
    addTearDown(() => tmp.deleteSync(recursive: true));
    late AppState s;
    late String loose;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      File('${tmp.path}/data/habits.json').writeAsStringSync(jsonEncode([]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      final a = await s.createNote(folder: 'University/Operating Systems');
      a.title = 'Processes';
      await s.saveNote(a);
      final b = await s.createNote(folder: 'Mathematics');
      b.title = 'Limits';
      await s.saveNote(b);
      final c = await s.createNote();
      c.title = 'Shopping list';
      await s.saveNote(c);
      loose = c.id;
    });
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => NotesPage(state: s))))));
    await t.pump(const Duration(milliseconds: 200));
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/folders_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    // Open University, then Operating Systems: you're in University/Operating Systems.
    await t.tap(find.byKey(const ValueKey('folder:University')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('folder:University/Operating Systems')));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.byTooltip('New note').first);
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    final made = s.notes.first;
    expect(made.folder, 'University/Operating Systems');
    // The cursor is in the title.
    final title = t.widget<TextField>(find.byWidgetPredicate((w) => w is TextField && (w.decoration?.hintText == 'Title')));
    expect(title.focusNode!.hasFocus, isTrue);
    await shot('1_new');

    // Right-click the loose note > Move to folder… > Mathematics.
    await t.tap(find.byWidgetPredicate((w) => w is WordText && w.data == 'Shopping list'), buttons: kSecondaryMouseButton);
    await t.pumpAndSettle();
    expect(find.text('Move to folder…'), findsOneWidget);
    await shot('2_menu');
    await t.tap(find.text('Move to folder…'));
    await t.pumpAndSettle();
    await shot('3_picker');
    await t.runAsync(() async {
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Mathematics')));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    expect(s.notes.firstWhere((n) => n.id == loose).folder, 'Mathematics');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
