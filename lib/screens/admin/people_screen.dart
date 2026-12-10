import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/account.dart';
import '../../providers/admin_providers.dart';
import '../../services/city_catalog.dart' show foldForSearch;
import '../../widgets/auth_widgets.dart';
import 'admin_widgets.dart';

enum PeopleFilter { all, admins, leaders, reviewers, suspended }

/// Whether [a] matches the search text (name, email or country) and the filter.
@visibleForTesting
bool peopleMatch(Account a, String query, PeopleFilter filter) {
  final ok = switch (filter) {
    PeopleFilter.all => true,
    PeopleFilter.admins => a.role == AccountRole.admin,
    PeopleFilter.leaders => a.role == AccountRole.leader,
    PeopleFilter.reviewers => a.reviewer,
    PeopleFilter.suspended => a.status == AccountStatus.suspended,
  };
  if (!ok) return false;
  final q = foldForSearch(query.trim());
  if (q.isEmpty) return true;
  return [a.name, a.email, countryOf(a)].any((s) => foldForSearch(s).contains(q));
}

/// Every member (approved and suspended), searchable; tap one to manage them.
class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  String _query = '';
  PeopleFilter _filter = PeopleFilter.all;

  static const _labels = {
    PeopleFilter.all: 'All',
    PeopleFilter.admins: 'Admins',
    PeopleFilter.leaders: 'Leaders',
    PeopleFilter.reviewers: 'Reviewers',
    PeopleFilter.suspended: 'Suspended',
  };

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(peopleProvider);
    return AdminPage(
      title: 'People',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: authInputDecoration('Search by name, email or country',
                  suffixIcon: const Icon(Icons.search, color: AuthColors.grey)),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                for (final f in PeopleFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(_labels[f]!),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                      selectedColor: AuthColors.royalBlue.withValues(alpha: 0.12),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        color: _filter == f ? AuthColors.royalBlue : const Color(0xff444444),
                      ),
                      showCheckmark: false,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: people.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => const AdminEmpty('People could not be loaded.'),
              data: (all) {
                final list = all.where((a) => peopleMatch(a, _query, _filter)).toList();
                if (list.isEmpty) return const AdminEmpty('No one matches.');
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _PersonRow(list[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow(this.a);
  final Account a;

  @override
  Widget build(BuildContext context) => AdminCard(
        onTap: () => context.push('/admin/people/${a.uid}'),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.name.isEmpty ? '(no name)' : a.name,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xff0f1923))),
                  const SizedBox(height: 2),
                  Text('${countryOf(a)} · ${a.email}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AuthColors.grey)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Wrap(spacing: 4, children: tagsFor(a)),
            const Icon(Icons.chevron_right, color: Color(0xffbbbbbb)),
          ],
        ),
      );
}

/// Role, reviewer and suspended labels for a person (teachers get none: the default).
List<Widget> tagsFor(Account a) => [
      if (a.status == AccountStatus.suspended) const AdminTag('Suspended', color: AuthColors.error),
      if (a.role != AccountRole.teacher) AdminTag(roleLabel(a.role)),
      if (a.reviewer) const AdminTag('Reviewer', color: Color(0xff007398)),
    ];
