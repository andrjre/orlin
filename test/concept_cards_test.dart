import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/flashcard.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/flashcards_page.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

// Concept cards: a question saved while reading waits in To write (never
// studied) until its answer is written; fields (tags) and papers are counted.
void main() {
  test('a question to write becomes a card when answered; papers and fields are counted', () async {
    final tmp = Directory.systemTemp.createTempSync('orlin_concepts');
    addTearDown(() => tmp.deleteSync(recursive: true));
    Directory('${tmp.path}/data').createSync(recursive: true);
    final s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
    await s.init();
    await s.saveCardToWrite(front: 'What does a log axis do?', deck: 'Concepts', tags: ['stats'], paper: 'Horizons');
    expect(s.cardsToWrite, hasLength(1));
    expect(s.flashcardDecks, contains('Concepts'));
    expect(s.ankiCards.where((c) => c.isDue), isEmpty); // not studied yet
    expect(s.cardsFromPaper('horizons '), 1);
    final q = s.cardsToWrite.single;
    await s.answerCardToWrite(q.id, front: q.front, back: 'Each gridline multiplies.', example: '200, 500, 1k',
        deck: 'Concepts', tags: ['stats', 'maths'], paper: 'Horizons');
    expect(s.cardsToWrite, isEmpty);
    final c = s.ankiCards.single;
    expect((c.example, c.paper, c.deck), ('200, 500, 1k', 'Horizons', 'Concepts'));
    expect(c.tags, ['stats', 'maths']);
    expect(s.allDecks.where((d) => d == 'Concepts'), hasLength(1));
    expect(c.isDue, isTrue);
    expect(s.cardTags, ['maths', 'stats']);
    expect(s.cardPapers, ['Horizons']);
    // Saved and read back, the new fields stay; an old card without them still loads.
    final j = jsonDecode(File('${tmp.path}/data/flashcards.json').readAsStringSync()) as List;
    expect(j.single['paper'], 'Horizons');
    expect(Flashcard.fromJson({'id': 'x', 'front': 'a', 'back': 'b', 'created': '2026-01-01T00:00:00Z'}).paper, '');
    await s.addFlashcard('q', 'a', ['note:Lecture 1', 'stats'], deck: 'Concepts');
    expect(s.cardTags, ['stats', 'maths']); // note: tags are not fields
    expect(s.cardTagsIn('Polish'), isEmpty);
    s.dispose();
  });

  testWidgets('Cards page: To write lists the question; the dialog answers it', (t) async {
    await t.runAsync(() async {
      final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
      for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
        await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
      }
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    final tmp = Directory.systemTemp.createTempSync('orlin_concepts_ui');
    addTearDown(() => tmp.deleteSync(recursive: true));
    late AppState s;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      await s.addFlashcard('What is IRT for?', 'Scoring a test by item difficulty.', ['stats'], deck: 'Concepts', paper: 'Horizons');
      await s.createDeck('Concepts');
      await s.saveCardToWrite(front: 'What is a 50% time horizon?', deck: 'Concepts', tags: ['ai-safety'], paper: 'Horizons');
    });
    t.view.physicalSize = const Size(1300, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => FlashcardsPage(state: s))))));
    await t.pump();
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/concepts_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    expect(find.text('FIELDS'), findsNothing);
    expect(find.text('To write  1'), findsNothing); // only inside the deck
    await t.tap(find.byWidgetPredicate((w) => w is WordText && w.data == 'Concepts'));
    await settle();
    await shot('deck');
    expect(find.text('stats'), findsNothing); // no field tabs
    await t.tap(find.text('To write  1'));
    await settle();
    expect(find.text('What is a 50% time horizon?'), findsOneWidget);
    await shot('to_write');
    await t.tap(find.text('What is a 50% time horizon?'));
    await settle();
    expect(find.text('Write the answer'), findsOneWidget);
    expect(find.text('FIELD'), findsNothing);
    expect(find.text('Paper'), findsNothing);
    // Tags are one plain box: "ai-safety" shown, a typed one added.
    expect(find.widgetWithText(TextField, 'ai-safety'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'ai-safety'), 'ai-safety, Time Horizons');
    // Question and Answer are the two big boxes, side by side.
    final big = find.byWidgetPredicate((w) => w is TextField && w.expands);
    expect(big, findsNWidgets(2));
    await t.enterText(big.at(1), 'How long a task a model finishes half the time.');
    await t.pump();
    await shot('dialog');
    await t.runAsync(() async {
      await t.tap(find.text('Add'));
      await Future.delayed(const Duration(milliseconds: 300));
    });
    await settle();
    expect(s.cardsToWrite, isEmpty);
    expect(s.ankiCards.map((c) => c.front), contains('What is a 50% time horizon?'));
    final made = s.ankiCards.firstWhere((c) => c.front == 'What is a 50% time horizon?');
    expect(made.tags, ['ai-safety', 'time-horizons']);
    expect(made.paper, 'Horizons'); // no paper box, but the old paper is kept

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
