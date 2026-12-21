import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'openai_receipt.dart';

class ReceiptApi {
  static const baseUrl =
      // flutter run --dart-define=API_URL=https://your-service.onrender.com
      String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:8080');

  Uri _u(String path) => Uri.parse('$baseUrl$path');

  final _openAi = OpenAiReceiptReader();

  /// Reads a receipt. With [openAiKey] the photo goes straight from this device
  /// to OpenAI; without one (or if OpenAI has a transient failure) it uses the
  /// backend's free Tesseract OCR. A rejected key is rethrown, not hidden.
  Future<Receipt> process(Uint8List bytes, String filename, void Function(String) onStatus,
      {String? openAiKey}) async {
    if (openAiKey != null) {
      onStatus('Reading your receipt with OpenAI...');
      try {
        return await _openAi.read(bytes, filename, openAiKey);
      } on OpenAiKeyException {
        rethrow;
      } catch (_) {
        onStatus('OpenAI did not answer, trying basic OCR...');
      }
    }
    return _viaBackend(bytes, filename, onStatus);
  }

  Future<Receipt> _viaBackend(
      Uint8List bytes, String filename, void Function(String) onStatus) async {
    await _waitForServer(onStatus);
    onStatus('Uploading your receipt...');
    final id = await _submit(bytes, filename);
    return _poll(id, onStatus);
  }

  Future<void> _waitForServer(void Function(String) onStatus) async {
    final sw = Stopwatch()..start();
    var attempt = 0;
    while (sw.elapsed < const Duration(minutes: 3)) {
      try {
        final r = await http.get(_u('/health')).timeout(const Duration(seconds: 10));
        if (r.statusCode == 200) return;
      } catch (_) {}
      attempt++;
      onStatus(attempt == 1
          ? 'Waking up the server...'
          : 'Still waking the server (${sw.elapsed.inSeconds}s)...');
      await Future.delayed(Duration(seconds: min(2 + attempt, 6)));
    }
    throw TimeoutException('The server did not wake up in time. Try again in a minute.');
  }

  Future<String> _submit(Uint8List bytes, String filename) async {
    for (var attempt = 1;; attempt++) {
      try {
        final req = http.MultipartRequest('POST', _u('/api/receipts'))
          ..files.add(http.MultipartFile.fromBytes('image', bytes, filename: filename));
        final res = await http.Response.fromStream(
            await req.send().timeout(const Duration(seconds: 60)));
        if (res.statusCode == 200 || res.statusCode == 202) {
          return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as String;
        }
        throw Exception('Could not upload the receipt (${res.statusCode}).');
      } catch (e) {
        if (attempt >= 3) rethrow;
        await Future.delayed(const Duration(seconds: 2));
      }
    }
  }

  Future<Receipt> _poll(String id, void Function(String) onStatus) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < const Duration(minutes: 2)) {
      try {
        final res = await http.get(_u('/api/receipts/$id')).timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          final j = jsonDecode(res.body) as Map<String, dynamic>;
          if (j['status'] == 'DONE') return Receipt.fromJson(j['result']);
          if (j['status'] == 'FAILED') throw Exception(j['error'] ?? 'Could not read receipt');
        } else if (res.statusCode == 404) {
          // Jobs live in memory, so a server restart loses them.
          throw Exception('The server restarted while reading. Please try again.');
        }
      } on TimeoutException {/* retry */}
      onStatus('Crunching the numbers...');
      await Future.delayed(const Duration(seconds: 2));
    }
    throw TimeoutException('Reading the receipt took too long.');
  }

  Future<List<PersonShare>> split(Map<String, dynamic> payload) async {
    final res = await http
        .post(_u('/api/receipts/split'),
            headers: {'Content-Type': 'application/json'}, body: jsonEncode(payload))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw Exception('Split failed: ${res.body}');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return (j['people'] as List).map((p) => PersonShare.fromJson(p)).toList();
  }
}