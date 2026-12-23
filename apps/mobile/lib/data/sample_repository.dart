import 'dart:typed_data';

import '../models/attendance.dart';
import '../models/employee.dart';
import '../models/geo_tag.dart';
import '../models/payslip.dart';
import '../models/target.dart';
import '../models/visit.dart';
import 'repository.dart';
import 'sample_data.dart';

/// Works like a small pretend server that lives inside the app, using the
/// sample data. It waits [delay] before each answer, like a real network,
/// so the loading spinners can be seen. Nothing is saved after the app
/// closes.
class SampleRepository implements Repository {
  SampleRepository({this.delay = const Duration(milliseconds: 500)});

  final Duration delay;

  /// Set to false to see the "Face not matched" screen.
  bool faceMatches = true;

  final List<Visit> _visits = SampleData.visits();
  AttendanceDay? _today;
  int _nextNumber = 2292;

  Future<void> _wait() => Future.delayed(delay);

  bool _isToday(DateTime d) {
    final now = DateTime.now();
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  @override
  Future<void> logIn(String login, String password) async {
    await _wait();
    // The pretend server accepts any password.
    if (login.trim().isEmpty || password.isEmpty) {
      throw const ApiException('Enter your employee ID and password.');
    }
  }

  @override
  Future<bool> verifyFace(Uint8List? selfie) async {
    await _wait();
    return faceMatches;
  }

  @override
  Future<void> logOut() async {}

  /// The sample data has only the employee interface.
  @override
  String get signedInRole => 'executive';

  @override
  Future<Employee> getEmployee() async {
    await _wait();
    return SampleData.employee;
  }

  @override
  Future<HomeSummary> getHomeSummary() async {
    await _wait();
    return HomeSummary(
      visitsDoneToday: SampleData.visitsDoneToday,
      visitsPlannedToday: SampleData.visitsPlannedToday,
      sales: SampleData.salesTarget,
    );
  }

  @override
  Future<List<Visit>> getVisits() async {
    await _wait();
    return List.of(_visits); // a copy, like a fresh answer from a server
  }

  @override
  Future<Visit> saveVisit(VisitInput input) async {
    await _wait();
    final old = input.id == null
        ? null
        : _visits.where((v) => v.id == input.id).firstOrNull;
    if (input.id != null && old == null) {
      throw const ApiException('This visit no longer exists.');
    }

    final visit = old == null ? _create(input) : _update(old, input);
    if (old == null) {
      _visits.insert(0, visit);
    } else {
      _visits[_visits.indexOf(old)] = visit;
    }
    return visit;
  }

  Visit _create(VisitInput input) {
    final now = DateTime.now();
    final status = input.submit ? VisitStatus.pending : VisitStatus.draft;
    return Visit(
      id: 'FV-${_nextNumber++}',
      outletName: input.outletName,
      area: input.geo?.place ?? '',
      outletType: input.outletType,
      status: status,
      createdAt: now,
      location: input.geo?.address ?? '',
      geo: input.geo,
      purpose: input.purpose,
      contactPerson: input.contactPerson,
      notes: input.notes,
      photos: List.of(input.photos),
      orderValue: input.orderValue,
      history: [
        if (input.submit)
          VisitEvent(
            title: 'Submitted for approval',
            by: 'You',
            time: now,
            status: VisitStatus.pending,
          ),
        VisitEvent(
          title: 'Visit created',
          by: 'You',
          time: now,
          note: input.geo == null ? null : 'GPS verified',
        ),
      ],
    );
  }

  Visit _update(Visit old, VisitInput input) {
    if (!old.isEditable) {
      throw const ApiException('This visit can no longer be changed.');
    }
    final status = input.submit ? VisitStatus.pending : VisitStatus.draft;
    final event = VisitEvent(
      title: switch (status) {
        VisitStatus.draft => 'Saved as draft',
        _ when old.status == VisitStatus.correction =>
          'Resubmitted for approval',
        _ => 'Submitted for approval',
      },
      by: 'You',
      time: DateTime.now(),
      status: input.submit ? VisitStatus.pending : null,
      note: input.geo == null ? null : 'GPS verified',
    );
    return old.copyWith(
      outletName: input.outletName,
      area: input.geo?.place, // null = keep the old place
      location: input.geo?.address,
      geo: input.geo,
      outletType: input.outletType,
      purpose: input.purpose,
      contactPerson: input.contactPerson,
      notes: input.notes,
      photos: List.of(input.photos),
      orderValue: input.orderValue,
      clearOrderValue: input.orderValue == null,
      status: status,
      clearComment: input.submit, // the comment has been dealt with
      history: [event, ...old.history],
    );
  }

  @override
  Future<AttendanceDay?> getToday() async {
    await _wait();
    final today = _today;
    return today != null && _isToday(today.date) ? today : null;
  }

  @override
  Future<AttendanceMonth> getAttendance(DateTime month) async {
    await _wait();
    final november = SampleData.november;
    if (month.year == november.month.year &&
        month.month == november.month.month) {
      return november;
    }
    final day = _today;
    final inMonth =
        day != null &&
        day.date.year == month.year &&
        day.date.month == month.month;
    return AttendanceMonth(
      month: DateTime(month.year, month.month),
      totals: {if (inMonth) day.status: 1},
      days: [if (inMonth) day],
    );
  }

  @override
  Future<AttendanceDay> checkIn({
    required Uint8List? selfie,
    required GeoTag geo,
  }) async {
    await _wait();
    if (_today != null && _isToday(_today!.date)) {
      throw const ApiException('You have already checked in today.');
    }
    final now = DateTime.now();
    final shiftStart = SampleData.employee.shiftStart;
    final day = AttendanceDay(
      date: DateTime(now.year, now.month, now.day),
      // On a real server, HR's rules decide this (for example grace time).
      status: now.hour * 60 + now.minute > shiftStart
          ? AttendanceStatus.late
          : AttendanceStatus.present,
      checkIn: now,
      details: 'GPS verified',
      selfie: selfie,
      geo: geo,
    );
    return _today = day;
  }

  @override
  Future<AttendanceDay> checkOut() async {
    await _wait();
    final day = _today;
    if (day == null || !_isToday(day.date)) {
      throw const ApiException('You have not checked in today.');
    }
    if (day.checkOut != null) return day;
    return _today = day.checkedOut(DateTime.now());
  }

  @override
  Future<TargetReport> getTargets(DateTime month) async {
    await _wait();
    return TargetReport(
      month: DateTime(month.year, month.month),
      sales: SampleData.salesTarget,
      targets: SampleData.targets,
      visitsPerWeek: SampleData.visitsPerWeek,
    );
  }

  @override
  Future<List<Payslip>> getPayslips() async {
    await _wait();
    return SampleData.payslips;
  }
}
