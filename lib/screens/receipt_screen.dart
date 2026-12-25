import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models.dart';
import '../services/key_store.dart';
import '../services/openai_receipt.dart';
import '../services/receipt_api.dart';
import '../services/split.dart';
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
  final _keys = KeyStore();
  final _picker = ImagePicker();
  final _tax = TextEditingController();
  final _tip = TextEditingController();

  String? _apiKey;
  bool _useBasicOcr = false;

  Stage stage = Stage.pick;
  String status = '';
  Receipt? receipt;
  List<ReceiptItem> items = [];
  SplitMode mode = SplitMode.even;
  int evenCount = 2;
  List<String> people = [];
  List<Set<int>> assigned = [];
  List<PersonShare> shares = [];

  @override
  void initState() {
    super.initState();
    _keys.readOpenAiKey().then((k) {
      if (mounted) setState(() => _apiKey = k);
    });
  }

  @override
  void dispose() {
    _tax.dispose();
    _tip.dispose();
    super.dispose();
  }

  void _snack(String m, {SnackBarAction? action}) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m), action: action));

  // ---- OpenAI key -------------------------------------------------------

  /// Lets the user add, replace or remove their own OpenAI key.
  Future<void> _keyDialog() async {
    final ctl = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Your OpenAI API key'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Receipts are read much more accurately with OpenAI. Your key is stored only '
                'on this device and sent only to OpenAI. Usage is billed to your OpenAI '
                'account.\n\nCreate one at platform.openai.com/api-keys.',
              ),
              if (_apiKey != null) ...[
                const SizedBox(height: 12),
                Text('Saved: ${KeyStore.mask(_apiKey!)}',
                    style: Theme.of(ctx).textTheme.labelLarge),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: ctl,
                autofocus: true,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: _apiKey == null ? 'sk-...' : 'Replace with a new key',
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            if (_apiKey != null)
              TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Remove key')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (!KeyStore.looksLikeOpenAiKey(ctl.text)) {
                  setD(() => error = 'That does not look like an OpenAI key (starts with sk-).');
                  return;
                }
                Navigator.pop(ctx, ctl.text.trim());
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (result.isEmpty) {
      await _keys.deleteOpenAiKey();
      if (!mounted) return;
      setState(() => _apiKey = null);
      _snack('OpenAI key removed from this device.');
    } else {
      await _keys.saveOpenAiKey(result);
      if (!mounted) return;
      setState(() => _apiKey = result);
      _snack('OpenAI key saved on this device.');
    }
  }

  /// Without a key, asks once whether to add one or use the free OCR.
  /// Returns false if the user backed out.
  Future<bool> _ensureReadMode() async {
    if (_apiKey != null || _useBasicOcr) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('How should we read it?'),
        content: const Text(
          'Add your own OpenAI API key for accurate results, or use free basic OCR, '
          'which works best on clear, printed receipts.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'basic'), child: const Text('Use basic OCR')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'key'), child: const Text('Add OpenAI key')),
        ],
      ),
    );
    if (choice == 'basic') {
      _useBasicOcr = true;
      return true;
    }
    if (choice == 'key') {
      await _keyDialog();
      return _apiKey != null;
    }
    return false;
  }

  // ---- reading ----------------------------------------------------------

  Future<void> _pick(ImageSource src) async {
    if (!await _ensureReadMode()) return;
    final x = await _picker.pickImage(source: src, maxWidth: 2000, imageQuality: 85);
    if (x == null || !mounted) return;
    setState(() {
      stage = Stage.loading;
      status = 'Reading your receipt...';
    });
    try {
      final bytes = await x.readAsBytes();
      final r = await _api.process(bytes, x.name, (s) {
        if (mounted) setState(() => status = s);
      }, openAiKey: _apiKey);
      if (!mounted) return;
      people = [FirebaseAuth.instance.currentUser?.displayName ?? 'Me'];
      items = [...r.items];
      assigned = List.generate(items.length, (_) => <int>{});
      _tax.text = money(r.taxCents);
      _tip.text = money(r.tipCents);
      setState(() {
        receipt = r;
        stage = Stage.review;
      });
    } on OpenAiKeyException catch (e) {
      if (!mounted) return;
      setState(() => stage = Stage.pick);
      _snack(e.message, action: SnackBarAction(label: 'Update key', onPressed: _keyDialog));
    } catch (e) {
      if (!mounted) return;
      setState(() => stage = Stage.pick);
      _snack(e is TimeoutException
          ? (e.message ?? 'That took too long. Please try again.')
          : e.toString().replaceFirst('Exception: ', ''));
    }
  }

  // ---- editing ----------------------------------------------------------

  /// Edits the item at [index], or adds one when it is null. OCR is never perfect.
  Future<void> _editItem([int? index]) async {
    final existing = index == null ? null : items[index];
    final name = TextEditingController(text: existing?.name ?? '');
    final price = TextEditingController(text: existing == null ? '' : money(existing.priceCents));
    final result = await showDialog<Object>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add item' : 'Edit item'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Price'),
          ),
        ]),
        actions: [
          if (existing != null)
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Delete')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              ReceiptItem(
                  name.text.trim().isEmpty ? 'Item' : name.text.trim(), toCents(price.text)),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // Controllers are not disposed here: the dialog is still animating out and
    // its TextFields still read them. They are freed with the closed dialog.
    if (!mounted || result == null) return;
    setState(() {
      if (result == false && index != null) {
        items.removeAt(index);
        assigned.removeAt(index);
      } else if (result is ReceiptItem) {
        if (index == null) {
          items.add(result);
          assigned.add(<int>{});
        } else {
          items[index] = result;
        }
      }
    });
  }

  Future<void> _addPerson() async {
    final ctl = TextEditingController();
    final n = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add a person'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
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
          {
            for (final p in s)
              if (p != i) p > i ? p - 1 : p
          }
      ];
    });
  }

  void _calculate() {
    if (items.isEmpty) {
      _snack('Add at least one item.');
      return;
    }
    if (mode == SplitMode.items && assigned.any((s) => s.isEmpty)) {
      _snack('Assign every item to at least one person.');
      return;
    }
    // The split is plain math, so it runs on the device: no server needed.
    final cents = [for (final it in items) it.priceCents];
    final tax = toCents(_tax.text), tip = toCents(_tip.text);
    setState(() {
      shares = mode == SplitMode.even
          ? splitEvenly(itemCents: cents, count: evenCount, taxCents: tax, tipCents: tip)
          : splitByItem(
              people: people,
              itemCents: cents,
              assignedTo: assigned,
              taxCents: tax,
              tipCents: tip,
            );
      stage = Stage.result;
    });
  }

  // ---- views ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Split a receipt'), actions: [
        IconButton(
          tooltip: 'OpenAI API key',
          icon: Icon(_apiKey == null ? Icons.key_off_rounded : Icons.key_rounded),
          onPressed: _keyDialog,
        ),
      ]),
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
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
              onPressed: () => _pick(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_rounded),
              label: const Text('Choose from gallery')),
          const SizedBox(height: 24),
          ActionChip(
            avatar:
                Icon(_apiKey == null ? Icons.text_snippet_outlined : Icons.auto_awesome_rounded),
            label: Text(_apiKey == null
                ? 'Basic OCR. Tap to add your OpenAI key'
                : 'Reading with OpenAI (${KeyStore.mask(_apiKey!)})'),
            onPressed: _keyDialog,
          ),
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
          if (_apiKey == null)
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
    final itemsSum = items.fold<int>(0, (a, i) => a + i.priceCents);
    final mismatch = r.subtotalCents > 0 && itemsSum != r.subtotalCents;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(r.merchant, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        SegmentedButton<SplitMode>(
          segments: const [
            ButtonSegment(
                value: SplitMode.even,
                label: Text('Split evenly'),
                icon: Icon(Icons.balance_rounded)),
            ButtonSegment(
                value: SplitMode.items, label: Text('By item'), icon: Icon(Icons.checklist_rounded))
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
            ActionChip(
                avatar: const Icon(Icons.person_add_rounded),
                label: const Text('Add'),
                onPressed: _addPerson),
          ]),
        const SizedBox(height: 8),
        Text('Tap an item to fix it.', style: t.textTheme.bodySmall),
        for (var i = 0; i < items.length; i++)
          Card(
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            color: t.colorScheme.surfaceContainerHighest,
            child: InkWell(
              onTap: () => _editItem(i),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(items[i].name, style: t.textTheme.titleSmall)),
                    Text(money(items[i].priceCents), style: t.textTheme.titleSmall),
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
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
              onPressed: () => _editItem(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add item')),
        ),
        if (mismatch)
          Card(
            elevation: 0,
            color: t.colorScheme.errorContainer,
            child: ListTile(
              leading: Icon(Icons.warning_amber_rounded, color: t.colorScheme.onErrorContainer),
              title: Text(
                  'Items add up to ${money(itemsSum)}, but the receipt subtotal is '
                  '${money(r.subtotalCents)}. A line may have been missed or misread.',
                  style: TextStyle(color: t.colorScheme.onErrorContainer)),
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
        Text('Everyone owes',
            style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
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
