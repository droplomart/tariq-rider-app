import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'order_screen.dart';

/// Used to show a message bar from outside a screen
final messengerKey = GlobalKey<ScaffoldMessengerState>();

class Push {
  static bool _ready = false;

  /// Call once when the app starts
  static Future<void> init() async {
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: 'AIzaSyCIgZs4CIxCxBPHiuRBeKHf8Pykt5_kL7A',
          appId: '1:806770273496:android:595b13cadfc195772abbad',
          messagingSenderId: '806770273496',
          projectId: 'tariq-hussan-grocery',
        ),
      );
      _ready = true;

      // Notification while the app is open
      FirebaseMessaging.onMessage.listen((m) async {
        final n = m.notification;
        for (var i = 0; i < 3; i++) {
          HapticFeedback.vibrate();
          await Future.delayed(const Duration(milliseconds: 400));
        }
        if (n == null) return;
        messengerKey.currentState?.showSnackBar(SnackBar(
          duration: const Duration(seconds: 6),
          content: Text('${n.title ?? ''}\n${n.body ?? ''}'),
        ));
        // The home screen refreshes itself every few seconds,
        // so new orders appear there on their own.
      });

      // Tapped a notification while the app was in background
      FirebaseMessaging.onMessageOpenedApp.listen(_open);

      // App was closed and opened by tapping a notification
      final first = await FirebaseMessaging.instance.getInitialMessage();
      if (first != null) {
        Future.delayed(const Duration(milliseconds: 900), () => _open(first));
      }

      FirebaseMessaging.instance.onTokenRefresh.listen(_save);
    } catch (_) {
      // App still works without notifications
    }
  }

  /// Call when the rider is logged in
  static Future<void> register() async {
    if (!_ready || Api.token == null) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
      final t = await FirebaseMessaging.instance.getToken();
      if (t != null) await _save(t);
    } catch (_) {}
  }

  static Future<void> _save(String t) async {
    if (Api.token == null) return;
    try {
      await Api.post('save_fcm', {'fcm_token': t});
    } catch (_) {}
  }

  static void _open(RemoteMessage m) {
    // Order given to this rider by admin: open it directly.
    // New order for everyone: the home screen already shows it with ACCEPT.
    final id = toI(m.data['order_id']);
    if (m.data['type'] == 'assigned' && id > 0) {
      navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => OrderScreen(id: id)),
      );
    }
  }
}
