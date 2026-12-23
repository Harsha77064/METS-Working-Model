import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fieldforce/data/repository.dart';
import 'package:fieldforce/data/sample_data.dart';
import 'package:fieldforce/data/sample_repository.dart';
import 'package:fieldforce/main.dart';
import 'package:fieldforce/models/geo_tag.dart';
import 'package:fieldforce/models/visit.dart';
import 'package:fieldforce/screens/main_shell.dart';
import 'package:fieldforce/services/device_service.dart';
import 'package:fieldforce/services/session_store.dart';
import 'package:fieldforce/services/visit_store.dart';

/// Pretend camera and GPS, because tests run on a computer.
class FakeDevice extends DeviceService {
  bool cancelCamera = false;
  bool locationOff = false;

  @override
  Future<Uint8List?> takePhoto({bool selfie = false}) async => cancelCamera
      ? null
      // The smallest possible PNG image: 1 x 1 pixel
      : base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
          'YPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
        );

  @override
  Future<GeoTag> currentLocation() async {
    if (locationOff) throw const DeviceException('Location is off.');
    return GeoTag(
      latitude: 17.4933,
      longitude: 78.3996,
      accuracy: 8,
      time: DateTime.now(),
      place: 'Kukatpally',
      address: 'KPHB Colony, Kukatpally',
    );
  }
}

/// Sample data whose visits can't be loaded or saved the first time.
class FlakyRepository extends SampleRepository {
  FlakyRepository() : super(delay: Duration.zero);

  int visitFailures = 1;
  bool saveFails = true;

  @override
  Future<List<Visit>> getVisits() async {
    if (visitFailures-- > 0) {
      throw const ApiException('No internet connection. Please try again.');
    }
    return super.getVisits();
  }

  @override
  Future<Visit> saveVisit(VisitInput input) async {
    if (saveFails) throw const ApiException('The server is taking too long.');
    return super.saveVisit(input);
  }
}

