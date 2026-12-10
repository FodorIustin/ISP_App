import 'package:cloud_firestore/cloud_firestore.dart';

/// One line of the admin log (`adminLog/{id}`, written only by Cloud Functions).
/// Kept after a person is deleted: only their uid and display name remain.
class AdminLogEntry {
  final String id;
  final String action;
  final String? actorUid;
  final String actorName;
  final String? targetUid;
  final String? targetName;
  final Map<String, dynamic> details;
  final DateTime? at;

  const AdminLogEntry({
    required this.id,
    required this.action,
    this.actorUid,
    this.actorName = '',
    this.targetUid,
    this.targetName,
    this.details = const {},
    this.at,
  });

  factory AdminLogEntry.fromMap(String id, Map<String, dynamic> data) => AdminLogEntry(
        id: id,
        action: data['action'] as String? ?? '',
        actorUid: data['actorUid'] as String?,
        actorName: data['actorName'] as String? ?? '',
        targetUid: data['targetUid'] as String?,
        targetName: data['targetName'] as String?,
        details: (data['details'] as Map?)?.cast<String, dynamic>() ?? const {},
        at: (data['at'] as Timestamp?)?.toDate(),
      );

  /// A sentence for the log screen, e.g. "Test Admin approved Ana Pop".
  String describe() {
    final who = actorName.isEmpty ? 'Someone' : actorName;
    final whom = (targetName ?? '').isEmpty ? 'someone' : targetName!;
    return switch (action) {
      'approve' => '$who approved $whom',
      'decline' => '$who declined $whom',
      'set_role' => '$who changed $whom from ${_role(details['from'])} to ${_role(details['to'])}',
      'set_reviewer' => details['reviewer'] == true
          ? '$who made $whom a content reviewer'
          : '$who removed the reviewer flag from $whom',
      'suspend' => '$who suspended $whom',
      'unsuspend' => '$who lifted the suspension of $whom',
      'remove' => '$who removed $whom',
      'make_admin' => '$whom became an admin (starter admin list)',
      'set_sensitive_countries' => _countries(who),
      'delete_own_account' => '$whom deleted their own account',
      _ => '$who: $action',
    };
  }

  String _countries(String who) {
    final list = (details['countries'] as List?)?.cast<String>() ?? const [];
    return list.isEmpty
        ? '$who cleared the sensitive countries'
        : '$who set the sensitive countries: ${list.join(', ')}';
  }

  static String _role(Object? r) => switch (r) {
        'teacher' => 'Teacher',
        'leader' => 'Leader',
        'admin' => 'Admin',
        _ => '$r',
      };
}
