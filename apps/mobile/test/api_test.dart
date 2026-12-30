import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fieldforce/data/api_client.dart';
import 'package:fieldforce/data/api_repository.dart';
import 'package:fieldforce/data/repository.dart';
import 'package:fieldforce/data/token_store.dart';
import 'package:fieldforce/models/geo_tag.dart';
import 'package:fieldforce/models/visit.dart';

/// These tests check the server code WITHOUT a server: MockClient answers
/// in its place and records every request the app sends.
void main() {
  late List<http.Request> sent;
  late MemoryTokenStore tokens;

  /// A repository whose "server" answers with [answer].
  ApiRepository repositoryWith(
    Future<http.Response> Function(http.Request request) answer,
  ) {
    sent = [];
    tokens = MemoryTokenStore();
    final client = MockClient((request) {
      sent.add(request);
      return answer(request);
    });
    return ApiRepository(
      ApiClient(
        baseUrl: 'https://api.test/v1/', // the last "/" is removed
        tokens: tokens,
        client: client,
      ),
    );
  }

  http.Response ok(Object? body) => http.Response(jsonEncode(body), 200);

  /// Multipart bodies contain binary photos, so read them byte by byte.
  String bodyOf(http.Request r) => latin1.decode(r.bodyBytes);

  final selfie = Uint8List.fromList([255, 216, 1, 2]);
  const visitJson = {
    'id': 'FV-2292',
    'outlet_name': 'Test Kirana',
    'outlet_type': 'Retailer',
    'status': 'pending',
    'created_at': '2026-12-08T05:35:00Z',
  };

  test('login, face check, then requests carry the token', () async {
    final repo = repositoryWith((r) async {
      switch (r.url.path) {
        case '/v1/auth/login':
          return ok({'login_token': 'step-1'});
        case '/v1/auth/face':
          return ok({'matched': true, 'access_token': 'secret'});
        default:
          return ok([visitJson]);
      }
    });

    await repo.logIn(' BDE-10427 ', 'pass');
    expect(sent[0].method, 'POST');
    expect(sent[0].url.toString(), 'https://api.test/v1/auth/login');
    expect(jsonDecode(sent[0].body), {
      'login': 'BDE-10427',
      'password': 'pass',
    });

    expect(await repo.verifyFace(selfie), isTrue);
    expect(sent[1].headers['content-type'], startsWith('multipart/form-data'));
    expect(bodyOf(sent[1]), contains('name="login_token"'));
    expect(bodyOf(sent[1]), contains('step-1'));
    expect(bodyOf(sent[1]), contains('name="selfie"; filename="selfie.jpg"'));
    expect(tokens.token, 'secret');

    final visits = await repo.getVisits();
    expect(visits.single.id, 'FV-2292');
    expect(sent[2].headers['Authorization'], 'Bearer secret');
  });
  test(
    'a new login without a refresh token clears an old refresh token',
    () async {
      final repo = repositoryWith((r) async {
        switch (r.url.path) {
          case '/v1/auth/login':
            return ok({'login_token': 'step-1'});
          case '/v1/auth/face':
            return ok({'matched': true, 'access_token': 'new-access'});
          default:
            return ok({});
        }
      });

      tokens.refresh = 'old-refresh';

      await repo.logIn('BDE-10427', 'pass');
      expect(await repo.verifyFace(selfie), isTrue);

      expect(tokens.token, 'new-access');
      expect(tokens.refresh, isNull);
    },
  );
  test('a face that does not match gives no token', () async {
    final repo = repositoryWith(
      (r) async => r.url.path.endsWith('login')
          ? ok({'login_token': 'step-1'})
          : ok({'matched': false}),
    );
    await repo.logIn('BDE-10427', 'pass');
    expect(await repo.verifyFace(selfie), isFalse);
    expect(tokens.token, isNull);
  });

  test("the server's error message is shown to the employee", () async {
    final repo = repositoryWith(
      (r) async => http.Response('{"detail": "Wrong password"}', 401),
    );
    tokens.token = 'old';
    await expectLater(
      repo.logIn('BDE-10427', 'bad'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          'Wrong password',
        ),
      ),
    );
    expect(tokens.token, isNull); // 401 = logged out
  });

  test('server errors, no internet and unreadable data', () async {
    var repo = repositoryWith((r) async => http.Response('<html>', 502));
    await expectLater(
      repo.getVisits(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('Server error (502)'),
        ),
      ),
    );

    repo = repositoryWith((r) async => throw http.ClientException('offline'));
    await expectLater(
      repo.getVisits(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('No internet'),
        ),
      ),
    );

    repo = repositoryWith((r) async => ok({'name': 'not an employee'}));
    await expectLater(
      repo.getEmployee(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('could not read'),
        ),
      ),
    );
  });

  test('a new visit is posted with its data and photos', () async {
    final repo = repositoryWith((r) async => ok(visitJson));
    final saved = await repo.saveVisit(
      VisitInput(
        submit: true,
        outletName: 'Test Kirana',
        outletType: 'Retailer',
        purpose: 'Order booking',
        orderValue: 5000,
        photos: [
          VisitPhoto('1', bytes: selfie),
          VisitPhoto('2', bytes: selfie),
        ],
      ),
    );
    expect(saved.id, 'FV-2292');
    final request = sent.single;
    expect(request.method, 'POST');
    expect(request.url.path, '/v1/visits');
    final body = bodyOf(request);
    expect(body, contains('name="data"'));
    expect(body, contains('"outlet_name":"Test Kirana"'));
    expect(body, contains('filename="photo_1.jpg"'));
    expect(body, contains('filename="photo_2.jpg"'));
  });

  test('an edited visit is sent with PUT to its own address', () async {
    final repo = repositoryWith((r) async => ok(visitJson));
    await repo.saveVisit(
      const VisitInput(
        id: 'FV-2291',
        submit: false,
        outletName: 'Test Kirana',
        outletType: 'Retailer',
        purpose: 'Follow-up',
      ),
    );
    expect(sent.single.method, 'PUT');
    expect(sent.single.url.path, '/v1/visits/FV-2291');
  });

  test('attendance: month in the address, today may be empty', () async {
    final repo = repositoryWith((r) async {
      if (r.url.path.endsWith('today')) return http.Response('null', 200);
      if (r.url.path.endsWith('check-in')) {
        return ok({
          'date': '2026-12-08',
          'status': 'late',
          'check_in': '2026-12-08T04:20:00Z',
        });
      }
      if (r.url.path.endsWith('check-out')) {
        return ok({
          'date': '2026-12-08',
          'status': 'late',
          'check_in': '2026-12-08T04:20:00Z',
          'check_out': '2026-12-08T12:30:00Z',
        });
      }

      return ok({'month': '2026-12-01', 'totals': {}, 'days': []});
    });

    expect(await repo.getToday(), isNull);
    await repo.getAttendance(DateTime(2026, 12));
    expect(sent[1].url.queryParameters, {'month': '2026-12'});

    final geo = GeoTag(
      latitude: 17.49,
      longitude: 78.39,
      accuracy: 8,
      time: DateTime.utc(2026, 12, 8, 4, 20),
      place: 'Kukatpally',
      address: 'KPHB Colony',
    );
    final day = await repo.checkIn(selfie: selfie, geo: geo);
    expect(day.checkIn, DateTime.utc(2026, 12, 8, 4, 20).toLocal());
    expect(bodyOf(sent[2]), contains('"accuracy_m":8'));
    expect(bodyOf(sent[2]), contains('name="selfie"'));
    final checkedOut = await repo.checkOut();

    expect(sent[3].method, 'POST');
    expect(sent[3].url.path, '/v1/attendance/check-out');
    expect(checkedOut.checkOut, DateTime.utc(2026, 12, 8, 12, 30).toLocal());
    expect(checkedOut.worked, const Duration(hours: 8, minutes: 10));
  });

  test('log out deletes the token even when the server is down', () async {
    final repo = repositoryWith((r) async => throw http.ClientException('x'));
    tokens.token = 'secret';
    await repo.logOut();
    expect(tokens.token, isNull);
  });
}
