/// Which screens each stage of an account may see (pure, so it is unit-tested).
/// The router asks [redirectFor] on every navigation; lib/services/session.dart
/// works out the stage.
library;

enum SessionStage {
  /// Not known yet (starting, or waiting for the account).
  loading,
  signedOut,

  /// Signed out because the account no longer exists (declined or removed).
  removed,

  /// Signed in, but the sign-up form was never finished (no account yet).
  needsProfile,
  unverified,
  pending,
  approved,
  suspended,
}

/// Screens anyone signed out may open.
const signedOutRoutes = {'/language', '/sign-in', '/sign-up', '/forgot-password'};

/// The one screen for each stage that is not a member.
const gateRoutes = {
  SessionStage.removed: '/declined',
  SessionStage.needsProfile: '/sign-up',
  SessionStage.unverified: '/confirm-email',
  SessionStage.pending: '/waiting',
  SessionStage.suspended: '/suspended',
};

/// Where to go after the splash screen.
String startRouteFor(SessionStage stage, {required bool languageChosen}) => switch (stage) {
      SessionStage.signedOut || SessionStage.loading =>
        languageChosen ? '/sign-in' : '/language',
      SessionStage.approved => '/home',
      _ => gateRoutes[stage]!,
    };

/// Screens only admins may open (the server checks every admin action again).
bool isAdminRoute(String location) => location == '/admin' || location.startsWith('/admin/');

/// null = stay; otherwise the route to go to instead of [location]. [isAdmin]: the
/// account is an approved admin.
String? redirectFor(SessionStage stage, String location, {bool isAdmin = false}) {
  if (location == '/splash' || stage == SessionStage.loading) return null;
  switch (stage) {
    case SessionStage.signedOut:
      return signedOutRoutes.contains(location) ? null : '/sign-in';
    case SessionStage.approved:
      final notForMembers =
          signedOutRoutes.contains(location) || gateRoutes.containsValue(location);
      return notForMembers || (isAdminRoute(location) && !isAdmin) ? '/home' : null;
    default:
      final only = gateRoutes[stage]!;
      return location == only ? null : only;
  }
}
