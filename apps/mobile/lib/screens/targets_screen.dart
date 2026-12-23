import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../models/target.dart';
import '../services/resource.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/pills.dart';
import '../widgets/resource_view.dart';

/// Performance tab (PDF page 8): sales ring, assigned targets, weekly bars.
class TargetsScreen extends StatefulWidget {
  const TargetsScreen({super.key});

  @override
  State<TargetsScreen> createState() => _TargetsScreenState();
}

class _TargetsScreenState extends State<TargetsScreen> {
  static final _month = DateTime(DateTime.now().year, DateTime.now().month);
  final _report = Resource<TargetReport>(
    () => Repository.instance.getTargets(_month),
  );

  @override
  void dispose() {
    _report.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Targets',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        actions: [MonthPill(formatMonth(_month))],
      ),
      body: ResourceView(
        resource: _report,
        builder: (context, report) => RefreshIndicator(
          onRefresh: () => refreshAll(context, [_report]),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _SalesCard(report: report),
              const SizedBox(height: 12),
              _AssignedCard(targets: report.targets),
              const SizedBox(height: 12),
              if (report.visitsPerWeek.isNotEmpty)
                WeeklyVisitsCard(weeks: report.visitsPerWeek),
            ],
          ),
        ),
      ),
    );
  }
}

class _SalesCard extends StatelessWidget {
  const _SalesCard({required this.report});

  final TargetReport report;

  /// Days from today until the end of the target month.
  int get _daysLeft {
    final month = report.month;
    final now = DateTime.now();
    // Day 0 of the next month = the last day of this month
    final lastDay = DateTime.utc(month.year, month.month + 1, 0);
    final today = DateTime.utc(now.year, now.month, now.day);
    return max(0, lastDay.difference(today).inDays);
  }

  @override
  Widget build(BuildContext context) {
    final sales = report.sales;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            SizedBox(
              width: 92,
              height: 92,
              child: Stack(
                fit: StackFit.expand, // the ring fills the whole box
                children: [
                  CircularProgressIndicator(
                    value: sales.progress,
                    strokeWidth: 11,
                    strokeCap: StrokeCap.round,
                    color: AppColors.primaryLight,
                    backgroundColor: AppColors.cardBorder,
                  ),
                  Center(
                    child: Text(
                      '${(sales.progress * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    sales.label,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                  Text.rich(
                    TextSpan(
                      text: formatLakh(sales.achieved),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                      children: [
                        TextSpan(
                          text: ' of ${formatLakh(sales.goal)}',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'On track · $_daysLeft days left',
                    style: const TextStyle(
                      color: AppColors.approved,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssignedCard extends StatelessWidget {
  const _AssignedCard({required this.targets});

  final List<Target> targets;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Row(
              children: [
                Expanded(
                  child: Text(
                    'Assigned targets',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(
                  Icons.lock_outline,
                  size: 13,
                  color: AppColors.textSecondary,
                ),
                SizedBox(width: 4),
                Text(
                  'Set by Team Lead',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            for (final target in targets) _TargetRow(target: target),
          ],
        ),
      ),
    );
  }
}

class _TargetRow extends StatelessWidget {
  const _TargetRow({required this.target});

  final Target target;

  @override
  Widget build(BuildContext context) {
    String show(int n) => target.isMoney ? formatLakh(n) : '$n';

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  target.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${show(target.achieved)} / ${show(target.goal)} ${target.unit}'
                    .trim(),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: target.progress,
            minHeight: 7,
            borderRadius: BorderRadius.circular(4),
            // Orange when the goal is almost reached
            color: target.progress >= 0.9
                ? AppColors.accent
                : AppColors.primaryLight,
            backgroundColor: AppColors.cardBorder,
          ),
        ],
      ),
    );
  }
}

/// A bar chart made of plain Containers, so no chart package is needed.
/// Copes with no weeks at all and with weeks that all have zero visits
/// (a fresh account), which used to give NaN bar heights.
class WeeklyVisitsCard extends StatelessWidget {
  const WeeklyVisitsCard({super.key, required this.weeks});

  final Map<String, int> weeks;

  @override
  Widget build(BuildContext context) {
    final highest = weeks.isEmpty ? 0 : weeks.values.reduce(max);
    // Zero-visit weeks still get a thin bar so the chart's floor is visible.
    double barHeight(int visits) =>
        highest == 0 ? 2 : max(2, 90 * visits / highest);
    const small = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Visits per week',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            if (weeks.isEmpty)
              const Text(
                'No visits recorded yet.',
                style: TextStyle(color: AppColors.textSecondary),
              )
            else
              Row(
                crossAxisAlignment:
                    CrossAxisAlignment.end, // bars share a floor
                spacing: 12,
                children: [
                  for (final MapEntry(key: week, value: visits)
                      in weeks.entries)
                    Expanded(
                      child: Column(
                        children: [
                          Text('$visits', style: small),
                          const SizedBox(height: 4),
                          Container(
                            height: barHeight(visits),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            week,
                            style: small.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
