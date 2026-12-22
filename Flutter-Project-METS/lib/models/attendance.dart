import 'dart:typed_data';

import '../data/json.dart';
import 'geo_tag.dart';

enum AttendanceStatus {
  present('Present'),
  late('Late'),
  leave('Leave'),
  absent('Absent');

  const AttendanceStatus(this.label);

  final String label;
}

/// One row of the daily log.
class AttendanceDay {
  const AttendanceDay({
    required this.date,
    required this.status,
    this.checkIn,
    this.checkOut,
    this.details = '',
    this.selfie,
    this.geo,
  });

  final DateTime date;
  final AttendanceStatus status;
  final DateTime? checkIn; // null on leave / absent days
  final DateTime? checkOut; // null while still working
  final String details; // "6 visits · GPS verified", "No check-in recorded"
  final Uint8List? selfie; // check-in photo taken on this phone
  final GeoTag? geo; // where the employee checked in

  /// Time worked. null until the employee has checked out.
  Duration? get worked => checkIn == null || checkOut == null
      ? null
      : checkOut!.difference(checkIn!);

  /// A copy with the check-out time added.
  AttendanceDay checkedOut(DateTime time) => AttendanceDay(
    date: date,
    status: status,
    checkIn: checkIn,
    checkOut: time,
    details: details,
    selfie: selfie,
    geo: geo,
  );

  factory AttendanceDay.fromJson(JsonMap json) {
    final geo = json.nullableObject('geo');
    return AttendanceDay(
      date: json.date('date'),
      status: json.choice('status', AttendanceStatus.values),
      checkIn: json.nullableTime('check_in'),
      checkOut: json.nullableTime('check_out'),
      details: json.optionalText('details'),
      geo: geo == null ? null : GeoTag.fromJson(geo),
    );
  }
}

/// A month's totals plus its daily log.
class AttendanceMonth {
  const AttendanceMonth({
    required this.month,
    required this.totals,
    required this.days,
  });

  final DateTime month; // first day of the month
  final Map<AttendanceStatus, int> totals;
  final List<AttendanceDay> days; // newest first

  factory AttendanceMonth.fromJson(JsonMap json) {
    final totals = json.amounts('totals');
    return AttendanceMonth(
      month: json.date('month'),
      totals: {
        for (final status in AttendanceStatus.values)
          status: totals[status.name] ?? 0,
      },
      days: readList(json.list('days'), AttendanceDay.fromJson),
    );
  }
}
