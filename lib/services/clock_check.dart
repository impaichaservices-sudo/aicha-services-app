import 'dart:io' show HttpDate;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Vérifie que la date et l'heure du téléphone sont justes, en les comparant
/// à l'heure d'un serveur Internet. Une date fausse range les ventes et les
/// journées de caisse au mauvais jour.
class ClockCheck {
  /// Écart entre le téléphone et l'heure réelle (null : pas encore vérifié).
  static final offset = ValueNotifier<Duration?>(null);

  /// Écart à partir duquel on prévient l'utilisateur.
  static const tolerance = Duration(minutes: 10);

  static bool _running = false;
  static DateTime? _lastCheck;

  static bool get wrong {
    final o = offset.value;
    return o != null && o.abs() > tolerance;
  }

  /// Heure réelle estimée (heure du téléphone corrigée de l'écart).
  static DateTime get realNow => DateTime.now().subtract(offset.value ?? Duration.zero);

  /// Lance la vérification (au plus une fois toutes les 30 minutes).
  static Future<void> check() async {
    if (kIsWeb || _running) return; // sur ordinateur, l'heure est réglée par le système
    final last = _lastCheck;
    if (last != null && DateTime.now().difference(last).abs() < const Duration(minutes: 30)) {
      return;
    }
    _running = true;
    try {
      for (final url in const ['https://www.google.com/', 'https://aichaservices.com/']) {
        try {
          final r = await http.head(Uri.parse(url)).timeout(const Duration(seconds: 8));
          final d = r.headers['date'];
          if (d == null) continue;
          final server = HttpDate.parse(d).toLocal();
          offset.value = DateTime.now().difference(server);
          _lastCheck = DateTime.now();
          return;
        } catch (_) {
          // pas de connexion ou serveur indisponible : on essaie le suivant
        }
      }
    } finally {
      _running = false;
    }
  }
}
