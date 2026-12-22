import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../face_check.dart';
import 'face_camera.dart';
import 'field_work_data.dart';
import 'models.dart';
import 'ui.dart';

Future<void> openAttendanceEvidence(
  BuildContext context,
  FieldWorkData data, {
  required bool checkout,
}) async {
  final saved = await openPage<bool>(
    context,
    _FieldEvidencePage(
      data: data,
      task: checkout ? _EvidenceTask.checkout : _EvidenceTask.checkin,
    ),
  );
  if (context.mounted && saved == true) {
    notify(context, checkout ? 'Check-out recorded.' : 'Check-in recorded.');
  }
}

class FieldWorkPage extends StatefulWidget {
  const FieldWorkPage({
    super.key,
    required this.data,
    required this.profile,
    this.openVisits = false,
  });
  final FieldWorkData data;
  final Profile profile;
  final bool openVisits;

  @override
  State<FieldWorkPage> createState() => _FieldWorkPageState();
}

enum _FieldTab { attendance, visits }

class _FieldWorkPageState extends State<FieldWorkPage> {
  late _FieldTab _tab = widget.openVisits
      ? _FieldTab.visits
      : _FieldTab.attendance;

  Future<void> _addVisit() async {
    final saved = await openPage<bool>(
      context,
      _FieldEvidencePage(data: widget.data, task: _EvidenceTask.visit),
    );
    if (mounted && saved == true) {
      notify(context, 'Field visit sent for approval.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar('My field work'),
    body: ListenableBuilder(
      listenable: widget.data,
      builder: (context, _) {
        final data = widget.data;
        final active = data.active;
        final live = data.livePosition;
        if (data.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        return PageList(
          children: [
            SegmentedButton<_FieldTab>(
              segments: const [
                ButtonSegment(
                  value: _FieldTab.attendance,
                  label: Text('Attendance'),
                  icon: Icon(Icons.schedule),
                ),
                ButtonSegment(
                  value: _FieldTab.visits,
                  label: Text('My visits'),
                  icon: Icon(Icons.pin_drop_outlined),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (selected) =>
                  setState(() => _tab = selected.single),
            ),
            if (data.loadError case final error?)
              Note(error, icon: Icons.warning_amber_rounded),
            if (_tab == _FieldTab.attendance) ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: title(widget.profile.name)),
                        StatusPill(
                          active == null ? 'Checked out' : 'Checked in',
                          active == null ? muted : green,
                          active == null ? line : const Color(0xFF163629),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Caption('Team Lead · ${widget.profile.code}'),
                    if (active != null)
                      TextRow(
                        'Checked in at',
                        _dateTime(context, active.started),
                      ),
                    const SizedBox(height: 12),
                    primary(
                      active == null ? 'Check in' : 'Check out',
                      () => openAttendanceEvidence(
                        context,
                        data,
                        checkout: active != null,
                      ),
                    ),
                  ],
                ),
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title('Live GPS tracking', size: 14),
                    const SizedBox(height: 7),
                    if (active == null)
                      const Caption(
                        'Tracking starts after check-in and stops at check-out.',
                      )
                    else if (data.trackingError case final error?) ...[
                      Caption(error, color: salmon),
                      TextButton(
                        onPressed: data.retryTracking,
                        child: const Text('Retry tracking'),
                      ),
                    ] else if (live == null)
                      const Caption(
                        'Waiting for the first live location update.',
                      )
                    else ...[
                      Caption(
                        'Last received position',
                        color: data.tracking ? green : muted,
                        bold: true,
                      ),
                      TextRow('Coordinates', live.description),
                      TextRow(
                        'Location time',
                        _dateTime(context, live.at),
                        divider: true,
                      ),
                    ],
                    const SizedBox(height: 6),
                    const Caption(
                      'Live updates run while the app is open and in the foreground.',
                    ),
                  ],
                ),
              ),
              _LinkPanel(
                'My attendance report',
                Icons.receipt_long_outlined,
                () => openPage<void>(
                  context,
                  LeadAttendanceReport(data: data, profile: widget.profile),
                ),
              ),
            ] else ...[
              primary('Add field visit', _addVisit),
              const Caption(
                'Capture a selfie and GPS position with each visit. Your visits go to Admin for approval.',
              ),
              if (data.visits.isEmpty)
                const EmptyMessage('No field visits recorded yet.'),
              for (final visit in data.visits)
                _LinkPanel(
                  visit.outlet,
                  Icons.place_outlined,
                  () => openPage<void>(context, _LeadVisitDetail(visit: visit)),
                  subtitle:
                      '${visit.type} · ${_dateTime(context, visit.savedAt)} · ${_statusLabel(visit.status)}',
                ),
            ],
          ],
        );
      },
    ),
  );
}

