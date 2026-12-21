import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:majority_rules/services/key_store.dart';
import 'package:majority_rules/services/openai_receipt.dart';
import 'package:majority_rules/util.dart';

void main() {
  group('money / toCents', () {
    test('round-trips and accepts comma decimals', () {
      expect(money(1234), '12.34');
      expect(toCents('12.34'), 1234);
      expect(toCents(' 4,50 '), 450);
      expect(toCents('abc'), 0);
      expect(toCents('0.1'), 10);
    });
  });

  group('parseReceiptJson', () {
    test('converts dollars to cents and fills missing totals', () {
      final r = parseReceiptJson({
        'merchant': 'Cafe',
        'items': [
          {'name': 'Latte', 'price': 4.5},
          {'name': '', 'price': '3.10'},
        ],
        'tax': 0.61,
        'tip': 0,
      });
      expect(r.merchant, 'Cafe');
      expect(r.items.map((i) => i.priceCents), [450, 310]);
      expect(r.items[1].name, 'Item');
      expect(r.subtotalCents, 760);
      expect(r.totalCents, 821);
    });

    test('keeps printed subtotal and total', () {
      final r = parseReceiptJson({'items': [], 'subtotal': 10, 'total': 12.5});
      expect(r.merchant, 'Receipt');
      expect(r.subtotalCents, 1000);
      expect(r.totalCents, 1250);
    });
  });

  group('OpenAiReceiptReader', () {
    test('sends the key only to OpenAI and parses the reply', () async {
      late http.Request sent;
      final client = MockClient((req) async {
        sent = req;
        final content = jsonEncode({
          'merchant': 'Diner',
          'items': [
            {'name': 'Burger', 'price': 12.99}
          ],
          'tax': 1.04,
        });
        return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': content}
                }
              ]
            }),
            200);
      });
      final r = await OpenAiReceiptReader(client)
          .read(Uint8List.fromList([1, 2, 3]), 'r.png', 'sk-test-key-1234567890');
      expect(sent.url.host, 'api.openai.com');
      expect(sent.headers['Authorization'], 'Bearer sk-test-key-1234567890');
      expect(sent.body, contains('data:image/png;base64,AQID'));
      expect(r.items.single.priceCents, 1299);
      expect(r.totalCents, 1299 + 104);
    });

    test('a rejected key raises OpenAiKeyException', () async {
      final client = MockClient((_) async => http.Response('{"error":{"message":"bad"}}', 401));
      expect(
        OpenAiReceiptReader(client).read(Uint8List(1), 'r.jpg', 'sk-wrong-key-123456789'),
        throwsA(isA<OpenAiKeyException>()),
      );
    });
  });

  group('KeyStore helpers', () {
    test('validates and masks keys', () {
      expect(KeyStore.looksLikeOpenAiKey('sk-proj-abcdefghijklmnop'), isTrue);
      expect(KeyStore.looksLikeOpenAiKey('hello'), isFalse);
      expect(KeyStore.looksLikeOpenAiKey('sk-abc def ghi jkl mno'), isFalse);
      expect(KeyStore.mask('sk-proj-abcdefghijklmnop'), 'sk-proj-…mnop');
    });
  });
}
