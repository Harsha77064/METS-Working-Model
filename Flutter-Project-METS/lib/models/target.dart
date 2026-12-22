import '../data/json.dart';

/// One monthly goal set by the Team Lead, e.g. "Field visits 58 / 120".
class Target {
  const Target({
    required this.label,
    required this.achieved,
    required this.goal,
    this.isMoney = false,
    this.unit = '',
  });

  final String label;
  final int achieved;
  final int goal;
  final bool isMoney; // true = show as rupees
  final String unit; // e.g. "days"

  /// 0.0 to 1.0, used by the progress bars.
  double get progress => goal == 0 ? 0 : (achieved / goal).clamp(0.0, 1.0);

  factory Target.fromJson(JsonMap json) => Target(
    label: json.text('label'),
    achieved: json.number('achieved'),
    goal: json.number('goal'),
    isMoney: json.flag('is_money'),
    unit: json.optionalText('unit'),
  );
}

/// Everything on the Performance tab for one month.
class TargetReport {
  const TargetReport({
    required this.month,
    required this.sales,
    required this.targets,
    required this.visitsPerWeek,
  });

  final DateTime month; // first day of the month
  final Target sales; // the big ring
  final List<Target> targets;
  final Map<String, int> visitsPerWeek; // {"W45": 24, ...}, oldest first

  factory TargetReport.fromJson(JsonMap json) => TargetReport(
    month: json.date('month'),
    sales: Target.fromJson(json.object('sales')),
    targets: readList(json.list('targets'), Target.fromJson),
    visitsPerWeek: {
      for (final (week, visits) in readList(
        json.list('visits_per_week'),
        (w) => (w.text('week'), w.number('visits')),
      ))
        week: visits,
    },
  );
}

/// The two numbers at the top of Home.
class HomeSummary {
  const HomeSummary({
    required this.visitsDoneToday,
    required this.visitsPlannedToday,
    required this.sales,
  });

  final int visitsDoneToday;
  final int visitsPlannedToday;
  final Target sales; // this month's sales target

  factory HomeSummary.fromJson(JsonMap json) => HomeSummary(
    visitsDoneToday: json.number('visits_done_today'),
    visitsPlannedToday: json.number('visits_planned_today'),
    sales: Target.fromJson(json.object('sales')),
  );
}
