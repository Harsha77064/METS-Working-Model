import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';

enum Attendance { present, late, leave, absent, notIn }

enum VisitStatus { pending, approved, correction, rejected, escalated }

enum PayrollChoice { calculated, changed, hold }

/// The review actions the server accepts, in the order the app offers them.
enum ReviewAction {
  approve('approve', VisitStatus.approved),
  correction('request-correction', VisitStatus.correction),
  reject('reject', VisitStatus.rejected),
  escalate('escalate', VisitStatus.escalated);

  const ReviewAction(this.path, this.status);
  final String path;
  final VisitStatus status;
}

extension AttendanceLabel on Attendance {
  String get label => switch (this) {
    Attendance.notIn => 'Not in',
    _ => name[0].toUpperCase() + name.substring(1),
  };
  bool get onDuty => this == Attendance.present || this == Attendance.late;

  static Attendance parse(String? value) => switch (value) {
    'present' => Attendance.present,
    'late' => Attendance.late,
    'leave' => Attendance.leave,
    'absent' => Attendance.absent,
    _ => Attendance.notIn,
  };
}

extension VisitStatusLabel on VisitStatus {
  String get label => name[0].toUpperCase() + name.substring(1);

  static VisitStatus parse(String? value) => VisitStatus.values.firstWhere(
    (status) => status.name == value,
    orElse: () => VisitStatus.pending,
  );
}

extension PayrollLabel on PayrollChoice {
  String get label => switch (this) {
    PayrollChoice.calculated => 'Recommend as calculated',
    PayrollChoice.changed => 'Recommend with a change',
    PayrollChoice.hold => 'Hold for review',
  };
}

// ---------------------------------------------------------------- helpers

DateTime? _time(Object? value) =>
    value is String ? DateTime.parse(value).toLocal() : null;

double _num(Object? value) => (value as num?)?.toDouble() ?? 0;

String _two(int n) => n.toString().padLeft(2, '0');

/// 9:05 AM
String clock(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  return '$hour:${_two(time.minute)} ${time.hour < 12 ? 'AM' : 'PM'}';
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Wed, 2 Dec
String shortDate(DateTime day) =>
    '${_days[day.weekday - 1]}, ${day.day} ${_months[day.month - 1].substring(0, 3)}';

/// "2026-11" → "November 2026"
String monthLabel(String period) {
  final parts = period.split('-');
  if (parts.length != 2) return period;
  return '${_months[int.parse(parts[1]) - 1]} ${parts[0]}';
}

/// ₹3.45L, ₹24,600 or ₹950
String rupees(double amount) {
  if (amount >= 100000) {
    final lakhs = amount / 100000;
    return '₹${lakhs.toStringAsFixed(lakhs >= 10 ? 1 : 2).replaceFirst(RegExp(r'\.?0+$'), '')}L';
  }
  final whole = amount.round().toString();
  if (whole.length <= 3) return '₹$whole';
  final head = whole.substring(0, whole.length - 3);
  final grouped = head.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{2})+$)'),
    (m) => '${m[1]},',
  );
  return '₹$grouped,${whole.substring(whole.length - 3)}';
}

String _plain(double value) => value == value.roundToDouble()
    ? value.round().toString()
    : value.toStringAsFixed(1);

// ---------------------------------------------------------------- people

/// The short form of an employee that visits and reports carry.
class Person {
  const Person({required this.id, required this.code, required this.name});

  factory Person.fromJson(Map<String, dynamic> json) => Person(
    id: json['id'] as int,
    code: json['code'] as String? ?? '',
    name: json['name'] as String? ?? '',
  );

  final int id;
  final String code, name;

  String get initials => name
      .split(' ')
      .where((part) => part.isNotEmpty)
      .take(2)
      .map((part) => part[0])
      .join()
      .toUpperCase();
  String get firstName => name.split(' ').first;
}

class LiveLocation {
  const LiveLocation({
    required this.latitude,
    required this.longitude,
    required this.at,
    this.accuracy,
    this.stale = false,
  });

