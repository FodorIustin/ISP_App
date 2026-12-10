import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/admin_providers.dart';
import '../../widgets/auth_widgets.dart';
import 'admin_widgets.dart';

/// The admin area (Profile → Admin; admins only): requests, people, sensitive
/// countries, the admin log.
class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingAccountsProvider).value?.length;
    final people = ref.watch(peopleProvider).value?.length;
    final sensitive = ref.watch(sensitiveCountriesProvider).value?.length;

    return AdminPage(
      title: 'Admin',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Entry(
            icon: Icons.how_to_reg_outlined,
            title: 'Requests',
            subtitle: 'People waiting for approval',
            badge: pending,
            highlight: (pending ?? 0) > 0,
            onTap: () => context.push('/admin/requests'),
          ),
          const SizedBox(height: 10),
          _Entry(
            icon: Icons.groups_outlined,
            title: 'People',
            subtitle: 'Roles, reviewers, suspend or remove',
            badge: people,
            onTap: () => context.push('/admin/people'),
          ),
          const SizedBox(height: 10),
          _Entry(
            icon: Icons.shield_outlined,
            title: 'Sensitive countries',
            subtitle: 'The map shows only a total there',
            badge: sensitive,
            onTap: () => context.push('/admin/sensitive-countries'),
          ),
          const SizedBox(height: 10),
          _Entry(
            icon: Icons.history,
            title: 'Admin log',
            subtitle: 'Who did what, and when',
            onTap: () => context.push('/admin/log'),
          ),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
    this.highlight = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final int? badge;
  final bool highlight;

  @override
  Widget build(BuildContext context) => AdminCard(
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, color: AuthColors.royalBlue),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xff0f1923))),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 12, color: AuthColors.grey)),
                ],
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: highlight ? const Color(0xffF9B625) : const Color(0xfff0efec),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('$badge',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xff0f1923))),
              ),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right, color: Color(0xffbbbbbb)),
          ],
        ),
      );
}
