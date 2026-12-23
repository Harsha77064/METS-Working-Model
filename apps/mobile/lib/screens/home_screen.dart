import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../models/attendance.dart';
import '../models/target.dart';
import '../models/visit.dart';
import '../services/attendance_store.dart';
import '../services/resource.dart';
import '../services/session_store.dart';
import '../services/visit_store.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/resource_view.dart';
import '../widgets/status_chip.dart';
import 'check_in_screen.dart';
import 'new_visit_screen.dart';
import 'salary_screen.dart';
import 'visit_detail_screen.dart';

/// Home tab (PDF page 2).
///
/// Layout from top to bottom:
///   1. Blue header  – greeting, name, team lead, avatar
///   2. Check-in card – overlaps the blue header
///   3. Two stat cards – visits today, monthly target
///   4. Four quick-action buttons
///   5. "Needs your attention" list
///
/// Check-in and visit data live in shared stores, so this screen only
/// listens to them. The two numbers come from the server's summary.
/// Each part shows its own spinner or error, and pulling down reloads all.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onOpenTab});

  /// Lets Home ask the shell to switch tabs (e.g. "My visits" -> Visits tab).
  /// Passing a function down like this is called a "callback".
  final ValueChanged<int> onOpenTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _summary = Resource<HomeSummary>(
    () => Repository.instance.getHomeSummary(),
  );

  @override
  void dispose() {
    _summary.dispose();
    super.dispose();
  }

  Future<void> _refresh() => refreshAll(context, [
    AttendanceStore.instance.today,
    VisitStore.instance.visits,
    _summary,
  ]);

  void _checkIn() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const CheckInScreen()));
  }

  /// Ask first, because checking out by accident would end the work day.
  Future<void> _checkOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Check out now?'),
        content: const Text('This ends your work day.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Yes, check out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await AttendanceStore.instance.checkOut();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
    }
  }

  void _openSalary() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SalaryScreen()));
  }

  void _newVisit() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const NewVisitScreen()));
  }

  void _openVisit(Visit visit) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => VisitDetailScreen(visitId: visit.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // RefreshIndicator = pull the page down to reload it
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(padding: EdgeInsets.zero, children: _buildPage()),
    );
  }

  List<Widget> _buildPage() {
    return [
      // ---- 1 + 2: blue header with the check-in card on top of it ----
      Stack(
        children: [
          // Blue background, only 170 px tall, so the card below
          // sticks out of it (the overlapping look from the design).
          Container(height: 170, color: AppColors.primary),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                children: [
                  const _GreetingHeader(),
                  const SizedBox(height: 20),
                  _CheckInCard(onCheckIn: _checkIn, onCheckOut: _checkOut),
                ],
              ),
            ),
          ),
        ],
      ),

      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ---- 3: stat cards side by side ----
            // IntrinsicHeight + stretch = both cards get the same height
            ResourceView(
              resource: _summary,
              compact: true,
              builder: (context, summary) => IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Expanded = "take an equal share of the row's width"
                    Expanded(child: _VisitsTodayCard(summary: summary)),
                    const SizedBox(width: 12),
                    Expanded(child: _MonthlyTargetCard(sales: summary.sales)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ---- 4: quick actions ----
            Row(
              children: [
                _QuickAction(
                  icon: Icons.add,
                  label: 'New visit',
                  onTap: _newVisit,
                ),
                _QuickAction(
                  icon: Icons.list_alt,
                  label: 'My visits',
                  onTap: () => widget.onOpenTab(1), // Visits tab
                ),
                _QuickAction(
                  icon: Icons.track_changes,
                  label: 'Targets',
                  onTap: () => widget.onOpenTab(3), // Performance tab
                ),
                _QuickAction(
                  icon: Icons.receipt_long,
                  label: 'Salary',
                  onTap: _openSalary,
                ),
              ],
            ),
            const SizedBox(height: 24),

            // ---- 5: needs your attention ----
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Expanded so a long title wraps instead of overflowing
                const Expanded(
                  child: Text(
                    'Needs your attention',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () => widget.onOpenTab(1),
                  child: const Text('See all'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            // Rebuilds when visits change, so a resubmitted visit leaves
            // this list right away.
            ResourceView(
              resource: VisitStore.instance.visits,
              compact: true,
              builder: (context, visits) {
                // Only visits sent back for correction need attention.
                final attention = visits.where((v) => v.needsAttention);
                if (attention.isEmpty) {
                  return const Text(
                    'All caught up!',
                    style: TextStyle(color: AppColors.textSecondary),
                  );
                }
                return Column(
                  children: [
                    for (final v in attention)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _AttentionCard(
                          visit: v,
                          onTap: () => _openVisit(v),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    ];
  }
}

// ======================================================================
// Small private widgets used only by this screen.
// The "_" at the start of a name makes it private to this file.
// Splitting a big build() into small widgets keeps code readable.
// ======================================================================

class _GreetingHeader extends StatelessWidget {
  const _GreetingHeader();

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final employee = SessionStore.instance.current;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_greeting(), style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 2),
              Text(
                employee.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Team Lead: ${employee.teamLead} · ${employee.territory}',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
        CircleAvatar(
          radius: 22,
          backgroundColor: AppColors.background,
          child: Text(
            employee.initials,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _CheckInCard extends StatelessWidget {
  const _CheckInCard({required this.onCheckIn, required this.onCheckOut});

  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ResourceView(
          resource: AttendanceStore.instance.today,
          compact: true,
          builder: _content,
        ),
      ),
    );
  }

  /// today = null when not checked in yet
  Widget _content(BuildContext context, AttendanceDay? today) {
    final employee = SessionStore.instance.current;
    final checkIn = today?.checkIn;
    final checkOut = today?.checkOut;

    // Three situations: not checked in, working, finished for the day.
    final (chip, message) = switch ((checkIn, checkOut)) {
      (null, _) => (
        const StatusChip(label: 'Not checked in', color: AppColors.pending),
        'Shift ${formatMinutes(employee.shiftStart)} – '
            '${formatMinutes(employee.shiftEnd)} · '
            'Location tracking starts at check-in',
      ),
      (final start?, null) => (
        StatusChip(
          label: 'Checked in ${formatTime(start)}',
          color: AppColors.approved,
        ),
        'Location: ${today?.geo?.place ?? 'not recorded'}',
      ),
      (final start?, final end?) => (
        const StatusChip(label: 'Checked out', color: AppColors.textSecondary),
        '${formatTime(start)} – ${formatTime(end)} · '
            '${formatDuration(end.difference(start))} worked',
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Today · ${formatShortDate(DateTime.now())}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            chip,
          ],
        ),
        const SizedBox(height: 8),
        Text(
          message,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        // No button once the day is finished.
        if (checkOut == null) ...[
          const SizedBox(height: 16),
          FilledButton(
            onPressed: checkIn == null ? onCheckIn : onCheckOut,
            child: Text(checkIn == null ? 'Check in now' : 'Check out'),
          ),
        ],
      ],
    );
  }
}

class _VisitsTodayCard extends StatelessWidget {
  const _VisitsTodayCard({required this.summary});

  final HomeSummary summary;

  @override
  Widget build(BuildContext context) {
    return _StatCard(
      title: 'Visits today',
      child: Text.rich(
        // Text.rich lets one line have different styles ("3" big, "/ 6" small)
        TextSpan(
          children: [
            TextSpan(
              text: '${summary.visitsDoneToday} ',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            TextSpan(
              text: '/ ${summary.visitsPlannedToday} planned',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyTargetCard extends StatelessWidget {
  const _MonthlyTargetCard({required this.sales});

  final Target sales;

  @override
  Widget build(BuildContext context) {
    final percent = sales.progress;
    return _StatCard(
      title: 'Monthly target',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${(percent * 100).round()}%',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent,
              minHeight: 6,
              color: AppColors.accent,
              backgroundColor: AppColors.cardBorder,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared frame for the two stat cards: a small grey title + any content.
class _StatCard extends StatelessWidget {
  const _StatCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Card(
          // InkWell adds the tap ripple effect
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                children: [
                  Icon(icon, color: AppColors.primaryLight),
                  const SizedBox(height: 6),
                  Text(label, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AttentionCard extends StatelessWidget {
  const _AttentionCard({required this.visit, required this.onTap});

  final Visit visit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      visit.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  StatusChip.forVisit(visit.status),
                ],
              ),
              if (visit.teamLeadComment != null) ...[
                const SizedBox(height: 6),
                Text(
                  'TL asked: ${visit.teamLeadComment}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
