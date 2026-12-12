import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/calories.dart';

void main() {
  test('apostrophes and one-letter typos still find the food', () {
    expect(searchLocal('mcdonalds cheeseburgher').first.name, "McDonald's Cheeseburger");
    expect(searchLocal("mcdonald's cheeseburger").first.name, "McDonald's Cheeseburger");
    expect(foodWordMatch('mascapone', 'mascarpone'), isTrue);
    expect(foodWordMatch('chees', 'cheddar'), isFalse);
    expect(foodWordMatch('egg', 'eggs'), isTrue);
  });
}
