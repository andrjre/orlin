import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/note_history.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/notes_page.dart';

void main() {
  group('NoteHistory', () {
    test('typing joins one step, a paste is its own', () {
      final t0 = DateTime(2026, 12, 9, 12);
      final h = NoteHistory('abc');
      h.changed('abcd', now: t0);
      h.changed('abcde', now: t0.add(const Duration(milliseconds: 300)));
      h.changed('abcde\n![pic](images/1.png)', now: t0.add(const Duration(milliseconds: 600)));
      h.changed('abcde\n![pic](images/1.png)x', now: t0.add(const Duration(milliseconds: 900)));
      expect(h.undo()!.text, 'abcde\n![pic](images/1.png)');
      final s = h.undo()!;
      expect(s.text, 'abcde');
      expect(s.at, 5);
      expect(h.undo()!.text, 'abc');
      expect(h.undo(), isNull);
      expect(h.redo()!.text, 'abcde');
      expect(h.redo()!.text, 'abcde\n![pic](images/1.png)');
    });

    test('a pause starts a new step; a new change clears redo', () {
      final t0 = DateTime(2026, 12, 9, 12);
      final h = NoteHistory('');
      h.changed('a', now: t0);
      h.changed('ab', now: t0.add(const Duration(seconds: 3)));
      expect(h.undo()!.text, 'a');
      h.changed('ax', now: t0.add(const Duration(seconds: 4)));
      expect(h.canRedo, isFalse);
      expect(h.undo()!.text, 'a');
      expect(h.undo()!.text, '');
    });
  });

  test('a picture goes on its own line under the cursor', () {
    const img = '![p](images/1.png)';
    expect(insertOwnLine('Shortest Job First is a non-preemptive', 30, img).text,
        'Shortest Job First is a non-preemptive\n$img');
    expect(insertOwnLine('| a | b |\n| c | d |\nafter', 3, img).text, '| a | b |\n$img\n| c | d |\nafter');
    expect(insertOwnLine('one\n\nthree', 4, img).text, 'one\n$img\nthree');
    expect(insertOwnLine('one', null, img).text, 'one\n$img');
  });

  testWidgets('Cmd+Z in a note undoes the note, not the last habit tick', (t) async {
    final tmp = Directory.systemTemp.createTempSync('orlin_note_undo');
    addTearDown(() => tmp.deleteSync(recursive: true));
    late AppState s;
    late String id;
    await t.runAsync(() async {
      final data = Directory('${tmp.path}/data')..createSync(recursive: true);
      File('${data.path}/habits.json').writeAsStringSync(jsonEncode([
        {'name': 'Journal', 'entries': {}},
      ]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      final n = await s.createNote();
      n.title = 'Processes';
      n.body = 'First line';
      await s.saveNote(n);
      id = n.id;
      await s.toggleOn(s.habits['Journal']!, s.todayKey);
    });
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => NotesPage(state: s)))));
    s.requestOpenNote(id);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    final body = find.byWidgetPredicate((w) => w is TextField && w.controller?.text == 'First line');
    expect(body, findsOneWidget);
    await t.tap(body);
    await t.pump();
    await t.enterText(body, 'First line, edited');
    await t.pump();

    // Focus leaves the text (as after pasting a picture): the page still undoes the note.
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(NotesPage.undoHook!(false), isTrue);
    await t.pump();
    expect(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == 'First line'), findsOneWidget);
    expect(s.habits['Journal']!.entries[s.todayKey]?.value, 1);

    // Cmd+Shift+Z from inside the text redoes it.
    await t.tap(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == 'First line'));
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump();
    expect(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == 'First line, edited'),
        findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
