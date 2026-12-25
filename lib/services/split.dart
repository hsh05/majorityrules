import '../models.dart';

/// Receipt split math, done on the device in whole cents so every share adds up
/// exactly to the bill.

/// Splits [total] cents in proportion to [weights] (largest-remainder method), so
/// the parts always sum to exactly [total]. A negative total, like a discount, is
/// split the same way with the sign flipped. All-zero weights split evenly.
List<int> allocate(int total, List<int> weights) {
  if (total < 0) return [for (final p in allocate(-total, weights)) -p];
  final n = weights.length;
  if (n == 0) return const [];
  var w = weights;
  var sum = w.fold<int>(0, (a, b) => a + b);
  if (sum == 0) {
    w = List.filled(n, 1);
    sum = n;
  }
  final out = List<int>.filled(n, 0);
  final rem = List<int>.filled(n, 0);
  var assigned = 0;
  for (var i = 0; i < n; i++) {
    out[i] = total * w[i] ~/ sum;
    rem[i] = total * w[i] % sum;
    assigned += out[i];
  }
  // Hand the leftover cents to the largest remainders; ties go to the earlier person.
  final order = List<int>.generate(n, (i) => i)
    ..sort((a, b) => rem[b] != rem[a] ? rem[b].compareTo(rem[a]) : a.compareTo(b));
  for (var k = 0; k < total - assigned; k++) {
    out[order[k]]++;
  }
  return out;
}

/// Splits the whole bill evenly between [count] people, named "Person 1", "Person 2"...
List<PersonShare> splitEvenly({
  required List<int> itemCents,
  required int count,
  required int taxCents,
  required int tipCents,
}) {
  final n = count < 1 ? 1 : count;
  final subtotal = itemCents.fold<int>(0, (a, b) => a + b);
  return _shares(
    [for (var i = 1; i <= n; i++) 'Person $i'],
    allocate(subtotal, List.filled(n, 1)),
    taxCents,
    tipCents,
  );
}

/// Each person pays for the items they are assigned (shared items are split
/// between the people on them). Tax and tip are shared in proportion to each
/// person's items. [assignedTo] holds, per item, the indexes into [people].
List<PersonShare> splitByItem({
  required List<String> people,
  required List<int> itemCents,
  required List<Set<int>> assignedTo,
  required int taxCents,
  required int tipCents,
}) {
  if (people.isEmpty) throw ArgumentError('Add at least one person.');
  if (assignedTo.length != itemCents.length) {
    throw ArgumentError('Every item needs its list of people.');
  }
  final sub = List<int>.filled(people.length, 0);
  for (var i = 0; i < itemCents.length; i++) {
    final who = assignedTo[i].toList()..sort();
    if (who.isEmpty) throw ArgumentError('Every item needs at least one person.');
    if (who.any((p) => p < 0 || p >= people.length)) {
      throw ArgumentError('Item ${i + 1} is assigned to someone who is not on the list.');
    }
    final parts = allocate(itemCents[i], List.filled(who.length, 1));
    for (var k = 0; k < who.length; k++) {
      sub[who[k]] += parts[k];
    }
  }
  return _shares(people, sub, taxCents, tipCents);
}

List<PersonShare> _shares(List<String> names, List<int> sub, int taxCents, int tipCents) {
  final tax = allocate(taxCents, sub);
  final tip = allocate(tipCents, sub);
  return [
    for (var i = 0; i < names.length; i++)
      PersonShare(
        name: names[i],
        subtotalCents: sub[i],
        taxCents: tax[i],
        tipCents: tip[i],
        totalCents: sub[i] + tax[i] + tip[i],
      ),
  ];
}
