import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/tasks.dart';

void main() {
  test('cursor settings round-trip, and the old switch carries over', () {
    final c = CursorPrefs(style: CursorStyle.ringDot, size: 2, smoothing: 0, react: false, ripple: false, glow: false);
    final back = Settings.fromJson(Settings(cursor: c).toJson()).cursor;
    expect(back.toJson(), c.toJson());
    expect(Settings.fromJson({'cursorGlow': false}).cursor.style, CursorStyle.system);
    expect(Settings.fromJson({'cursorGlow': true}).cursor.style, CursorStyle.ring);
    expect(Settings.fromJson({}).cursor.smoothing, 2);
    expect(CursorPrefs(smoothing: 0).lag, 0);
  });

  test('typing settings round-trip; unknown values fall back', () {
    final t = TypingPrefs(caret: CaretStyle.block, font: 'sfmono');
    expect(Settings.fromJson(Settings(typing: t).toJson()).typing.toJson(), t.toJson());
    final bad = TypingPrefs.fromJson({'caret': 'wavy', 'font': 'Comic Sans'});
    expect(bad.caret, CaretStyle.line);
    expect(bad.font, 'system');
  });
}