enum _EvidenceTask {
  checkin('Check in', 'Confirm check-in'),
  checkout('Check out', 'Confirm check-out'),
  visit('Field visit', 'Save visit');

  const _EvidenceTask(this.title, this.action);
  final String title, action;
}

class _FieldEvidencePage extends StatefulWidget {
  const _FieldEvidencePage({required this.data, required this.task});
  final FieldWorkData data;
  final _EvidenceTask task;

  @override
  State<_FieldEvidencePage> createState() => _FieldEvidencePageState();
}

class _FieldEvidencePageState extends State<_FieldEvidencePage> {
  final _form = GlobalKey<FormState>();
  final _outlet = TextEditingController();
  final _details = TextEditingController();
  static const _types = [
    'Order booking',
    'Follow-up',
    'Collections',
    'New outlet',
    'Other',
  ];
  String _type = _types.first;
  Uint8List? _selfie;
  FieldPosition? _position;
  String? _gpsError;
  bool _locating = false;
  bool _saving = false;

  bool get _visit => widget.task == _EvidenceTask.visit;

  /// A visit always needs its photo; attendance only while the face check is on.
  bool get _needsSelfie => _visit || FaceCheck.required;
  bool get _faceCheckComplete => !_needsSelfie || _selfie != null;

  @override
  void dispose() {
    _outlet.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _position = null;
      _gpsError = null;
    });
    try {
      final position = await widget.data.location.current();
      if (!mounted) return;
      if (!position.isFresh) {
        throw const FieldWorkException(
          'The location fix is out of date. Try again.',
        );
      }
      setState(() => _position = position);
    } on Object catch (error) {
      if (mounted) setState(() => _gpsError = locationError(error));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _submit() async {
    if (_saving || _locating || !_faceCheckComplete || _position == null) {
      return;
    }
    if (_visit && !_form.currentState!.validate()) return;
    final selfie = _selfie;
    final position = _position!;
    setState(() => _saving = true);
    try {
      if (_visit && selfie != null) {
        await widget.data.recordVisit(
          outlet: _outlet.text,
          type: _type,
          details: _details.text,
          selfie: selfie,
          position: position,
        );
      } else {
        await widget.data.recordAttendance(
          checkout: widget.task == _EvidenceTask.checkout,
          selfie: selfie,
          position: position,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on FieldWorkException catch (error) {
      if (mounted) notify(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(widget.task.title),
    body: Form(
      key: _form,
      child: AbsorbPointer(
        absorbing: _saving || _locating,
        child: PageList(
          children: [
            if (_visit) ...[
              TextFormField(
                controller: _outlet,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Customer or outlet *',
                ),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Enter the outlet name.'
                    : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Visit purpose'),
                items: [
                  for (final type in _types)
                    DropdownMenuItem(value: type, child: Text(type)),
                ],
                onChanged: (value) => setState(() => _type = value!),
              ),
              TextFormField(
                controller: _details,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                decoration: const InputDecoration(labelText: 'Visit details *'),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Describe the field visit.'
                    : null,
              ),
            ],
            if (_needsSelfie)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title(
                      _visit ? 'Visit selfie' : 'Face verification',
                      size: 15,
                    ),
                    const SizedBox(height: 5),
                    Caption(
                      _visit
                          ? 'Capture a live selfie at the visit site. It is sent with the visit.'
                          : 'Capture a live selfie. The server checks it against your enrolled photo.',
                    ),
                    const SizedBox(height: 11),
                    FaceCamera(
                      onPhotoChanged: (photo) => setState(() {
                        _selfie = photo;
                        _position = null;
                        _gpsError = null;
                      }),
                      capturedLabel: _visit
                          ? 'Visit selfie attached.'
                          : 'Attendance selfie captured.',
                    ),
                  ],
                ),
              ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title('GPS location', size: 15),
                  const SizedBox(height: 5),
                  if (_position case final position?) ...[
                    Caption(position.description, color: green),
                    Caption(
                      'Location time · ${_dateTime(context, position.at)}',
                    ),
                  ] else
                    const Caption(
                      'Capture your current device location to continue.',
                    ),
                  if (_gpsError case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Caption(error, color: salmon),
                    ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: !_faceCheckComplete || _locating || _saving
                        ? null
                        : _locate,
                    icon: const Icon(Icons.my_location),
                    label: Text(
                      _locating
                          ? 'Getting location…'
                          : _position == null
                          ? 'Capture GPS location'
                          : 'Refresh GPS location',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    bottomNavigationBar: ActionBar(
      child: primary(
        _saving ? 'Saving…' : widget.task.action,
        !_faceCheckComplete || _position == null || _saving || _locating
            ? null
            : _submit,
      ),
    ),
  );
}

class LeadAttendanceReport extends StatefulWidget {
  const LeadAttendanceReport({
    super.key,
    required this.data,
    required this.profile,
  });
  final FieldWorkData data;
  final Profile profile;

  @override
  State<LeadAttendanceReport> createState() => _LeadAttendanceReportState();
}

class _LeadAttendanceReportState extends State<LeadAttendanceReport> {
  bool _thisMonth = true;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar('My attendance report'),
    body: ListenableBuilder(
      listenable: widget.data,
      builder: (context, _) {
        final now = DateTime.now();
        final shifts = widget.data.shifts
            .where(
              (shift) =>
                  !_thisMonth ||
                  (shift.started.year == now.year &&
                      shift.started.month == now.month),
            )
            .toList();
        final completed = shifts.where((shift) => !shift.isOpen);
        final hours = completed.fold(
          Duration.zero,
          (sum, shift) => sum + shift.duration,
        );
        return PageList(
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('This month')),
                ButtonSegment(value: false, label: Text('All history')),
              ],
              selected: {_thisMonth},
              onSelectionChanged: (selected) =>
                  setState(() => _thisMonth = selected.single),
            ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title(
                    '${widget.profile.name} · ${widget.profile.code}',
                    size: 15,
                  ),
                  TextRow('Completed shifts', '${completed.length}'),
                  TextRow(
                    'Time in completed shifts',
                    _duration(hours),
                    divider: true,
                  ),
                ],
              ),
            ),
            if (shifts.isEmpty)
              const EmptyMessage('No attendance records in this period.'),
            for (final shift in shifts)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title(
                      MaterialLocalizations.of(context)
                          .formatFullDate(shift.started),
                      size: 14,
                    ),
                    TextRow('Check in', _dateTime(context, shift.started)),
                    if (shift.checkIn case final position?)
                      Caption(position.description),
                    TextRow(
                      'Check out',
                      shift.ended == null
                          ? 'In progress'
                          : _dateTime(context, shift.ended!),
                      divider: true,
                    ),
                    if (!shift.isOpen)
                      TextRow('Time on duty', _duration(shift.duration)),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _LeadVisitDetail extends StatelessWidget {
  const _LeadVisitDetail({required this.visit});
  final LeadVisit visit;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(visit.outlet),
    body: PageList(
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title(visit.outlet),
              TextRow('Purpose', visit.type),
              TextRow(
                'Recorded',
                _dateTime(context, visit.savedAt),
                divider: true,
              ),
              TextRow(
                'GPS location',
                visit.position?.description ?? '—',
                divider: true,
              ),
              TextRow('Status', _statusLabel(visit.status), divider: true),
              const SizedBox(height: 8),
              Text(visit.details),
            ],
          ),
        ),
        if (visit.photoUrl case final url?)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title('Visit selfie', size: 14),
                const SizedBox(height: 8),
                SizedBox(
                  height: 250,
                  width: double.infinity,
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Center(child: Caption('Photo unavailable')),
                  ),
                ),
              ],
            ),
          )
        else
          const Caption('No photo was attached to this visit.'),
      ],
    ),
  );
}