void main() {
  late FakeDevice device;
  late SampleRepository sample;

  setUp(() {
    DeviceService.instance = device = FakeDevice();
    // Fresh sample data with no waiting, and a logged-in employee, so each
    // test starts the same way.
    Repository.instance = sample = SampleRepository(delay: Duration.zero);
    SessionStore.instance.clear();
    SessionStore.instance.employee.value = SampleData.employee;
  });

  testWidgets('App starts on Home and switches tabs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const FieldForceApp(home: MainShell()));
    await tester.pumpAndSettle(); // wait for the data to load

    // All 5 tabs are in the bottom bar.
    for (final label in [
      'Home',
      'Visits',
      'Attendance',
      'Performance',
      'Profile',
    ]) {
      expect(find.text(label), findsWidgets);
    }

    // Visits tab: all 6 visits, then the "Approved" filter leaves 2.
    await tester.tap(find.text('Visits'));
    await tester.pumpAndSettle();
    expect(find.text('Field visits'), findsOneWidget);
    expect(find.text('Lakshmi Agencies, Miyapur'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Approved'));
    await tester.pumpAndSettle();
    expect(find.text('Balaji Kirana, Bachupally'), findsOneWidget);
    expect(find.text('Venkat Stores, JNTU Road'), findsOneWidget);
    expect(find.text('Lakshmi Agencies, Miyapur'), findsNothing);
  });

  testWidgets('Fix & resubmit moves a correction back to pending', (
    WidgetTester tester,
  ) async {
    // Phone-sized screen (390 x 844 logical pixels)
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const FieldForceApp(home: MainShell()));
    await tester.pumpAndSettle(); // wait for the data to load

    // Home -> tap the "Needs your attention" card -> Visit detail
    await tester.tap(find.text('Sri Sai Traders, Kukatpally'));
    await tester.pumpAndSettle();
    expect(find.text('Visit #FV-2291'), findsOneWidget);
    expect(find.text('Correction requested'), findsWidgets);

    // Detail -> Fix & resubmit -> form is pre-filled
    await tester.tap(find.text('Fix & resubmit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit visit #FV-2291'), findsOneWidget);
    expect(find.text('Sri Sai Traders'), findsOneWidget);
    // It keeps its original time and place
    expect(
      find.text('Auto-tagged: Today 11:05 AM · KPHB Colony, Kukatpally'),
      findsOneWidget,
    );

    // Add the missing photo and submit
    await tester.ensureVisible(find.text('Camera'));
    await tester.tap(find.text('Camera'));
    await tester.pump();
    await tester.tap(find.text('Submit for approval'));
    await tester.pumpAndSettle();

    // Back on detail: now pending, with a new history entry
    expect(find.text('Visit #FV-2291'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Resubmitted for approval'), findsOneWidget);
    expect(find.text('Fix & resubmit'), findsNothing);
  });

  testWidgets('New visit form validates, then adds the visit to the list', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const FieldForceApp(home: MainShell()));
    await tester.pumpAndSettle(); // wait for the data to load
    await tester.tap(find.text('Visits'));
    await tester.pumpAndSettle();
    device.locationOff = true;
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('New field visit'), findsOneWidget);

    // Submitting an empty form shows the error messages
    await tester.tap(find.text('Submit for approval'));
    await tester.pump();
    expect(find.text('Enter the outlet name'), findsOneWidget);
    expect(find.text('Required for orders'), findsOneWidget);
    await tester.ensureVisible(find.text('Camera')); // scroll down
    await tester.pump();
    expect(find.text('Add at least 1 photo'), findsOneWidget);

    // Fill it in properly
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Test Kirana');
    await tester.enterText(fields.at(2), '5000');
    await tester.ensureVisible(find.text('Camera'));
    await tester.tap(find.text('Camera'));
    await tester.pump();
    await tester.tap(find.text('Submit for approval'));
    await tester.pumpAndSettle();

    // Without a location it can't be submitted
    expect(find.text('New field visit'), findsOneWidget);
    device.locationOff = false;
    await tester.drag(find.byType(ListView).last, const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5)); // let the message close
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit for approval'));
    await tester.pumpAndSettle();

    // Back on the list, the new visit is at the top as Pending
    expect(find.text('Field visits'), findsOneWidget);
    expect(find.text('Test Kirana, Kukatpally'), findsOneWidget);
  });

  testWidgets('Check in, see it in the attendance log, then check out', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const FieldForceApp(home: MainShell()));
    await tester.pumpAndSettle(); // wait for the data to load

    // The Home quick action opens the New visit form
    await tester.tap(find.text('New visit'));
    await tester.pumpAndSettle();
    expect(find.text('New field visit'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // Opening the check-in screen alone must not check you in
    expect(find.text('Not checked in'), findsOneWidget);
    await tester.tap(find.text('Check in now'));
    await tester.pumpAndSettle();
    expect(find.text('Selfie evidence'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Not checked in'), findsOneWidget);

    await tester.tap(find.text('Check in now'));
    await tester.pumpAndSettle();
    // Cancelling the selfie must not check you in
    device.cancelCamera = true;
    await tester.tap(find.text('Take selfie & check in'));
    await tester.pumpAndSettle();
    expect(find.text('Selfie evidence'), findsOneWidget);
    device.cancelCamera = false;
    await tester.tap(find.text('Take selfie & check in'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Checked in '), findsOneWidget);

    // Attendance tab: this month's log shows today's check-in
    await tester.tap(find.text('Attendance'));
    await tester.pumpAndSettle();
    expect(find.text('In progress · GPS verified'), findsOneWidget);

    // Check out: cancelling changes nothing, confirming ends the day
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Check out'), findsOneWidget);
    await tester.tap(find.text('Check out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, check out'));
    await tester.pumpAndSettle();
    expect(find.text('Checked out'), findsOneWidget);
    expect(find.text('Check out'), findsNothing);
  });

  testWidgets('Login, face check, then Targets, Salary, Profile and log out', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    SessionStore.instance.clear(); // start logged out
    await tester.pumpWidget(const FieldForceApp());
    await tester.pumpAndSettle(); // checks for a saved session first

    // An empty password is refused
    final next = find.text('Sign in');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsNWidgets(2));
    await tester.enterText(find.byType(TextFormField).at(0), 'BDE-10427');
    await tester.enterText(find.byType(TextFormField).at(1), 'anything');
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Start face scan'), findsOneWidget);

    // Closing the camera goes back to the start
    device.cancelCamera = true;
    await tester.tap(find.text('Start face scan'));
    await tester.pumpAndSettle();
    expect(find.text('Start face scan'), findsOneWidget);
    device.cancelCamera = false;

    // A failed match must not offer a way into the app
    sample.faceMatches = false;
    await tester.tap(find.text('Start face scan'));
    await tester.pumpAndSettle();
    expect(find.text('Face not matched'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    sample.faceMatches = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Face matched'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Ravi Kumar'), findsOneWidget);

    await tester.tap(find.text('Performance'));
    await tester.pumpAndSettle();
    expect(find.text('62%'), findsOneWidget);
    expect(find.text('₹1.4L / ₹2L'), findsOneWidget);
    expect(find.text('22 / 24 days'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Salary statements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salary statements'));
    await tester.pumpAndSettle();
    expect(find.text('₹26,563'), findsOneWidget); // same total as the PDF
    await tester.tap(find.text('Oct'));
    await tester.pumpAndSettle();
    expect(find.text('₹26,120'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('FieldForce'), findsOneWidget);
    // Nothing of this employee is left on the phone
    expect(SessionStore.instance.employee.value, isNull);
    expect(VisitStore.instance.visits.hasData, isFalse);
  });

  testWidgets('A spinner shows while the data loads', (tester) async {
    Repository.instance = SampleRepository(delay: const Duration(seconds: 1));
    await tester.pumpWidget(const FieldForceApp(home: MainShell()));
    await tester.pump(); // the first frame starts the loading
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(find.text('Sri Sai Traders, Kukatpally'), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Sri Sai Traders, Kukatpally'), findsOneWidget);
  });

  testWidgets('A failed load shows the reason and Try again works', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final flaky = FlakyRepository();
    Repository.instance = flaky;

    await tester.pumpWidget(const FieldForceApp(home: MainShell()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Visits'));
    await tester.pumpAndSettle();
    expect(
      find.text('No internet connection. Please try again.'),
      findsWidgets,
    );
    await tester.tap(find.text('Try again').last);
    await tester.pumpAndSettle();
    expect(find.text('Lakshmi Agencies, Miyapur'), findsOneWidget);

    // A visit that can't be saved keeps the form open with what was typed
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Test Kirana');
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(find.text('The server is taking too long.'), findsOneWidget);
    expect(find.text('New field visit'), findsOneWidget);
    expect(find.text('Test Kirana'), findsOneWidget);

    flaky.saveFails = false;
    await tester.pump(const Duration(seconds: 5)); // let the message close
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(find.text('Field visits'), findsOneWidget);
    expect(find.text('Test Kirana, Kukatpally'), findsOneWidget);
  });

  testWidgets('Tab labels stay on one line on a small phone with large text', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const FieldForceApp(home: MainShell()));
    await tester.pumpAndSettle();
    final bar = find.byType(NavigationBar);
    Finder label(String text) =>
        find.descendant(of: bar, matching: find.text(text));
    final home = tester.getSize(label('Home')).height;
    for (final text in ['Visits', 'Attendance', 'Performance', 'Profile']) {
      expect(tester.getSize(label(text)).height, home, reason: text);
    }
  });
}
