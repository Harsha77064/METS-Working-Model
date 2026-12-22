import 'package:material_ui/material_ui.dart';

/// Message for buttons whose feature isn't built yet.
void showComingSoon(BuildContext context, String feature) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('$feature — coming soon')));
}
