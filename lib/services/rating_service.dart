import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/order.dart';
import '../models/rating.dart';
import 'notify_service.dart';
import 'offline_queue.dart';

/// Avis des clients après chaque commande livrée.
class RatingService {
  static final _fs = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get ratings => _fs.collection('ratings');

  static Stream<ServiceRating?> ofOrder(String orderId) => ratings
      .doc(orderId)
      .snapshots()
      .map((d) => d.exists ? ServiceRating.fromDoc(d) : null)
      .handleError((_) {});

  /// Enregistre l'avis (marche aussi sans connexion : part au retour d'Internet).
  static Future<void> submit(ShopOrder o, Map<String, int> scores, String comment) {
    final now = DateTime.now();
    return syncWrite(ratings.doc(o.id).set({
      'shopId': o.shopId,
      'orderId': o.id,
      'orderNumber': o.displayNumber,
      'clientId': o.buyerId,
      'clientName': o.buyerName,
      'agentName': o.handledByName,
      for (final k in ratingCriteria.keys) k: scores[k] ?? 0,
      'comment': comment.length > 500 ? comment.substring(0, 500) : comment,
      'month': monthKey(now),
      'localAt': now.millisecondsSinceEpoch,
      'createdAt': FieldValue.serverTimestamp(),
    }));
  }

  /// Avis d'une liste de mois (une boutique, ou toutes si [shopId] est vide).
  static Future<List<ServiceRating>> ofMonths(String shopId, List<String> months) async {
    final out = <ServiceRating>[];
    for (var i = 0; i < months.length; i += 30) {
      final chunk = months.sublist(i, i + 30 > months.length ? months.length : i + 30);
      Query<Map<String, dynamic>> q = ratings.where('month', whereIn: chunk);
      if (shopId.isNotEmpty) q = q.where('shopId', isEqualTo: shopId);
      final s = await readQuery(q);
      out.addAll(s.docs.map(ServiceRating.fromDoc));
    }
    out.sort((a, b) => (b.at ?? DateTime(2000)).compareTo(a.at ?? DateTime(2000)));
    return out;
  }

  /// Analyse détaillée par l'IA (connexion nécessaire).
  static Future<String> aiAnalysis(RatingStats st, String period) async {
    final comments = st.list
        .where((r) => r.comment.trim().isNotEmpty)
        .take(60)
        .map((r) => '(${r.average.toStringAsFixed(1)}/5) ${r.comment.trim()}')
        .toList();
    final (code, j) = await NotifyService.callWorker({
      'action': 'ai_reviews',
      'summary': st.summary(period),
      'comments': comments,
    });
    if (code == 200 && j['text'] is String) return j['text'] as String;
    final err = '${j['error'] ?? ''}';
    if (code == 0) throw Exception('Pas de connexion : l\'analyse par l\'IA demande Internet.');
    if (err.contains('IA non configur')) throw Exception('L\'IA n\'est pas activée sur le serveur.');
    if (code == 400) throw Exception('Le serveur Cloudflare n\'est pas à jour.');
    throw Exception('L\'analyse n\'a pas pu être faite. Réessayez.');
  }
}
