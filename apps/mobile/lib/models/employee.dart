import '../data/json.dart';

/// The logged-in employee (Market Executive / BDE).
///
/// A "model" is a plain Dart class that describes one piece of data.
/// The server sends it as JSON, e.g. { "employee_id": "BDE-10427", ... },
/// and fromJson() turns that JSON into an Employee object.
class Employee {
  const Employee({
    required this.employeeId,
    required this.name,
    required this.role,
    required this.mobile,
    required this.joined,
    required this.teamLead,
    required this.territory,
    required this.shiftStart,
    required this.shiftEnd,
  });

  final String employeeId;
  final String name;
  final String role; // "Market Executive"
  final String mobile;
  final DateTime joined;
  final String teamLead;
  final String territory;
  final int shiftStart; // minutes after midnight: 570 = 9:30 AM
  final int shiftEnd; // 1110 = 6:30 PM

  /// "Ravi Kumar" -> "RK" (used in the round avatar)
  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

  factory Employee.fromJson(JsonMap json) => Employee(
    employeeId: json.text('employee_id'),
    name: json.text('name'),
    role: json.text('role'),
    mobile: json.optionalText('mobile'),
    joined: json.date('joined'),
    teamLead: json.optionalText('team_lead'),
    territory: json.optionalText('territory'),
    shiftStart: json.timeOfDay('shift_start'),
    shiftEnd: json.timeOfDay('shift_end'),
  );
}
