import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/account_providers.dart';
import '../services/admin_service.dart' show adminErrorMessage;
import '../services/auth_service.dart';
import '../widgets/auth_widgets.dart';

/// What deleting an account removes, as the person reads it before confirming.
const deleteAccountExplanation = [
  'Your account and profile, with your photo',
  'Your messages and the photos you sent in chats',
  'Your one-to-one conversations (for the other person too)',
  'Your lesson progress',
];

/// Profile → Delete my account. Says what goes, asks for the password, then the server
/// deletes everything (functions/accounts/delete.js) and the app returns to Sign in.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    final session = ref.read(sessionProvider);
    final service = ref.read(authServiceProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    session.expectOwnDeletion();
    try {
      await service.deleteMyAccount(_password.text);
    } on FirebaseAuthException catch (e) {
      session.cancelOwnDeletion();
      if (mounted) setState(() => _error = AuthMessages.reauth(e.code));
      return;
    } catch (e) {
      session.cancelOwnDeletion();
      if (mounted) setState(() => _error = adminErrorMessage(e));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    session.ownDeletionDone();
    await service.signOut();
    if (mounted) context.go('/sign-in');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Delete my account'),
        backgroundColor: Colors.white,
        foregroundColor: AuthColors.royalBlue,
        surfaceTintColor: Colors.white,
        elevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          children: [
            const Text('This deletes, for good:',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xff0f1923))),
            const SizedBox(height: 10),
            for (final line in deleteAccountExplanation)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(Icons.remove_circle_outline, size: 16, color: AuthColors.error),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(line, style: const TextStyle(fontSize: 14, height: 1.35))),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            const Text(
              'Documents you uploaded stay available to ISP teachers, without your name. '
              'This can\'t be undone; you can sign up again later as a new person.',
              style: TextStyle(fontSize: 13, color: AuthColors.grey, height: 1.4),
            ),
            const SizedBox(height: 24),
            const Text('Enter your password to confirm',
                style: TextStyle(fontSize: 13, color: Color(0xff0f1923))),
            const SizedBox(height: 8),
            PasswordField(
              controller: _password,
              showRules: false,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _delete(),
            ),
            if (_error != null) ...[const SizedBox(height: 16), AuthMessage(_error!)],
            const SizedBox(height: 24),
            SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: _password.text.isEmpty || _busy ? null : _delete,
                style: FilledButton.styleFrom(
                  backgroundColor: AuthColors.error,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Delete my account', style: TextStyle(fontSize: 15)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
