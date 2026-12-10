import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'firebase_options.dart';
import 'screens/admin/admin_home_screen.dart';
import 'screens/admin/admin_log_screen.dart';
import 'screens/admin/people_screen.dart';
import 'screens/admin/person_screen.dart';
import 'screens/admin/requests_screen.dart';
import 'screens/admin/sensitive_countries_screen.dart';
import 'screens/delete_account_screen.dart';
import 'services/push_service.dart';
import 'screens/auth/account_state_screens.dart';
import 'screens/auth/confirm_email_screen.dart';
import 'screens/auth/forgot_password_screen.dart';
import 'screens/auth/sign_in_screen.dart';
import 'screens/auth/sign_up_screen.dart';
import 'screens/change_language_screen.dart';
import 'screens/country_detail_screen.dart';
import 'screens/document_translate_screen.dart';
import 'screens/documents_screen.dart';
import 'screens/language_screen.dart';
import 'screens/lesson_complete_screen.dart';
import 'screens/lesson_detail_screen.dart';
import 'screens/lesson_questions_screen.dart';
import 'screens/lesson_results_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/conversations_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/upload_document_screen.dart';
import 'screens/user_profile_screen.dart';
import 'screens/world_map_screen.dart';
import 'services/emulators.dart';
import 'services/session.dart';
import 'services/session_routes.dart';
import 'widgets/main_shell.dart';

final _router = GoRouter(
  initialLocation: '/splash',
  // every navigation is checked against the account's state (session_routes.dart): a
  // pending person can only see "Waiting", a signed-out one only the sign-in screens…
  refreshListenable: appSession,
  redirect: (context, state) => redirectFor(appSession.stage, state.matchedLocation,
      isAdmin: appSession.account?.isAdmin ?? false),
  routes: [
    GoRoute(
      path: '/splash',
      builder: (context, state) => const SplashScreen(),
    ),
    GoRoute(
      path: '/language',
      builder: (context, state) => const LanguageScreen(),
    ),
    GoRoute(
      path: '/sign-in',
      builder: (context, state) => const SignInScreen(),
    ),
    GoRoute(
      path: '/sign-up',
      builder: (context, state) => const SignUpScreen(),
    ),
    GoRoute(
      path: '/forgot-password',
      builder: (context, state) =>
          ForgotPasswordScreen(initialEmail: state.extra is String ? state.extra! as String : ''),
    ),
    GoRoute(
      path: '/confirm-email',
      builder: (context, state) => const ConfirmEmailScreen(),
    ),
    GoRoute(
      path: '/waiting',
      builder: (context, state) => const WaitingApprovalScreen(),
    ),
    GoRoute(
      path: '/suspended',
      builder: (context, state) => const SuspendedScreen(),
    ),
    GoRoute(
      path: '/declined',
      builder: (context, state) => const DeclinedScreen(),
    ),
    GoRoute(
      path: '/change-language',
      builder: (context, state) => const ChangeLanguageScreen(),
    ),
    GoRoute(
      path: '/country/:countryName',
      builder: (context, state) => CountryDetailScreen(
        countryName: state.pathParameters['countryName']!,
      ),
    ),
    GoRoute(
      path: '/home',
      builder: (context, state) => const MainShell(),
    ),
    GoRoute(
      path: '/lesson/:lessonId',
      builder: (context, state) => LessonDetailScreen(
        lessonId: state.pathParameters['lessonId']!,
      ),
    ),
    GoRoute(
      path: '/lesson-complete/:lessonId',
      builder: (context, state) => LessonCompleteScreen(
        lessonId: state.pathParameters['lessonId']!,
      ),
    ),
    GoRoute(
      path: '/lesson-questions/:lessonId',
      builder: (context, state) => LessonQuestionsScreen(
        lessonId: state.pathParameters['lessonId']!,
      ),
    ),
    GoRoute(
      path: '/lesson-results/:lessonId',
      builder: (context, state) => LessonResultsScreen(
        lessonId: state.pathParameters['lessonId']!,
      ),
    ),
    GoRoute(
      path: '/user/:userId',
      builder: (context, state) => UserProfileScreen(
        userId: state.pathParameters['userId']!,
      ),
    ),
    GoRoute(
      path: '/conversations',
      builder: (context, state) => const ConversationsScreen(),
    ),
    GoRoute(
      path: '/chat/:chatId',
      builder: (context, state) => ChatScreen(
        chatId: state.pathParameters['chatId']!,
      ),
    ),
    GoRoute(
      path: '/documents',
      builder: (context, state) => const DocumentsScreen(),
    ),
    // before /documents/:documentId, so "upload" is not taken for a document id
    GoRoute(
      path: '/documents/upload',
      builder: (context, state) => const UploadDocumentScreen(),
    ),
    GoRoute(
      path: '/documents/:documentId',
      builder: (context, state) => DocumentTranslateScreen(
        documentId: state.pathParameters['documentId']!,
      ),
    ),
    GoRoute(
      path: '/world-map',
      builder: (context, state) => const WorldMapScreen(),
    ),
    GoRoute(
      path: '/delete-account',
      builder: (context, state) => const DeleteAccountScreen(),
    ),
    // admins only (redirectFor); every action is checked again by the server
    GoRoute(
      path: '/admin',
      builder: (context, state) => const AdminHomeScreen(),
      routes: [
        GoRoute(path: 'requests', builder: (context, state) => const RequestsScreen()),
        GoRoute(path: 'people', builder: (context, state) => const PeopleScreen()),
        GoRoute(
          path: 'people/:uid',
          builder: (context, state) => PersonScreen(uid: state.pathParameters['uid']!),
        ),
        GoRoute(
          path: 'sensitive-countries',
          builder: (context, state) => const SensitiveCountriesScreen(),
        ),
        GoRoute(path: 'log', builder: (context, state) => const AdminLogScreen()),
      ],
    ),
  ],
);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // the bundled fonts (world map) ask for their licences to be shown with the app
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        ['Inter'], await rootBundle.loadString('assets/fonts/inter/OFL.txt'));
    yield LicenseEntryWithLineBreaks(
        ['Montserrat'], await rootBundle.loadString('assets/fonts/montserrat/OFL.txt'));
  });
  if (useEmulators) {
    // local emulators, debug builds only (docs/world-map.md)
    await startWithEmulators();
  } else {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    await dropEmulatorSession();
  }
  // push notifications (off with the emulators); a tap opens the right screen
  PushService.instance.openRoute = (route) => _router.push(route);
  PushService.instance.start();
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'My App',
      debugShowCheckedModeBanner: false,
      routerConfig: _router,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
    );
  }
}
