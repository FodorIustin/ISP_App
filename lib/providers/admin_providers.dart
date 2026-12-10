import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/account.dart';
import '../models/admin_log_entry.dart';
import '../services/admin_service.dart';

final adminServiceProvider = Provider<AdminService>((ref) => AdminService());

/// Requests waiting for an admin (oldest first).
final pendingAccountsProvider = StreamProvider.autoDispose<List<Account>>(
  (ref) => ref.watch(adminServiceProvider).pending(),
);

/// Signed up, email not confirmed yet.
final unconfirmedAccountsProvider = StreamProvider.autoDispose<List<Account>>(
  (ref) => ref.watch(adminServiceProvider).unconfirmed(),
);

/// Approved and suspended members, by name.
final peopleProvider = StreamProvider.autoDispose<List<Account>>(
  (ref) => ref.watch(adminServiceProvider).people(),
);

final accountProvider = StreamProvider.autoDispose.family<Account?, String>(
  (ref, uid) => ref.watch(adminServiceProvider).account(uid),
);

final adminLogProvider = StreamProvider.autoDispose<List<AdminLogEntry>>(
  (ref) => ref.watch(adminServiceProvider).log(),
);

final sensitiveCountriesProvider = StreamProvider.autoDispose<List<String>>(
  (ref) => ref.watch(adminServiceProvider).sensitiveCountries(),
);
