import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/account.dart';
import '../../providers/admin_providers.dart';
import '../../providers/city_providers.dart';
import '../../widgets/auth_widgets.dart';
import 'admin_widgets.dart';

/// People waiting for approval (email confirmed), oldest first, with Approve and
/// Decline. Below, sign-ups whose email is not confirmed yet (only Decline; they are
/// deleted automatically after 7 days). Updates live when another admin acts.
class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingAccountsProvider);
    final unconfirmed = ref.watch(unconfirmedAccountsProvider).value ?? const <Account>[];

    return AdminPage(
      title: 'Requests',
      body: pending.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const AdminEmpty('Requests could not be loaded.'),
        data: (list) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (list.isEmpty)
              const AdminEmpty('No one is waiting for approval.')
            else
              for (final a in list) ...[
                RequestCard(account: a, key: ValueKey(a.uid)),
                const SizedBox(height: 10),
              ],
            if (unconfirmed.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Email not confirmed yet',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xff0f1923))),
              const SizedBox(height: 4),
              const Text(
                'They can\'t be approved until they click the link in their email. '
                'Accounts not confirmed within 7 days are deleted automatically.',
                style: TextStyle(fontSize: 12, color: AuthColors.grey, height: 1.4),
              ),
              const SizedBox(height: 10),
              for (final a in unconfirmed) ...[
                RequestCard(account: a, key: ValueKey(a.uid), unconfirmed: true),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// One request: who, from where, since when; Approve / Decline.
class RequestCard extends ConsumerStatefulWidget {
  const RequestCard({super.key, required this.account, this.unconfirmed = false});

  final Account account;
  final bool unconfirmed;

  @override
  ConsumerState<RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends ConsumerState<RequestCard> {
  bool _busy = false;

  Future<void> _approve() async {
    setState(() => _busy = true);
    final a = widget.account;
    await runAdminAction(context, () => ref.read(adminServiceProvider).approve(a.uid),
        done: '${a.name} is approved.');
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _decline() async {
    final a = widget.account;
    final ok = await confirmAction(
      context,
      title: 'Decline ${a.name}?',
      message: 'Their account and everything they entered will be deleted. '
          'They can sign up again later.',
      confirmLabel: 'Decline',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    await runAdminAction(context, () => ref.read(adminServiceProvider).decline(a.uid),
        done: '${a.name} was declined.');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.account;
    final city = ref.watch(cityCatalogProvider).value?.find(a.countryCode, a.cityId)?.name;
    final place = [countryOf(a), ?city].join(' · ');

    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(a.name.isEmpty ? '(no name)' : a.name,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xff0f1923))),
          const SizedBox(height: 2),
          SelectableText(a.email, style: const TextStyle(fontSize: 13, color: AuthColors.teal)),
          const SizedBox(height: 8),
          _Line(Icons.place_outlined, place),
          _Line(Icons.translate, a.language),
          _Line(Icons.event_outlined, 'Signed up ${formatDate(a.createdAt)}'),
          if (a.consentAt != null)
            _Line(Icons.check_circle_outline, 'Consent given ${formatDate(a.consentAt)}'),
          const SizedBox(height: 12),
          if (_busy)
            const Center(
                child: SizedBox(
                    width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _decline,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AuthColors.error,
                      side: const BorderSide(color: AuthColors.error),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Decline'),
                  ),
                ),
                if (!widget.unconfirmed) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _approve,
                      style: FilledButton.styleFrom(
                        backgroundColor: AuthColors.royalBlue,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: const Text('Approve'),
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          children: [
            Icon(icon, size: 14, color: AuthColors.grey),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12, color: Color(0xff444444)))),
          ],
        ),
      );
}
