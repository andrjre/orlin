import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/flashcards_page.dart';
import 'package:orlin/ui/theme.dart';

// Card study time goes to Study even when the session is ended early, and time
// away from the cards (a long gap between actions) only counts up to 3 minutes.
void main() {
  testWidgets('ending a card session early still saves its minutes', (t) async {
    final tmp = Directory.systemTemp.createTempSync('orlin_card_time');
    addTearDown(() => tmp.deleteSync(recursive: true));
    late AppState s;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      for (var i = 0; i < 5; i++) {
        await s.addFlashcard('Q$i', 'A$i', const [], deck: 'OS');
      }
    });
    var now = DateTime.now();
    studyClock = () => now;
    addTearDown(() => studyClock = DateTime.now);
    t.view.physicalSize = const Size(1300, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => FlashcardsPage(state: s)))));
    await t.pump();
    await t.tap(find.text('Study new'));
    await t.pump(const Duration(milliseconds: 300));
    // Two cards, 2 minutes each, then 20 minutes away, then End session.
    for (var i = 0; i < 2; i++) {
      now = now.add(const Duration(minutes: 1));
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      now = now.add(const Duration(minutes: 1));
      await t.runAsync(() async {
        await t.sendKeyEvent(LogicalKeyboardKey.digit3);
        await Future.delayed(const Duration(milliseconds: 50));
      });
      await t.pump(const Duration(milliseconds: 300));
    }
    now = now.add(const Duration(minutes: 20));
    await t.runAsync(() async {
      await t.tap(find.text('End session'));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await t.pump(const Duration(milliseconds: 300));
    expect(s.studySessions, hasLength(1));
    expect(s.studySessions.single.minutes, 4 + 3); // 4 studying + at most 3 of the 20 away
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
