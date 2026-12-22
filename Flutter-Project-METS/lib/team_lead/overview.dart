import 'package:material_ui/material_ui.dart';

import 'field_work.dart';
import 'field_work_data.dart';
import 'models.dart';
import 'reviews.dart';
import 'ui.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.data,
    required this.onReviews,
    required this.onMap,
    required this.onTargets,
    required this.onPayroll,
    required this.fieldWork,
  });
  final FieldForceData data;
  final FieldWorkData fieldWork;
  final VoidCallback onReviews, onMap, onTargets, onPayroll;

  @override
  Widget build(BuildContext context) {
    final me = data.me;
    final pending = data.count(VisitStatus.pending);
    final unverified = data.monthly.length - data.recommendationsSubmitted;
    final flagged = data.visits
        .where((visit) => visit.needsAttention)
        .firstOrNull;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    final visitsTarget = data.teamTarget('eligible_visits');
    final teamTarget = data.teamTarget('sales') ?? visitsTarget;
    return PageList(
      padding: EdgeInsets.zero,
      children: [
        Stack(
          children: [
            Container(height: 151, width: double.infinity, color: blue),
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(19, 22, 19, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Caption(greeting, color: textMain),
                            title(me.name, size: 23),
                            const SizedBox(height: 3),
                            Caption('Team Lead · ${me.place}', color: textMain),
                          ],
                        ),
                      ),
                      Initials(
                        me.initials,
                        size: 46,
                        color: const Color(0xFF1B284D),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Panel(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: title(
                                'Today · ${shortDate(data.day ?? DateTime.now())}',
                                size: 14,
                              ),
                            ),
                            StatusPill(
                              '${data.employees.length} in team',
                              muted,
                              line,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        AttendanceCounts(
                          Attendance.values.map(data.attendanceCount).toList(),
                        ),
                        const SizedBox(height: 12),
                        primary(
                          pending == 0
                              ? 'Open visit reviews'
                              : 'Review $pending pending visits',
                          onReviews,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: ListenableBuilder(
            listenable: fieldWork,
            builder: (context, _) => Panel(
              onTap: () => openPage<void>(
                context,
                FieldWorkPage(data: fieldWork, profile: me),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: title('My field work', size: 14)),
                      if (!fieldWork.loading)
                        StatusPill(
                          fieldWork.active == null
                              ? 'Checked out'
                              : 'Checked in',
                          fieldWork.active == null ? muted : green,
                          fieldWork.active == null
                              ? line
                              : const Color(0xFF163629),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 5,
                    children: [
                      OutlinedButton.icon(
                        onPressed: fieldWork.loading
                            ? null
                            : () => openAttendanceEvidence(
                                context,
                                fieldWork,
                                checkout: fieldWork.active != null,
                              ),
                        icon: const Icon(Icons.schedule, size: 16),
                        label: Text(
                          fieldWork.loading
                              ? 'Attendance'
                              : fieldWork.active == null
                              ? 'Check in'
                              : 'Check out',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => openPage<void>(
                          context,
                          FieldWorkPage(
                            data: fieldWork,
                            profile: me,
                            openVisits: true,
                          ),
                        ),
                        icon: const Icon(Icons.pin_drop_outlined, size: 16),
                        label: const Text('My visits'),
                      ),
                      TextButton(
                        onPressed: () => openPage<void>(
                          context,
                          FieldWorkPage(data: fieldWork, profile: me),
                        ),
                        child: const Text('Attendance & GPS'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: Panel(
                  onTap: onReviews,
                  child: _HomeMetric(
                    label: 'Visits today',
                    value: '${data.completedVisits}',
                    suffix: '/ ${data.scheduledVisits} planned',
                    fraction: data.scheduledVisits == 0
                        ? 0
                        : (data.completedVisits / data.scheduledVisits).clamp(
                            0,
                            1,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Panel(
                  onTap: onTargets,
                  child: _HomeMetric(
                    label: teamTarget == null
                        ? 'Team target'
                        : 'Team ${teamTarget.label.toLowerCase()}',
                    value: '${teamTarget?.percent ?? 0}%',
                    fraction: teamTarget?.fraction ?? 0,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: _Shortcut(
                  Icons.fact_check_outlined,
                  'Reviews',
                  onReviews,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _Shortcut(Icons.location_on_outlined, 'Team map', onMap),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _Shortcut(Icons.track_changes, 'Targets', onTargets),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _Shortcut(
                  Icons.receipt_long_outlined,
                  'Payroll',
                  onPayroll,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title('Needs your attention'),
              const SizedBox(height: 9),
              if (flagged != null) ...[
                Panel(
                  onTap: () async {
                    final reviewed = await openVisit(context, data, flagged);
                    if (context.mounted && reviewed == true) onReviews();
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title(flagged.fullOutlet, size: 14),
                      const SizedBox(height: 5),
                      StatusPill.mismatch,
                      const SizedBox(height: 5),
                      Caption(
                        '${flagged.employee.name} · ${flagged.flags.map((f) => f.message).join(', ')}',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 9),
              ],
              Panel(
                onTap: onPayroll,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: title(
                            '${monthLabel(data.payrollPeriod).split(' ').first} performance',
                            size: 14,
                          ),
                        ),
                        unverified == 0
                            ? StatusPill.submitted
                            : StatusPill.toVerify,
                      ],
                    ),
                    const SizedBox(height: 4),
                    Caption(
                      unverified == 0
                          ? 'All recommendations are submitted'
                          : '$unverified ${unverified == 1 ? 'employee needs' : 'employees need'} a payroll recommendation',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HomeMetric extends StatelessWidget {
  const _HomeMetric({
    required this.label,
    required this.value,
    required this.fraction,
    this.suffix,
  });
  final String label, value;
  final String? suffix;
  final double fraction;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Caption(label),
      const SizedBox(height: 4),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          title(value, size: 22),
          if (suffix != null) Caption(suffix!),
        ],
      ),
      const SizedBox(height: 6),
      LinearProgressIndicator(
        value: fraction,
        minHeight: 6,
        color: orange,
        backgroundColor: line,
        borderRadius: BorderRadius.circular(7),
      ),
    ],
  );
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Panel(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3),
    child: Column(
      children: [
        Icon(icon, size: 20, color: lightBlue),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}

class TeamPage extends StatefulWidget {
  const TeamPage({
    super.key,
    required this.data,
    required this.onMap,
    required this.onEmployee,
  });
  final FieldForceData data;
  final VoidCallback onMap;
  final ValueChanged<Employee> onEmployee;
  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  static const _filters = ['All', 'Present', 'Late', 'Not in'];
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final members = data.employees.where(
      (employee) => switch (_filter) {
        1 => employee.attendance == Attendance.present,
        2 => employee.attendance == Attendance.late,
        3 => !employee.attendance.onDuty,
        _ => true,
      },
    );
    return Column(
      children: [
        ColoredBox(
          color: surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: title('My team', size: 24)),
                    OutlinedButton(
                      onPressed: widget.onMap,
                      child: const Text('Map'),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 7,
                  children: [
                    for (int i = 0; i < _filters.length; i++)
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(_filters[i]),
                        selected: i == _filter,
                        selectedColor: blue,
                        onSelected: (_) => setState(() => _filter = i),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: PageList(
            children: [
              AttendanceCounts(
                Attendance.values.map(data.attendanceCount).toList(),
              ),
              if (data.employees.isEmpty && !data.loading)
                const EmptyMessage('No employees are assigned to your team.'),
              for (final employee in members)
                EmployeeTile(
                  employee: employee,
                  subtitle: employee.summary,
                  trailing: StatusPill.attendance(employee.attendance),
                  onTap: () => widget.onEmployee(employee),
                ),
              const Note('You can see only the employees assigned to you.'),
            ],
          ),
        ),
      ],
    );
  }
}

class EmployeeTile extends StatelessWidget {
  const EmployeeTile({
    super.key,
    required this.employee,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
  });
  final Person employee;
  final String subtitle;
  final Widget trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
    onTap: onTap,
    child: Row(
      children: [
        Initials(employee.initials),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title(employee.name, size: 14),
              const SizedBox(height: 3),
              Caption(subtitle),
            ],
          ),
        ),
        const SizedBox(width: 8),
        trailing,
      ],
    ),
  );
}

class TeamMapPage extends StatelessWidget {
  const TeamMapPage({super.key, required this.data});
  final FieldForceData data;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final shown = data.employees.where((e) => e.location != null).toList();
      final hidden = data.employees.where((e) => e.location == null).toList();
      final markers = placeMarkers([
        for (final employee in shown)
          (
            label: employee.firstName,
            lat: employee.location!.latitude,
            lon: employee.location!.longitude,
            color: employee.location!.stale
                ? muted
                : employee.attendance == Attendance.late
                ? yellow
                : green,
          ),
      ]);
      String why(Employee e) => switch (e.attendance) {
        Attendance.leave => '${e.firstName} is on leave',
        Attendance.notIn => '${e.firstName} has not checked in',
        Attendance.absent => '${e.firstName} is absent',
        _ => '${e.firstName} has checked out',
      };
      return Scaffold(
        appBar: pageBar(
          'Team map',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (data.updatedAt case final at?)
                Caption('Updated ${clock(at)}'),
              IconButton(
                tooltip: 'Refresh',
                onPressed: data.loading ? null : data.load,
                icon: const Icon(Icons.refresh, size: 20),
              ),
            ],
          ),
        ),
        body: PageList(
          children: [
            SchematicMap(height: 255, markers: markers),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: title(
                          '${shown.length} ${shown.length == 1 ? 'employee' : 'employees'} on duty',
                        ),
                      ),
                      const StatusPill('Live GPS', green, Color(0xFF163629)),
                    ],
                  ),
                  if (shown.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Caption('Nobody is sharing a location right now.'),
                    ),
                  for (final employee in shown)
                    InkWell(
                      onTap: () async {
                        final review = await openPage<bool>(
                          context,
                          EmployeePage(data: data, employee: employee),
                        );
                        if (context.mounted && review == true) {
                          Navigator.of(context).pop(employee);
                        }
                      },
                      child: TextRow(
                        employee.name,
                        '${employee.area ?? ''} · ${employee.updated}${employee.location!.stale ? ' (stale)' : ''}',
                        divider: employee != shown.first,
                      ),
                    ),
                ],
              ),
            ),
            if (hidden.isNotEmpty)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Location not shown',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        StatusPill('${hidden.length}', muted, line),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Caption('${hidden.map(why).join('. ')}.'),
                  ],
                ),
              ),
            const Note(
              'Location is shared only between check-in and check-out.',
            ),
          ],
        ),
      );
    },
  );
}

class EmployeePage extends StatefulWidget {
  const EmployeePage({super.key, required this.data, required this.employee});
  final FieldForceData data;
  final Employee employee;

  @override
  State<EmployeePage> createState() => _EmployeePageState();
}

class _EmployeePageState extends State<EmployeePage> {
  late final _history = widget.data.attendanceHistory(
    widget.employee.id,
    from: DateTime.now().subtract(const Duration(days: 10)),
  );

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final employee = widget.employee;
    final today = DateTime.now();
    final visits = data.visits
        .where(
          (visit) =>
              visit.employee.id == employee.id &&
              DateUtils.isSameDay(visit.createdAt, today),
        )
        .toList();
    final pending = data.count(VisitStatus.pending, employee: employee);
    final location = employee.location;
    return Scaffold(
      appBar: pageBar(
        employee.name,
        trailing: StatusPill.attendance(employee.attendance),
      ),
      body: PageList(
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Initials(employee.initials),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title('Market Executive', size: 14),
                          Caption(
                            '${employee.code} · ${employee.area ?? data.me.place}',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                TextRow(
                  'Checked in',
                  employee.checkIn == null
                      ? employee.summary
                      : '${employee.checkIn} · GPS verified',
                ),
                TextRow(
                  'Last location',
                  location == null
                      ? 'Location not shared'
                      : '${location.coordinates} · ${employee.updated}',
                  divider: true,
                ),
              ],
            ),
          ),
          if (location != null)
            SchematicMap(
              height: 110,
              markers: [
                MapMarker(
                  '${employee.firstName} · ${employee.updated}',
                  .05,
                  .05,
                  location.stale ? muted : green,
                ),
              ],
            ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: title("Today's visits", size: 14)),
                    Caption('${employee.visits} of ${employee.planned}'),
                  ],
                ),
                if (visits.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Caption('No visits submitted today.'),
                  ),
                for (final visit in visits)
                  InkWell(
                    onTap: () async {
                      final reviewed = await openVisit(context, data, visit);
                      if (context.mounted && reviewed == true) {
                        Navigator.of(context).pop(true);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  visit.outlet,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Caption(
                                  '${visit.start}${visit.area == null ? '' : ' · ${visit.area}'}',
                                ),
                              ],
                            ),
                          ),
                          StatusPill.visit(visit.status),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(
                  '${monthLabel(data.targetPeriod).split(' ').first} target',
                  size: 14,
                ),
                if (employee.targets.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Caption('No targets set for this month.'),
                  ),
                for (final target in employee.targets)
                  ProgressMetric(
                    target.label,
                    target.progressText,
                    target.fraction,
                  ),
              ],
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title('Recent attendance', size: 14),
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _history,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Caption(snapshot.error.toString()),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Padding(
                        padding: EdgeInsets.all(12),
                        child: LinearProgressIndicator(),
                      );
                    }
                    final days = snapshot.data!
                        .where(
                          (d) =>
                              d['status'] != 'off' && d['status'] != 'holiday',
                        )
                        .take(3);
                    if (days.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Caption('No recent attendance.'),
                      );
                    }
                    return Column(
                      children: [
                        for (final day in days)
                          _HistoryRow(
                            shortDate(DateTime.parse(day['date'] as String)),
                            _shiftTimes(day),
                            AttendanceLabel.parse(day['status'] as String?),
                          ),
                      ],
                    );
                  },
                ),
                TextButton(
                  onPressed: () => openPage<void>(
                    context,
                    EmployeeAttendancePage(data: data, employee: employee),
                  ),
                  child: const Text('View attendance history'),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: ActionBar(
        child: primary(
          pending == 0 ? 'Open employee reviews' : 'Review pending visits',
          () => Navigator.of(context).pop(true),
        ),
      ),
    );
  }
}

