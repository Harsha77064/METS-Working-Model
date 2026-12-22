import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:fieldforce/data/json.dart';
import 'package:fieldforce/data/sample_repository.dart';
import 'package:fieldforce/models/attendance.dart';
import 'package:fieldforce/models/employee.dart';
import 'package:fieldforce/models/geo_tag.dart';
import 'package:fieldforce/models/payslip.dart';
import 'package:fieldforce/models/target.dart';
import 'package:fieldforce/models/visit.dart';
import 'package:fieldforce/utils/formatters.dart';

/// JSON text -> the Map that the app reads, like an answer from the server.
JsonMap json(String text) => asObject(jsonDecode(text));

const visitJson = '''{
  "id": "FV-2291",
  "outlet_name": "Sri Sai Traders",
  "area": "Kukatpally",
  "outlet_type": "Retailer",
  "status": "correction",
  "created_at": "2026-12-03T05:35:00Z",
  "location": "KPHB Colony, Kukatpally",
  "geo": {"latitude": 17.4933, "longitude": 78.3996, "accuracy_m": 8,
          "time": "2026-12-03T05:35:00Z"},
  "purpose": "Order booking",
  "contact_person": "Mr. Srinivas",
  "notes": "Will reorder next week.",
  "team_lead_comment": "Please add a shop-front photo.",
  "photos": ["https://files.example.com/1.jpg",
             {"url": "https://files.example.com/2.jpg", "label": "Counter"}],
  "order_value": 12500.0,
  "history": [
    {"title": "Correction requested", "by": "Priya Sharma",
     "time": "2026-12-03T07:00:00Z", "status": "correction", "note": null}
  ]
}''';

