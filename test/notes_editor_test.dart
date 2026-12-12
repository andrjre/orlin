import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/notes_page.dart';

void main() {
  testWidgets('editing a note: join lines, bullets, bold, table cell, undo', (t) async {
    final tmp = Directory.systemTemp.createTempSync('orlin_notes_ed');
    addTearDown(() => tmp.deleteSync(recursive: true));
    const start = 'Line one\nLine two\n- bullet\nafter\n\n| a | b |\n| --- | --- |\n| c | d |\n\nend';
    late AppState s;
    late String id;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      File('${tmp.path}/data/habits.json').writeAsStringSync(jsonEncode([]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      final n = await s.createNote();
      n.title = 'Test';
      n.body = start;
      await s.saveNote(n);
      id = n.id;
    });
    t.view.physicalSize = const Size(1400, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => NotesPage(state: s)))));
    s.requestOpenNote(id);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    String body() => s.notes.firstWhere((n) => n.id == id).body;
    Future<void> settle() async { for (var k = 0; k < 8; k++) await t.pump(const Duration(milliseconds: 150)); }
    TextField field(String has) =>
        t.widget<TextField>(find.byWidgetPredicate((w) => w is TextField && (w.controller?.text.contains(has) ?? false)).first);
    Future<void> at(TextField f, int offset) async {
      f.focusNode!.requestFocus();
      await t.pump();
      f.controller!.selection = TextSelection.collapsed(offset: offset);
      await t.pump();
    }

    // Backspace at the start of a line joins it to the line above.
    final f = field('Line two');
    await at(f, f.controller!.text.indexOf('Line two'));
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle();
    expect(body(), startsWith('Line oneLine two\n'));

    // At the start of a bullet it removes the bullet first, then joins.
    await at(f, f.controller!.text.indexOf('- bullet'));
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle();
    expect(body(), contains('\nbullet\n'));

    // Cmd+B on a selection.
    final c = field('after').controller!;
    field('after').focusNode!.requestFocus();
    await t.pump();
    final a = c.text.indexOf('after');
    c.selection = TextSelection(baseOffset: a, extentOffset: a + 5);
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle();
    expect(body(), contains('**after**'));

    // A table cell.
    final cell = t.widget<TextField>(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == 'd'));
    cell.focusNode!.requestFocus();
    await t.pump();
    t.testTextInput.updateEditingValue(const TextEditingValue(text: 'done', selection: TextSelection.collapsed(offset: 4)));
    await settle();
    expect(body(), contains('| c | done |'));

    // Undo all of it, step by step, back to the original.
    for (var i = 0; i < 8; i++) {
      NotesPage.undoHook!(false);
      await settle();
    }
    expect(body(), start);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
