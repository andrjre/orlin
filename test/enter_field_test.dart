import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/flashcard.dart';
import 'package:orlin/ui/enter_field.dart';

void main() {
  testWidgets('Shift+Enter adds a line, Enter runs onEnter', (t) async {
    final c = TextEditingController();
    var entered = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(
        body: EnterField(controller: c, autofocus: true, onEnter: () => entered++))));
    await t.pump();
    await t.enterText(find.byType(TextField), 'line one');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(c.text, 'line one\n');
    expect(entered, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(entered, 1);
    expect(c.text, 'line one\n');
  });

  testWidgets('Cmd+E makes inline code, a block, or an empty block', (t) async {
    final c = TextEditingController();
    await t.pumpWidget(MaterialApp(home: Scaffold(
        body: EnterField(controller: c, autofocus: true, onEnter: () {}))));
    await t.pump();
    Future<void> cmdE() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyE);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    }
    c.value = const TextEditingValue(text: 'use map here',
        selection: TextSelection(baseOffset: 4, extentOffset: 7));
    await cmdE();
    expect(c.text, 'use `map` here');
    c.value = const TextEditingValue(text: 'Q\na = 1\nb = 2',
        selection: TextSelection(baseOffset: 2, extentOffset: 13));
    await cmdE();
    expect(c.text, 'Q\n```\na = 1\nb = 2\n```');
    c.value = const TextEditingValue(text: 'What does this print?',
        selection: TextSelection.collapsed(offset: 21));
    await cmdE();
    expect(c.text, 'What does this print?\n```\n\n```');
    expect(c.selection.baseOffset, 'What does this print?\n```\n'.length);
  });

  test('splitCodeBlocks', () {
    final p = splitCodeBlocks('What prints?\n```python\nfor i in range(2):\n    print(i)\n```\nexplain');
    expect(p.map((e) => e.code).toList(), [false, true, false]);
    expect(p[1].text, 'for i in range(2):\n    print(i)');
    expect(splitCodeBlocks('plain\ntwo lines').single.text, 'plain\ntwo lines');
  });
}
