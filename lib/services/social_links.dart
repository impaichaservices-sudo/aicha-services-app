import 'package:cloud_firestore/cloud_firestore.dart';

import 'offline_queue.dart';

/// Réseaux sociaux d'AÏCHA SERVICES (document settings/social).
/// Les valeurs par défaut servent tant que le Super Admin n'a rien changé.
class SocialLinks {
  static const defaults = {
    'facebook': 'https://www.facebook.com/aichaservices/',
    'tiktok': 'https://www.tiktok.com/@aichaservices',
    'instagram': '',
    'youtube': '',
    'whatsapp': 'https://wa.me/22385471412',
  };

  /// Ordre d'affichage.
  static const keys = ['facebook', 'tiktok', 'instagram', 'youtube', 'whatsapp'];

  static const labels = {
    'facebook': 'Facebook',
    'tiktok': 'TikTok',
    'instagram': 'Instagram',
    'youtube': 'YouTube',
    'whatsapp': 'WhatsApp',
  };

  static DocumentReference<Map<String, dynamic>> get doc =>
      FirebaseFirestore.instance.collection('settings').doc('social');

  static Map<String, String> _merge(Map<String, dynamic>? d) => {
        for (final k in keys) k: ((d?[k] as String?) ?? defaults[k]!).trim(),
      };

  static Stream<Map<String, String>> watch() =>
      doc.snapshots().map((s) => _merge(s.data())).handleError((_) {});

  static Future<void> save(Map<String, String> links) =>
      syncWrite(doc.set({for (final k in keys) k: (links[k] ?? '').trim()}));

  /// Ajoute https:// si besoin et corrige « htpps ».
  static String normalize(String url) {
    var u = url.trim().replaceFirst(RegExp(r'^htpps?://'), 'https://');
    if (u.isEmpty) return u;
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'https://$u';
    return u;
  }
}
