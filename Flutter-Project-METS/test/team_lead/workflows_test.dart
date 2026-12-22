import 'package:fieldforce/team_lead/shell.dart';
import 'package:fieldforce/team_lead/models.dart';
import 'package:fieldforce/team_lead/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_backend.dart';

Future<void> tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target.first);
  await tester.tap(target.first);
  await tester.pumpAndSettle();
}

Future<void> tab(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(NavigationDestination, label));
  await tester.pumpAndSettle();
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(410, 880);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<FakeBackend> openApp(WidgetTester tester) async {
  _phone(tester);
  final backend = FakeBackend();
  final api = backend.api();
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(),
      home: TeamLeadShell(api: api, onLoggedOut: () {}),
    ),
  );
  await tester.pumpAndSettle();
  return backend;
}

void main() {
  test('loading reads every screen from the server', () async {
    final backend = FakeBackend();
    final data = FieldForceData(backend.api());
    addTearDown(data.dispose);
    await data.load();
    expect(data.error, isNull);
    expect(data.me.name, 'Priya Sharma');
    expect(data.me.teamId, 1);
    expect(data.employees.map((e) => e.name), ['Ravi Kumar', 'Anita Sharma']);
    expect(data.employees.first.attendance, Attendance.present);
    expect(data.employees.first.planned, 6);
    expect(data.employees.first.sales?.progressText, '₹1.03L / ₹3L');
    expect(data.employees.last.attendance, Attendance.notIn);
    expect(data.count(VisitStatus.pending), 2);
    expect(data.visits.last.needsAttention, isTrue);
    expect(data.visits.last.can(ReviewAction.approve), isFalse);
    expect(data.teamTarget('sales')?.percent, 38);
    expect(data.payrollPeriod, '2026-11');
    expect(data.monthly.single.paidDays, 25);
  });

  test('a decision sends the visit version and reason code', () async {
    final backend = FakeBackend();
    backend.routes['POST /approvals/FV-2/escalate'] = (_) => {
      ...backend.visits[1],
      'status': 'escalated',
      'allowed_actions': <String>[],
    };
    final data = FieldForceData(backend.api());
    addTearDown(data.dispose);
    await data.load();
    final flagged = data.visits.firstWhere((v) => v.id == 'FV-2');
    final updated = await data.decide(
      flagged,
      ReviewAction.escalate,
      reasonCode: 'location_mismatch',
      notes: '  Photo is far from the outlet. ',
    );
    expect(backend.calls('POST', '/approvals/FV-2/escalate').single.json, {
      'expected_version': 3,
      'reason_code': 'location_mismatch',
      'notes': 'Photo is far from the outlet.',
    });
    expect(updated.status, VisitStatus.escalated);
    expect(data.count(VisitStatus.escalated), 1);
    expect(data.count(VisitStatus.pending), 1);
  });

  testWidgets('home shows the team from the server', (tester) async {
    await openApp(tester);
    expect(find.text('Priya Sharma'), findsOneWidget);
    expect(find.text('Team Lead · Hyderabad West'), findsOneWidget);
    expect(find.text('Review 2 pending visits'), findsOneWidget);
    expect(find.text('/ 12 planned'), findsOneWidget);
    expect(find.text('38%'), findsOneWidget);
    expect(find.text('Ravi Kumar · GPS accuracy was low'), findsOneWidget);
  });

  testWidgets('approving a visit updates the review list', (tester) async {
    final backend = await openApp(tester);
    await tap(tester, 'Review 2 pending visits');
    await tap(tester, 'Om Sai Stores, Kondapur');
    expect(find.text('Visit #FV-1'), findsOneWidget);
    await tap(tester, 'Approve');
    expect(find.text('Visit approved'), findsOneWidget);
    expect(backend.calls('POST', '/approvals/FV-1/approve').single.json, {
      'expected_version': 1,
    });
    await tap(tester, 'Back to reviews');
    expect(find.text('Pending · 1'), findsOneWidget);
  });

  testWidgets(
    'a flagged visit cannot be approved and escalation needs a reason',
    (tester) async {
      final backend = await openApp(tester);
      backend.routes['POST /approvals/FV-2/escalate'] = (_) => {
        ...backend.visits[1],
        'status': 'escalated',
        'allowed_actions': <String>[],
      };
      await tap(tester, 'Review 2 pending visits');
      await tap(tester, 'New Bharat Traders');
      expect(find.text('Approve'), findsNothing);
      await tap(tester, 'Escalate to Admin');
      await tap(tester, 'Send to Admin');
      expect(find.text('Select a reason.'), findsOneWidget);
      await tap(tester, 'Location does not match');
      await tester.enterText(find.byType(TextFormField), 'Check the GPS.');
      await tap(tester, 'Send to Admin');
      expect(find.text('With Admin'), findsOneWidget);
      expect(backend.calls('POST', '/approvals/FV-2/escalate').single.json, {
        'expected_version': 3,
        'reason_code': 'location_mismatch',
        'notes': 'Check the GPS.',
      });
    },
  );

  testWidgets('a payroll hold needs remarks and is sent once', (tester) async {
    final backend = await openApp(tester);
    await tab(tester, 'Performance');
    await tap(tester, 'Verify monthly performance');
    expect(find.text('0 of 1 submitted'), findsOneWidget);
    await tap(tester, 'Ravi Kumar');
    await tap(tester, 'Hold for review');
    await tap(tester, 'Submit recommendation');
    expect(find.text('Add remarks for a change or hold.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Check two absences.');
    await tap(tester, 'Submit recommendation');
    expect(backend.calls('POST', '/payroll/recommendations').single.json, {
      'employee_id': 3,
      'period': '2026-11',
      'choice': 'hold',
      'remarks': 'Check two absences.',
    });
    expect(find.text('1 of 1 submitted'), findsOneWidget);
    expect(
      find.text('Recommendation for Ravi Kumar submitted'),
      findsOneWidget,
    );
  });

  testWidgets('the team page filters by attendance', (tester) async {
    await openApp(tester);
    await tab(tester, 'Team');
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('Anita Sharma'), findsOneWidget);
    await tap(tester, 'Not in');
    expect(find.text('Ravi Kumar'), findsNothing);
    expect(find.text('Anita Sharma'), findsOneWidget);
  });

  testWidgets('tab labels stay on one line on a small phone with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final api = FakeBackend().api();
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: TeamLeadShell(api: api, onLoggedOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
    final home = tester.getSize(find.text('Home').last).height;
    for (final label in ['Reviews', 'Team', 'Performance', 'Profile']) {
      expect(tester.getSize(find.text(label).last).height, home, reason: label);
    }
  });
}
