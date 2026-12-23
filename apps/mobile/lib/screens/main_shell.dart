import 'package:material_ui/material_ui.dart';

import 'attendance_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'targets_screen.dart';
import 'visits_screen.dart';
import '../widgets/fitted_tab_labels.dart';

/// The "shell" is the frame that stays on screen after login:
/// a body that changes + the bottom navigation bar with 5 tabs.
///
/// It is a StatefulWidget because it has to REMEMBER which tab is selected
/// (_currentIndex) and redraw when you tap a different tab.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0; // 0 = Home, 1 = Visits, ... 4 = Profile

  void _openTab(int index) => setState(() => _currentIndex = index);

  // One body widget per tab, in the same order as the bottom bar.
  // "late" = build this list the first time it's used (it needs _openTab).
  late final List<Widget> _tabs = [
    HomeScreen(onOpenTab: _openTab),
    const VisitsScreen(),
    const AttendanceScreen(),
    const TargetsScreen(),
    ProfileScreen(onOpenTab: _openTab),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack keeps every tab alive and just shows one of them,
      // so scroll positions / typed text are not lost when switching tabs.
      body: IndexedStack(index: _currentIndex, children: _tabs),
      // Five labels share a phone's width: keep each on one line.
      bottomNavigationBar: FittedTabLabels(
        labels: const [
          'Home',
          'Visits',
          'Attendance',
          'Performance',
          'Profile',
        ],
        style: const TextStyle(fontSize: 11, letterSpacing: 0),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          // setState (inside _openTab) tells Flutter "data changed, rebuild"
          onDestinationSelected: _openTab,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.location_on_outlined),
              label: 'Visits',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_today_outlined),
              label: 'Attendance',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart),
              label: 'Performance',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}
