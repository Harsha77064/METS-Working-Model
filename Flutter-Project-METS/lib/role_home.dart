import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'data/repository.dart';
import 'data/token_store.dart';
import 'screens/login_screen.dart';
import 'screens/main_shell.dart';
import 'services/session_store.dart';
import 'team_lead/api.dart' as tl;
import 'team_lead/shell.dart';

/// One app, two interfaces. After sign-in the server says who the user is:
///  - "team_lead" opens the Team Lead interface (lib/team_lead/),
///  - "executive" opens the employee interface (lib/screens/).
class AppSession {
  AppSession._();

  /// Lets code outside the widget tree (such as an ended session) change
  /// the screen.
  static final navigator = GlobalKey<NavigatorState>();

  /// The interface on screen: null on the sign-in screens. The app's colours
  /// follow it, because each interface has its own theme.
  static final role = ValueNotifier<String?>(null);

  /// Talks to the server for the Team Lead screens. null without a server
  /// (the sample data only has the employee interface).
  static tl.Api? teamLeadApi;

  /// Called once at start when the app has a server address.
  static void connect(TokenStore tokens) {
    teamLeadApi = tl.Api(baseUrl: apiBaseUrl, tokens: SharedTokenStore(tokens))
      ..onSignedOut = () =>
          showLogin(notice: 'Your session ended. Please sign in again.');
  }

  /// The interface for [role]. Set [role] on [AppSession.role] first.
  static Widget homeFor(String role) {
    final api = teamLeadApi;
    if (role == 'team_lead' && api != null) {
      return TeamLeadShell(api: api, onLoggedOut: showLogin);
    }
    return const MainShell();
  }

  /// Opens the interface for the user who just signed in. Without a server
  /// there is only the employee interface.
  static void openSignedIn(NavigatorState navigator) {
    if (teamLeadApi != null) {
      openHome(Repository.instance.signedInRole);
      return;
    }
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const MainShell()),
      (_) => false,
    );
  }

  /// Opens the interface for [role] and removes the sign-in screens, so
  /// "back" can't return to them.
  static void openHome(String signedIn) {
    role.value = signedIn;
    navigator.currentState?.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => homeFor(signedIn)),
      (_) => false,
    );
  }

  /// Back to sign-in, for example after logout.
  static void showLogin({String? notice}) {
    role.value = null;
    SessionStore.instance.clear();
    final navigator = AppSession.navigator.currentState;
    if (navigator == null) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
    if (notice != null) {
      ScaffoldMessenger.maybeOf(navigator.context)
          ?.showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  /// The role of a saved session that is still valid, or null when the user
  /// has to sign in. Loads the employee's details for the employee screens.
  static Future<String?> restore() async {
    final api = teamLeadApi;
    if (api == null) return null; // sample data: always sign in
    final saved = await api.restoreRole();
    try {
      if (saved == 'executive') {
        SessionStore.instance.employee.value = await Repository.instance
            .getEmployee();
      } else if (saved != 'team_lead') {
        return null; // admins and unknown roles sign in elsewhere
      }
    } catch (_) {
      return null;
    }
    role.value = saved;
    return saved;
  }
}

/// The first screen: reopens the saved session's interface, or shows sign-in.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  late final _start = AppSession.restore();

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _start,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final role = snapshot.data;
      return role == null ? const LoginScreen() : AppSession.homeFor(role);
    },
  );
}

/// Gives the Team Lead screens the same secure tokens as the employee
/// screens, so there is one sign-in and one logout.
class SharedTokenStore implements tl.TokenStore {
  SharedTokenStore(this._tokens);

  final TokenStore _tokens;

  @override
  Future<({String? access, String? refresh})> read() async =>
      (access: await _tokens.read(), refresh: await _tokens.readRefresh());

  @override
  Future<void> save({required String access, required String refresh}) =>
      _tokens.save(access, refresh: refresh);

  @override
  Future<void> clear() => _tokens.delete();
}