  static LiveLocation? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return LiveLocation(
      latitude: _num(json['latitude']),
      longitude: _num(json['longitude']),
      accuracy: (json['accuracy_m'] as num?)?.toDouble(),
      at: _time(json['captured_at'] ?? json['time']) ?? DateTime.now(),
      stale: json['freshness'] == 'stale',
    );
  }

  final double latitude, longitude;
  final double? accuracy;
  final DateTime at;
  final bool stale;

  String get coordinates {
    final lat =
        '${latitude.abs().toStringAsFixed(4)}° ${latitude >= 0 ? 'N' : 'S'}';
    final lon =
        '${longitude.abs().toStringAsFixed(4)}° ${longitude >= 0 ? 'E' : 'W'}';
    return accuracy == null
        ? '$lat, $lon'
        : '$lat, $lon (± ${accuracy!.round()} m)';
  }
}

class Target {
  const Target({
    required this.metric,
    required this.label,
    required this.target,
    required this.achieved,
    required this.isMoney,
    this.unit,
  });

  factory Target.fromJson(Map<String, dynamic> json) => Target(
    metric: json['metric'] as String,
    label: json['label'] as String? ?? json['metric'] as String,
    unit: json['unit'] as String?,
    isMoney: json['is_money'] == true || json['unit'] == 'INR',
    target: _num(json['target']),
    achieved: _num(json['achieved']),
  );

  final String metric, label;
  final String? unit;
  final bool isMoney;
  final double target, achieved;

  double get fraction => target <= 0 ? 0 : (achieved / target).clamp(0, 1);
  int get percent => target <= 0 ? 0 : (achieved / target * 100).round();
  String format(double value) => isMoney ? rupees(value) : _plain(value);
  String get progressText => '${format(achieved)} / ${format(target)}';
}

/// A team member as the Team and Home screens show them today.
class Employee extends Person {
  const Employee({
    required super.id,
    required super.code,
    required super.name,
    required this.attendance,
    required this.visits,
    required this.approved,
    required this.planned,
    this.area,
    this.checkInAt,
    this.location,
    this.targets = const [],
  });

  factory Employee.fromJson(
    Map<String, dynamic> json, {
    required int planned,
    List<Target> targets = const [],
  }) {
    final visits = json['visits'] as Map<String, dynamic>? ?? const {};
    return Employee(
      id: json['id'] as int,
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      area: json['territory'] as String?,
      attendance: AttendanceLabel.parse(json['attendance_status'] as String?),
      checkInAt: _time(json['check_in_at']),
      visits: (visits['submitted'] as num?)?.toInt() ?? 0,
      approved: (visits['approved'] as num?)?.toInt() ?? 0,
      planned: planned,
      location: LiveLocation.fromJson(json['latest_location']),
      targets: targets,
    );
  }

  final Attendance attendance;
  final String? area;
  final DateTime? checkInAt;
  final int visits, approved, planned;
  final LiveLocation? location;
  final List<Target> targets;

  String? get checkIn => checkInAt == null ? null : clock(checkInAt!);
  String? get updated => location == null ? null : clock(location!.at);
  Target? target(String metric) =>
      targets.where((t) => t.metric == metric).firstOrNull;
  Target? get sales => target('sales');

  String get summary => switch (attendance) {
    Attendance.present ||
    Attendance.late => 'In ${checkIn ?? '—'} · $visits of $planned visits',
    Attendance.leave => 'On approved leave',
    Attendance.absent => 'Absent',
    Attendance.notIn => 'Not checked in yet',
  };
}

// ---------------------------------------------------------------- visits

class Photo {
  const Photo(this.url, this.label);
  final String url, label;
}

class AuditEvent {
  const AuditEvent({
    required this.title,
    required this.by,
    required this.time,
    this.status,
    this.note,
    this.reasonCode,
  });

  factory AuditEvent.fromJson(Map<String, dynamic> json) => AuditEvent(
    title: json['title'] as String? ?? '',
    by: json['by'] as String? ?? '',
    time: _time(json['time']) ?? DateTime.now(),
    status: json['status'] as String?,
    note: json['note'] as String?,
    reasonCode: json['reason_code'] as String?,
  );

  final String title, by;
  final DateTime time;
  final String? status, note, reasonCode;
}

class Flag {
  const Flag(this.code, this.message);
  final String code, message;
}

class Visit {
  const Visit({
    required this.id,
    required this.outlet,
    required this.employee,
    required this.status,
    required this.createdAt,
    required this.version,
    this.area,
    this.outletType,
    this.purpose,
    this.submittedAt,
    this.geo,
    this.notes,
    this.contact,
    this.orderValue,
    this.photos = const [],
    this.history = const [],
    this.flags = const [],
    this.allowedActions = const [],
    this.comment,
  });

