import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/admin_providers.dart';
import '../../widgets/auth_widgets.dart';
import 'admin_widgets.dart';

/// Who did what, newest first (the last 200 entries). Written only by the server.
class AdminLogScreen extends ConsumerWidget {
  const AdminLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(adminLogProvider);
    return AdminPage(
      title: 'Admin log',
      body: log.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const AdminEmpty('The log could not be loaded.'),
        data: (list) => list.isEmpty
            ? const AdminEmpty('Nothing yet.')
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final e = list[i];
                  return AdminCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.describe(),
                            style: const TextStyle(fontSize: 13, color: Color(0xff0f1923), height: 1.35)),
                        const SizedBox(height: 4),
                        Text(formatDate(e.at, time: true),
                            style: const TextStyle(fontSize: 11, color: AuthColors.grey)),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
