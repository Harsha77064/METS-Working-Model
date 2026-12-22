import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../models/employee.dart';
import 'attendance_store.dart';
import 'visit_store.dart';

/// Who is logged in. Filled in after the face check.
class SessionStore {
  SessionStore._();

  static final instance = SessionStore._();

  final employee = ValueNotifier<Employee?>(null);

  /// The logged-in employee. Only use after login.
  Employee get current =>
      employee.value ?? (throw StateError('Nobody is logged in'));

  /// Logs out on the server, deletes the token and forgets all data, so the
  /// next person on this phone starts clean.
  Future<void> logOut() async {
    await Repository.instance.logOut();
    clear();
  }

  void clear() {
    employee.value = null;
    VisitStore.instance.clear();
    AttendanceStore.instance.clear();
  }
}
