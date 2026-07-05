import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:voip_call/firebase_options.dart';
import 'package:voip_call/screens/home_screen.dart';
import 'package:voip_call/screens/incoming_call_screen.dart';
import 'package:voip_call/screens/ongoing_call_screen.dart';
import 'package:voip_call/voip/voip_media_service.dart';
import 'package:voip_call/voip_call_handler.dart';

/// Background FCM handler — must be a top-level function.
/// For the killed state, FcmMessagingService on the native side handles it.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('Background FCM received: ${message.data}');
}

/// Entrypoint for the headless media engine spawned natively when a call
/// connects (Android: ACTIVE edge, iOS: didActivate). Runs in its own isolate,
/// separate from the UI engine's main().
///
/// Lives in the root library (next to main()) so the native 2-arg
/// DartEntrypoint("voipMain") resolves it without a library URI.
///
/// The `@pragma('vm:entry-point')` is REQUIRED — without it this function is
/// tree-shaken out of release builds and the native spawn does nothing.
@pragma('vm:entry-point')
void voipMain(List<String> args) {
  // No UI, but platform channels need the binding initialized.
  WidgetsFlutterBinding.ensureInitialized();
  final callId = args.isNotEmpty ? args.first : '';
  VoipMediaService.instance.start(initialCallId: callId);
}

final _router = GoRouter(
  initialLocation: '/',
  refreshListenable: VoipCallHandler.instance.callState,
  redirect: (context, state) {
    final callState = VoipCallHandler.instance.callState.value;
    final location = state.uri.path;

    if (callState == 'RINGING' && location != '/incoming-call') {
      return '/incoming-call';
    }
    if ((callState == 'DIALING' || callState == 'ACTIVE' || callState == 'HELD') &&
        location != '/ongoing-call') {
      return '/ongoing-call';
    }
    if ((callState == 'IDLE' || callState == 'ENDED' || callState == 'REJECTED') &&
        location != '/') {
      return '/';
    }
    return null;
  },
  routes: [
    GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
    GoRoute(path: '/incoming-call', builder: (_, __) => const IncomingCallScreen()),
    GoRoute(path: '/ongoing-call', builder: (_, __) => const OngoingCallScreen()),
  ],
);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // Register Pigeon FlutterApi receiver before runApp
  VoipCallHandler.instance.setup();

  await FirebaseMessaging.instance.requestPermission();

  final token = await FirebaseMessaging.instance.getToken();
  debugPrint('FCM token: $token');
  FirebaseMessaging.instance.onTokenRefresh.listen(
    (newToken) => debugPrint('FCM token refreshed: $newToken'),
  );

  runApp(const VoipApp());
}

class VoipApp extends StatelessWidget {
  const VoipApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'VoIP Call',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00C896),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      routerConfig: _router,
    );
  }
}
