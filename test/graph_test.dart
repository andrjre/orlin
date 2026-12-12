// Where keywords link, and the note graph.
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/keyword_graph.dart';
import 'package:orlin/core/notes.dart';

const fr = 'University/Y2S1/Formal Reasoning', os = 'University/Y2S1/Operating Systems';

Note note(String id, String folder, String body, {String? title}) =>
    Note(id: id, title: title ?? id, folder: folder, body: body);
Keyword kw(String word, String noteId, {bool global = false, List<String>? aliases}) =>
    Keyword(id: word, word: word, noteId: noteId, global: global, aliases: aliases);

void main() {
  test('a keyword links in its own subject and below, unless set to link everywhere', () {
    expect(keywordLinksIn(global: false, home: fr, folder: fr), isTrue);
    expect(keywordLinksIn(global: false, home: fr, folder: '$fr/Week 3'), isTrue);
    expect(keywordLinksIn(global: false, home: fr, folder: os), isFalse);
    expect(keywordLinksIn(global: true, home: fr, folder: os), isTrue);
    expect(keywordLinksIn(global: false, home: '', folder: os), isTrue); // made in a note with no folder
  });

  test('graph: keywords join notes only where they link; hand marks and [[links]] always', () {
    final notes = [
      note('lean', fr, 'Tactics: apply and cases.'),
      note('fr2', fr, 'Use cases on an Or, then apply the lemma.'),
      note('os1', os, 'We apply a patch to the kernel. The Kernel runs.'),
      note('os2', os, 'Each process gets a PCB. See [[Processes]].'),
      note('proc', os, 'A process is …', title: 'Processes'),
      note('gp', 'University/Y2S1/Group Project', 'The <kw>cases</kw> we tested; kernel stuff.'),
    ];
    final keywords = [
      kw('apply', 'lean'),
      kw('cases', 'lean'),
      kw('Kernel', 'os1', global: true),
      kw('process', 'proc', aliases: ['PCB']),
    ];
    final edges = {for (final e in buildNoteGraph(notes, keywords)) '${e.a}-${e.b}': e};
    // Same subject: joined by both words.
    expect(edges['fr2-lean']!.keywords, {'apply', 'cases'});
    // "apply" in an OS note doesn't link (Formal Reasoning only).
    expect(edges.keys.any((k) => k.contains('os1') && k.contains('lean')), isFalse);
    // Marked by hand in another subject: counts.
    expect(edges['gp-lean']!.keywords, {'cases'});
    // A keyword set to link everywhere joins across subjects.
    expect(edges['gp-os1']!.keywords, {'kernel'});
    // Its phrase (PCB) and a [[link]] both join os2 to Processes.
    expect(edges['os2-proc']!.keywords, {'process'});
    expect(edges['os2-proc']!.linked, isTrue);
  });

  test('headings and unlinked words leave no edge', () {
    final notes = [note('a', fr, 'cases here'), note('b', fr, '## cases\nnothing'), note('c', fr, 'cases too')];
    final edges = buildNoteGraph(notes, [kw('cases', 'a')], unlinked: {'c|cases'});
    expect(edges, isEmpty);
  });
}
