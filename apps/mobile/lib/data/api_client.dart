import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'repository.dart';
import 'token_store.dart';

/// A file to upload, such as a selfie or a visit photo.
class UploadFile {
  const UploadFile(this.field, this.bytes, this.filename);

  final String field;
  final Uint8List bytes;
  final String filename;
}

/// Sends Employee API requests and handles access-token refresh.
class ApiClient {
  ApiClient({
    required String baseUrl,
    required this.tokens,
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _client = client ?? http.Client();

  final String baseUrl;
  final TokenStore tokens;
  final Duration timeout;
  final http.Client _client;

  Future<bool>? _refreshing;

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$baseUrl$path');
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  Future<Object?> get(
    String path, {
    Map<String, String>? query,
    bool auth = true,
  }) =>
      _send(
        () => http.Request('GET', _uri(path, query)),
        auth: auth,
      );

  Future<Object?> post(String path, [Object? body]) =>
      _sendJson('POST', path, body, auth: true);

  Future<Object?> postUnauthenticated(String path, [Object? body]) =>
      _sendJson('POST', path, body, auth: false);

  Future<Object?> put(String path, [Object? body]) =>
      _sendJson('PUT', path, body, auth: true);

  Future<Object?> _sendJson(
    String method,
    String path,
    Object? body, {
    required bool auth,
  }) {
    return _send(
      () => http.Request(method, _uri(path))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body ?? const {}),
      auth: auth,
    );
  }

  /// Rebuilds the multipart request on every attempt so uploads can retry.
  Future<Object?> upload(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, String> fields = const {},
    List<UploadFile> files = const [],
    bool auth = true,
  }) {
    return _send(() {
      final request = http.MultipartRequest(method, _uri(path))
        ..fields.addAll(fields);
      if (data != null) request.fields['data'] = jsonEncode(data);
      for (final file in files) {
        request.files.add(
          http.MultipartFile.fromBytes(
            file.field,
            file.bytes,
            filename: file.filename,
          ),
        );
      }
      return request;
    }, auth: auth);
  }

  Future<Object?> _send(
    http.BaseRequest Function() build, {
    required bool auth,
    bool retried = false,
  }) async {
    final request = build();
    request.headers['Accept'] = 'application/json';

    if (auth) {
      final token = await tokens.read();
      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
      }
    }

    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        'The server is taking too long. Please try again.',
      );
    } on http.ClientException {
      throw const ApiException('No internet connection. Please try again.');
    }

    final status = response.statusCode;
    final Object? body;
    try {
      body = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      if (status >= 200 && status < 300) throw _unreadable(request);
      throw ApiException('Server error ($status). Please try again later.');
    }

    if (status >= 200 && status < 300) return body;

    if (status == 401) {
      if (auth && !retried && await _refresh()) {
        return _send(build, auth: true, retried: true);
      }

      await tokens.delete();
      throw ApiException(_detail(body) ?? 'Please log in again.');
    }

    throw ApiException(
      _detail(body) ??
          (status >= 500
              ? 'Server error ($status). Please try again later.'
              : 'The request failed ($status).'),
    );
  }

  /// Shares one refresh operation between simultaneous unauthorized requests.
  Future<bool> _refresh() {
    return _refreshing ??= _performRefresh().whenComplete(() {
      _refreshing = null;
    });
  }

  Future<bool> _performRefresh() async {
    final refreshToken = await tokens.readRefresh();
    if (refreshToken == null || refreshToken.isEmpty) return false;

    try {
      final request = http.Request('POST', _uri('/auth/refresh'))
        ..headers['Accept'] = 'application/json'
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({'refresh_token': refreshToken});

      final response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      ).timeout(timeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return false;

      final accessToken = decoded['access_token'];
      if (accessToken is! String || accessToken.isEmpty) return false;

      // Some backends rotate refresh tokens; others omit the field.
      // Preserve the current refresh token if no replacement is returned.
      final replacement = decoded['refresh_token'];
      final nextRefresh = replacement is String && replacement.isNotEmpty
          ? replacement
          : refreshToken;

      await tokens.save(accessToken, refresh: nextRefresh);
      return true;
    } on TimeoutException {
      return false;
    } on http.ClientException {
      return false;
    } on FormatException {
      return false;
    }
  }

  String? _detail(Object? body) {
    if (body is Map && body['detail'] is String) return body['detail'];
    return null;
  }

  ApiException _unreadable(http.BaseRequest request) {
    debugPrint('Unreadable answer from ${request.method} ${request.url}');
    return const ApiException(
      'The server sent data the app could not read. Please contact support.',
    );
  }

  T parse<T>(Object? body, T Function(Object? body) read) {
    try {
      return read(body);
    } on FormatException catch (e) {
      debugPrint('Unreadable answer from the server: ${e.message}');
      throw const ApiException(
        'The server sent data the app could not read. Please contact support.',
      );
    }
  }
}
