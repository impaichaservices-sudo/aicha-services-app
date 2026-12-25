import 'dart:ui' show PlatformDispatcher;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Rapports de plantage : chaque erreur de l'application est envoyée dans
/// Firestore (collection crashLogs), lisible par le Super Admin dans
/// Paramètres → Rapports de plantage. Sans module natif à configurer.
class CrashReport {
  static const _build = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
  static const _maxPerRun = 15;

  static int _sent = 0;
  static final _seen = <String>{};

  static CollectionReference<Map<String, dynamic>> get logs =>
      FirebaseFirestore.instance.collection('crashLogs');

  /// À appeler une fois, juste après l'initialisation de Firebase.
  static void init() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
      record(details.exception, details.stack,
          fatal: false, where: details.context?.toDescription() ?? '');
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      record(error, stack, fatal: true);
      return true; // erreur gérée : l'application continue
    };
  }

  // Erreurs de réseau : normales au Mali, inutile de les remonter.
  static bool _isNoise(String msg) {
    const noise = [
      'SocketException',
      'HandshakeException',
      'Connection closed',
      'Connection reset',
      'Failed host lookup',
      'NetworkImageLoadException',
      'ClientException',
      'unavailable',
      'TimeoutException',
    ];
    return noise.any(msg.contains);
  }

  static String _cut(String t, int n) => t.length <= n ? t : t.substring(0, n);

  /// Envoie une erreur (au plus 15 par lancement, sans doublon).
  static void record(Object error, StackTrace? stack, {bool fatal = false, String where = ''}) {
    try {
      final msg = '$error';
      if (_isNoise(msg) || _sent >= _maxPerRun) return;
      if (!_seen.add(_cut(msg, 200))) return;
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return; // seuls les utilisateurs connectés peuvent écrire
      _sent++;
      logs.add({
        'uid': uid,
        'at': FieldValue.serverTimestamp(),
        'message': _cut(msg, 1000),
        'stack': _cut('${stack ?? ''}', 4000),
        'fatal': fatal,
        'where': _cut(where, 300),
        'version': '$_build',
        'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      }).then((_) {}, onError: (Object _) {});
    } catch (_) {
      // un rapport de plantage ne doit jamais faire planter l'application
    }
  }
}
