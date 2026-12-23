import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fieldforce/data/api_client.dart';
import 'package:fieldforce/data/api_repository.dart';
import 'package:fieldforce/data/repository.dart';
import 'package:fieldforce/data/token_store.dart';
import 'package:fieldforce/face_check.dart';
import 'package:fieldforce/models/geo_tag.dart';
import 'package:fieldforce/role_home.dart';
import 'package:fieldforce/screens/login_screen.dart';
import 'package:fieldforce/screens/main_shell.dart';
import 'package:fieldforce/services/session_store.dart';

/// The server can switch the face check off. Then nobody is asked for a
/// selfie, at sign-in or at check-in.
void main() {
  final sent = <String, String>{};

  ApiRepository server({required bool faceCheck}) {
    final client = MockClient((r) async {
      sent[r.url.path] = r.body;
      final body = switch (r.url.path) {
        '/v1/auth/login' => {
          'login_token': 'step-1',
          'role': 'executive',
          'face_check_required': faceCheck,
        },
        '/v1/auth/face' => {
          'matched': true,
          'access_token': 'a1',
          'refresh_token': 'r1',
        },
        '/v1/me' => {
          'employee_id': 'EMP-1',
          'name': 'Asha Rao',
          'role': 'Market Executive',
          'joined': '2026-12-18',
          'shift_start': '09:30',
          'shift_end': '18:30',
          'face_check_required': faceCheck,
        },
        '/v1/attendance/check-in' => {
          'date': '2026-12-18',
          'status': 'present',
          'check_in': '2026-12-18T04:00:00Z',
        },
        _ => null,
      };
      return body == null
          ? http.Response('{"detail":"Not found"}', 404)
          : http.Response(jsonEncode(body), 200);
    });
    return ApiRepository(
      ApiClient(
        baseUrl: 'https://api.test/v1',
        tokens: MemoryTokenStore(),
        client: client,
      ),
    );
  }

  setUp(() {
    final before = Repository.instance;
    sent.clear();
    AppSession.teamLeadApi = null;
    addTearDown(() {
      Repository.instance = before;
      FaceCheck.required = true;
      SessionStore.instance.clear();
    });
  });

  Future<void> signIn(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.enterText(find.byType(TextFormField).at(0), 'EMP-1');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret123');
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
  }

  testWidgets('off: the password alone opens the app', (tester) async {
    Repository.instance = server(faceCheck: false);
    await signIn(tester);
    expect(find.byType(MainShell), findsOneWidget);
    expect(sent['/v1/auth/face'], isNot(contains('name="selfie"')));
  });

  testWidgets('on: the face check still comes after the password', (
    tester,
  ) async {
    Repository.instance = server(faceCheck: true);
    await signIn(tester);
    expect(find.text('Start face scan'), findsOneWidget);
    expect(sent.containsKey('/v1/auth/face'), isFalse);
  });

  test('off: check-in sends the location without a selfie', () async {
    final repo = server(faceCheck: false);
    await repo.logIn('EMP-1', 'secret123');
    expect(FaceCheck.required, isFalse);
    await repo.checkIn(
      selfie: null,
      geo: GeoTag(
        latitude: 17.4,
        longitude: 78.4,
        accuracy: 8,
        time: DateTime.now(),
        place: 'KPHB',
        address: 'KPHB, Hyderabad',
      ),
    );
    final body = sent['/v1/attendance/check-in']!;
    expect(body, contains('"latitude":17.4'));
    expect(body, isNot(contains('name="selfie"')));
  });
}
