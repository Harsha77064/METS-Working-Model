import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fieldforce/data/api_client.dart';
import 'package:fieldforce/data/repository.dart';
import 'package:fieldforce/data/token_store.dart';

void main() {
  late MemoryTokenStore tokens;
  late List<http.Request> sent;

  ApiClient makeClient(
    Future<http.Response> Function(http.Request) answer,
  ) {
    sent = [];
    tokens = MemoryTokenStore();

    return ApiClient(
      baseUrl: 'https://api.test/v1',
      tokens: tokens,
      client: MockClient((request) {
        sent.add(request);
        return answer(request);
      }),
    );
  }

  http.Response jsonResponse(int status, Object body) {
    return http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );
  }

  test('refreshes access token and retries original request', () async {
    var protectedCalls = 0;

    final client = makeClient((request) async {
      if (request.url.path == '/v1/auth/refresh') {
        expect(jsonDecode(request.body), {
          'refresh_token': 'old-refresh',
        });
        return jsonResponse(200, {
          'access_token': 'new-access',
          'refresh_token': 'new-refresh',
        });
      }

      protectedCalls++;
      if (protectedCalls == 1) {
        return jsonResponse(401, {'detail': 'Expired'});
      }

      return jsonResponse(200, {'ok': true});
    });

    tokens.token = 'old-access';
    tokens.refresh = 'old-refresh';

    final result = await client.get('/protected');

    expect(result, {'ok': true});
    expect(sent.length, 3);
    expect(sent[0].headers['Authorization'], 'Bearer old-access');
    expect(sent[1].url.path, '/v1/auth/refresh');
    expect(sent[2].headers['Authorization'], 'Bearer new-access');
    expect(tokens.token, 'new-access');
    expect(tokens.refresh, 'new-refresh');
  });

  test('failed refresh clears both tokens', () async {
    final client = makeClient((request) async {
      if (request.url.path == '/v1/auth/refresh') {
        return jsonResponse(401, {'detail': 'Refresh expired'});
      }
      return jsonResponse(401, {'detail': 'Access expired'});
    });

    tokens.token = 'old-access';
    tokens.refresh = 'old-refresh';

    await expectLater(
      client.get('/protected'),
      throwsA(isA<ApiException>()),
    );

    expect(sent.length, 2);
    expect(tokens.token, isNull);
    expect(tokens.refresh, isNull);
  });

  test('missing refresh token does not call refresh endpoint', () async {
    final client = makeClient((request) async {
      return jsonResponse(401, {'detail': 'Unauthorized'});
    });

    tokens.token = 'old-access';

    await expectLater(
      client.get('/protected'),
      throwsA(isA<ApiException>()),
    );

    expect(sent.length, 1);
    expect(tokens.token, isNull);
    expect(tokens.refresh, isNull);
  });

  test('second 401 does not trigger another refresh', () async {
    var refreshCalls = 0;
    var protectedCalls = 0;

    final client = makeClient((request) async {
      if (request.url.path == '/v1/auth/refresh') {
        refreshCalls++;
        return jsonResponse(200, {
          'access_token': 'new-access',
          'refresh_token': 'new-refresh',
        });
      }

      protectedCalls++;
      return jsonResponse(401, {'detail': 'Still unauthorized'});
    });

    tokens.token = 'old-access';
    tokens.refresh = 'old-refresh';

    await expectLater(
      client.get('/protected'),
      throwsA(isA<ApiException>()),
    );

    expect(refreshCalls, 1);
    expect(protectedCalls, 2);
    expect(sent.length, 3);
    expect(tokens.token, isNull);
    expect(tokens.refresh, isNull);
  });
}
