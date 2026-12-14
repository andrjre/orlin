import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/tasks.dart';

void main() {
  test('tab width: 2 by default, 4 when chosen, kept through settings.json', () {
    expect(TypingPrefs().tabSize, 2);
    expect(TypingPrefs.fromJson(const {}).tabSize, 2);
    final four = TypingPrefs().copyWith(tabSize: 4);
    expect(four.toJson()['tab'], 4);
    expect(TypingPrefs.fromJson(four.toJson()).tabSize, 4);
    expect(TypingPrefs().toJson().containsKey('tab'), isFalse);
    expect(TypingPrefs.fromJson(const {'tab': 7}).tabSize, 2);
  });
}