class EmployeeAttendanceDirectory extends StatelessWidget {
  const EmployeeAttendanceDirectory({super.key, required this.data});
  final FieldForceData data;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar('Employee attendance history'),
    body: PageList(
      children: [
        if (data.employees.isEmpty)
          const EmptyMessage('No employees are assigned to you.'),
        for (final employee in data.employees)
          _LinkPanel(
            employee.name,
            Icons.badge_outlined,
            () => openPage<void>(
              context,
              EmployeeAttendancePage(data: data, employee: employee),
            ),
            subtitle: employee.code,
          ),
      ],
    ),
  );
}

class EmployeeAttendancePage extends StatefulWidget {
  const EmployeeAttendancePage({
    super.key,
    required this.data,
    required this.employee,
  });
  final FieldForceData data;
  final Person employee;

  @override
  State<EmployeeAttendancePage> createState() => _EmployeeAttendancePageState();
}

class _EmployeeAttendancePageState extends State<EmployeeAttendancePage> {
  late final _history = widget.data.attendanceHistory(widget.employee.id);

  @override
  Widget build(BuildContext context) {
    final employee = widget.employee;
    return Scaffold(
      appBar: pageBar('Attendance history'),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _history,
        builder: (context, snapshot) => PageList(
          children: [
            Panel(
              child: Row(
                children: [
                  Initials(employee.initials),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title(employee.name),
                        Caption('${employee.code} · Last 30 days'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (snapshot.hasError)
              EmptyMessage(snapshot.error.toString())
            else if (!snapshot.hasData)
              const Center(child: CircularProgressIndicator())
            else if (snapshot.data!.isEmpty)
              const EmptyMessage('No attendance records in this period.')
            else
              for (final day in snapshot.data!) _AttendanceDay(day),
          ],
        ),
      ),
    );
  }
}

class _AttendanceDay extends StatelessWidget {
  const _AttendanceDay(this.day);
  final Map<String, dynamic> day;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.parse(day['date'] as String);
    String at(String key) => day[key] is String
        ? clock(DateTime.parse(day[key] as String).toLocal())
        : '—';
    final status = day['status'] as String?;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: title('${shortDate(date)} ${date.year}', size: 14),
              ),
              if (status == 'off' || status == 'holiday')
                StatusPill(status == 'off' ? 'Day off' : 'Holiday', muted, line)
              else
                StatusPill.attendance(AttendanceLabel.parse(status)),
            ],
          ),
          TextRow('Check in', at('check_in')),
          TextRow('Check out', at('check_out'), divider: true),
        ],
      ),
    );
  }
}

class _LinkPanel extends StatelessWidget {
  const _LinkPanel(this.label, this.icon, this.onTap, {this.subtitle});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Panel(
    onTap: onTap,
    child: Row(
      children: [
        Icon(icon, color: lightBlue, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title(label, size: 14),
              if (subtitle case final description?) Caption(description),
            ],
          ),
        ),
        const Icon(Icons.chevron_right, color: muted),
      ],
    ),
  );
}

String _dateTime(BuildContext context, DateTime date) {
  final localizations = MaterialLocalizations.of(context);
  return '${localizations.formatShortDate(date)} · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
}

String _duration(Duration time) =>
    '${time.inHours}h ${time.inMinutes.remainder(60)}m';

String _statusLabel(String status) => switch (status) {
  'draft' => 'Draft',
  'correction' => 'Correction requested',
  _ => status[0].toUpperCase() + status.substring(1),
};
