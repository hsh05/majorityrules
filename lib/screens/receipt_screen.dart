import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models.dart';
import '../services/receipt_api.dart';
import '../util.dart';

enum Stage { pick, loading, review, result }

enum SplitMode { even, items }

class ReceiptScreen extends StatefulWidget {
  const ReceiptScreen({super.key});
  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  final _api = ReceiptApi();
  final _picker = ImagePicker();
  final _tax = TextEditingController();
  final _tip = TextEditingController();

  Stage stage = Stage.pick;
  String status = '';
  Receipt? receipt;
  SplitMode mode = SplitMode.even;
  int evenCount = 2;
  List<String> people = [];
  List<Set<int>> assigned = [];
  List<PersonShare> shares = [];

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pick(ImageSource src) async {
    final x = await _picker.pickImage(source: src, maxWidth: 2000, imageQuality: 85);
    if (x == null) return;
    setState(() {
      stage = Stage.loading;
      status = 'Reading your receipt...';
    });
    try {
      final bytes = await x.readAsBytes();
      final r = await _api.process(bytes, x.name, (s) {
        if (mounted) setState(() => status = s);
      });
      if (!mounted) return;
      people = [FirebaseAuth.instance.currentUser?.displayName ?? 'Me'];
      assigned = List.generate(r.items.length, (_) => <int>{});
      _tax.text = money(r.taxCents);
      _tip.text = money(r.tipCents);
      setState(() {
        receipt = r;
        stage = Stage.review;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => stage = Stage.pick);
      _snack('Could not read that receipt: ${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<void> _addPerson() async {
    final ctl = TextEditingController();
    final n = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add a person'),
        content: TextField(controller: ctl, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Add')),
        ],
      ),
    );
    if (n != null && n.trim().isNotEmpty) setState(() => people.add(n.trim()));
  }

  void _removePerson(int i) {
    setState(() {
      people.removeAt(i);
      assigned = [
        for (final s in assigned)
          {for (final p in s) if (p != i) p > i ? p - 1 : p}
      ];
    });
  }

  Future<void> _calculate() async {
    final r = receipt!;
    if (mode == SplitMode.items && assigned.any((s) => s.isEmpty)) {
      _snack('Assign every item to at least one person.');
      return;
    }
    await guarded(context, () async {
      final res = await _api.split({
        'mode': mode == SplitMode.even ? 'EVEN' : 'ITEMS',
        'evenCount': evenCount,
        'people': mode == SplitMode.even ? [] : people,
        'items': [
          for (var i = 0; i < r.items.length; i++)
            {'priceCents': r.items[i].priceCents, 'assignedTo': assigned[i].toList()}
        ],
        'taxCents': toCents(_tax.text),
        'tipCents': toCents(_tip.text),
      });
      if (!mounted) return;
      setState(() {
        shares = res;
        stage = Stage.result;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Split a receipt')),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: KeyedSubtree(
          key: ValueKey(stage),
          child: switch (stage) {
            Stage.pick => _pickView(),
            Stage.loading => _loadingView(),
            Stage.review => _reviewView(),
            Stage.result => _resultView(),
          },
        ),
      ),
    );
  }

  Widget _pickView() {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.receipt_long_rounded, size: 80, color: t.colorScheme.primary),
          const SizedBox(height: 16),
          Text('Snap the receipt', style: t.textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('Lay it flat with good light so every line is readable.',
            textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => _pick(ImageSource.camera),
            icon: const Icon(Icons.photo_camera_rounded),
            label: const Text('Take photo')),
          const SizedBox(height:  12),
          FilledButton.tonalIcon(
            onPressed: () => _pick(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_rounded),
            label: const Text('Choose from gallery')),
        ]),
      ),
    );
  }

  Widget _loadingView() {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 56, width: 56, child: CircularProgressIndicator(strokeWidth: 5)),
          const SizedBox(height: 24),
          Text(status, style: t.textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          const Text(
            'Free servers nap when nobody is around. Waking one up can take up to a minute, '
            'and we will keep trying for you.',
            textAlign: TextAlign.center,
          ),
        ]),
      ),
    );
  }

  Widget _reviewView() {
    final r = receipt!;
    final t = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(r.merchant, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        SegmentedButton<SplitMode>(
          segments: const [
            ButtonSegment(value: SplitMode.even, label: Text('Split evenly'), icon: Icon(Icons.balance_rounded)),
            ButtonSegment(value: SplitMode.items, label: Text('By item'), icon: Icon(Icons.checklist_rounded))
          ],
          selected: {mode},
          onSelectionChanged: (s) => setState(() => mode = s.first),
        ),
        const SizedBox(height: 16),
        if (mode == SplitMode.even)
          Card(
            elevation: 0,
            child: ListTile(
              title: const Text('Number of people'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  onPressed: evenCount > 1 ? () => setState(() => evenCount--) : null,
                  icon: const Icon(Icons.remove_circle_outline)),
                Text('$evenCount', style: t.textTheme.titleLarge),
                IconButton(
                  onPressed: () => setState(() => evenCount++),
                  icon: const Icon(Icons.add_circle_outline)),
              ]),
            ),
          )
        else
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (var i = 0; i < people.length; i++)
              InputChip(
                label: Text(people[i]),
                onDeleted: people.length > 1 ? () => _removePerson(i) : null),
              ActionChip(avatar: const Icon(Icons.person_add_rounded), label: const Text('Add'), onPressed: _addPerson),
          ]),
        const SizedBox(height: 8),
        for (var i = 0; i < r.items.length; i++)
          Card(
            elevation: 0,
            color: t.colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(r.items[i].name, style: t.textTheme.titleSmall)),
                  Text(money(r.items[i].priceCents), style: t.textTheme.titleSmall),
                ]),
                if (mode == SplitMode.items)
                  Wrap(spacing: 6, children: [
                    for (var p = 0; p < people.length; p++)
                      FilterChip(
                        label: Text(people[p]),
                        selected: assigned[i].contains(p),
                        onSelected: (on) =>
                            setState(() => on ? assigned[i].add(p) : assigned[i].remove(p)),
                      ),
                    ActionChip(
                      label: const Text('Everyone'),
                      onPressed: () => setState(
                        () => assigned[i] = {for (var p = 0; p < people.length; p++) p})),
                  ]),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _tax,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Tax'))),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _tip,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Tip'))),
        ]),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _calculate,
          icon: const Icon(Icons.calculate_rounded),
          label: const Text('Work it out'),
        ),
      ],
    );
  }

  Widget _resultView() {
    final t = Theme.of(context);
    final total = shares.fold<int>(0, (a, s) => a + s.totalCents);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Everyone owes', style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        for (final s in shares)
          Card(
            elevation: 0,
            color: t.colorScheme.primaryContainer,
            child: ListTile(
              title: Text(s.name, style: t.textTheme.titleMedium),
              subtitle: Text(
                'Items ${money(s.subtotalCents)} + tax ${money(s.taxCents)} + tip ${money(s.tipCents)}'),
              trailing: Text(money(s.totalCents),
                style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            ),
          ),
        const SizedBox(height: 8),
        Text('Total ${money(total)}', textAlign: TextAlign.end, style: t.textTheme.titleMedium),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() => stage = Stage.review),
              child: const Text('Adjust'))),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: () => setState(() => stage = Stage.pick),
              child: const Text('New receipt'))),
        ]),
      ],
    );
  }
}