import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../face_check.dart';
import '../role_home.dart';
import '../services/session_store.dart';
import '../theme/app_theme.dart';
import '../utils/coming_soon.dart';
import 'face_check_screen.dart';

/// Sign in (PDF page 1). The face check follows when the server asks for it.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _idCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _busy = false; // waiting for the server
  String? _error; // e.g. "Wrong password", from the server

  @override
  void dispose() {
    _idCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // The server checks the password. (The sample data accepts any.)
      final repository = Repository.instance;
      await repository.logIn(_idCtrl.text, _passwordCtrl.text);
      if (!mounted) return;
      if (!FaceCheck.required) {
        await repository.verifyFace(null); // no selfie: just opens the session
        SessionStore.instance.employee.value = await repository.getEmployee();
        if (mounted) AppSession.openSignedIn(Navigator.of(context));
        return;
      }
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const FaceCheckScreen()));
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.primary,
      // Slivers are scrollable pieces. SliverFillRemaining stretches the dark
      // panel to the bottom, but the page still scrolls on small phones.
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: _Header()),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Employee or Team Lead ID, or email'),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _idCtrl,
                      validator: _required,
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 14),
                    const Text('Password'),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: true, // shows dots instead of letters
                      validator: _required,
                      onFieldSubmitted: (_) => _continue(), // Enter key
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () =>
                            showComingSoon(context, 'Password reset'),
                        child: const Text('Forgot password?'),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: AppColors.correction),
                        ),
                      ),
                    FilledButton(
                      onPressed: _busy ? null : _continue,
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Sign in'),
                    ),
                    const SizedBox(height: 14),
                    const _Notice(),
                    const Spacer(), // pushes the version text to the bottom
                    const SizedBox(height: 16),
                    const Text(
                      'v1.2 · Market Executives and Team Leads',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.location_on_outlined,
                color: AppColors.primaryLight,
                size: 28,
              ),
            ),
            const Text(
              'FieldForce',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
            ),
            const Text(
              'Sign in to log attendance and visits, or to manage your team.',
            ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Icon(Icons.error_outline, size: 18, color: AppColors.textSecondary),
          Expanded(
            child: Text(
              'Use the ID and password your admin gave you. Location is shared '
              'only while you are checked in.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
