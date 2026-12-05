import 'token_storage.dart';

class MemoryTokenStorage implements TokenStorage {
  String? _token;

  @override
  Future<String?> readToken() async {
    return _token;
  }

  @override
  Future<void> saveToken(String token) async {
    if (token.trim().isEmpty) {
      throw ArgumentError('Access token cannot be empty.');
    }

    _token = token;
  }

  @override
  Future<void> clearToken() async {
    _token = null;
  }
}
