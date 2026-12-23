import 'package:material_ui/material_ui.dart';

import '../models/attendance.dart';
import '../models/visit.dart';
import '../theme/app_theme.dart';

/// Small colored pill like "Correction" / "Pending" / "Approved".
/// Used on Home, Visits list and Visit detail — that's why it lives in
/// widgets/ (reusable) instead of inside one screen file.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, required this.color});

  /// Convenience constructor: pick label + color from a VisitStatus.
  /// [label] lets a screen override the text, e.g. "Correction requested".
  factory StatusChip.forVisit(VisitStatus status, {String? label}) {
    final color = switch (status) {
      VisitStatus.draft => AppColors.primaryLight,
      VisitStatus.pending => AppColors.pending,
      VisitStatus.approved => AppColors.approved,
      VisitStatus.correction => AppColors.correction,
      VisitStatus.rejected => AppColors.rejected,
    };
    return StatusChip(label: label ?? status.label, color: color);
  }

  factory StatusChip.forAttendance(AttendanceStatus status) =>
      StatusChip(label: status.label, color: attendanceColor(status));

  static Color attendanceColor(AttendanceStatus status) => switch (status) {
    AttendanceStatus.present => AppColors.approved,
    AttendanceStatus.late => AppColors.pending,
    AttendanceStatus.leave => AppColors.primaryLight,
    AttendanceStatus.absent => AppColors.correction,
  };

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15), // faded background
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
