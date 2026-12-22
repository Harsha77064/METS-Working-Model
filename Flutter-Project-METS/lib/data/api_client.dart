import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'repository.dart';
import 'token_store.dart';

/// A file to upload, such as a selfie or a visit photo.
class UploadFile {
  const UploadFile(this.field, this.bytes, this.filename);

  final String field; // the form field name, e.g. "photos"
  final Uint8List bytes;
  final String filename;
}

/// Sends requests to the backend and reads its JSON answers.
///
/// - Adds `Authorization: Bearer <token>` once the employee is logged in.
/// - Turns every problem (no internet, timeout, error answer, unreadable
///   JSON) into an ApiException with a message the employee can understand.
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

  final String baseUrl; // e.g. "https://api.example.com/v1"
  final TokenStore tokens;
  final Duration timeout;
  final http.Client _client;

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$baseUrl$path');
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  Future<Object?> get(String path, {Map<String, String>? query}) =>
      _send(http.Request('GET', _uri(path, query)));

  /// Sends [body] as JSON.
  Future<Object?> post(String path, [Object? body]) =>
      _sendJson('POST', path, body);

  Future<Object?> put(String path, [Object? body]) =>
      _sendJson('PUT', path, body);

  Future<Object?> _sendJson(String method, String path, Object? body) {
    final request = http.Request(method, _uri(path))
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(body ?? const {});
    return _send(request);
  }

  /// Sends files with a form ("multipart/form-data"). The other data goes
  /// as JSON text in a field called "data".
  Future<Object?> upload(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, String> fields = const {},
    List<UploadFile> files = const [],
  }) {
    final request = http.MultipartRequest(method, _uri(path))
      ..fields.addAll(fields);
    if (data != null) request.fields['data'] = jsonEncode(data);
    for (final f in files) {
      request.files.add(
        http.MultipartFile.fromBytes(f.field, f.bytes, filename: f.filename),
      );
    }
    return _send(request);
  }

  Future<Object?> _send(http.BaseRequest request) async {
    final token = await tokens.read();
    request.headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';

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

  /// FastAPI puts its error message in {"detail": "..."}.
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

  /// Reads an answer with [read]. If the JSON isn't what the app expects,
  /// the employee sees a message instead of a crash.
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
