import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the session tokens that the server gives after the face check.
///
/// Employees and Team Leads share this one store: the access token signs
/// each request, and the refresh token renews it without a new sign-in.
abstract class TokenStore {
  Future<String?> read();
  Future<String?> readRefresh();

  /// Saves the access token and, when given, the refresh token.
  Future<void> save(String token, {String? refresh});

  /// Forgets both tokens.
  Future<void> delete();
}

/// Stores the tokens encrypted on the phone (Android Keystore), so other
/// apps can't read them.
class SecureTokenStore implements TokenStore {
  static const _key = 'access_token';
  static const _refreshKey = 'refresh_token';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<String?> readRefresh() => _storage.read(key: _refreshKey);

  @override
  Future<void> save(String token, {String? refresh}) async {
    await _storage.write(key: _key, value: token);
    if (refresh != null) await _storage.write(key: _refreshKey, value: refresh);
  }

  @override
  Future<void> delete() async {
    await _storage.delete(key: _key);
    await _storage.delete(key: _refreshKey);
  }
}

/// Keeps the tokens in memory only. Used by tests.
class MemoryTokenStore implements TokenStore {
  String? token;
  String? refresh;

  @override
  Future<String?> read() async => token;

  @override
  Future<String?> readRefresh() async => refresh;

  @override
  Future<void> save(String token, {String? refresh}) async {
    this.token = token;
    if (refresh != null) this.refresh = refresh;
  }

  @override
  Future<void> delete() async => token = refresh = null;
}
