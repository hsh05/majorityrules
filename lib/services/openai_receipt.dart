import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models.dart';

/// Thrown when OpenAI refuses the user's key (wrong, revoked, or no credit), so
/// the UI can ask for a new one instead of silently falling back.
class OpenAiKeyException implements Exception {
  final String message;
  OpenAiKeyException(this.message);
  @override
  String toString() => message;
}

/// Reads a receipt photo with OpenAI vision, called straight from the device
/// with the user's own key.
class OpenAiReceiptReader {
  static const model = String.fromEnvironment('OPENAI_MODEL', defaultValue: 'gpt-4o-mini');
  static final _endpoint = Uri.parse('https://api.openai.com/v1/chat/completions');

  static const _prompt = '''
You read receipt photos. Reply with JSON only, in this shape:
{"merchant": string, "items": [{"name": string, "price": number}],
 "subtotal": number, "tax": number, "tip": number, "total": number}
"price" is the full line total for that item (quantity already applied), as a decimal number.
Discounts that apply to one item reduce that item's price. Do not include subtotal, tax, tip or
total as items. Use 0 for anything not printed.''';

  final http.Client _client;
  OpenAiReceiptReader([http.Client? client]) : _client = client ?? http.Client();

  Future<Receipt> read(Uint8List image, String filename, String apiKey) async {
    final mime = _mimeFor(filename);
    final body = jsonEncode({
      'model': model,
      'response_format': {'type': 'json_object'},
      'messages': [
        {'role': 'system', 'content': _prompt},
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': 'Extract this receipt.'},
            {
              'type': 'image_url',
              'image_url': {'url': 'data:$mime;base64,${base64Encode(image)}'}
            },
          ],
        },
      ],
    });

    final res = await _client
        .post(_endpoint,
            headers: {'Authorization': 'Bearer $apiKey', 'Content-Type': 'application/json'},
            body: body)
        .timeout(const Duration(seconds: 90));

    if (res.statusCode == 401) {
      throw OpenAiKeyException('OpenAI rejected your API key. Check it in Settings.');
    }
    if (res.statusCode == 429) {
      final msg = _errorMessage(res.body);
      if (msg.contains('quota') || msg.contains('billing')) {
        throw OpenAiKeyException('Your OpenAI account is out of credit.');
      }
      throw Exception('OpenAI is rate limiting requests. Try again shortly.');
    }
    if (res.statusCode != 200) {
      throw Exception('OpenAI error ${res.statusCode}: ${_errorMessage(res.body)}');
    }

    final content = (jsonDecode(res.body) as Map<String, dynamic>)['choices'][0]['message']
        ['content'] as String;
    return parseReceiptJson(jsonDecode(content) as Map<String, dynamic>);
  }

  static String _errorMessage(String body) {
    try {
      return ((jsonDecode(body) as Map)['error']?['message'] as String?) ?? body;
    } catch (_) {
      return body;
    }
  }

  static String _mimeFor(String filename) {
    final f = filename.toLowerCase();
    if (f.endsWith('.png')) return 'image/png';
    if (f.endsWith('.webp')) return 'image/webp';
    if (f.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }
}

/// Turns the model's decimal-dollar JSON into an integer-cents [Receipt],
/// filling in subtotal/total when the receipt didn't print them.
Receipt parseReceiptJson(Map<String, dynamic> j) {
  int cents(Object? v) {
    final d = v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return (d * 100).round();
  }

  final items = <ReceiptItem>[
    for (final e in (j['items'] as List? ?? const []))
      if (e is Map)
        ReceiptItem(
          ((e['name'] as String?)?.trim().isNotEmpty ?? false) ? (e['name'] as String).trim() : 'Item',
          cents(e['price']),
        ),
  ];
  final tax = cents(j['tax']);
  final tip = cents(j['tip']);
  var subtotal = cents(j['subtotal']);
  var total = cents(j['total']);
  if (subtotal == 0) subtotal = items.fold(0, (a, i) => a + i.priceCents);
  if (total == 0) total = subtotal + tax + tip;
  final merchant = (j['merchant'] as String?)?.trim();
  return Receipt(
    merchant: (merchant == null || merchant.isEmpty) ? 'Receipt' : merchant,
    items: items,
    subtotalCents: subtotal,
    taxCents: tax,
    tipCents: tip,
    totalCents: total,
  );
}
