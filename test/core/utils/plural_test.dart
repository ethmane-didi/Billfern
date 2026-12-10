import 'package:billfern/core/utils/plural.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('regular nouns add an s except for one', () {
    expect(Plural.noun(1, 'subscription'), 'subscription');
    expect(Plural.noun(0, 'subscription'), 'subscriptions');
    expect(Plural.noun(3, 'subscription'), 'subscriptions');
    expect(Plural.count(1, 'change'), '1 change');
    expect(Plural.count(2, 'change'), '2 changes');
  });

  test('irregular forms are passed explicitly', () {
    expect(Plural.count(1, 'change was', 'changes were'), '1 change was');
    expect(Plural.count(4, 'change was', 'changes were'), '4 changes were');
  });
}
