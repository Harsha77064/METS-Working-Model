import 'dart:typed_data';

import 'package:fieldforce/models/visit.dart';
import 'package:fieldforce/widgets/photo_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The image a tile draws, or null when it shows only its colored box.
ImageProvider? _tileImage(WidgetTester tester) {
  final box = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(PhotoTile),
          matching: find.byType(Container),
        )
        .first,
  );
  return (box.decoration! as BoxDecoration).image?.image;
}

Future<void> _show(WidgetTester tester, VisitPhoto photo) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SizedBox(width: 100, child: PhotoTile(photo: photo, index: 0)),
    ),
  ),
);

void main() {
  testWidgets('a photo stored on the server is loaded from its link', (
    tester,
  ) async {
    await _show(
      tester,
      const VisitPhoto(
        'Shop front',
        url: 'https://api.test/files/visit-photo/7',
      ),
    );
    final image = _tileImage(tester);
    expect(image, isA<NetworkImage>());
    expect(
      (image! as NetworkImage).url,
      'https://api.test/files/visit-photo/7',
    );
  });

  testWidgets('a photo just taken shows from memory', (tester) async {
    await _show(tester, VisitPhoto('', bytes: Uint8List.fromList([1, 2, 3])));
    expect(_tileImage(tester), isA<MemoryImage>());
  });

  testWidgets('a sample photo with no image shows only the colored box', (
    tester,
  ) async {
    await _show(tester, const VisitPhoto('Shop front'));
    expect(_tileImage(tester), isNull);
    expect(find.text('Shop front'), findsOneWidget);
  });
}
