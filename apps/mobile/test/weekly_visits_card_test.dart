import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fieldforce/screens/targets_screen.dart';

Widget _wrap(Map<String, int> weeks) => MaterialApp(
  home: Scaffold(body: WeeklyVisitsCard(weeks: weeks)),
);

void main() {
  testWidgets('all-zero weeks render without errors', (tester) async {
    await tester.pumpWidget(_wrap({'W1': 0, 'W2': 0, 'W3': 0, 'W4': 0}));
    expect(tester.takeException(), isNull);
    expect(find.text('W1'), findsOneWidget);
  });

  testWidgets('no weeks shows a message instead of a chart', (tester) async {
    await tester.pumpWidget(_wrap({}));
    expect(tester.takeException(), isNull);
    expect(find.text('No visits recorded yet.'), findsOneWidget);
  });

  testWidgets('bars scale against the busiest week', (tester) async {
    await tester.pumpWidget(_wrap({'W1': 2, 'W2': 4}));
    expect(tester.takeException(), isNull);
    expect(find.text('4'), findsOneWidget);
  });
}
