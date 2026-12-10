import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/account_providers.dart';
import '../../services/auth_service.dart';
import '../../widgets/auth_widgets.dart';

/// After sign-up: the person must click the link in the email Firebase sent. Then
/// "I've confirmed" (or simply coming back to the app) asks Firebase, and the server
/// turns the account into a request for the admins. The router then moves on.
class ConfirmEmailScreen extends ConsumerStatefulWidget {
  const ConfirmEmailScreen({super.key});

  @override
  ConsumerState<ConfirmEmailScreen> createState() => _ConfirmEmailScreenState();
}

class _ConfirmEmailScreenState extends ConsumerState<ConfirmEmailScreen>
    with WidgetsBindingObserver {
  static const _resendWait = 60; // seconds between two emails

  bool _checking = false;
  String? _message;
  bool _messageIsError = false;
  int _waitLeft = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  // back from the mail app: maybe the link was just clicked
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check(quiet: true);
  }

  void _show(String? text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  Future<void> _check({bool quiet = false}) async {
    if (_checking) return;
    setState(() => _checking = !quiet);
    try {
      final confirmed = await ref.read(authServiceProvider).checkEmailConfirmed();
      // confirmed: the router moves on by itself once the server has answered
      if (!confirmed && !quiet) {
        _show('Not confirmed yet. Open the link in the email first (check your spam folder too).',
            error: true);
      }
    } catch (e) {
      if (!quiet) {
        final offline = errorCodeOf(e) == 'network-request-failed';
        _show(offline ? AuthMessages.offline : AuthMessages.generic, error: true);
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _resend() async {
    if (_waitLeft > 0) return;
    try {
      await ref.read(authServiceProvider).sendConfirmationEmail();
      _show('We sent the email again.');
      _startWait();
    } catch (e) {
      final code = errorCodeOf(e);
      _show(code == 'too-many-requests' ? AuthMessages.tooMany : AuthMessages.signUp(code), error: true);
    }
  }

  void _startWait() {
    setState(() => _waitLeft = _resendWait);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _waitLeft -= 1);
      if (_waitLeft <= 0) t.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    final email = ref.read(sessionProvider).user?.email ?? 'your email';
    return AuthPage(
      icon: Icons.mark_email_unread_outlined,
      title: 'Confirm your email',
      subtitle: 'We sent a link to $email. Open it, then come back here.',
      children: [
        if (_message != null) ...[
          AuthMessage(_message!, isError: _messageIsError),
          const SizedBox(height: 16),
        ],
        PrimaryButton(label: "I've confirmed my email", loading: _checking, onPressed: _check),
        const SizedBox(height: 12),
        Center(
          child: SecondaryButton(
            label: _waitLeft > 0 ? 'Send the email again ($_waitLeft s)' : 'Send the email again',
            onPressed: _waitLeft > 0 ? null : _resend,
          ),
        ),
        Center(
          child: SecondaryButton(
            label: 'Wrong email? Sign out',
            onPressed: () => ref.read(authServiceProvider).signOut(),
          ),
        ),
      ],
    );
  }
}
