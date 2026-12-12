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
import 'package:orlin/ui/spell.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

// Stands in for NSSpellChecker.
const _dict = {'recieve': ['receive', 'relieve'], 'teh': ['the'], 'seperate': ['separate'], 'systms': ['systems']};
List<List<Object>> _check(String text) => [
      for (final e in _dict.entries)
        for (final m in RegExp('\\b${e.key}\\b').allMatches(text)) [m.start, m.end - m.start, e.value],
    ];

void main() {
  test('code, tags, links and URLs are not spell checked', () {
    const t = 'a `teh` <kw>teh</kw> [[teh]] https://teh.com teh';
    final skip = Spell.skipRanges(t);
    bool skipped(int at) => skip.any((k) => at >= k.$1 && at < k.$2);
    expect(skipped(t.indexOf('teh')), isTrue);
    expect(skipped(t.lastIndexOf('teh')), isFalse);
    expect(skipped(t.indexOf('[[teh')), isTrue);
    expect(skipped(t.indexOf('https')), isTrue);
  });

  testWidgets('misspelled words are underlined and right-click offers guesses', (t) async {
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('orlin/spell'), (c) async {
      if (c.method == 'check') return _check(c.arguments as String);
      return null;
    });
    final tmp = Directory.systemTemp.createTempSync('orlin_spell');
    addTearDown(() => tmp.deleteSync(recursive: true));
    const start = '# Processes\n\nA process can recieve signals from teh kernel.\n\nKeep `teh` code as it is, '
        'and keep each process in a seperate address space.';
    late AppState s;
    late String id;
    await t.runAsync(() async {
      Directory('${tmp.path}/data').createSync(recursive: true);
      File('${tmp.path}/data/habits.json').writeAsStringSync(jsonEncode([]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
      final n = await s.createNote();
      n.title = 'Operating systms';
      n.body = start;
      await s.saveNote(n);
      id = n.id;
    });
    t.view.physicalSize = const Size(1100, 560);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ListenableBuilder(listenable: s, builder: (_, __) => NotesPage(state: s))))));
    s.requestOpenNote(id);
    for (var k = 0; k < 6; k++) { await t.pump(const Duration(milliseconds: 150)); }
    Future<void> shot(String n) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/spell_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    final finder = find.byWidgetPredicate((w) => w is EditableText && w.controller.text.contains('recieve'));
    final ed = t.widget<EditableText>(finder);
    final text = ed.controller.text;
    // Underlined: recieve, teh (prose) and seperate; not the `teh` in code.
    final span = ed.controller.buildTextSpan(context: t.element(finder), withComposing: false);
    final wavy = <String>[];
    span.visitChildren((sp) {
      if (sp is TextSpan && sp.style?.decorationStyle == TextDecorationStyle.wavy) wavy.add(sp.text!);
      return true;
    });
    expect(wavy, ['recieve', 'teh', 'seperate']);
    // The title too.
    final tf = find.byWidgetPredicate((w) => w is EditableText && w.controller.text == 'Operating systms');
    final tspan = t.widget<EditableText>(tf).controller.buildTextSpan(context: t.element(tf), withComposing: false);
    final twavy = <String>[];
    tspan.visitChildren((sp) {
      if (sp is TextSpan && sp.style?.decorationStyle == TextDecorationStyle.wavy) twavy.add(sp.text!);
      return true;
    });
    expect(twavy, ['systms']);
    await shot('1_underlined');

    // Right-click "recieve": the guesses come first; picking one fixes the word.
    final re = t.state<EditableTextState>(finder).renderEditable;
    final at = text.indexOf('recieve') + 3;
    final box = re.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 1)).first;
    await t.tapAt(re.localToGlobal(box.toRect().center), buttons: kSecondaryMouseButton);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('receive'), findsOneWidget);
    expect(find.text('Learn “recieve”'), findsOneWidget);
    await shot('2_menu');
    await t.runAsync(() async {
      await t.tap(find.text('receive'));
      await Future.delayed(const Duration(milliseconds: 900));
    });
    for (var k = 0; k < 6; k++) { await t.pump(const Duration(milliseconds: 150)); }
    final body = s.notes.firstWhere((n) => n.id == id).body;
    expect(body, contains('can receive signals'));
    expect(body, contains('`teh`'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
