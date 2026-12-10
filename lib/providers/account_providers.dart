import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/auth_service.dart';
import '../services/session.dart';

/// The app's session (who is signed in, their account and its stage). Replaced in tests.
final sessionProvider = Provider<Session>((ref) => appSession);

final authServiceProvider = Provider<AuthService>((ref) => AuthService());
