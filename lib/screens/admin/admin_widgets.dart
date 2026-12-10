import 'package:flutter/material.dart';

import '../../models/account.dart';
import '../../services/admin_service.dart';
import '../../services/country_codes.dart';
import '../../widgets/auth_widgets.dart';

/// The frame of every admin screen: white, title in Royal Blue, back arrow.
class AdminPage extends StatelessWidget {
  const AdminPage({super.key, required this.title, required this.body, this.actions});

  final String title;
  final Widget body;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xfff7f6f3),
        appBar: AppBar(
          title: Text(title),
          backgroundColor: Colors.white,
          foregroundColor: AuthColors.royalBlue,
          surfaceTintColor: Colors.white,
          elevation: 0,
          actions: actions,
        ),
        body: SafeArea(top: false, child: body),
      );
}

/// A white rounded card, like the profile's sections.
class AdminCard extends StatelessWidget {
  const AdminCard({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xffeeeeee), width: 0.5),
            ),
            child: child,
          ),
        ),
      );
}

/// Centered grey text for empty lists and loading errors.
class AdminEmpty extends StatelessWidget {
  const AdminEmpty(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AuthColors.grey, height: 1.4)),
        ),
      );
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "10 Dec 2026"; with [time] "10 Dec 2026, 14:05". Local time.
String formatDate(DateTime? d, {bool time = false}) {
  if (d == null) return '';
  final l = d.toLocal();
  final day = '${l.day} ${_months[l.month - 1]} ${l.year}';
  if (!time) return day;
  String two(int n) => n.toString().padLeft(2, '0');
  return '$day, ${two(l.hour)}:${two(l.minute)}';
}

/// "Romania" (the stored name, shown as the app shows countries everywhere).
String countryOf(Account a) =>
    countryByCode(a.countryCode)?.name ?? (a.country.isEmpty ? 'No country' : a.country);

String roleLabel(AccountRole r) => switch (r) {
      AccountRole.teacher => 'Teacher',
      AccountRole.leader => 'Leader',
      AccountRole.admin => 'Admin',
    };

/// A small coloured label: "Admin", "Suspended", "Reviewer"…
class AdminTag extends StatelessWidget {
  const AdminTag(this.text, {super.key, this.color = AuthColors.royalBlue});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
      );
}

/// Asks before something that can't be undone. → true when confirmed.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(
              foregroundColor: destructive ? AuthColors.error : AuthColors.royalBlue),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Runs an admin action and tells the admin how it went in a short message at the
/// bottom. → true when it worked.
Future<bool> runAdminAction(
  BuildContext context,
  Future<void> Function() action, {
  required String done,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    messenger.hideCurrentSnackBar(); // the newest message replaces the last one
    messenger.showSnackBar(SnackBar(content: Text(done)));
    return true;
  } catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(adminErrorMessage(e)),
      backgroundColor: AuthColors.error,
    ));
    return false;
  }
}
