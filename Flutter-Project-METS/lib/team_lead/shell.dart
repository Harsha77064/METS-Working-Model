import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'field_work.dart';
import 'field_work_data.dart';
import 'models.dart';
import 'overview.dart';
import 'performance.dart';
import 'reviews.dart';
import 'ui.dart';
import '../widgets/fitted_tab_labels.dart';

/// The Team Lead interface: Home, Reviews, Team, Performance and Profile.
/// The app opens it after a Team Lead signs in (see lib/role_home.dart).
enum _Tab { home, reviews, team, performance, profile }

class TeamLeadShell extends StatefulWidget {
  const TeamLeadShell({
    super.key,
    required this.api,
    required this.onLoggedOut,
  });
  final Api api;

  /// Shows the shared sign-in screen after logout.
  final VoidCallback onLoggedOut;

  @override
  State<TeamLeadShell> createState() => _TeamLeadShellState();
}

class _TeamLeadShellState extends State<TeamLeadShell>
    with WidgetsBindingObserver {
  late final _data = FieldForceData(widget.api)..load();
  late final _fieldWork = FieldWorkData(widget.api);
  _Tab _tab = _Tab.home;
  bool _monthly = false;
  VisitStatus _reviewStatus = VisitStatus.pending;
  Employee? _reviewEmployee;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _fieldWork.setForeground(
      lifecycle == null || lifecycle == AppLifecycleState.resumed,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _fieldWork.setForeground(true);
      unawaited(_data.load());
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _fieldWork.setForeground(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _fieldWork.dispose();
    _data.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    _fieldWork.setForeground(false);
    await widget.api.logout();
    if (!mounted) return;
    widget.onLoggedOut();
  }

  void _selectTab(_Tab tab) => setState(() {
    _tab = tab;
    _monthly = false;
    _reviewEmployee = null;
    _reviewStatus = VisitStatus.pending;
  });

  void _reviews({Employee? employee}) => setState(() {
    _tab = _Tab.reviews;
    _reviewEmployee = employee;
    _reviewStatus = VisitStatus.pending;
  });

  void _openMonthly() => setState(() {
    _tab = _Tab.performance;
    _monthly = true;
  });

  Future<void> _openEmployee(Employee employee) async {
    final showReviews = await openPage<bool>(
      context,
      EmployeePage(data: _data, employee: employee),
    );
    if (mounted && showReviews == true) _reviews(employee: employee);
  }

  Future<void> _map() async {
    final employee = await openPage<Employee>(
      context,
      TeamMapPage(data: _data),
    );
    if (mounted && employee != null) _reviews(employee: employee);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _data,
    builder: (context, _) {
      final data = _data;
      if (data.profile == null) {
        return Scaffold(
          body: Center(
            child: data.error == null
                ? const CircularProgressIndicator()
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Caption(data.error!, color: salmon, bold: true),
                        const SizedBox(height: 12),
                        primary('Try again', data.load),
                        TextButton(
                          onPressed: _logout,
                          child: const Text('Sign out'),
                        ),
                      ],
                    ),
                  ),
          ),
        );
      }
      final Widget page = switch (_tab) {
        _Tab.home => HomePage(
          data: data,
          onReviews: () => _reviews(),
          onMap: _map,
          onTargets: () => _selectTab(_Tab.performance),
          onPayroll: _openMonthly,
          fieldWork: _fieldWork,
        ),
        _Tab.reviews => ReviewList(
          data: data,
          status: _reviewStatus,
          employee: _reviewEmployee,
          onStatus: (status) => setState(() => _reviewStatus = status),
          onClearEmployee: () => setState(() => _reviewEmployee = null),
        ),
        _Tab.team => TeamPage(
          data: data,
          onMap: _map,
          onEmployee: _openEmployee,
        ),
        _Tab.performance =>
          _monthly
              ? MonthlyPage(
                  data: data,
                  onBack: () => setState(() => _monthly = false),
                )
              : TargetsPage(data: data, onMonthly: _openMonthly),
        _Tab.profile => ProfilePage(
          data: data,
          onTeam: () => _selectTab(_Tab.team),
          onMonthly: _openMonthly,
          onAttendance: () => openPage<void>(
            context,
            LeadAttendanceReport(data: _fieldWork, profile: data.me),
          ),
          onEmployeeAttendance: () =>
              openPage<void>(context, EmployeeAttendanceDirectory(data: data)),
          onLogout: _logout,
        ),
      };
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (data.error case final error?)
                Material(
                  color: const Color(0xFF48281E),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.cloud_off, color: salmon),
                    title: Text(error, style: const TextStyle(fontSize: 12)),
                    trailing: TextButton(
                      onPressed: data.load,
                      child: const Text('Retry'),
                    ),
                  ),
                ),
              if (data.loading) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: RefreshIndicator(onRefresh: data.load, child: page),
              ),
            ],
          ),
        ),
        // Five labels share a phone's width: keep each on one line.
        bottomNavigationBar: FittedTabLabels(
          labels: const ['Home', 'Reviews', 'Team', 'Performance', 'Profile'],
          style: const TextStyle(fontSize: 11, letterSpacing: 0),
          child: NavigationBar(
            height: 62,
            labelTextStyle: WidgetStateProperty.resolveWith(
              (states) => TextStyle(
                fontSize: 11,
                letterSpacing: 0,
                fontWeight: states.contains(WidgetState.selected)
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
            selectedIndex: _tab.index,
            backgroundColor: surface,
            indicatorColor: const Color(0xFF263252),
            onDestinationSelected: (index) => _selectTab(_Tab.values[index]),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home, color: lightBlue),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.fact_check_outlined),
                selectedIcon: Icon(Icons.fact_check, color: lightBlue),
                label: 'Reviews',
              ),
              NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                selectedIcon: Icon(Icons.groups, color: lightBlue),
                label: 'Team',
              ),
              NavigationDestination(
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart, color: lightBlue),
                label: 'Performance',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person, color: lightBlue),
                label: 'Profile',
              ),
            ],
          ),
        ),
      );
    },
  );
}