void main() {
  group('Reading server JSON', () {
    test('a full visit', () {
      final visit = Visit.fromJson(json(visitJson));
      expect(visit.id, 'FV-2291');
      expect(visit.status, VisitStatus.correction);
      expect(visit.createdAt, DateTime.utc(2026, 12, 3, 5, 35).toLocal());
      expect(visit.orderValue, 12500); // 12500.0 is accepted
      expect(visit.photos.map((p) => p.url), [
        'https://files.example.com/1.jpg',
        'https://files.example.com/2.jpg',
      ]);
      expect(visit.photos[1].label, 'Counter');
      expect(visit.geo!.accuracy, 8);
      expect(visit.geo!.place, '17.4933° N, 78.3996° E'); // no place name
      expect(visit.history.single.status, VisitStatus.correction);
      expect(visit.needsAttention, isTrue);
    });

    test('optional fields may be missing', () {
      final visit = Visit.fromJson(
        json('''{"id": "FV-1", "outlet_name": "A", "outlet_type": "Retailer",
                 "status": "PENDING", "created_at": "2026-12-03T05:35:00Z"}'''),
      );
      expect(visit.status, VisitStatus.pending); // capitals are fine
      expect(visit.area, '');
      expect(visit.photos, isEmpty);
      expect(visit.history, isEmpty);
      expect(visit.orderValue, isNull);
      expect(visit.teamLeadComment, isNull);
    });

    test('a bad item is skipped, the rest of the list is kept', () {
      final good = jsonDecode(visitJson) as Map<String, dynamic>;
      final unknownStatus = {...good, 'id': 'FV-2', 'status': 'on_hold'};
      final missingName = {...good, 'id': 'FV-3'}..remove('outlet_name');
      final visits = readList([
        good,
        unknownStatus,
        missingName,
        'not an object',
      ], Visit.fromJson);
      expect(visits.map((v) => v.id), ['FV-2291']);
    });

    test('a wrong field explains what is wrong', () {
      expect(
        () => json('{"order_value": "12500"}').number('order_value'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('"order_value" should be a number'),
          ),
        ),
      );
      expect(() => asObject([1, 2]), throwsFormatException);
    });

    test('employee, with dates and shift times', () {
      final employee = Employee.fromJson(
        json('''{"employee_id": "BDE-10427", "name": "Ravi Kumar",
                 "role": "Market Executive", "mobile": "+91 98XXX XX210",
                 "joined": "2025-03-12", "team_lead": "Priya Sharma",
                 "territory": "Hyderabad West",
                 "shift_start": "09:30", "shift_end": "18:30"}'''),
      );
      expect(employee.joined, DateTime(2025, 3, 12));
      expect(formatMinutes(employee.shiftStart), '9:30 AM');
      expect(formatMinutes(employee.shiftEnd), '6:30 PM');
      expect(employee.initials, 'RK');
      expect(
        () => json('{"shift_start": "9.30"}').timeOfDay('shift_start'),
        throwsFormatException,
      );
    });

    test('attendance month with totals', () {
      final month = AttendanceMonth.fromJson(
        json('''{"month": "2026-11-01",
                 "totals": {"present": 22, "late": 2, "leave": 1},
                 "days": [{"date": "2026-11-30", "status": "present",
                           "check_in": "2026-11-30T03:52:00Z",
                           "check_out": "2026-11-30T13:11:00Z"},
                          {"date": "2026-11-29", "status": "holiday"}]}'''),
      );
      expect(month.totals[AttendanceStatus.present], 22);
      expect(month.totals[AttendanceStatus.absent], 0); // missing = 0
      expect(month.days, hasLength(1)); // "holiday" is unknown: skipped
      expect(month.days.single.worked, const Duration(hours: 9, minutes: 19));
    });

    test('targets, home summary and payslip', () {
      final report = TargetReport.fromJson(
        json('''{"month": "2026-12-01",
                 "sales": {"label": "Sales value", "achieved": 310000,
                           "goal": 500000, "is_money": true},
                 "targets": [{"label": "Attendance", "achieved": 22,
                              "goal": 24, "unit": "days"}],
                 "visits_per_week": [{"week": "W48", "visits": 26},
                                     {"week": "W49", "visits": 18}]}'''),
      );
      expect(report.sales.progress, 0.62);
      expect(report.targets.single.unit, 'days');
      expect(report.visitsPerWeek, {'W48': 26, 'W49': 18});

      final summary = HomeSummary.fromJson(
        json('''{"visits_done_today": 3, "visits_planned_today": 6,
                 "sales": {"label": "Sales value", "achieved": 1,
                           "goal": 2}}'''),
      );
      expect(summary.visitsPlannedToday, 6);

      final slip = Payslip.fromJson(
        json('''{"month": "2026-11-01", "credited_on": "2026-12-01",
                 "account_ending": "4417",
                 "earnings": {"Basic + HRA": 22000, "Target incentive": 4000},
                 "deductions": {"PF": 1800},
                 "paid_days": 25, "working_days": 26}'''),
      );
      expect(slip.netPay, 24200);
      expect(slip.earnings.keys, ['Basic + HRA', 'Target incentive']);
    });
  });

  group('Data the app sends', () {
    final geo = GeoTag(
      latitude: 17.4933,
      longitude: 78.3996,
      accuracy: 8,
      time: DateTime.utc(2026, 12, 3, 5, 35),
      place: 'Kukatpally',
      address: 'KPHB Colony, Kukatpally',
    );

    test('a GPS reading, in UTC, and back', () {
      final sent = geo.toJson();
      expect(sent['time'], '2026-12-03T05:35:00.000Z');
      final back = GeoTag.fromJson(JsonMap(jsonDecode(jsonEncode(sent))));
      expect(back.place, 'Kukatpally');
      expect(back.time, geo.time.toLocal());
    });

    test('a visit: form fields, GPS, and which old photos to keep', () {
      final input = VisitInput(
        id: 'FV-2291',
        submit: true,
        outletName: 'Sri Sai Traders',
        outletType: 'Retailer',
        purpose: 'Order booking',
        orderValue: 12500,
        geo: geo,
        photos: [
          const VisitPhoto('', url: 'https://files.example.com/1.jpg'),
          VisitPhoto('11:42 AM', bytes: Uint8List.fromList([1, 2, 3])),
        ],
      );
      final sent = input.toJson();
      expect(sent['outlet_name'], 'Sri Sai Traders');
      expect(sent['submit'], isTrue);
      expect(sent['order_value'], 12500);
      expect(sent['geo'], geo.toJson());
      expect(sent['keep_photos'], ['https://files.example.com/1.jpg']);
      expect(input.newPhotos.single, [1, 2, 3]);
      expect(jsonEncode(sent), isA<String>()); // all of it is valid JSON
    });
  });

  test('times are shown as "Today 11:05 AM" or "Tue 1 Dec"', () {
    final now = DateTime(2026, 12, 8, 15);
    expect(
      formatWhen(DateTime(2026, 12, 8, 11, 5), now: now),
      'Today 11:05 AM',
    );
    expect(formatWhen(DateTime(2026, 12, 1, 17, 10), now: now), 'Tue 1 Dec');
    expect(
      formatWhen(DateTime(2026, 12, 1, 17, 10), now: now, withTime: true),
      'Tue 1 Dec 5:10 PM',
    );
  });

  test('sample attendance: November comes from the design', () async {
    final sample = SampleRepository(delay: Duration.zero);
    final november = await sample.getAttendance(DateTime(2026, 11));
    expect(november.totals[AttendanceStatus.present], 22);
    expect(november.days.first.details, '6 visits · GPS verified');
  });
}
