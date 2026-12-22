import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fieldforce/data/api_client.dart';
import 'package:fieldforce/data/api_repository.dart';
import 'package:fieldforce/data/repository.dart';
import 'package:fieldforce/data/token_store.dart';
import 'package:fieldforce/role_home.dart';
import 'package:fieldforce/screens/main_shell.dart';
import 'package:fieldforce/team_lead/shell.dart';

/// One app for every role: the server's answer at sign-in decides whether
/// the Team Lead or the employee interface opens.
void main() {
  late MemoryTokenStore tokens;

  ApiRepository serverSaying(String role) {
    tokens = MemoryTokenStore();
    final client = MockClient((r) async {
      final body = switch (r.url.path) {
        '/v1/auth/login' => {'login_token': 'step-1', 'role': role},
        '/v1/auth/face' => {
          'matched': true,
          'access_token': 'a1',
          'refresh_token': 'r1',
        },
        _ => null,
      };
      return body == null
          ? http.Response('{"detail":"Not found"}', 404)
          : http.Response(jsonEncode(body), 200);
    });
    return ApiRepository(
      ApiClient(baseUrl: 'https://api.test/v1', tokens: tokens, client: client),
    );
  }

  final selfie = Uint8List.fromList([255, 216, 1, 2]);

  test('a Team Lead signs in as a Team Lead, with a lasting session', () async {
    final repo = serverSaying('team_lead');
    await repo.logIn('TL-2041', 'secret');
    expect(await repo.verifyFace(selfie), isTrue);
    expect(repo.signedInRole, 'team_lead');
    expect((tokens.token, tokens.refresh), ('a1', 'r1'));
  });

  test('an employee signs in as an employee', () async {
    final repo = serverSaying('executive');
    await repo.logIn('BDE-10427', 'secret');
    expect(await repo.verifyFace(selfie), isTrue);
    expect(repo.signedInRole, 'executive');
  });

  test('an admin is sent to the admin dashboard', () async {
    final repo = serverSaying('admin');
    await expectLater(
      repo.logIn('admin@mets.local', 'secret'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('admin dashboard'),
        ),
      ),
    );
  });

  test('each role opens its own interface', () {
    AppSession.connect(MemoryTokenStore());
    expect(AppSession.homeFor('team_lead'), isA<TeamLeadShell>());
    expect(AppSession.homeFor('executive'), isA<MainShell>());
  });

  test('both interfaces share one sign-in', () async {
    final shared = MemoryTokenStore()..token = 'a1';
    final store = SharedTokenStore(shared);
    await store.save(access: 'a2', refresh: 'r2');
    expect((shared.token, shared.refresh), ('a2', 'r2'));
    await store.clear();
    expect(await store.read(), (access: null, refresh: null));
  });
}
