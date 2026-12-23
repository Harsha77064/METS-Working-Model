import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'models.dart';
import 'ui.dart';

Future<bool?> openVisit(
  BuildContext context,
  FieldForceData data,
  Visit visit,
) => openPage<bool>(
  context,
  visit.status == VisitStatus.pending && visit.allowedActions.isNotEmpty
      ? VisitDetailPage(data: data, visit: visit)
      : VisitOutcomePage(visit: visit, data: data),
);

/// Reason labels shown to the lead, with the codes the server stores.
const _reasons = {
  ReviewAction.correction: {
    'Photo is unclear': 'photo_unclear',
    'Photo is missing': 'photo_missing',
    'Visit details are wrong': 'details_incorrect',
    'Other': 'other',
  },
  ReviewAction.reject: {
    'Outside assigned area': 'outside_assigned_area',
    'Duplicate visit': 'duplicate_visit',
    'Visit could not be verified': 'unverifiable_visit',
    'Other': 'other',
  },
  ReviewAction.escalate: {
    'Location does not match': 'location_mismatch',
    'Photo looks suspicious': 'suspicious_photo',
    'Employee disputes a decision': 'disputed_decision',
    'Other': 'other',
  },
};

String reasonLabel(String? code) {
  for (final group in _reasons.values) {
    for (final entry in group.entries) {
      if (entry.value == code) return entry.key;
    }
  }
  return code ?? '';
}

class ReviewList extends StatelessWidget {
  const ReviewList({
    super.key,
    required this.data,
    required this.status,
    required this.onStatus,
    required this.onClearEmployee,
    this.employee,
  });
  final FieldForceData data;
  final VisitStatus status;
  final Person? employee;
  final ValueChanged<VisitStatus> onStatus;
  final VoidCallback onClearEmployee;

  @override
  Widget build(BuildContext context) {
    final visits = data.visits.where(
      (visit) =>
          visit.status == status &&
          (employee == null || visit.employee.id == employee!.id),
    );
    final pending = data.count(VisitStatus.pending, employee: employee);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 0, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title('Visit reviews', size: 24),
                const SizedBox(height: 7),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final option in VisitStatus.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              option == VisitStatus.pending
                                  ? 'Pending · $pending'
                                  : option.label,
                              style: const TextStyle(fontSize: 12),
                            ),
                            showCheckmark: false,
                            selected: status == option,
                            selectedColor: blue,
                            onSelected: (_) => onStatus(option),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: PageList(
            children: [
              if (employee != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: InputChip(
                    avatar: const Icon(Icons.person_outline, size: 17),
                    label: Text(employee!.name),
                    onDeleted: onClearEmployee,
                    deleteButtonTooltipMessage: 'Show all employees',
                  ),
                ),
              Caption(
                status == VisitStatus.pending
                    ? 'WAITING FOR YOUR REVIEW'
                    : status.label.toUpperCase(),
                bold: true,
              ),
              if (visits.isEmpty)
                EmptyMessage('No ${status.name} visits to display.'),
              for (final visit in visits)
                Panel(
                  onTap: () => openVisit(context, data, visit),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: title(visit.fullOutlet, size: 14)),
                          if (!visit.needsAttention) ...[
                            const SizedBox(width: 6),
                            StatusPill.visit(visit.status),
                          ],
                        ],
                      ),
                      if (visit.needsAttention) ...[
                        const SizedBox(height: 5),
                        StatusPill.mismatch,
                      ],
                      const SizedBox(height: 5),
                      Caption(
                        '${visit.employee.name} · ${shortDate(visit.createdAt)}, ${visit.start} · ${visit.photos.length} ${visit.photos.length == 1 ? 'photo' : 'photos'}',
                      ),
                    ],
                  ),
                ),
              const Note(
                'You can see only visits from employees assigned to you.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class VisitDetailPage extends StatefulWidget {
  const VisitDetailPage({super.key, required this.data, required this.visit});
  final FieldForceData data;
  final Visit visit;

  @override
  State<VisitDetailPage> createState() => _VisitDetailPageState();
}

class _VisitDetailPageState extends State<VisitDetailPage> {
  Visit get visit => widget.visit;
  bool _navigating = false;
  bool _saving = false;

