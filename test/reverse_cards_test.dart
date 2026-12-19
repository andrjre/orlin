// Deck settings and reverse cards: twins appear (after learning), the other
// direction waits a day after a review, edits and deletes go through the card,
// turning reverse off keeps progress, subdecks inherit.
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
import 'package:orlin/core/flashcard.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/reverse_cards.dart';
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

final _past = DateTime.now().toUtc().subtract(const Duration(days: 3)).toIso8601String();
final _later = DateTime.now().toUtc().add(const Duration(days: 4)).toIso8601String();
Map<String, dynamic> card(String id, String deck, String front, String back, {bool learned = false, bool due = false}) => {
      'id': id, 'front': front, 'back': back, 'deck': deck, 'created': '2026-12-01T00:00:00.000Z',
      if (learned) ...{'due': due ? _past : _later, 'interval': 4, 'reviews': 3, 'firstSeen': _past},
    };

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('orlin_reverse'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('settings: a subdeck uses its nearest parent\'s', () {
    final all = {'Mind::Language': const DeckSettings(reverse: true)};
    expect(deckSettingsFor('Mind::Language::Polish', all).reverse, isTrue);
    expect(deckSettingsSource('Mind::Language::Polish', all), 'Mind::Language');
    expect(deckSettingsFor('Mind', all).reverse, isFalse);
  });

  test('long answers and code stay one-way', () {
    Flashcard c(String back) => Flashcard(id: 'x', front: 'q', back: back);
    expect(canReverse(c('tak')), isTrue);
    expect(canReverse(c('a' * (reverseMaxAnswer + 1))), isFalse);
    expect(canReverse(c('```\ncode\n```')), isFalse);
  });

  test('reverse after learning: only learned cards get a twin, text swapped', () async {
    final s = await start([
      card('1', 'Language::Polish', 'tak', 'yes', learned: true),
      card('2', 'Language::Polish', 'nie', 'no'), // new: waits
      card('3', 'Mind', 'Why sleep?', 'Memory', learned: true), // other deck: none
    ]);
    await s.setDeckSettings('Language', const DeckSettings(reverse: true));
    final twin = s.ankiCards.singleWhere((c) => c.isReverse);
    expect((twin.id, twin.front, twin.back, twin.deck), ('1~r', 'yes', 'tak', 'Language::Polish'));
    expect(twin.isNew, isTrue);
    expect(s.reverseCountsIn('Language'), (active: 1, waiting: 1, oneWay: 0));

    // Card 2 graduates (Good twice from new) and only then gets its twin.
    final nie = s.ankiCards.firstWhere((c) => c.id == '2');
    await s.reviewCard(nie, 2); // Good: learning step 2, not learned yet
    expect(s.ankiCards.any((c) => c.id == '2~r'), isFalse);
    await s.reviewCard(nie, 2); // Good again: graduated
    expect(isLearned(nie), isTrue);
    expect(s.ankiCards.any((c) => c.id == '2~r'), isTrue);
    s.dispose();
  });

  test('without waiting, every card gets its twin at once', () async {
    final s = await start([card('1', 'Polish', 'tak', 'yes'), card('2', 'Polish', 'nie', 'no')]);
    await s.setDeckSettings('Polish', const DeckSettings(reverse: true, reverseAfterLearned: false));
    expect(s.ankiCards.where((c) => c.isReverse).map((c) => c.id), ['1~r', '2~r']);
    // Twins sit right after their cards.
    expect(s.ankiCards.map((c) => c.id), ['1', '1~r', '2', '2~r']);
    s.dispose();
  });

  test('answering one direction puts the other off until tomorrow', () async {
    final s = await start([card('1', 'Polish', 'tak', 'yes', learned: true, due: true)]);
    await s.setDeckSettings('Polish', const DeckSettings(reverse: true));
    final fwd = s.ankiCards.firstWhere((c) => c.id == '1');
    final rev = s.ankiCards.firstWhere((c) => c.id == '1~r');
    expect(rev.isDue, isTrue); // new twin
    await s.reviewCard(fwd, 2);
    expect(rev.isDue, isFalse);
    expect(rev.buriedUntil, Flashcard.todayUtc());
    s.dispose();
  });

  test('editing a twin edits its card; deleting a twin makes the card one-way', () async {
    final s = await start([card('1', 'Polish', 'tak', 'yes', learned: true)]);
    await s.setDeckSettings('Polish', const DeckSettings(reverse: true));
    final rev = s.ankiCards.firstWhere((c) => c.id == '1~r');
    // In the twin's dialog the question is "yes"; fix the answer.
    await s.updateFlashcard(rev, 'yes', 'tak!', const []);
    final fwd = s.ankiCards.firstWhere((c) => c.id == '1');
    expect((fwd.front, fwd.back), ('tak!', 'yes'));
    expect((rev.front, rev.back), ('yes', 'tak!'));

    await s.deleteFlashcard(rev);
    expect(s.ankiCards.any((c) => c.isReverse), isFalse);
    expect(fwd.tags, contains(noReverseTag));
    s.dispose();
  });

  test('deleting a card deletes its twin', () async {
    final s = await start([card('1', 'Polish', 'tak', 'yes', learned: true)]);
    await s.setDeckSettings('Polish', const DeckSettings(reverse: true));
    await s.deleteFlashcard(s.ankiCards.firstWhere((c) => c.id == '1'));
    expect(s.ankiCards, isEmpty);
    s.dispose();
  });

  test('turning reverse off keeps progress for when it comes back on', () async {
    final s = await start([card('1', 'Polish', 'tak', 'yes', learned: true)]);
    await s.setDeckSettings('Polish', const DeckSettings(reverse: true));
    final rev = s.ankiCards.firstWhere((c) => c.id == '1~r');
    await s.reviewCard(rev, 2);
    final reviews = rev.reviews;
    await s.setDeckSettings('Polish', const DeckSettings(reverse: false));
    expect(s.ankiCards.any((c) => c.isReverse), isFalse);
    expect(s.reverseParked.single.id, '1~r');
    await s.setDeckSettings('Polish', null); // default: off
    await s.setDeckSettings('Polish', const DeckSettings(reverse: true));
    expect(s.ankiCards.firstWhere((c) => c.id == '1~r').reviews, reviews);
    expect(s.reverseParked, isEmpty);

    // Saved: a fresh start sees the same.
    final again = await start(jsonDecode(File('${tmp.path}/data/flashcards.json').readAsStringSync())
        .cast<Map<String, dynamic>>());
    expect(again.ankiCards.map((c) => c.id), ['1', '1~r']);
    again.dispose();
    s.dispose();
  });

  test('a deck\'s settings follow it when renamed or moved', () async {
    final s = await start([card('1', 'Polish', 'tak', 'yes', learned: true), card('2', 'Language', 'x', 'y')]);
    await s.setDeckSettings('Polish', const DeckSettings(reverse: true));
    await s.nestDeck('Polish', 'Language');
    expect(s.settings.deckSettings.keys, ['Language::Polish']);
    expect(s.ankiCards.firstWhere((c) => c.id == '1~r').deck, 'Language::Polish');
    s.dispose();
  });

  testWidgets('deck settings dialog: inherited, then saved as the deck own settings', (t) async {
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
        card('1', 'Mind::Language::Polish', 'tak', 'yes', learned: true, due: true),
        card('2', 'Mind::Language::Polish', 'nie', 'no'),
      ]);
      await s.setDeckSettings('Mind::Language', const DeckSettings(reverse: true));
    });
    t.view.physicalSize = const Size(1300, 820);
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
        File('$shots/reverse_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await t.tap(find.byWidgetPredicate((w) => w is WordText && w.data == 'Polish'), buttons: kSecondaryButton);
    await settle();
    await t.tap(find.text('Settings…'));
    await settle();
    expect(find.text('Polish settings'), findsOneWidget);
    expect(find.textContaining('Uses the settings of Language'), findsOneWidget);
    expect(find.textContaining('1 reverse card'), findsOneWidget);
    await shot('settings');
    // Turn off waiting: saved as Polish's own, and card 2 gets its twin now.
    await t.tap(find.byType(Switch).at(1));
    await settle();
    await t.runAsync(() async {
      await t.tap(find.text('Save'));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await settle();
    expect(s.settings.deckSettings['Mind::Language::Polish']?.reverseAfterLearned, isFalse);
    expect(s.ankiCards.any((c) => c.id == '2~r'), isTrue);

    // Study: a reverse card says so.
    await t.tap(find.textContaining('Study (1 due').first);
    await settle();
    await shot('study');
    await t.runAsync(() async => s.dispose());
    await t.pumpWidget(const SizedBox());
  });
}
