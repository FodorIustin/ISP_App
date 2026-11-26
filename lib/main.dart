import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_options.dart';
import 'screens/access_code_screen.dart';
import 'screens/change_language_screen.dart';
import 'screens/country_detail_screen.dart';
import 'screens/document_translate_screen.dart';
import 'screens/documents_screen.dart';
import 'screens/language_screen.dart';
import 'screens/lesson_complete_screen.dart';
import 'screens/lesson_detail_screen.dart';
import 'screens/lesson_questions_screen.dart';
import 'screens/lesson_results_screen.dart';
import 'screens/login_screen.dart';
import 'screens/register_auth_screen.dart';
import 'screens/register_profile_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/conversations_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/upload_document_screen.dart';
import 'screens/user_profile_screen.dart';
import 'screens/world_map_screen.dart';
import 'services/emulators.dart';
import 'widgets/main_shell.dart';

final _router = GoRouter(
  initialLocation: '/splash',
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
      path: '/access-code',
      builder: (context, state) => const AccessCodeScreen(),
    ),
    GoRoute(
      path: '/register-auth',
      builder: (context, state) => const RegisterAuthScreen(),
    ),
    GoRoute(
      path: '/register-profile',
      builder: (context, state) => const RegisterProfileScreen(),
    ),
    GoRoute(
      path: '/login',
      builder: (context, state) => const LoginScreen(),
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
  await GoogleSignIn.instance.initialize(
    clientId: '30164116362-7dru1hifp7gqkeoisecca55jnefersip.apps.googleusercontent.com',
  );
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
