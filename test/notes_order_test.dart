import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/notes.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/notes_page.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('notes can be put in any order by dragging or Move up / down', (t) async {
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final tmp = Directory.systemTemp.createTempSync('orlin_order');
    addTearDown(() => tmp.deleteSync(recursive: true));
    late AppState s;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      File('${tmp.path}/data/habits.json').writeAsStringSync(jsonEncode([]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      for (final title in ['Introduction', 'Processes', 'Concurrency', 'File Systems']) {
        final n = await s.createNote(folder: 'OS');
        n.title = title;
        await s.saveNote(n);
      }
      final other = await s.createNote(folder: 'Maths');
      other.title = 'Limits';
      await s.saveNote(other);
    });
    List<String> order(String folder) =>
        (s.notes.where((n) => n.folder == folder).toList()..sort(s.compareNotes)).map((n) => n.title).toList();
    Note named(String title) => s.notes.firstWhere((n) => n.title == title);

    // No order yet: by title.
    expect(order('OS'), ['Concurrency', 'File Systems', 'Introduction', 'Processes']);
    await t.runAsync(() async {
      await s.placeNote(named('Introduction'), named('Concurrency'), after: false);
      await s.placeNote(named('Processes'), named('Introduction'), after: true);
    });
    expect(order('OS'), ['Introduction', 'Processes', 'Concurrency', 'File Systems']);
    await t.runAsync(() => s.moveNoteBy(named('File Systems'), -1));
    expect(order('OS'), ['Introduction', 'Processes', 'File Systems', 'Concurrency']);
    // Kept after a restart.
    await t.runAsync(() async {
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
    });
    expect(order('OS'), ['Introduction', 'Processes', 'File Systems', 'Concurrency']);
    // Dropping a note from another folder moves it in, at that place.
    await t.runAsync(() => s.placeNote(named('Limits'), named('Processes'), after: true));
    expect(named('Limits').folder, 'OS');
    expect(order('OS'), ['Introduction', 'Processes', 'Limits', 'File Systems', 'Concurrency']);

    // In the sidebar: drag Concurrency onto the top half of Introduction.
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => NotesPage(state: s))))));
    await t.pump(const Duration(milliseconds: 200));
    final conc = find.byKey(ValueKey('nd:${named('Concurrency').id}'));
    if (conc.evaluate().isEmpty) {
      await t.tap(find.byKey(const ValueKey('folder:OS')));
      await t.pump();
    }
    final from = t.getCenter(conc.first);
    final to = t.getTopLeft(find.byKey(ValueKey('nd:${named('Introduction').id}')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(0, -20));
    await t.pump();
    await g.moveTo(Offset(from.dx, to.dy + 2));
    await t.pump();
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/notes_order_drag.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await t.runAsync(() async {
      await g.up();
      await Future.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(order('OS').first, 'Concurrency');
  });
}
