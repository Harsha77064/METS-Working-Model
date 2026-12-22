import 'package:fieldforce/team_lead/api.dart';
import 'package:fieldforce/team_lead/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_backend.dart';

void main() {
  test('a saved session reopens with the role from the server', () async {
    final backend = FakeBackend();
    backend.routes['GET /auth/me'] = (_) => {
      'role': 'Team Lead',
      'role_code': 'team_lead',
    };
    expect(await backend.api().restoreRole(), 'team_lead');
    expect(await backend.api(tokens: MemoryTokenStore()).restoreRole(), isNull);
  });

  test('an ended session asks for sign-in at start', () async {
    final backend = FakeBackend();
    backend.failures['GET /auth/me'] = (401, {'detail': 'Session ended.'});
    backend.failures['POST /auth/refresh'] = (401, {'detail': 'Expired.'});
    final tokens = MemoryTokenStore()
      ..access = 'old'
      ..refresh = 'old';
    expect(await backend.api(tokens: tokens).restoreRole(), isNull);
    expect((tokens.access, tokens.refresh), (null, null));
  });

  test(
    'an expired access token is renewed once and the request retried',
    () async {
      final backend = FakeBackend();
      backend.failures['GET /auth/me'] = (401, {'detail': 'Expired'});
      backend.routes['POST /auth/refresh'] = (_) => {
        'access_token': 'new-access',
        'refresh_token': 'new-refresh',
      };
      final tokens = MemoryTokenStore()
        ..access = 'old'
        ..refresh = 'refresh';
      final api = backend.api(tokens: tokens);
      final me = await api.get('/auth/me') as Map<String, dynamic>;
      expect(me['name'], 'Priya Sharma');
      expect(tokens.access, 'new-access');
      expect(backend.calls('POST', '/auth/refresh').single.json, {
        'refresh_token': 'refresh',
      });
    },
  );

  test('a revoked session signs the user out', () async {
    final backend = FakeBackend();
    backend.failures['GET /auth/me'] = (401, {'detail': 'Expired'});
    backend.failures['POST /auth/refresh'] = (
      401,
      {'detail': 'Please log in again.'},
    );
    final tokens = MemoryTokenStore()
      ..access = 'old'
      ..refresh = 'refresh';
    final api = backend.api(tokens: tokens);
    var signedOut = false;
    api.onSignedOut = () => signedOut = true;
    await expectLater(api.get('/auth/me'), throwsA(isA<ApiException>()));
    expect(signedOut, isTrue);
    expect(tokens.refresh, isNull);
  });

  test('money and dates are formatted for India', () {
    expect(rupees(345500), '₹3.46L');
    expect(rupees(1200000), '₹12L');
    expect(rupees(24600), '₹24,600');
    expect(rupees(950), '₹950');
    expect(monthLabel('2026-11'), 'November 2026');
    expect(clock(DateTime(2026, 12, 2, 9, 5)), '9:05 AM');
    expect(clock(DateTime(2026, 12, 2, 0, 30)), '12:30 AM');
  });
}
