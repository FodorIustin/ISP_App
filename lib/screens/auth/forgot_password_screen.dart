import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/account_providers.dart';
import '../../services/auth_service.dart';
import '../../widgets/auth_widgets.dart';

/// Sends Firebase's password reset email. The answer is the same whether or not the
/// email has an account, so nobody can use this screen to find out who is a member.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _loading = false;
  String? _error;
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_email.text.trim().isEmpty || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _sent = false;
    });
    String? error;
    try {
      await ref.read(authServiceProvider).sendPasswordReset(_email.text);
    } catch (e) {
      error = AuthMessages.reset(errorCodeOf(e)); // null for "no such account" too
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = error;
      _sent = error == null;
    });
  }

  void _back() => context.canPop() ? context.pop() : context.go('/sign-in');

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Reset your password',
      subtitle: "Enter your account's email. We'll send you a link to choose a new password.",
      onBack: _back,
      children: [
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _send(),
          decoration: authInputDecoration('Email'),
        ),
        const SizedBox(height: 16),
        if (_error != null) ...[AuthMessage(_error!), const SizedBox(height: 16)],
        if (_sent) ...[
          const AuthMessage(AuthMessages.resetSent, isError: false),
          const SizedBox(height: 16),
        ],
        PrimaryButton(
          label: _sent ? 'Send again' : 'Send link',
          loading: _loading,
          onPressed: _email.text.trim().isEmpty ? null : _send,
        ),
        const SizedBox(height: 12),
        Center(child: SecondaryButton(label: 'Back to sign in', onPressed: () => context.go('/sign-in'))),
      ],
    );
  }
}
