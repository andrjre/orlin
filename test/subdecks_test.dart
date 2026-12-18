// Nested flashcard decks ("Parent::Child"): tree order, move, rename, delete.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/decks.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/flashcards_page.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

late Directory tmp;

Future<AppState> start(List<Map<String, dynamic>> cards) async {
  final data = Directory('${tmp.path}/data')..createSync(recursive: true);
  File('${data.path}/habits.json').writeAsStringSync('[]');
  File('${data.path}/flashcards.json').writeAsStringSync(jsonEncode(cards));
  final s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
  await s.init();
  return s;
}

Map<String, dynamic> card(String id, String deck) =>
    {'id': id, 'front': 'q$id', 'back': 'a$id', 'created': '2026-12-01T00:00:00.000Z', if (deck.isNotEmpty) 'deck': deck};

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('orlin_subdecks'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('core', () {
    test('tree order adds missing parents and follows the arranged order', () {
      expect(deckTreeOrder(['Bio::Cells', 'Polish', 'Bio::Genes::DNA'], ['Polish', 'Bio', 'Bio::Genes', 'Bio::Cells']),
          ['Polish', 'Bio', 'Bio::Genes', 'Bio::Genes::DNA', 'Bio::Cells']);
      expect(deckTreeOrder(['b', 'A', 'c::x'], []), ['A', 'b', 'c', 'c::x']);
    });

    test('rename and delete move whole branches', () {
      expect(renameInBranch('Bio::Cells::Mito', 'Bio::Cells', 'Cells'), 'Cells::Mito');
      expect(renameInBranch('Biology', 'Bio', 'X'), 'Biology'); // a prefix of the name is not a parent
      expect(afterDelete('A::B', 'A::B'), 'A');
      expect(afterDelete('A::B::C', 'A::B'), 'A::C');
      expect(afterDelete('A::C', 'A'), 'C');
      expect(afterDelete('A', 'A'), '');
      expect(cleanDeckName(' Bio :: ::Cells '), 'Bio::Cells');
    });

    test('a deck cannot move into itself or its subdecks', () {
      final all = ['A', 'A::B', 'A::B::C', 'D'];
      expect(moveTargets('A::B', all), ['', 'D']);
      expect(moveTargets('D', all), ['A', 'A::B', 'A::B::C']);
    });
  });

  test('nesting, renaming and deleting carry cards, questions and folder links', () async {
    final s = await start([card('1', 'Bio'), card('2', 'Cells'), card('3', 'Cells::Mito'), card('4', 'Polish')]);
    await s.saveCardToWrite(front: 'why?', deck: 'Cells::Mito');
    await s.linkFolderDeck('Uni/Cells', 'Cells');
    expect(s.allDecks, ['Bio', 'Cells', 'Cells::Mito', 'Polish']);

    // Drop Cells onto Bio: Cells and its subdeck go inside.
    expect(await s.nestDeck('Cells', 'Bio'), 'Bio::Cells');
    expect(s.allDecks, ['Bio', 'Bio::Cells', 'Bio::Cells::Mito', 'Polish']);
    expect(s.ankiCards.map((c) => c.deck), ['Bio', 'Bio::Cells', 'Bio::Cells::Mito', 'Polish']);
    expect(s.cardsToWrite.single.deck, 'Bio::Cells::Mito');
    expect(s.settings.folderDecks['Uni/Cells'], 'Bio::Cells');
    expect(s.dueInDeck('Bio'), 0); // all new; counted through subdecks below
    expect(s.ankiCards.where((c) => inDeck(c.deck, 'Bio')).length, 3);

    // Not into itself.
    expect(await s.nestDeck('Bio', 'Bio::Cells'), isNull);

    // Rename the parent: the branch follows.
    await s.renameDeck('Bio', 'Biology');
    expect(s.allDecks, ['Biology', 'Biology::Cells', 'Biology::Cells::Mito', 'Polish']);

    // Delete the middle deck: its card goes up to Biology, Mito moves up a level.
    await s.deleteDeck('Biology::Cells');
    expect(s.allDecks, ['Biology', 'Biology::Mito', 'Polish']);
    expect(s.ankiCards.map((c) => c.deck), ['Biology', 'Biology', 'Biology::Mito', 'Polish']);
    expect(s.settings.folderDecks['Uni/Cells'], 'Biology');

    // Saved to disk, not only in memory.
    final again = await start(jsonDecode(File('${tmp.path}/data/flashcards.json').readAsStringSync())
        .cast<Map<String, dynamic>>());
    expect(again.allDecks, ['Biology', 'Biology::Mito', 'Polish']);
    again.dispose();
    s.dispose();
  });

  test('dropping a deck next to a subdeck makes it a sibling there', () async {
    final s = await start([card('1', 'A::x'), card('2', 'A::y'), card('3', 'B')]);
    await s.placeDeck('B', 'A::x', after: true);
    expect(s.allDecks, ['A', 'A::x', 'A::B', 'A::y']);
    expect(s.ankiCards.last.deck, 'A::B');
    await s.moveDeckBy('A::B', -1);
    expect(s.allDecks, ['A', 'A::B', 'A::x', 'A::y']);
    await s.toggleDeckCollapsed('A');
    expect(s.settings.collapsedDecks, {'A'});
    s.dispose();
  });

  testWidgets('Cards sidebar shows subdecks indented and folds them', (t) async {
    await t.runAsync(() async {
      final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
      for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
        await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
      }
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    late AppState s;
    await t.runAsync(() async {
      s = await start([
        card('1', 'Polish'), card('2', 'Polish::Verbs'), card('3', 'Polish::Verbs'), card('4', 'Polish::Nouns'),
        card('5', 'Operating Systems::Memory'), card('6', 'Operating Systems::Scheduling'), card('7', 'Mind'),
      ]);
    });
    t.view.physicalSize = const Size(1300, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => FlashcardsPage(state: s))))));
    await t.pump();
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/subdecks_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    Finder deck(String label) => find.byWidgetPredicate((w) => w is WordText && w.data == label);

    expect(deck('Verbs'), findsOneWidget); // leaf name, not "Polish::Verbs"
    await t.tap(deck('Polish'));
    await settle();
    expect(find.text('qNouns'), findsNothing);
    await shot('tree');

    // Fold Polish: its subdecks hide.
    await t.tap(find.descendant(of: find.ancestor(of: deck('Polish'), matching: find.byType(Row)).first, matching: find.byIcon(Icons.expand_more)));
    await settle();
    expect(deck('Verbs'), findsNothing);
    expect(s.settings.collapsedDecks, {'Polish'});
    await shot('folded');

    // Right-click menu offers the new actions.
    await t.tap(deck('Mind'), buttons: kSecondaryButton);
    await settle();
    expect(find.text('New subdeck…'), findsOneWidget);
    expect(find.text('Move into…'), findsOneWidget);
    await shot('menu');
    await t.tapAt(const Offset(1200, 650));
    await settle();
    await t.runAsync(() async => s.dispose());
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a deck with nothing left today turns green with Study more', (t) async {
    await t.runAsync(() async {
      final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
      for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
        await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
      }
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    final later = DateTime.now().toUtc().add(const Duration(days: 3)).toIso8601String();
    final past = DateTime.now().toUtc().subtract(const Duration(days: 3)).toIso8601String();
    Map<String, dynamic> reviewed(String id, String deck, String due) =>
        {...card(id, deck), 'due': due, 'interval': 3, 'reviews': 2, 'firstSeen': past};
    late AppState s;
    await t.runAsync(() async {
      s = await start([
        reviewed('1', 'Polish::Verbs', later), reviewed('2', 'Polish::Nouns', later), // done
        reviewed('3', 'Mind', past), // a review due
      ]);
    });
    expect(s.deckDoneToday('Polish'), isTrue);
    expect(s.deckDoneToday('Polish::Verbs'), isTrue);
    expect(s.deckDoneToday('Mind'), isFalse);
    expect(s.deckDoneToday(''), isFalse);
    t.view.physicalSize = const Size(1300, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => FlashcardsPage(state: s))))));
    await t.pump();
    expect(find.text('Study (1 due)'), findsOneWidget); // All still has Mind due
    await t.tap(find.byWidgetPredicate((w) => w is WordText && w.data == 'Polish'));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Done · Study more'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsWidgets); // the button and the done decks' ticks
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/subdecks_done.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await t.tap(find.text('Done · Study more'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('qVerbs'), findsNothing); // sanity: no stray text
    await t.runAsync(() async => s.dispose());
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Add & next saves the card and opens an empty one in the same deck', (t) async {
    late AppState s;
    await t.runAsync(() async => s = await start([card('1', 'Polish::Verbs')]));
    t.view.physicalSize = const Size(1300, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Builder(builder: (ctx) =>
        TextButton(onPressed: () => openCardDialog(ctx, s, decks: s.allDecks, deck: 'Polish::Verbs'),
            child: const Text('open'))))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    final big = find.byWidgetPredicate((w) => w is TextField && w.expands);
    await t.enterText(big.at(0), 'być');
    await t.enterText(big.at(1), 'to be');
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.text('Add & next'));
    });
    // The save writes files: give it real time, then let the dialog reopen.
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(s.ankiCards.where((c) => c.front == 'być').single.deck, 'Polish::Verbs');
    expect(find.text('New card'), findsOneWidget); // open again
    expect(find.text('być'), findsNothing);       // and empty
    expect(find.text('Verbs'), findsOneWidget);   // same deck picked
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    await t.runAsync(() async => s.dispose());
  });
}