  factory Visit.fromJson(Map<String, dynamic> json) => Visit(
    id: json['id'] as String,
    outlet: json['outlet_name'] as String? ?? '',
    area: json['area'] as String?,
    outletType: json['outlet_type'] as String?,
    purpose: json['purpose'] as String?,
    employee: Person.fromJson(json['employee'] as Map<String, dynamic>),
    status: VisitStatusLabel.parse(json['status'] as String?),
    createdAt: _time(json['created_at']) ?? DateTime.now(),
    submittedAt: _time(json['submitted_at']),
    geo: LiveLocation.fromJson(json['geo']),
    notes: json['notes'] as String?,
    contact: json['contact_person'] as String?,
    orderValue: (json['order_value'] as num?)?.toDouble(),
    photos: [
      for (final p in json['photos'] as List<dynamic>? ?? const [])
        Photo(
          (p as Map<String, dynamic>)['url'] as String,
          p['label'] as String? ?? 'Photo',
        ),
    ],
    history: [
      for (final e in json['history'] as List<dynamic>? ?? const [])
        AuditEvent.fromJson(e as Map<String, dynamic>),
    ],
    flags: [
      for (final f in json['flags'] as List<dynamic>? ?? const [])
        Flag(
          (f as Map<String, dynamic>)['code'] as String,
          f['message'] as String? ?? f['code'] as String,
        ),
    ],
    allowedActions: [
      for (final a in json['allowed_actions'] as List<dynamic>? ?? const [])
        a as String,
    ],
    comment: json['team_lead_comment'] as String?,
    version: (json['version'] as num?)?.toInt() ?? 1,
  );

  final String id, outlet;
  final String? area, outletType, purpose, notes, contact, comment;
  final Person employee;
  final VisitStatus status;
  final DateTime createdAt;
  final DateTime? submittedAt;
  final LiveLocation? geo;
  final double? orderValue;
  final List<Photo> photos;
  final List<AuditEvent> history;
  final List<Flag> flags;
  final List<String> allowedActions;
  final int version;

  String get fullOutlet => area == null ? outlet : '$outlet, $area';
  String get start => clock(createdAt);
  String get submitted => submittedAt == null ? '—' : clock(submittedAt!);
  String get description => notes?.trim().isNotEmpty == true ? notes! : '—';
  String get summary => [
    ?outletType,
    ?purpose,
    if (orderValue != null && orderValue! > 0) rupees(orderValue!),
  ].join(' · ');
  bool get mismatch => flags.isNotEmpty;
  bool get needsAttention => mismatch && status == VisitStatus.pending;
  bool can(ReviewAction action) => allowedActions.contains(action.path);

  /// The latest review decision, if any. The server lists events newest first.
  AuditEvent? get decision {
    for (final e in history) {
      if (e.status != null && e.status != 'pending' && e.status != 'draft') {
        return e;
      }
    }
    return null;
  }
}

// ---------------------------------------------------------------- monthly

class Recommendation {
  const Recommendation(this.choice, this.remarks);

  static Recommendation? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return Recommendation(
      PayrollChoice.values.firstWhere(
        (c) => c.name == json['choice'],
        orElse: () => PayrollChoice.calculated,
      ),
      json['remarks'] as String? ?? '',
    );
  }

  final PayrollChoice choice;
  final String remarks;
}

/// One employee's month, for the payroll recommendation.
class EmployeeMonth {
  const EmployeeMonth({
    required this.employee,
    required this.period,
    required this.attendance,
    required this.paidDays,
    required this.scheduledDays,
    required this.targets,
    required this.achievementPct,
    required this.approved,
    required this.rejected,
    this.recommendation,
  });

  factory EmployeeMonth.fromJson(Map<String, dynamic> json) {
    final att = json['attendance'] as Map<String, dynamic>? ?? const {};
    final visits = json['visits'] as Map<String, dynamic>? ?? const {};
    int n(Map<String, dynamic> m, String k) => (m[k] as num?)?.toInt() ?? 0;
    return EmployeeMonth(
      employee: Person.fromJson(json['employee'] as Map<String, dynamic>),
      period: json['period'] as String,
      attendance: [
        n(att, 'present'),
        n(att, 'late'),
        n(att, 'leave'),
        n(att, 'absent'),
      ],
      paidDays: n(att, 'paid_days'),
      scheduledDays: n(att, 'scheduled_days'),
      targets: [
        for (final t in json['targets'] as List<dynamic>? ?? const [])
          Target.fromJson(t as Map<String, dynamic>),
      ],
      achievementPct: _num(json['achievement_pct']),
      approved: n(visits, 'approved'),
      rejected: n(visits, 'rejected'),
      recommendation: Recommendation.fromJson(json['recommendation']),
    );
  }

