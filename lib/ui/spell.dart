import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// A word the Mac's spell checker doesn't know, with its suggestions.
class Misspelling {
  const Misspelling(this.start, this.end, this.guesses);
  final int start, end;
  final List<String> guesses;

  Misspelling shift(int by) => Misspelling(start + by, end + by, guesses);
}

/// Spell check through NSSpellChecker (SpellBridge in MainFlutterWindow.swift).
class Spell {
  static const _ch = MethodChannel('orlin/spell');

  /// Settings > Text > Spell check.
  static bool get enabled => Typing.prefs.value.spell;
  static bool _missing = false; // no Mac side (tests)

  /// Misspelled words in [text], leaving out code, tags, links and URLs.
  static Future<List<Misspelling>> check(String text) async {
    if (!enabled || _missing || text.trim().isEmpty) return const [];
    List<Object?>? raw;
    try {
      raw = await _ch.invokeListMethod<Object?>('check', text);
    } on MissingPluginException {
      _missing = true;
      return const [];
    } catch (_) {
      return const [];
    }
    final skip = skipRanges(text);
    final out = <Misspelling>[];
    for (final r in raw ?? const []) {
      final l = r as List<Object?>;
      final s = l[0] as int, e = s + (l[1] as int);
      if (e > text.length) continue;
      if (skip.any((k) => s < k.$2 && e > k.$1)) continue;
      out.add(Misspelling(s, e, [for (final g in l[2] as List<Object?>) g as String]));
    }
    return out;
  }

  /// Red wavy underline for a misspelled word.
  static const style = TextStyle(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: Color(0xFFE5484D),
      decorationThickness: 1.4);

  /// Right-click items for the misspelled word under the selection (right-click
  /// selects the word): its guesses, then Learn and Ignore. Empty when the word is fine.
  static List<ContextMenuButtonItem> menuItems(SpellMarks c, EditableTextState es, {VoidCallback? onLearned}) {
    final sel = es.textEditingValue.selection;
    final text = es.textEditingValue.text;
    final miss = sel.isValid && enabled ? c.misspellingAt(sel.start) : null;
    if (miss == null || miss.end > text.length) return const [];
    final word = text.substring(miss.start, miss.end);
    return [
      for (final g in miss.guesses)
        ContextMenuButtonItem(
          label: g,
          onPressed: () {
            ContextMenuController.removeAny();
            es.userUpdateTextEditingValue(
              TextEditingValue(
                text: text.replaceRange(miss.start, miss.end, g),
                selection: TextSelection.collapsed(offset: miss.start + g.length),
              ),
              SelectionChangedCause.toolbar,
            );
          },
        ),
      if (miss.guesses.isEmpty) const ContextMenuButtonItem(label: 'No guesses', onPressed: null),
      ContextMenuButtonItem(
        label: 'Learn “$word”',
        onPressed: () async {
          ContextMenuController.removeAny();
          await learn(word);
          (onLearned ?? c.respell)();
        },
      ),
      ContextMenuButtonItem(
        label: 'Ignore',
        onPressed: () async {
          ContextMenuController.removeAny();
          await ignore(word);
          (onLearned ?? c.respell)();
        },
      ),
    ];
  }

  static Future<void> learn(String word) async {
    try { await _ch.invokeMethod('learn', word); } catch (_) {}
  }

  static Future<void> ignore(String word) async {
    try { await _ch.invokeMethod('ignore', word); } catch (_) {}
  }

  static final _skipRes = [
    RegExp(r'^```[^\n]*\n[\s\S]*?(^```|\Z)', multiLine: true), // code blocks
    RegExp(r'`[^`\n]*`'),                                   // inline code
    RegExp(r'<[^<>\n]+>'),                                  // tags (<u>, <kw>, <center> ...)
    RegExp(r'\[\[[^\]\n]*\]\]'),                            // [[note links]]
    RegExp(r'!?\[[^\]\n]*\]\([^)\n]*\)'),                   // pictures and links
    RegExp(r'(https?://|www\.)\S+'),                        // URLs
    RegExp(r'\S+@\S+\.\S+'),                                // e-mail addresses
  ];

