import '../data/json.dart';

/// One month's salary statement.
class Payslip {
  const Payslip({
    required this.month,
    required this.creditedOn,
    required this.accountEnding,
    required this.earnings,
    required this.deductions,
    required this.paidDays,
    required this.workingDays,
  });

  final DateTime month;
  final DateTime creditedOn;
  final String accountEnding; // last 4 digits only
  final Map<String, int> earnings; // {"Basic + HRA": 22000, ...}
  final Map<String, int> deductions;
  final int paidDays;
  final int workingDays;

  /// Calculated, so it can never disagree with the lines above it.
  int get netPay => _sum(earnings) - _sum(deductions);

  static int _sum(Map<String, int> lines) =>
      lines.values.fold(0, (total, amount) => total + amount);

  factory Payslip.fromJson(JsonMap json) => Payslip(
    month: json.date('month'),
    creditedOn: json.date('credited_on'),
    accountEnding: json.text('account_ending'),
    earnings: json.amounts('earnings'),
    deductions: json.amounts('deductions'),
    paidDays: json.number('paid_days'),
    workingDays: json.number('working_days'),
  );
}
