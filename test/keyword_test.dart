// Keyword words found in plain note text.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/ui/notes_page.dart';

List<String> linked(String text) {
  final spans = <InlineSpan>[];
  KeywordHighlight.add(text, null, const TextStyle(color: Colors.red), spans);
  return [for (final s in spans.cast<TextSpan>()) if (s.style?.color == Colors.red) s.text!];
}

void main() {
  setUp(() {
    KeywordHighlight.update(['process', 'Process control block', 'process table', 'File', 'rw [h]']);
    KeywordHighlight.skip = const {};
  });

  test('the longest keyword wins, with any spacing', () {
    expect(linked('Process control block'), ['Process control block']);
    expect(linked('Process control  block'), ['Process control  block']);
    expect(linked('a process and its table'), ['process']);
  });

  test('plurals link to the keyword', () {
    expect(linked('Process control blocks'), ['Process control blocks']);
    expect(linked('two processes, many Files'), ['processes', 'Files']);
    expect(linked('processor'), isEmpty);
    expect(KeywordHighlight.wordAt('the process control blocks', 10)?.word, 'Process control block');
  });

  test('unlinking a keyword also unlinks its plural', () {
    KeywordHighlight.skip = {'process control block'};
    expect(linked('Process control blocks'), isEmpty);
    expect(KeywordHighlight.wordAt('Process control blocks', 10)?.skipped, isTrue);
    expect(linked('one process'), ['process']);
  });

  test('keywords with symbols still match as written', () {
    expect(linked('use rw [h] here'), ['rw [h]']);
  });

  test('a phrase added to a keyword links to that keyword', () {
    KeywordHighlight.update(['process identifier'], aliases: {'process identification': 'process identifier'});
    expect(linked('the Process Identification number'), ['Process Identification']);
    expect(KeywordHighlight.wordAt('process identification', 3)?.word, 'process identifier');
    KeywordHighlight.skip = {'process identifier'};
    expect(linked('process identification'), isEmpty);
  });

  test('headings never link keywords', () {
    expect(KeywordHighlight.wordAt('## Process control block', 5), isNull);
    expect(KeywordHighlight.wordAt('intro\nProcess control block', 8)?.word, 'Process control block');
    KeywordHighlight.off = true;
    expect(linked('Process control block'), isEmpty);
    KeywordHighlight.off = false;
  });
}
