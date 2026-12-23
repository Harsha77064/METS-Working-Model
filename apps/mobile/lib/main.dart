import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'data/api_client.dart';
import 'data/api_repository.dart';
import 'data/repository.dart';
import 'data/token_store.dart';
import 'role_home.dart';
import 'team_lead/ui.dart' as team_lead;
import 'theme/app_theme.dart';

/// Every Dart program starts at main(). runApp() puts our root widget on screen.
void main() {
  // With a server address, use the server. Without one, keep the sample data.
  if (apiBaseUrl.isNotEmpty) {
    final tokens = SecureTokenStore();
    Repository.instance = ApiRepository(
      ApiClient(baseUrl: apiBaseUrl, tokens: tokens),
    );
    AppSession.connect(tokens);
  }
  runApp(const FieldForceApp());
}

/// Root widget of the app.
///
/// Employees and Team Leads use the same app. The sign-in decides which
/// interface opens (see role_home.dart); the colours follow that interface.
class FieldForceApp extends StatelessWidget {
  const FieldForceApp({super.key, this.home = const StartScreen()});

  /// First screen. Tests pass MainShell() here to skip the login.
  final Widget home;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: AppSession.role,
      builder: (context, role, _) => MaterialApp(
        title: 'FieldForce',
        navigatorKey: AppSession.navigator,
        debugShowCheckedModeBanner: false, // hides the red "DEBUG" ribbon
        theme: role == 'team_lead' ? team_lead.appTheme() : AppTheme.dark,
        home: home,
      ),
    );
  }
}
