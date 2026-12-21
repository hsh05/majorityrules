class ReceiptItem {
  final String name;
  final int priceCents;
  ReceiptItem(this.name, this.priceCents);
}

class Receipt {
  final String merchant;
  final List<ReceiptItem> items;
  final int subtotalCents, taxCents, tipCents, totalCents;

  Receipt({
    required this.merchant,
    required this.items,
    required this.subtotalCents,
    required this.taxCents,
    required this.tipCents,
    required this.totalCents,
  });

  factory Receipt.fromJson(Map<String, dynamic> j) => Receipt(
        merchant: (j['merchant'] as String?) ?? 'Receipt',
        items: ((j['items'] as List?) ?? [])
            .map((e) => ReceiptItem(e['name'] as String, (e['priceCents'] as num).toInt()))
            .toList(),
        subtotalCents: (j['subtotalCents'] as num?)?.toInt() ?? 0,
        taxCents: (j['taxCents'] as num?)?.toInt() ?? 0,
        tipCents: (j['tipCents'] as num?)?.toInt() ?? 0,
        totalCents: (j['totalCents'] as num?)?.toInt() ?? 0,
      );
}

class PersonShare {
  final String name;
  final int subtotalCents, taxCents, tipCents, totalCents;
  PersonShare.fromJson(Map<String, dynamic> j)
      : name = j['name'] as String,
        subtotalCents = (j['subtotalCents'] as num).toInt(),
        taxCents = (j['taxCents'] as num).toInt(),
        tipCents = (j['tipCents'] as num).toInt(),
        totalCents = (j['totalCents'] as num).toInt();
}