import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../models/attendance.dart';
import '../models/geo_tag.dart';
import 'resource.dart';

/// Today's attendance, shared by Home and the Attendance tab.
class AttendanceStore {
  AttendanceStore._();

  static final instance = AttendanceStore._();

  /// Today's record. Its data is null when not checked in yet.
  final today = Resource<AttendanceDay?>(() => Repository.instance.getToday());

  /// Goes up after every check-in and check-out, so the Attendance tab
  /// knows to reload this month.
  final changes = ValueNotifier(0);

  /// Throws an ApiException if the server refuses or can't be reached.
  Future<void> checkIn({
    required Uint8List? selfie,
    required GeoTag geo,
  }) async {
    today.set(await Repository.instance.checkIn(selfie: selfie, geo: geo));
    changes.value++;
  }

  Future<void> checkOut() async {
    today.set(await Repository.instance.checkOut());
    changes.value++;
  }

  void clear() => today.clear();
}
