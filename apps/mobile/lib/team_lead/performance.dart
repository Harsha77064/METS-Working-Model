import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'models.dart';
import 'overview.dart';
import 'ui.dart';

class TargetsPage extends StatelessWidget {
  const TargetsPage({super.key, required this.data, required this.onMonthly});
  final FieldForceData data;
  final VoidCallback onMonthly;

  @override
  Widget build(BuildContext context) {
    final main = data.teamTarget('sales') ?? data.teamTargets.firstOrNull;
    final others = data.teamTargets.where((t) => t != main).toList();
    final ranked = [...data.employees]
      ..sort(
        (a, b) => (b.target(main?.metric ?? '')?.fraction ?? 0).compareTo(
          a.target(main?.metric ?? '')?.fraction ?? 0,
        ),
      );
    final now = DateTime.now();
    final daysLeft = DateUtils.getDaysInMonth(now.year, now.month) - now.day;
    return Column(
      children: [
        ColoredBox(
          color: surface,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(child: title('Team targets', size: 24)),
                StatusPill(monthLabel(data.targetPeriod), textMain, line),
              ],
            ),
          ),
        ),
        Expanded(
          child: PageList(
            children: [
              if (main == null)
                const EmptyMessage('No targets are set for this month.')
              else
                Panel(
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 82,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CircularProgressIndicator(
                              value: main.fraction,
                              color: lightBlue,
                              backgroundColor: line,
                              strokeWidth: 8,
                              strokeCap: StrokeCap.round,
                            ),
                            Center(child: title('${main.percent}%', size: 19)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 17),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Caption('Team ${main.label.toLowerCase()}'),
                            Text(
                              '${main.format(main.achieved)} of ${main.format(main.target)}',
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Caption(
                              '$daysLeft ${daysLeft == 1 ? 'day' : 'days'} left',
                              color: green,
                              bold: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (others.isNotEmpty)
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title('Team targets'),
                      for (final target in others)
                        ProgressMetric(
                          target.label,
                          target.progressText,
                          target.fraction,
                        ),
                    ],
                  ),
                ),
              if (main != null)
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title('${main.label} by employee'),
                      for (final employee in ranked)
                        if (employee.target(main.metric) case final t?)
                          ProgressMetric(
                            employee.name,
                            t.progressText,
                            t.fraction,
                            color: t.fraction < .5 ? orange : lightBlue,
                          ),
                    ],
                  ),
                ),
              const Note(
                'Only approved and eligible visits count towards targets.',
                icon: Icons.info_outline,
              ),
              primary('Verify monthly performance', onMonthly),
            ],
          ),
        ),
      ],
    );
  }
}

class MonthlyPage extends StatefulWidget {
  const MonthlyPage({super.key, required this.data, required this.onBack});
  final FieldForceData data;
  final VoidCallback onBack;
  @override
  State<MonthlyPage> createState() => _MonthlyPageState();
}

class _MonthlyPageState extends State<MonthlyPage> {
  String? _submittedName;

  Future<void> _review(EmployeeMonth month) async {
    final result = await openPage<bool>(
      context,
      _PayrollPage(data: widget.data, month: month),
    );
    if (mounted && result == true) {
      setState(() => _submittedName = month.employee.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final submitted = data.recommendationsSubmitted;
    final total = data.monthly.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: surface,
          child: Row(
            children: [
              BackButton(onPressed: widget.onBack),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: title('Monthly performance', size: 20),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: PageList(
            children: [
              if (_submittedName != null)
                Semantics(
                  liveRegion: true,
                  child: Panel(
                    color: const Color(0xFF163629),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.check_circle_outline,
                          color: green,
                          size: 20,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Caption(
                            'Recommendation for $_submittedName submitted',
                            color: green,
                            bold: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Panel(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: title(monthLabel(data.payrollPeriod))),
                        Caption('$submitted of $total submitted'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: total == 0 ? 0 : submitted / total,
                      minHeight: 6,
                      color: lightBlue,
                      backgroundColor: line,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ],
                ),
              ),
              if (total == 0)
                const EmptyMessage('No employees to verify for this month.'),
              for (final month in data.monthly)
                EmployeeTile(
                  employee: month.employee,
                  subtitle:
                      '${month.achievementPct.round()}% of targets achieved',
                  trailing: month.recommendation != null
                      ? StatusPill.submitted
                      : StatusPill.toVerify,
                  onTap: () => _review(month),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PayrollPage extends StatefulWidget {
  const _PayrollPage({required this.data, required this.month});
  final FieldForceData data;
  final EmployeeMonth month;
  @override
  State<_PayrollPage> createState() => _PayrollPageState();
}

class _PayrollPageState extends State<_PayrollPage> {
  final _form = GlobalKey<FormState>();
  final _remarks = TextEditingController();
  PayrollChoice _choice = PayrollChoice.calculated;
  bool _saving = false;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.data.recommend(widget.month, _choice, _remarks.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) notify(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final month = widget.month;
    final submitted = month.recommendation;
    return Scaffold(
      appBar: pageBar(
        month.employee.name,
        trailing: Caption(monthLabel(month.period)),
      ),
      body: Form(
        key: _form,
        child: PageList(
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title('Attendance'),
                  const SizedBox(height: 9),
                  AttendanceCounts(month.attendance),
                  const SizedBox(height: 7),
                  TextRow(
                    'Paid days',
                    '${month.paidDays} of ${month.scheduledDays}',
                    divider: true,
                  ),
                ],
              ),
            ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title('Targets'),
                  if (month.targets.isEmpty)
                    const Caption('No targets were set for this month.'),
                  for (final target in month.targets)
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
                  title('Visits'),
                  TextRow('Approved and counted', '${month.approved}'),
                  TextRow(
                    'Rejected, not counted',
                    '${month.rejected}',
                    divider: true,
                  ),
                ],
              ),
            ),
            if (submitted == null) ...[
              title('Payroll recommendation *', size: 14),
              Panel(
                padding: EdgeInsets.zero,
                child: RadioGroup<PayrollChoice>(
                  groupValue: _choice,
                  onChanged: (choice) {
                    if (choice != null) setState(() => _choice = choice);
                  },
                  child: Column(
                    children: [
                      for (final choice in PayrollChoice.values)
                        RadioListTile<PayrollChoice>(
                          value: choice,
                          title: Text(
                            choice.label,
                            style: const TextStyle(fontSize: 14),
                          ),
                          dense: true,
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),
              ),
              const Caption(
                'Remarks (required for a change or hold)',
                color: textMain,
              ),
              TextFormField(
                controller: _remarks,
                minLines: 3,
                maxLines: 6,
                maxLength: 500,
                decoration: const InputDecoration(hintText: 'Add your remarks'),
                validator: (value) =>
                    _choice != PayrollChoice.calculated &&
                        (value?.trim().isEmpty ?? true)
                    ? 'Add remarks for a change or hold.'
                    : null,
              ),
            ] else
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: title('Payroll recommendation', size: 14),
                        ),
                        StatusPill.submitted,
                      ],
                    ),
                    const SizedBox(height: 8),
                    Caption(submitted.choice.label, color: textMain),
                    if (submitted.remarks.isNotEmpty)
                      Caption(submitted.remarks),
                  ],
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: ActionBar(
        child: submitted == null
            ? primary(
                _saving ? 'Submitting…' : 'Submit recommendation',
                _saving ? null : _submit,
              )
            : primary(
                'Back to monthly performance',
                () => Navigator.of(context).pop(),
              ),
      ),
    );
  }
}