  Future<void> _outcome(Visit updated) async {
    _navigating = true;
    await openPage<bool>(
      context,
      VisitOutcomePage(visit: updated, data: widget.data),
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _approve() async {
    if (_navigating || _saving) return;
    setState(() => _saving = true);
    try {
      final updated = await widget.data.decide(visit, ReviewAction.approve);
      if (mounted) await _outcome(updated);
    } on ApiException catch (e) {
      if (mounted) _failed(e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _failed(ApiException e) {
    notify(context, e.message);
    // Someone else changed the visit: show the latest state.
    if (e.status == 409) {
      widget.data.load();
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _decisionForm(ReviewAction action) async {
    if (_navigating || _saving) return;
    _navigating = true;
    final updated = await openPage<Visit>(
      context,
      _DecisionForm(data: widget.data, visit: visit, action: action),
    );
    if (!mounted) return;
    _navigating = false;
    if (updated != null) await _outcome(updated);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar('Visit #${visit.id}'),
    body: PageList(
      children: [
        if (visit.needsAttention)
          Panel(
            color: const Color(0xFF47251B),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: salmon, size: 18),
                    SizedBox(width: 6),
                    Expanded(
                      child: Caption(
                        'Location check flagged',
                        color: salmon,
                        bold: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final flag in visit.flags)
                  Caption(flag.message, color: textMain),
              ],
            ),
          ),
        _VisitHeader(visit: visit, detail: true),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title('Photos', size: 14),
              const SizedBox(height: 9),
              if (visit.photos.isEmpty) const Caption('No photos attached.'),
              Row(
                children: [
                  for (final photo in visit.photos.take(3))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: _EvidenceTile(photo: photo),
                      ),
                    ),
                  for (var i = visit.photos.length; i < 3; i++) const Spacer(),
                ],
              ),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title('Location', size: 14),
              const SizedBox(height: 8),
              SchematicMap(
                height: 130,
                markers: [
                  MapMarker(
                    'Visit',
                    .05,
                    .06,
                    visit.mismatch ? salmon : lightBlue,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Caption(
                visit.geo?.coordinates ?? 'No GPS location recorded',
                color: textMain,
                bold: true,
              ),
              if (visit.area != null) Caption(visit.area!),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title('Timestamps', size: 14),
              TextRow(
                'Visit started',
                '${shortDate(visit.createdAt)}, ${visit.start}',
              ),
              if (visit.geo case final geo?)
                TextRow('GPS reading', clock(geo.at), divider: true),
              TextRow('Submitted', visit.submitted, divider: true),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title('Description', size: 14),
              const SizedBox(height: 5),
              if (visit.summary.isNotEmpty) Caption(visit.summary),
              if (visit.contact != null) Caption('Met ${visit.contact}'),
              Caption(visit.description, color: textMain),
            ],
          ),
        ),
        Note(
          visit.can(ReviewAction.approve)
              ? 'If approved, this visit counts towards eligible field visits and sales value.'
              : 'This visit is flagged. Escalate it to Admin, send it back or reject it.',
          icon: Icons.info_outline,
        ),
      ],
    ),
    bottomNavigationBar: ActionBar(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (visit.can(ReviewAction.approve))
            primary(
              _saving ? 'Approving…' : 'Approve',
              _saving ? null : _approve,
            )
          else if (visit.can(ReviewAction.escalate))
            primary(
              'Escalate to Admin',
              () => _decisionForm(ReviewAction.escalate),
              color: orange,
            ),
          if (visit.can(ReviewAction.approve) &&
              visit.can(ReviewAction.escalate))
            TextButton(
              onPressed: () => _decisionForm(ReviewAction.escalate),
              child: const Text('Escalate to Admin'),
            )
          else
            const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: visit.can(ReviewAction.correction)
                      ? () => _decisionForm(ReviewAction.correction)
                      : null,
                  child: const Text(
                    'Request correction',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: _rejectStyle(),
                  onPressed: visit.can(ReviewAction.reject)
                      ? () => _decisionForm(ReviewAction.reject)
                      : null,
                  child: const Text('Reject'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

ButtonStyle _rejectStyle() => OutlinedButton.styleFrom(
  foregroundColor: salmon,
  side: const BorderSide(color: Color(0xFF824C3B)),
);

class _EvidenceTile extends StatelessWidget {
  const _EvidenceTile({required this.photo});
  final Photo photo;

  Widget _image({BoxFit fit = BoxFit.cover}) => Image.network(
    photo.url,
    fit: fit,
    errorBuilder: (_, _, _) =>
        const Center(child: Icon(Icons.broken_image_outlined, color: muted)),
    loadingBuilder: (context, child, progress) => progress == null
        ? child
        : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
  );

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(6),
    onTap: () => showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(photo.label),
        content: SizedBox(
          width: 360,
          height: 360,
          child: _image(fit: BoxFit.contain),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: AspectRatio(aspectRatio: 1, child: _image()),
        ),
        const SizedBox(height: 5),
        Text(
          photo.label,
          maxLines: 2,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _VisitHeader extends StatelessWidget {
  const _VisitHeader({
    required this.visit,
    this.detail = false,
    this.subtitle,
    this.flagged = false,
  });
  final Visit visit;
  final bool detail, flagged;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: title(visit.outlet, size: 15)),
            const SizedBox(width: 6),
            if (flagged)
              StatusPill.mismatch
            else
              StatusPill.visit(visit.status),
          ],
        ),
        const SizedBox(height: 4),
        Caption(
          subtitle ??
              (detail && visit.summary.isNotEmpty
                  ? visit.summary
                  : 'Visit #${visit.id} · ${visit.employee.name}'),
        ),
        if (detail) ...[
          const SizedBox(height: 10),
          const Divider(height: 1, color: line),
          const SizedBox(height: 10),
          Row(
            children: [
              Initials(visit.employee.initials, size: 34),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title(visit.employee.name, size: 13),
                    Caption('Market Executive · ${visit.employee.code}'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

class _DecisionForm extends StatefulWidget {
  const _DecisionForm({
    required this.data,
    required this.visit,
    required this.action,
  });
  final FieldForceData data;
  final Visit visit;
  final ReviewAction action;

  @override
  State<_DecisionForm> createState() => _DecisionFormState();
}

class _DecisionFormState extends State<_DecisionForm> {
  final _form = GlobalKey<FormState>();
  final _notes = TextEditingController();
  String? _reason;
  bool _saving = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final updated = await widget.data.decide(
        widget.visit,
        widget.action,
        reasonCode: _reasons[widget.action]![_reason],
        notes: _notes.text,
      );
      if (mounted) Navigator.of(context).pop(updated);
    } on ApiException catch (e) {
      if (!mounted) return;
      notify(context, e.message);
      if (e.status == 409) {
        widget.data.load();
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visit = widget.visit;
    final status = widget.action.status;
    final (
      pageTitle,
      groupLabel,
      choices,
      fieldLabel,
      placeholder,
      button,
    ) = switch (status) {
      VisitStatus.correction => (
        'Request correction',
        'Reason *',
        _reasons[ReviewAction.correction]!.keys.toList(),
        'What should ${visit.employee.firstName} fix? *',
        'The invoice photo is blurred. Please take it again.',
        'Send back to ${visit.employee.firstName}',
      ),
      VisitStatus.rejected => (
        'Reject visit',
        'Reason *',
        _reasons[ReviewAction.reject]!.keys.toList(),
        'Explain your decision *',
        'The same order was already submitted earlier.',
        'Reject visit',
      ),
      VisitStatus.escalated => (
        'Escalate to Admin',
        'What is the problem? *',
        _reasons[ReviewAction.escalate]!.keys.toList(),
        'Details *',
        'Explain what Admin should check.',
        'Send to Admin',
      ),
      _ => throw StateError('A decision form requires a reason.'),
    };
    return Scaffold(
      appBar: pageBar(pageTitle),
      body: Form(
        key: _form,
        child: PageList(
          children: [
            _VisitHeader(
              visit: visit,
              flagged: status == VisitStatus.escalated,
            ),
            title(groupLabel, size: 14),
            FormField<String>(
              validator: (value) => value == null ? 'Select a reason.' : null,
              builder: (field) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Panel(
                    padding: EdgeInsets.zero,
                    child: RadioGroup<String>(
                      groupValue: _reason,
                      onChanged: (value) {
                        field.didChange(value);
                        setState(() => _reason = value);
                      },
                      child: Column(
                        children: [
                          for (final reason in choices)
                            RadioListTile<String>(
                              value: reason,
                              title: Text(
                                reason,
                                style: const TextStyle(fontSize: 14),
                              ),
                              dense: true,
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (field.hasError)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Caption(field.errorText!, color: salmon),
                    ),
                ],
              ),
            ),
            Caption(fieldLabel, color: textMain),
            TextFormField(
              controller: _notes,
              minLines: 3,
              maxLines: 6,
              maxLength: 500,
              decoration: InputDecoration(hintText: placeholder),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Add details for this decision.'
                  : null,
            ),
            if (status == VisitStatus.escalated)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title('Sent with this report', size: 14),
                    const Caption(
                      'Photos, GPS coordinates, timestamps and audit history.',
                    ),
                  ],
                ),
              )
            else
              Note(
                status == VisitStatus.correction
                    ? 'The employee can resubmit after making the requested correction.'
                    : 'A rejected visit cannot be resubmitted in this workflow.',
              ),
          ],
        ),
      ),
      bottomNavigationBar: ActionBar(
        child: status == VisitStatus.rejected
            ? SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: _rejectStyle(),
                  onPressed: _saving ? null : _submit,
                  child: Text(_saving ? 'Sending…' : button),
                ),
              )
            : primary(
                _saving ? 'Sending…' : button,
                _saving ? null : _submit,
                color: status == VisitStatus.escalated ? orange : null,
              ),
      ),
    );
  }
}

class VisitOutcomePage extends StatelessWidget {
  const VisitOutcomePage({super.key, required this.visit, required this.data});
  final Visit visit;
  final FieldForceData data;

  @override
  Widget build(BuildContext context) {
    final first = visit.employee.firstName;
    final (heading, helper, effect, icon, color) = switch (visit.status) {
      VisitStatus.approved => (
        'Visit approved',
        'Decision recorded for $first.',
        'Counts towards eligible field visits and sales value.',
        Icons.check_circle_outline,
        green,
      ),
      VisitStatus.correction => (
        'Sent back to $first',
        'The visit can return after resubmission.',
        'Does not count towards targets until approved.',
        Icons.check_circle_outline,
        salmon,
      ),
      VisitStatus.rejected => (
        'Visit rejected',
        'Decision recorded for $first.',
        'Does not count towards targets.',
        Icons.cancel_outlined,
        muted,
      ),
      VisitStatus.escalated => (
        'With Admin',
        'Escalation recorded for Admin review.',
        'On hold. Does not count towards targets.',
        Icons.check_circle_outline,
        lightBlue,
      ),
      VisitStatus.pending => (
        'Waiting for review',
        'No decision yet.',
        'Does not count towards targets until approved.',
        Icons.hourglass_empty,
        yellow,
      ),
    };
    Color stageColor(String? status) => switch (status) {
      'approved' => green,
      'correction' => salmon,
      'rejected' => muted,
      'escalated' => lightBlue,
      'pending' => yellow,
      _ => muted,
    };
    return Scaffold(
      appBar: pageBar('Visit #${visit.id}'),
      body: PageList(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Column(
              children: [
                Icon(icon, color: color, size: 44),
                const SizedBox(height: 8),
                title(heading, size: 20),
                const SizedBox(height: 4),
                Caption(helper),
              ],
            ),
          ),
          _VisitHeader(visit: visit, subtitle: effect),
          if (visit.photos.isNotEmpty)
            Panel(
              child: Row(
                children: [
                  for (final photo in visit.photos.take(3))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: _EvidenceTile(photo: photo),
                      ),
                    ),
                  for (var i = visit.photos.length; i < 3; i++) const Spacer(),
                ],
              ),
            ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title('Audit history'),
                const SizedBox(height: 12),
                for (final event in visit.history)
                  _AuditItem(
                    event.title,
                    '${event.by} · ${shortDate(event.time)}, ${clock(event.time)}',
                    color: stageColor(event.status),
                    stages: [
                      if (event.status case final status?)
                        StatusPill.visit(VisitStatusLabel.parse(status)),
                    ],
                    note: event.reasonCode == null && event.note == null
                        ? null
                        : [
                            if (event.reasonCode != null)
                              reasonLabel(event.reasonCode),
                            ?event.note,
                          ].join(': '),
                  ),
              ],
            ),
          ),
          const Note(
            'Audit entries are kept on the server and cannot be changed.',
          ),
        ],
      ),
      bottomNavigationBar: ActionBar(
        child: primary(
          'Back to reviews',
          () => Navigator.of(context).pop(true),
        ),
      ),
    );
  }
}

class _AuditItem extends StatelessWidget {
  const _AuditItem(
    this.label,
    this.actor, {
    required this.color,
    required this.stages,
    this.note,
  });
  final String label, actor;
  final Color color;
  final List<Widget> stages;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 11),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Icon(Icons.circle, color: color, size: 9),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title(label, size: 13),
              Caption(actor),
              const SizedBox(height: 5),
              Wrap(
                spacing: 5,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: stages,
              ),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Caption(note!, color: textMain),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
