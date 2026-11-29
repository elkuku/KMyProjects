import 'package:flutter_test/flutter_test.dart';
import 'package:kuku_project_checker/support/plural.dart';

void main() {
  test('countLabel uses the singular only for one', () {
    expect(countLabel(0, 'problem'), '0 problems');
    expect(countLabel(1, 'problem'), '1 problem');
    expect(countLabel(2, 'problem'), '2 problems');
  });

  test('irregular plurals are passed in', () {
    expect(advisoryCount(1), '1 advisory');
    expect(advisoryCount(2), '2 advisories');
    expect(packageCount(1), '1 package');
    expect(packageCount(3), '3 packages');
  });
}
