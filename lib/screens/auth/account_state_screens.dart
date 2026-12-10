import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/account_providers.dart';
import '../../widgets/auth_widgets.dart';

/// Email confirmed, waiting for an admin. The session watches the account, so the
/// app moves on by itself the moment the person is approved.
class WaitingApprovalScreen extends ConsumerWidget {
  const WaitingApprovalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.read(sessionProvider).account?.name ?? '';
    return AuthPage(
      icon: Icons.hourglass_top_rounded,
      title: name.isEmpty ? 'Thank you!' : 'Thank you, $name!',
      subtitle: 'Your email is confirmed. An ISP admin will review your request. '
          "You can close the app: once you're approved, it opens straight to the home screen.",
      children: [
        Center(
          child: SecondaryButton(
            label: 'Sign out',
            onPressed: () => ref.read(authServiceProvider).signOut(),
          ),
        ),
      ],
    );
  }
}

class SuspendedScreen extends ConsumerWidget {
  const SuspendedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AuthPage(
      icon: Icons.block_rounded,
      title: 'Your account is suspended',
      subtitle: "You can't use ISPapp for now. If you think this is a mistake, please "
          'contact your ISP leader.',
      children: [
        Center(
          child: SecondaryButton(
            label: 'Sign out',
            onPressed: () => ref.read(authServiceProvider).signOut(),
          ),
        ),
      ],
    );
  }
}

/// The account no longer exists: the request was declined, or the account was removed.
/// (Both look the same to the app, and nothing about the person is kept to tell them
/// apart.) The person is already signed out.
class DeclinedScreen extends ConsumerWidget {
  const DeclinedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AuthPage(
      icon: Icons.info_outline_rounded,
      title: 'This account is no longer active',
      subtitle: "Your request wasn't approved, or the account was removed. Your details "
          'have been deleted. If you have questions, please contact your ISP leader.',
      children: [
        PrimaryButton(
          label: 'OK',
          onPressed: () => ref.read(sessionProvider).acknowledgeRemoved(),
        ),
      ],
    );
  }
}