  final Person employee;
  final String period;
  final List<int> attendance; // present, late, leave, absent
  final int paidDays, scheduledDays, approved, rejected;
  final List<Target> targets;
  final double achievementPct;
  final Recommendation? recommendation;

  Target? get sales => targets.where((t) => t.metric == 'sales').firstOrNull;
}

// ---------------------------------------------------------------- profile

class Profile {
  const Profile({
    required this.id,
    required this.code,
    required this.name,
    this.territory,
    this.mobile,
    this.teamId,
    this.teamName,
    this.headcount = 0,
  });

  factory Profile.fromJson(Map<String, dynamic> json) {
    final teams = json['teams'] as List<dynamic>? ?? const [];
    final team = teams.isEmpty ? null : teams.first as Map<String, dynamic>;
    return Profile(
      id: json['id'] as int,
      code:
          json['team_lead_code'] as String? ??
          json['employee_id'] as String? ??
          '',
      name: json['display_name'] as String? ?? json['name'] as String? ?? '',
      territory: json['territory'] as String?,
      mobile: json['mobile'] as String?,
      teamId: team?['id'] as int?,
      teamName: team?['name'] as String?,
      headcount: (team?['headcount'] as num?)?.toInt() ?? 0,
    );
  }

  final int id;
  final String code, name;
  final String? territory, mobile, teamName;
  final int? teamId;
  final int headcount;

  String get initials => Person(id: id, code: code, name: name).initials;
  String get place => teamName ?? territory ?? '';
}

// ---------------------------------------------------------------- the store

/// Everything the Team Lead screens show, loaded from the backend.
class FieldForceData extends ChangeNotifier {
  FieldForceData(this.api);

  final Api api;

  Profile? profile;
  List<Employee> employees = const [];
  List<Visit> visits = const [];
  List<Target> teamTargets = const [];
  List<EmployeeMonth> monthly = const [];
  String targetPeriod = '';
  String payrollPeriod = '';
  DateTime? day;
  int scheduledVisits = 0, completedVisits = 0;
  Map<String, int> attendanceTotals = const {};

  bool loading = false;
  String? error;
  DateTime? updatedAt;
  bool _disposed = false;

  Profile get me => profile!;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Loads every screen's data. Errors are kept in [error] for the screens.
  Future<void> load() async {
    if (loading) return;
    loading = true;
    error = null;
    _changed();
    try {
      profile = Profile.fromJson(
        await api.get('/auth/me') as Map<String, dynamic>,
      );
      final teamId = profile!.teamId;
      final results = await Future.wait([
        api.get('/dashboard/team-lead', {'team_id': teamId}),
        if (teamId != null)
          api.get('/teams/$teamId/members')
        else
          Future.value({'items': <Object>[]}),
        api.get('/targets/achievement', {'team_id': teamId}),
        api.get('/visits', {'scope': 'team', 'limit': 300}),
        api.get('/reports/performance', {'team_id': teamId}),
      ]);
      _readDashboard(results[0] as Map<String, dynamic>);
      final achievement = results[2] as Map<String, dynamic>;
      targetPeriod = achievement['period'] as String? ?? '';
      teamTargets = [
        for (final t in achievement['team'] as List<dynamic>? ?? const [])
          Target.fromJson(t as Map<String, dynamic>),
      ];
      final targetsById = {
        for (final row
            in achievement['employees'] as List<dynamic>? ?? const [])
          ((row as Map<String, dynamic>)['employee'] as Map)['id'] as int: [
            for (final t in row['targets'] as List<dynamic>? ?? const [])
              Target.fromJson(t as Map<String, dynamic>),
          ],
      };
      final members = results[1] as Map<String, dynamic>;
      final count = (members['items'] as List<dynamic>).length;
      final planned = count == 0 ? 0 : (scheduledVisits / count).round();
      employees = [
        for (final m in members['items'] as List<dynamic>)
          Employee.fromJson(
            m as Map<String, dynamic>,
            planned: planned,
            targets: targetsById[m['id']] ?? const [],
          ),
      ];
      visits = [
        for (final v in results[3] as List<dynamic>)
          Visit.fromJson(v as Map<String, dynamic>),
      ];
      final report = results[4] as Map<String, dynamic>;
      payrollPeriod = report['period'] as String? ?? '';
      monthly = [
        for (final item in report['items'] as List<dynamic>? ?? const [])
          EmployeeMonth.fromJson(item as Map<String, dynamic>),
      ];
      updatedAt = DateTime.now();
    } on ApiException catch (e) {
      error = e.message;
    } on Object catch (e) {
      debugPrint('Could not read the server data: $e');
      error = 'The server sent data the app could not read.';
    } finally {
      loading = false;
      _changed();
    }
  }

