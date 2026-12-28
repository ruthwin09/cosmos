import 'dart:async';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

class OrderAlerts {
  StreamSubscription<String>? tokens;
  StreamSubscription<RemoteMessage>? messages;
  int generation = 0;
  void stop() {
    generation++;
    tokens?.cancel();
    messages?.cancel();
  }

  Future<void> start(
    Future<void> Function(String) register,
    void Function() refresh,
    void Function() failed,
  ) async {
    stop();
    final current = generation;
    const appId = String.fromEnvironment('FIREBASE_APP_ID');
    if (appId.isEmpty) return;
    Future<void> bind(String token) async {
      if (current != generation) return;
      try {
        await register(token);
      } catch (_) {
        if (current == generation) failed();
      }
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            appId: appId,
            apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
            messagingSenderId: String.fromEnvironment('FIREBASE_SENDER_ID'),
            projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
          ),
        );
      }
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission();
      if (current != generation ||
          permission.authorizationStatus == AuthorizationStatus.denied)
        return;
      tokens = messaging.onTokenRefresh.listen(
        bind,
        onError: (_) {
          if (current == generation) failed();
        },
      );
      messages = FirebaseMessaging.onMessage.listen((_) {
        if (current == generation) refresh();
      });
      if (Platform.isIOS) {
        for (int i = 0; i < 10 && await messaging.getAPNSToken() == null; i++) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      final token = await messaging.getToken();
      if (token != null) await bind(token);
    } catch (_) {
      if (current == generation) failed();
    }
  }
}
