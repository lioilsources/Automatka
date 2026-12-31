import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _androidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
const _iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');

/// Zaregistruje push token přihlášeného rodiče. Bez konfigurace Firebase nebo
/// oprávnění se tiše přeskočí: appka musí fungovat i bez pushe.
/// iOS posílá přímo přes APNs, proto se ukládá APNs token, ne FCM.
Future<void> registerPushToken() async {
  if (_projectId.isEmpty) return;
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: _apiKey,
          appId: Platform.isIOS ? _iosAppId : _androidAppId,
          messagingSenderId: _senderId,
          projectId: _projectId,
        ),
      );
    }
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied) return;

    final token = Platform.isIOS
        ? await messaging.getAPNSToken()
        : await messaging.getToken();
    if (token == null) return;

    final platform = Platform.isIOS ? 'ios' : 'android';
    await _save(platform, token);
    if (!Platform.isIOS) {
      messaging.onTokenRefresh.listen((t) => _save(platform, t));
    }
  } catch (e) {
    debugPrint('Push není k dispozici: $e');
  }
}

Future<void> _save(String platform, String token) =>
    Supabase.instance.client.rpc('register_device', params: {
      'p_platform': platform,
      'p_push_token': token,
    });