  void _readDashboard(Map<String, dynamic> json) {
    day = DateTime.tryParse(json['date'] as String? ?? '');
    final v = json['visits'] as Map<String, dynamic>? ?? const {};
    scheduledVisits = (v['scheduled'] as num?)?.toInt() ?? 0;
    completedVisits = (v['completed'] as num?)?.toInt() ?? 0;
    attendanceTotals = {
      for (final e
          in (json['attendance'] as Map<String, dynamic>? ?? const {}).entries)
        e.key: (e.value as num).toInt(),
    };
  }

  // ------------------------------------------------------------ queries

  int count(VisitStatus status, {Person? employee}) => visits
      .where(
        (visit) =>
            visit.status == status &&
            (employee == null || visit.employee.id == employee.id),
      )
      .length;

  int attendanceCount(Attendance status) =>
      employees.where((person) => person.attendance == status).length;

  Target? teamTarget(String metric) =>
      teamTargets.where((t) => t.metric == metric).firstOrNull;

  int get recommendationsSubmitted =>
      monthly.where((m) => m.recommendation != null).length;

  Employee? employeeById(int id) =>
      employees.where((e) => e.id == id).firstOrNull;

  // ------------------------------------------------------------ writes

  /// Sends a review decision. Returns the updated visit.
  Future<Visit> decide(
    Visit visit,
    ReviewAction action, {
    String? reasonCode,
    String? notes,
  }) async {
    final body = await api.post('/approvals/${visit.id}/${action.path}', {
      'expected_version': visit.version,
      'reason_code': ?reasonCode,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
    final updated = Visit.fromJson(body as Map<String, dynamic>);
    visits = [for (final v in visits) v.id == updated.id ? updated : v];
    _changed();
    unawaited(_quietReload());
    return updated;
  }

  /// Sends the monthly payroll recommendation for one employee.
  Future<void> recommend(
    EmployeeMonth month,
    PayrollChoice choice,
    String remarks,
  ) async {
    await api.post('/payroll/recommendations', {
      'employee_id': month.employee.id,
      'period': month.period,
      'choice': choice.name,
      'remarks': remarks.trim(),
    });
    final report = await api.get('/reports/performance', {
      'team_id': profile?.teamId,
      'period': month.period,
    }) as Map<String, dynamic>;
    monthly = [
      for (final item in report['items'] as List<dynamic>? ?? const [])
        EmployeeMonth.fromJson(item as Map<String, dynamic>),
    ];
    _changed();
  }

  Future<void> _quietReload() async {
    try {
      final teamId = profile?.teamId;
      _readDashboard(
        await api.get('/dashboard/team-lead', {'team_id': teamId})
            as Map<String, dynamic>,
      );
      _changed();
    } on ApiException {
      // The next full refresh shows any problem.
    }
  }

  /// Today's details for one employee (Employee screen).
  Future<Map<String, dynamic>> employeeDetail(int id) async =>
      await api.get('/employees/$id') as Map<String, dynamic>;

  /// Attendance days for one employee, newest first.
  Future<List<Map<String, dynamic>>> attendanceHistory(
    int employeeId, {
    DateTime? from,
  }) async {
    final start = from ?? DateTime.now().subtract(const Duration(days: 30));
    final body = await api.get('/attendance/team', {
      'team_id': profile?.teamId,
      'employee_id': employeeId,
      'from': '${start.year}-${_two(start.month)}-${_two(start.day)}',
    }) as Map<String, dynamic>;
    return [
      for (final item in body['items'] as List<dynamic>)
        item as Map<String, dynamic>,
    ];
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