String _shiftTimes(Map<String, dynamic> day) {
  String? at(String key) => day[key] is String
      ? clock(DateTime.parse(day[key] as String).toLocal())
      : null;
  final checkIn = at('check_in');
  if (checkIn == null) {
    return AttendanceLabel.parse(day['status'] as String?).label;
  }
  return '$checkIn – ${at('check_out') ?? 'in progress'}';
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow(this.date, this.time, this.status);
  final String date, time;
  final Attendance status;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Caption(date, color: textMain, bold: true),
              Caption(time),
            ],
          ),
        ),
        StatusPill.attendance(status),
      ],
    ),
  );
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    required this.data,
    required this.onTeam,
    required this.onMonthly,
    required this.onAttendance,
    required this.onEmployeeAttendance,
    required this.onLogout,
  });
  final FieldForceData data;
  final VoidCallback onTeam,
      onMonthly,
      onAttendance,
      onEmployeeAttendance,
      onLogout;
  @override
  Widget build(BuildContext context) => PageList(
    padding: EdgeInsets.zero,
    children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 26),
        color: surface,
        child: Column(
          children: [
            Initials(data.me.initials, size: 68, color: blue),
            const SizedBox(height: 10),
            title(data.me.name, size: 22),
            const SizedBox(height: 5),
            Caption('Team Lead · ${data.me.code}'),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Column(
          children: [
            Panel(
              child: Column(
                children: [
                  TextRow('Territory', data.me.territory ?? '—'),
                  TextRow(
                    'Team',
                    '${data.me.place} · ${data.employees.length} employees',
                    divider: true,
                  ),
                  TextRow('Mobile', data.me.mobile ?? '—', divider: true),
                ],
              ),
            ),
            const SizedBox(height: 11),
            const Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Your access',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      StatusPill('Team Lead', lightBlue, Color(0xFF293352)),
                    ],
                  ),
                  SizedBox(height: 7),
                  Caption(
                    'Visits, attendance, targets and on-duty location of your assigned team only.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 11),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    title: const Text('My team'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: onTeam,
                  ),
                  const Divider(height: 1, color: line),
                  ListTile(
                    title: const Text('Monthly performance'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: onMonthly,
                  ),
                  const Divider(height: 1, color: line),
                  ListTile(
                    title: const Text('My attendance report'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: onAttendance,
                  ),
                  const Divider(height: 1, color: line),
                  ListTile(
                    title: const Text('Employee attendance history'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: onEmployeeAttendance,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 11),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: salmon,
                  side: const BorderSide(color: Color(0xFF744535)),
                ),
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                      title: const Text('Log out?'),
                      content: const Text(
                        'You will return to the FieldForce sign-in screen.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text('Log out'),
                        ),
                      ],
                    ),
                  );
                  if (context.mounted && confirmed == true) onLogout();
                },
                child: const Text('Log out'),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
