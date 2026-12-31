import 'dart:typed_data';

import '../face_check.dart';
import '../models/attendance.dart';
import '../models/employee.dart';
import '../models/geo_tag.dart';
import '../models/payslip.dart';
import '../models/target.dart';
import '../models/visit.dart';
import 'api_client.dart';
import 'json.dart';
import 'repository.dart';

/// Gets the data from the backend server.
///
/// The paths and field names follow BACKEND_HANDOVER.md. They are
/// suggestions: when the backend team's API is ready, change them HERE to
/// match it. No screen needs to change.
class ApiRepository implements Repository {
  ApiRepository(this._api);

  final ApiClient _api;

  /// Short-lived token from step 1 of the login, sent with the selfie.
  String? _loginToken;

  @override
  String signedInRole = 'executive';

  /// "2026-12" for ?month=2026-12
  String _month(DateTime m) =>
      '${m.year}-${m.month.toString().padLeft(2, '0')}';

  // ---- Login ----

  @override
  Future<void> logIn(String login, String password) async {
    final body = await _api.postUnauthenticated('/auth/login', {
      'login': login.trim(),
      'password': password,
    });
    final (token, role) = _api.parse(body, (b) {
      final json = asObject(b);
      return (json.text('login_token'), json.optionalText('role', 'executive'));
    });
    if (role == 'admin') {
      throw const ApiException('Admins sign in on the admin dashboard.');
    }
    FaceCheck.read(asObject(body).raw);
    _loginToken = token;
    signedInRole = role;
  }

  @override
  Future<bool> verifyFace(Uint8List? selfie) async {
    final loginToken = _loginToken;
    if (loginToken == null) {
      throw const ApiException('Please enter your password again.');
    }
    final body = await _api.upload(
      'POST',
      '/auth/face',
      auth: false,
      fields: {'login_token': loginToken},
      files: [if (selfie != null) UploadFile('selfie', selfie, 'selfie.jpg')],
    );
    final (matched, token, refresh) = _api.parse(body, (b) {
      final json = asObject(b);
      final matched = json.flag('matched');
      return (
        matched,
        matched ? json.text('access_token') : null,
        matched ? json.nullableText('refresh_token') : null,
      );
    });
    if (token != null) {
      _loginToken = null;
      await _api.tokens.save(token, refresh: refresh);
    }
    return matched;
  }

  @override
  Future<void> logOut() async {
    try {
      await _api.post('/auth/logout');
    } on ApiException {
      // Log out on the phone even when the server can't be reached.
    } finally {
      _loginToken = null;
      await _api.tokens.delete();
    }
  }

  // ---- Data for the screens ----

  @override
  Future<Employee> getEmployee() async =>
      _api.parse(await _api.get('/me'), (b) {
        final json = asObject(b);
        FaceCheck.read(json.raw);
        return Employee.fromJson(json);
      });

  @override
  Future<HomeSummary> getHomeSummary() async => _api.parse(
    await _api.get('/me/summary'),
    (b) => HomeSummary.fromJson(asObject(b)),
  );

  @override
  Future<List<Visit>> getVisits() async =>
      _api.parse(await _api.get('/visits'), (b) => readList(b, Visit.fromJson));

  @override
  Future<Visit> saveVisit(VisitInput input) async {
    final id = input.id;
    final body = await _api.upload(
      id == null ? 'POST' : 'PUT',
      id == null ? '/visits' : '/visits/${Uri.encodeComponent(id)}',
      data: input.toJson(),
      files: [
        for (final (i, bytes) in input.newPhotos.indexed)
          UploadFile('photos', bytes, 'photo_${i + 1}.jpg'),
      ],
    );
    return _api.parse(body, (b) => Visit.fromJson(asObject(b)));
  }

  @override
  Future<AttendanceDay?> getToday() async => _api.parse(
    await _api.get('/attendance/today'),
    (b) => b == null ? null : AttendanceDay.fromJson(asObject(b)),
  );

  @override
  Future<AttendanceMonth> getAttendance(DateTime month) async => _api.parse(
    await _api.get('/attendance', query: {'month': _month(month)}),
    (b) => AttendanceMonth.fromJson(asObject(b)),
  );

  @override
  Future<AttendanceDay> checkIn({
    required Uint8List? selfie,
    required GeoTag geo,
  }) async => _api.parse(
    await _api.upload(
      'POST',
      '/attendance/check-in',
      data: {'geo': geo.toJson()},
      files: [if (selfie != null) UploadFile('selfie', selfie, 'selfie.jpg')],
    ),
    (b) => AttendanceDay.fromJson(asObject(b)),
  );

  @override
  Future<AttendanceDay> checkOut() async => _api.parse(
    await _api.post('/attendance/check-out'),
    (b) => AttendanceDay.fromJson(asObject(b)),
  );

  @override
  Future<TargetReport> getTargets(DateTime month) async => _api.parse(
    await _api.get('/targets', query: {'month': _month(month)}),
    (b) => TargetReport.fromJson(asObject(b)),
  );

  @override
  Future<List<Payslip>> getPayslips() async => _api.parse(
    await _api.get('/payslips'),
    (b) => readList(b, Payslip.fromJson),
  );
}