  /// Parts of a note that are not prose.
  static List<(int, int)> skipRanges(String text) => [
        for (final re in _skipRes)
          for (final m in re.allMatches(text)) (m.start, m.end),
      ];
}

/// Spell check state for a text controller: checks the text a moment after it
/// stops changing and keeps the marks in place while typing. The controller
/// calls [spellSoon] when its text changes and draws [spellMarks].
mixin SpellMarks on TextEditingController {
  /// Misspelled words, for the text in [_spellText]. While typing they are moved
  /// along with the text (see [misspelledNow]) until the next check comes back.
  List<Misspelling> misspelled = const [];
  String _spellText = '';
  Timer? _spellTimer;
  bool _gone = false;

  /// Checks the text a moment after it stops changing.
  void spellSoon([Duration wait = const Duration(milliseconds: 450)]) {
    if (_gone || !Spell.enabled || text == _spellText) return;
    _spellTimer?.cancel();
    _spellTimer = Timer(wait, () async {
      final t = text;
      final r = await Spell.check(t);
      if (_gone || text != t) return;
      misspelled = r;
      _spellText = t;
      notifyListeners();
    });
  }

  /// Checks again now (after Learn / Ignore).
  void respell() { _spellText = '\u0000'; spellSoon(Duration.zero); }

  /// [misspelled] mapped onto the current text: words before or after the edit
  /// since the last check keep their place, words touching it are dropped.
  List<Misspelling> get misspelledNow {
    if (misspelled.isEmpty) return const [];
    final a = _spellText, b = text;
    if (a == b) return misspelled;
    var p = 0;
    final n = a.length < b.length ? a.length : b.length;
    while (p < n && a.codeUnitAt(p) == b.codeUnitAt(p)) { p++; }
    var q = 0;
    while (q < n - p && a.codeUnitAt(a.length - 1 - q) == b.codeUnitAt(b.length - 1 - q)) { q++; }
    final oldEnd = a.length - q, delta = b.length - a.length;
    return [
      for (final m in misspelled)
        if (m.end < p) m
        else if (m.start > oldEnd) m.shift(delta),
    ];
  }

  /// The misspelled word at [offset], if any.
  Misspelling? misspellingAt(int offset) {
    for (final m in misspelledNow) {
      if (offset >= m.start && offset <= m.end) return m;
    }
    return null;
  }

  /// What to underline now: not the word being typed (it's marked once the
  /// cursor leaves it). Also starts a check if spell check was just turned on.
  List<Misspelling> spellMarks() {
    if (!Spell.enabled) return const [];
    if (text != _spellText && !(_spellTimer?.isActive ?? false)) spellSoon();
    final sel = selection;
    final at = sel.isValid && sel.isCollapsed ? sel.baseOffset : -1;
    return [for (final m in misspelledNow) if (at != m.end) m];
  }

  @override
  void dispose() {
    _gone = true;
    _spellTimer?.cancel();
    super.dispose();
  }
}

/// A plain text field's controller with spell check (note titles).
class SpellController extends TextEditingController with SpellMarks {
  SpellController() { addListener(spellSoon); }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final marks = spellMarks();
    if (marks.isEmpty) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    final out = <InlineSpan>[];
    var pos = 0;
    for (final m in marks) {
      if (m.start < pos || m.end > text.length) continue;
      if (m.start > pos) out.add(TextSpan(text: text.substring(pos, m.start)));
      out.add(TextSpan(text: text.substring(m.start, m.end), style: Spell.style));
      pos = m.end;
    }
    if (pos < text.length) out.add(TextSpan(text: text.substring(pos)));
    return TextSpan(style: style, children: out);
  }
}
