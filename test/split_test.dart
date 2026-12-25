import 'package:flutter_test/flutter_test.dart';
import 'package:majority_rules/models.dart';
import 'package:majority_rules/services/split.dart';

int total(List<PersonShare> s) => s.fold(0, (a, p) => a + p.totalCents);

void main() {
  group('allocate', () {
    test('always sums to the total', () {
      final parts = allocate(100, [1, 1, 1]);
      expect(parts.reduce((a, b) => a + b), 100);
      expect(parts, [34, 33, 33]);
    });

    test('handles negative totals like discounts', () {
      expect(allocate(-100, [1, 1, 1]).reduce((a, b) => a + b), -100);
    });

    test('splits evenly when every weight is zero', () {
      expect(allocate(10, [0, 0]), [5, 5]);
    });

    test('splits in proportion to the weights', () {
      expect(allocate(228, [1463, 1387]), [117, 111]);
    });
  });

  group('splitEvenly', () {
    test('includes tax and tip and names people', () {
      final s = splitEvenly(itemCents: [1000, 1001], count: 3, taxCents: 157, tipCents: 300);
      expect(s, hasLength(3));
      expect(s.first.name, 'Person 1');
      expect(total(s), 1000 + 1001 + 157 + 300);
    });

    test('matches the receipt checked by hand on the emulator', () {
      final s = splitEvenly(itemCents: [1250, 425, 900, 300], count: 2, taxCents: 228, tipCents: 500);
      expect([for (final p in s) p.totalCents], [1802, 1801]);
    });

    test('treats a count below one as one person', () {
      expect(splitEvenly(itemCents: [500], count: 0, taxCents: 0, tipCents: 0), hasLength(1));
    });
  });

  group('splitByItem', () {
    test('shares tax by what each person ordered', () {
      final s = splitByItem(
        people: ['Ann', 'Bo'],
        itemCents: [3000, 1000, 999],
        assignedTo: [{0}, {1}, {0, 1}],
        taxCents: 400,
        tipCents: 0,
      );
      expect(s[0].subtotalCents + s[1].subtotalCents, 4999);
      expect(s[0].taxCents, greaterThan(s[1].taxCents));
      expect(total(s), 4999 + 400);
    });

    test('matches the receipt checked by hand on the emulator', () {
      final s = splitByItem(
        people: ['Mester', 'Ana'],
        itemCents: [1250, 425, 900, 300],
        assignedTo: [{0}, {0, 1}, {1}, {1}],
        taxCents: 228,
        tipCents: 500,
      );
      expect([for (final p in s) p.subtotalCents], [1463, 1412]);
      expect([for (final p in s) p.taxCents], [116, 112]);
      expect([for (final p in s) p.tipCents], [254, 246]);
      expect([for (final p in s) p.totalCents], [1833, 1770]);
    });

    test('rejects unassigned items and unknown people', () {
      expect(
        () => splitByItem(
            people: ['A'], itemCents: [100], assignedTo: [<int>{}], taxCents: 0, tipCents: 0),
        throwsArgumentError,
      );
      expect(
        () => splitByItem(
            people: ['A'], itemCents: [100], assignedTo: [{3}], taxCents: 0, tipCents: 0),
        throwsArgumentError,
      );
    });
  });
}
