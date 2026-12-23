import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../face_check.dart';

/// A problem the user can read, such as a wrong password or no connection.
class ApiException implements Exception {
  const ApiException(this.message, {this.status, this.code});
  final String message;
  final int? status;
  final String? code;

  @override
  String toString() => message;
}

/// A file sent with a multipart form, such as a selfie.
class UploadFile {
  const UploadFile(this.field, this.bytes, this.filename);
  final String field;
  final Uint8List bytes;
  final String filename;
}

/// Keeps the session tokens between app starts. In the app this is the
/// shared secure session (see lib/session.dart), so the Team Lead screens and
/// the employee screens use the same sign-in.
abstract class TokenStore {
  Future<({String? access, String? refresh})> read();
  Future<void> save({required String access, required String refresh});
  Future<void> clear();
}

class MemoryTokenStore implements TokenStore {
  String? access, refresh;

  @override
  Future<({String? access, String? refresh})> read() async =>
      (access: access, refresh: refresh);

  @override
  Future<void> save({required String access, required String refresh}) async {
    this.access = access;
    this.refresh = refresh;
  }

  @override
  Future<void> clear() async => access = refresh = null;
}

/// Talks to the backend. Adds the access token, renews it once when the
/// server says it expired, and turns every failure into an [ApiException].
class Api {
  Api({
    required String baseUrl,
    required this.tokens,
    http.Client? client,
    this.timeout = const Duration(seconds: 25),
  }) : baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _client = client ?? http.Client();

  final String baseUrl;
  final TokenStore tokens;
  final Duration timeout;
  final http.Client _client;

  /// Called when the session ends on the server, so the app can show sign-in.
  VoidCallback? onSignedOut;

  Future<bool>? _refreshing;

  Uri uri(String path, [Map<String, Object?>? query]) {
    final params = <String, String>{
      for (final entry in (query ?? const {}).entries)
        if (entry.value != null) entry.key: '${entry.value}',
    };
    final url = Uri.parse('$baseUrl$path');
    return params.isEmpty ? url : url.replace(queryParameters: params);
  }

  Future<Object?> get(String path, [Map<String, Object?>? query]) =>
      _send(() => http.Request('GET', uri(path, query)));

  Future<Object?> post(String path, [Object? body]) =>
      _send(() => _json('POST', path, body));

  Future<Object?> patch(String path, [Object? body]) =>
      _send(() => _json('PATCH', path, body));

  http.Request _json(String method, String path, Object? body) =>
      http.Request(method, uri(path))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body ?? const {});

  /// Multipart form: [data] goes as JSON text in a field called "data".
  Future<Object?> upload(
    String path, {
    Map<String, Object?>? data,
    Map<String, String> fields = const {},
    List<UploadFile> files = const [],
    bool auth = true,
  }) => _send(() {
    final request = http.MultipartRequest('POST', uri(path))
      ..fields.addAll(fields);
    if (data != null) request.fields['data'] = jsonEncode(data);
    for (final f in files) {
      request.files.add(
        http.MultipartFile.fromBytes(f.field, f.bytes, filename: f.filename),
      );
    }
    return request;
  }, auth: auth);

  Future<Object?> _send(
    http.BaseRequest Function() build, {
    bool auth = true,
    bool retried = false,
  }) async {
    final request = build();
    request.headers['Accept'] = 'application/json';
    if (auth) {
      final access = (await tokens.read()).access;
      if (access != null) request.headers['Authorization'] = 'Bearer $access';
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      throw const ApiException('The server is taking too long. Try again.');
    } on http.ClientException {
      throw const ApiException(
        'Can’t reach the server. Check your connection and try again.',
      );
    }

    final status = response.statusCode;
    Object? body;
    try {
      body = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      body = null;
    }
    if (status >= 200 && status < 300) return body;

    final detail = body is Map && body['detail'] is String
        ? body['detail'] as String
        : null;
    final code = body is Map && body['code'] is String
        ? body['code'] as String
        : null;
    if (status == 401 && auth) {
      if (!retried && await refresh()) {
        return _send(build, auth: auth, retried: true);
      }
      await tokens.clear();
      onSignedOut?.call();
      throw ApiException(
        detail ?? 'Please sign in again.',
        status: status,
        code: code,
      );
    }
    throw ApiException(
      detail ??
          (status >= 500
              ? 'Server error ($status). Try again later.'
              : 'The request failed ($status).'),
      status: status,
      code: code,
    );
  }

  /// Swaps the refresh token for new tokens. Runs once even when several
  /// requests expire together.
  Future<bool> refresh() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    final saved = (await tokens.read()).refresh;
    if (saved == null) return false;
    try {
      final body = await _send(
        () => _json('POST', '/auth/refresh', {'refresh_token': saved}),
        auth: false,
      );
      await saveTokens(body);
      return true;
    } on ApiException {
      return false;
    }
  }

  Future<void> saveTokens(Object? body) async {
    final map = body as Map<String, dynamic>;
    await tokens.save(
      access: map['access_token'] as String,
      refresh: map['refresh_token'] as String,
    );
  }

  // ------------------------------------------------------------ session

  /// The role of a saved session that is still valid ("team_lead",
  /// "executive"), or null when the user has to sign in.
  Future<String?> restoreRole() async {
    final saved = await tokens.read();
    if (saved.refresh == null && saved.access == null) return null;
    try {
      final me = await get('/auth/me');
      if (me is Map) FaceCheck.read(me);
      // "role" is a label such as "Team Lead"; "role_code" is "team_lead".
      return me is Map && me['role_code'] is String
          ? me['role_code'] as String
          : null;
    } on ApiException {
      return null;
    }
  }

  Future<void> logout() async {
    try {
      await post('/auth/logout');
    } on ApiException {
      // The session may already be gone; sign out locally either way.
    }
    await tokens.clear();
  }
}
