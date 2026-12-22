import 'package:material_ui/material_ui.dart';

import '../services/session_store.dart';
import '../theme/app_theme.dart';
import '../utils/coming_soon.dart';
import '../utils/formatters.dart';
import '../widgets/info_row.dart';
import '../widgets/status_chip.dart';
import 'login_screen.dart';
import 'salary_screen.dart';

/// Profile tab (PDF page 11).
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.onOpenTab});

  final ValueChanged<int> onOpenTab; // same callback idea as HomeScreen

  Future<void> _logOut(BuildContext context) async {
    final navigator = Navigator.of(context);
    // Deletes the login token and forgets this employee's data.
    await SessionStore.instance.logOut();
    // Removes every open screen, so "back" can't return to the app.
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final employee = SessionStore.instance.current;
    const line = Divider(height: 1, color: AppColors.cardBorder);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          color: AppColors.card,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                spacing: 6,
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: AppColors.primary,
                    child: Text(
                      employee.initials,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    employee.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${employee.role} · ${employee.employeeId}',
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            spacing: 12,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Column(
                    children: [
                      InfoRow(label: 'Team Lead', value: employee.teamLead),
                      line,
                      InfoRow(label: 'Territory', value: employee.territory),
                      line,
                      InfoRow(label: 'Mobile', value: employee.mobile),
                      line,
                      InfoRow(
                        label: 'Joined',
                        value: formatDate(employee.joined),
                      ),
                    ],
                  ),
                ),
              ),
              const _LocationCard(),
              Card(
                // Clip keeps the tap ripple inside the rounded corners
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    _MenuRow(
                      label: 'Attendance history',
                      onTap: () => onOpenTab(2), // Attendance tab
                    ),
                    line,
                    _MenuRow(
                      label: 'Salary statements',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SalaryScreen()),
                      ),
                    ),
                    line,
                    _MenuRow(
                      label: 'Change password',
                      onTap: () => showComingSoon(context, 'Change password'),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  foregroundColor: AppColors.correction,
                  side: const BorderSide(color: AppColors.correction),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => _logOut(context),
                child: const Text('Log out'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Expanded(
                  child: Text(
                    'Location sharing',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                StatusChip(label: 'Consent given', color: AppColors.approved),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Tracked only between check-in and check-out, Mon–Sat '
              '9:00 AM – 7:00 PM, every 5 minutes. Visible to your Team Lead '
              'and HR. Never tracked after check-out.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => showComingSoon(context, 'Tracking policy'),
              child: const Text('View tracking policy'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            const Icon(Icons.chevron_right, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}
