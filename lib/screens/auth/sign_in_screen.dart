import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/account_providers.dart';
import '../../services/auth_service.dart';
import '../../widgets/auth_widgets.dart';

/// Email + password. Where the person goes next is decided by the router from their
/// account's state (lib/services/session_routes.dart), not here.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  String? _error;

  /// e.g. "Your account has been deleted." (shown once)
  String? _notice;

  @override
  void initState() {
    super.initState();
    _notice = ref.read(sessionProvider).takeNotice();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _canSubmit => _email.text.trim().isNotEmpty && _password.text.isNotEmpty;

  Future<void> _signIn() async {
    if (!_canSubmit || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).signIn(_email.text, _password.text);
      // the router moves on once the account is known
    } catch (e) {
      if (mounted) setState(() => _error = AuthMessages.signIn(errorCodeOf(e)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Sign in',
      subtitle: 'Welcome back to ISP',
      children: [
        if (_notice != null) ...[AuthMessage(_notice!, isError: false), const SizedBox(height: 16)],
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                decoration: authInputDecoration('Email'),
              ),
              const SizedBox(height: 16),
              PasswordField(
                controller: _password,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _signIn(),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: SecondaryButton(
            label: 'Forgot password?',
            onPressed: () => context.push('/forgot-password', extra: _email.text.trim()),
          ),
        ),
        if (_error != null) ...[AuthMessage(_error!), const SizedBox(height: 16)],
        const SizedBox(height: 8),
        PrimaryButton(label: 'Sign in', loading: _loading, onPressed: _canSubmit ? _signIn : null),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text("New to ISP?", style: TextStyle(color: AuthColors.grey)),
            SecondaryButton(label: 'Create an account', onPressed: () => context.go('/sign-up')),
          ],
        ),
        Center(
          child: SecondaryButton(label: 'Language', onPressed: () => context.go('/language')),
        ),
      ],
    );
  }
}
