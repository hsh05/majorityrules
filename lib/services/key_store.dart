import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the user's own OpenAI API key in the platform keystore (Keychain on
/// iOS, Keystore-backed storage on Android). The key only ever leaves the device
/// in requests to api.openai.com.
class KeyStore {
  static const _storage = FlutterSecureStorage();
  static const _openAiKey = 'openai_api_key';

  Future<String?> readOpenAiKey() async {
    final k = await _storage.read(key: _openAiKey);
    return (k == null || k.trim().isEmpty) ? null : k.trim();
  }

  Future<void> saveOpenAiKey(String key) =>
      _storage.write(key: _openAiKey, value: key.trim());

  Future<void> deleteOpenAiKey() => _storage.delete(key: _openAiKey);

  /// Cheap sanity check so obvious paste mistakes are caught before a request.
  static bool looksLikeOpenAiKey(String key) {
    final k = key.trim();
    return k.startsWith('sk-') && k.length >= 20 && !k.contains(RegExp(r'\s'));
  }

  /// "sk-proj-…a1B2" style hint for showing which key is saved.
  static String mask(String key) =>
      key.length <= 12 ? 'sk-…' : '${key.substring(0, 8)}…${key.substring(key.length - 4)}';
}
