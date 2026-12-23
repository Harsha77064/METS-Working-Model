import 'dart:typed_data';

import '../models/attendance.dart';
import '../models/employee.dart';
import '../models/geo_tag.dart';
import '../models/payslip.dart';
import '../models/target.dart';
import '../models/visit.dart';
import 'sample_repository.dart';

/// A problem the employee should see, such as "Wrong password" or
/// "No internet connection".
class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Turns any error into a sentence for the screen.
String errorMessage(Object error) => error is ApiException
    ? error.message
    : 'Something went wrong. Please try again.';

/// The ONLY place screens get data from and send data to.
///
/// "abstract" means this class only lists the functions. Two classes fill
/// them in:
///  - SampleRepository: sample data inside the app (used today).
///  - ApiRepository: the backend server. main() switches to it when the app
///    is started with a server address (see config.dart).
///
/// Every function returns a Future, because a server takes time to answer.
/// When something goes wrong it throws an ApiException with a message.
abstract class Repository {
  /// The repository the whole app uses. Tests replace it with their own.
  static Repository instance = SampleRepository();

  // ---- Login ----

  /// Step 1: check the employee ID (or mobile) and password.
  Future<void> logIn(String login, String password);

  /// Step 2: send the selfie. true = the face matches; the employee is now
  /// logged in. Without a selfie when the server has the face check off.
  Future<bool> verifyFace(Uint8List? selfie);

  Future<void> logOut();

  /// The role the server gave at sign-in: "executive" or "team_lead". The
  /// app opens the matching interface after the face check.
  String get signedInRole;

  // ---- Data for the screens ----

  Future<Employee> getEmployee();

  Future<HomeSummary> getHomeSummary();

  Future<List<Visit>> getVisits();

  /// Creates a visit, or updates one when [VisitInput.id] is set. Returns the
  /// visit as the server saved it, with its number and history.
  Future<Visit> saveVisit(VisitInput input);

  /// Today's attendance. null = not checked in yet.
  Future<AttendanceDay?> getToday();

  Future<AttendanceMonth> getAttendance(DateTime month);

  Future<AttendanceDay> checkIn({
    required Uint8List? selfie,
    required GeoTag geo,
  });

  Future<AttendanceDay> checkOut();

  Future<TargetReport> getTargets(DateTime month);

  /// Newest first.
  Future<List<Payslip>> getPayslips();
}
