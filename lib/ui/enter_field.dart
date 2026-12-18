import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'theme.dart';

/// Text field where Enter runs [onEnter] (move on / save), Shift+Enter
/// starts a new line and Cmd+E makes code. Grows with its text up to [maxLines], then scrolls.
class EnterField extends StatelessWidget {
  const EnterField({
    super.key,
    required this.controller,
    required this.onEnter,
    this.decoration,
    this.style,
    this.autofocus = false,
    this.maxLines = 6,
    this.expands = false,
  });
  /// Fill the height it is given (a big box) instead of growing with the text.
  final bool expands;

  final TextEditingController controller;
  final VoidCallback onEnter;
  final InputDecoration? decoration;
  final TextStyle? style;
  final bool autofocus;
  final int maxLines;

  /// Cmd+E: selection on one line -> `inline`, over lines -> ``` block,
  /// nothing selected -> empty block with the cursor inside.
  void _code() {
    final v = controller.value;
    final sel = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    final inner = sel.textInside(v.text);
    if (inner.isNotEmpty && !inner.contains('\n')) {
      controller.value = v.replaced(sel, '`$inner`');
      return;
    }
    final before = sel.start > 0 && v.text[sel.start - 1] != '\n' ? '\n' : '';
    final after = sel.end < v.text.length && v.text[sel.end] != '\n' ? '\n' : '';
    final open = '$before```\n';
    final block = '$open$inner\n```$after';
    final text = v.text.replaceRange(sel.start, sel.end, block);
    final cursor = sel.start + open.length + inner.length;
    controller.value = TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: cursor));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.keyE && HardwareKeyboard.instance.isMetaPressed) {
      if (e is KeyDownEvent) _code();
      return KeyEventResult.handled;
    }
    if (e.logicalKey != LogicalKeyboardKey.enter &&
        e.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    final v = controller.value;
    // Let an input method finish what it is composing.
    if (v.composing.isValid && !v.composing.isCollapsed) return KeyEventResult.ignored;
    if (HardwareKeyboard.instance.isShiftPressed) {
      final sel = v.selection.isValid
          ? v.selection
          : TextSelection.collapsed(offset: v.text.length);
      controller.value = v.replaced(sel, '\n');
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent) onEnter();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: TextField(
          cursorWidth: Typing.caretWidth, cursorRadius: Typing.caretRadius, cursorColor: Typing.caretColor,
          controller: controller,
          autofocus: autofocus,
          style: style,
          decoration: decoration,
          minLines: expands ? null : 1,
          maxLines: expands ? null : maxLines,
          expands: expands,
          textAlignVertical: expands ? TextAlignVertical.top : null,
          keyboardType: TextInputType.multiline,
        ),
      );
}
