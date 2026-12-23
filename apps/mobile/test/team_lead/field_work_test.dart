import 'dart:async';

import 'package:fieldforce/face_check.dart';
import 'package:fieldforce/team_lead/field_work_data.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_backend.dart';

class _FakeLocation extends FieldLocation {
  _FakeLocation() {
    updates = StreamController<FieldPosition>.broadcast(
      onListen: () => subscriptions++,
      onCancel: () => cancellations++,
    );
  }

  late final StreamController<FieldPosition> updates;
  int subscriptions = 0;
  int cancellations = 0;

  @override
  Stream<FieldPosition> watch() => updates.stream;
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

Map<String, dynamic> _shift({bool open = true}) => {
  'id': 41,
  'check_in_at': DateTime.now().toUtc().toIso8601String(),
  'check_out_at': open ? null : DateTime.now().toUtc().toIso8601String(),
  'check_in_location': {
    'latitude': 17.42,
    'longitude': 78.45,
    'accuracy_m': 15,
    'time': DateTime.now().toUtc().toIso8601String(),
  },
  'worked_seconds': 0,
};

void main() {
  test(
    'check-in goes to the server, then live GPS is sent until check-out',
    () async {
      final backend = FakeBackend();
      backend.routes['POST /attendance/check-in'] = (_) {
        backend.activeShift = _shift();
        return {'status': 'present'};
      };
      backend.routes['POST /attendance/check-out'] = (_) {
        backend.activeShift = null;
        return {'status': 'present'};
      };
      backend.routes['POST /tracking/location'] = (_) => {
        'accepted': <String>[],
      };
      final location = _FakeLocation();
      final data = FieldWorkData(backend.api(), location: location);
      addTearDown(location.updates.close);
      addTearDown(data.dispose);

      final selfie = Uint8List.fromList([65, 66]);
      final fix = FieldPosition(17.42, 78.45, 15, DateTime.now());

      data.setForeground(true);
      await data.ready;
      expect(data.active, isNull);
      expect(location.subscriptions, 0);
      await expectLater(
        data.recordAttendance(
          checkout: false,
          selfie: Uint8List(0),
          position: fix,
        ),
        throwsA(isA<FieldWorkException>()),
      );
      expect(backend.calls('POST', '/attendance/check-in'), isEmpty);

      await data.recordAttendance(
        checkout: false,
        selfie: selfie,
        position: fix,
      );
      await _settle();
      final checkIn = backend.calls('POST', '/attendance/check-in').single.body;
      expect(checkIn, contains('"latitude":17.42'));
      expect(checkIn, contains('"accuracy_m":15.0'));
      expect(checkIn, contains('name="selfie"'));
      expect(data.active?.id, 41);
      expect(location.subscriptions, 1);

      location.updates.add(FieldPosition(17.43, 78.46, 9, DateTime.now()));
      await _settle();
      expect(data.livePosition?.latitude, 17.43);
      final points = backend.calls('POST', '/tracking/location').single.json;
      expect((points['points'] as List).single['latitude'], 17.43);

      await data.recordAttendance(
        checkout: true,
        selfie: selfie,
        position: fix,
      );
      await _settle();
      expect(
        backend.calls('POST', '/attendance/check-out').single.body,
        contains('"shift_id":41'),
      );
      expect(data.active, isNull);
      expect(location.cancellations, 1);
    },
  );

  test('with the face check off, check-in needs only the location', () async {
    FaceCheck.required = false;
    addTearDown(() => FaceCheck.required = true);
    final backend = FakeBackend();
    backend.routes['POST /attendance/check-in'] = (_) => {'status': 'present'};
    final data = FieldWorkData(backend.api(), location: _FakeLocation());
    addTearDown(data.dispose);
    await data.ready;
    await data.recordAttendance(
      checkout: false,
      selfie: null,
      position: FieldPosition(17.42, 78.45, 15, DateTime.now()),
    );
    final body = backend.calls('POST', '/attendance/check-in').single.body;
    expect(body, contains('"latitude":17.42'));
    expect(body, isNot(contains('name="selfie"')));
  });

  test('a server refusal is shown and the shift stays as it was', () async {
    final backend = FakeBackend();
    backend.failures['POST /attendance/check-in'] = (
      422,
      {'detail': 'GPS accuracy is too low.', 'code': 'LOCATION_INACCURATE'},
    );
    final data = FieldWorkData(backend.api(), location: _FakeLocation());
    addTearDown(data.dispose);
    await data.ready;
    await expectLater(
      data.recordAttendance(
        checkout: false,
        selfie: Uint8List.fromList([65]),
        position: FieldPosition(17.42, 78.45, 500, DateTime.now()),
      ),
      throwsA(
        isA<FieldWorkException>().having(
          (e) => e.message,
          'message',
          'GPS accuracy is too low.',
        ),
      ),
    );
    expect(data.active, isNull);
  });

  test(
    'field visits need a fresh fix and are submitted with the selfie',
    () async {
      final backend = FakeBackend();
      backend.routes['POST /visits'] = (_) {
        backend.myVisits = [
          {
            'id': 'FV-9',
            'outlet_name': 'Green Mart',
            'purpose': 'Follow-up',
            'notes': 'Checked shelves.',
            'created_at': DateTime.now().toUtc().toIso8601String(),
            'status': 'pending',
            'photos': [
              {'url': 'http://test/files/visit-photo/9'},
            ],
          },
        ];
        return backend.myVisits.first;
      };
      final data = FieldWorkData(backend.api(), location: _FakeLocation());
      addTearDown(data.dispose);
      await data.ready;
      final selfie = Uint8List.fromList([65]);

      await expectLater(
        data.recordVisit(
          outlet: 'Green Mart',
          type: 'Follow-up',
          details: 'Checked shelves.',
          selfie: selfie,
          position: FieldPosition(
            17.4,
            78.4,
            8,
            DateTime.now().subtract(const Duration(minutes: 3)),
          ),
        ),
        throwsA(isA<FieldWorkException>()),
      );
      expect(backend.calls('POST', '/visits'), isEmpty);

      await data.recordVisit(
        outlet: ' Green Mart ',
        type: 'Follow-up',
        details: ' Checked shelves. ',
        selfie: selfie,
        position: FieldPosition(17.4, 78.4, 8, DateTime.now()),
      );
      final sent = backend.calls('POST', '/visits').single.body;
      expect(sent, contains('"outlet_name":"Green Mart"'));
      expect(sent, contains('"submit":true'));
      expect(sent, contains('name="photos"'));
      expect(data.visits.single.id, 'FV-9');
      expect(data.visits.single.photoUrl, isNotNull);
    },
  );
}
