import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/account.dart';
import '../../providers/admin_providers.dart';
import '../../providers/city_providers.dart';
import '../../widgets/auth_widgets.dart';
import 'admin_widgets.dart';
import 'people_screen.dart' show tagsFor;

/// One member: their details; role, reviewer flag, suspend / unsuspend, remove.
/// The server refuses anything that would leave ISP without an admin, and the
/// message it gives is shown as it is.
class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({super.key, required this.uid});
  final String uid;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    await runAdminAction(context, action, done: done);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setRole(Account a, AccountRole role, bool self) async {
    if (role == a.role) return;
    if (self && a.role == AccountRole.admin) {
      final ok = await confirmAction(context,
          title: 'Stop being an admin?',
          message: 'You will lose access to the admin screens. Another admin can give it back.',
          confirmLabel: 'Change my role',
          destructive: true);
      if (!ok) return;
    } else if (role == AccountRole.admin) {
      final ok = await confirmAction(context,
          title: 'Make ${a.name} an admin?',
          message: 'Admins approve people, change roles, suspend and remove accounts.',
          confirmLabel: 'Make admin');
      if (!ok) return;
    }
    final service = ref.read(adminServiceProvider);
    await _run(() => service.setRole(a.uid, role), '${a.name} is now ${roleLabel(role).toLowerCase()}.');
  }

  Future<void> _setReviewer(Account a, bool value) {
    final service = ref.read(adminServiceProvider);
    return _run(() => service.setReviewer(a.uid, value),
        value ? '${a.name} is now a content reviewer.' : '${a.name} is no longer a reviewer.');
  }

  Future<void> _suspend(Account a) async {
    final ok = await confirmAction(context,
        title: 'Suspend ${a.name}?',
        message: 'They can\'t use the app until you lift the suspension. '
            'Nothing is deleted; they are left off the map meanwhile.',
        confirmLabel: 'Suspend',
        destructive: true);
    if (!ok) return;
    final service = ref.read(adminServiceProvider);
    await _run(() => service.suspend(a.uid), '${a.name} is suspended.');
  }

  Future<void> _unsuspend(Account a) {
    final service = ref.read(adminServiceProvider);
    return _run(() => service.unsuspend(a.uid), '${a.name} can use the app again.');
  }

  Future<void> _remove(Account a) async {
    final ok = await confirmAction(context,
        title: 'Remove ${a.name}?',
        message: 'Their account, profile, photo, messages and one-to-one conversations are '
            'deleted for good. Documents they uploaded stay. This can\'t be undone.',
        confirmLabel: 'Remove',
        destructive: true);
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final service = ref.read(adminServiceProvider);
    final removed = await runAdminAction(context, () => service.remove(a.uid), done: '${a.name} was removed.');
    if (!mounted) return;
    setState(() => _busy = false);
    if (removed) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider(widget.uid));
    final myUid = ref.watch(adminServiceProvider).myUid;
    return AdminPage(
      title: 'Person',
      body: account.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const AdminEmpty('This account could not be loaded.'),
        data: (a) => a == null
            ? const AdminEmpty('This account no longer exists.')
            : _body(a, self: a.uid == myUid),
      ),
    );
  }

  Widget _body(Account a, {required bool self}) {
    final city = ref.watch(cityCatalogProvider).value?.find(a.countryCode, a.cityId)?.name;
    final suspended = a.status == AccountStatus.suspended;
    return AbsorbPointer(
      absorbing: _busy,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AdminCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(self ? '${a.name} (you)' : a.name,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xff0f1923))),
                    ),
                    Wrap(spacing: 4, children: tagsFor(a)),
                  ],
                ),
                const SizedBox(height: 4),
                SelectableText(a.email, style: const TextStyle(fontSize: 13, color: AuthColors.teal)),
                const SizedBox(height: 10),
                _Detail('Country', countryOf(a)),
                if (city != null) _Detail('City', city),
                _Detail('Language', a.language),
                _Detail('Signed up', formatDate(a.createdAt)),
                if (a.approvedAt != null) _Detail('Approved', formatDate(a.approvedAt)),
                if (a.consentAt != null) _Detail('Consent', formatDate(a.consentAt)),
              ],
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: 16),
          const _Heading('Role'),
          SegmentedButton<AccountRole>(
            segments: [
              for (final r in AccountRole.values) ButtonSegment(value: r, label: Text(roleLabel(r))),
            ],
            selected: {a.role},
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: AuthColors.royalBlue,
              selectedForegroundColor: Colors.white,
              foregroundColor: AuthColors.royalBlue,
              backgroundColor: Colors.white,
              side: const BorderSide(color: AuthColors.border),
            ),
            onSelectionChanged: (s) => _setRole(a, s.first, self),
          ),
          const SizedBox(height: 6),
          const Text(
            'Leaders will run their country\'s group; admins manage people. '
            'The last admin can\'t be changed.',
            style: TextStyle(fontSize: 12, color: AuthColors.grey, height: 1.4),
          ),
          const SizedBox(height: 16),
          AdminCard(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Content reviewer', style: TextStyle(fontSize: 14)),
              subtitle: const Text('Checks translations and documents',
                  style: TextStyle(fontSize: 12, color: AuthColors.grey)),
              value: a.reviewer,
              activeThumbColor: Colors.white,
              activeTrackColor: AuthColors.royalBlue,
              inactiveThumbColor: AuthColors.grey,
              inactiveTrackColor: const Color(0xffeeeeee),
              trackOutlineColor: const WidgetStatePropertyAll(AuthColors.border),
              onChanged: (v) => _setReviewer(a, v),
            ),
          ),
          const SizedBox(height: 24),
          if (self)
            const Text(
              'To delete your own account, use Profile → Delete my account.',
              style: TextStyle(fontSize: 12, color: AuthColors.grey, height: 1.4),
            )
          else ...[
            OutlinedButton.icon(
              onPressed: () => suspended ? _unsuspend(a) : _suspend(a),
              icon: Icon(suspended ? Icons.lock_open : Icons.block, size: 18),
              label: Text(suspended ? 'Lift suspension' : 'Suspend'),
              style: OutlinedButton.styleFrom(
                foregroundColor: suspended ? AuthColors.royalBlue : const Color(0xffDD7D1B),
                side: BorderSide(color: suspended ? AuthColors.royalBlue : const Color(0xffDD7D1B)),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => _remove(a),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Remove account'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AuthColors.error,
                side: const BorderSide(color: AuthColors.error),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xff0f1923))),
      );
}

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 90,
                child: Text(label, style: const TextStyle(fontSize: 12, color: AuthColors.grey))),
            Expanded(child: Text(value, style: const TextStyle(fontSize: 13, color: Color(0xff0f1923)))),
          ],
        ),
      );
}
