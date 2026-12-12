import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/commerce.dart';
import 'commerce_service.dart';
import 'session.dart';

/// Ce que le Super Admin peut remettre à zéro pour une boutique.
class ResetPart {
  final String key;
  final String title;
  final String detail;
  final List<String> collections;
  final List<String> series; // numéros remis à 1
  const ResetPart(this.key, this.title, this.detail, this.collections, [this.series = const []]);
}

const resetParts = [
  ResetPart('sales', 'Ventes et caisse',
      'Ventes, journées de caisse, sorties de caisse, paiements des clients. Numéros VTE à 1.',
      ['sales', 'cashSessions', 'cashMovements', 'payments'], ['']),
  ResetPart('docs', 'Devis et factures', 'Tous les devis et factures. Numéros DEV / FAC à 1.',
      ['quotes', 'invoices'], ['quote', 'invoice']),
  ResetPart('calcs', 'Calculs d\'impression', 'Calculs AGPRINT\'CALC enregistrés. Numéros CAL à 1.',
      ['printCalcs'], ['calc']),
  ResetPart('customers', 'Clients et crédits', 'Fiches des clients de la caisse (pas les comptes de l\'application).',
      ['customers']),
  ResetPart('stock', 'Stock', 'Quantités de tous les produits à 0 et historique des mouvements effacé. Les produits restent.',
      ['stockMovements']),
  ResetPart('orders', 'Commandes de l\'application', 'Commandes passées par les clients dans l\'application.',
      ['orders']),
  ResetPart('expenses', 'Dépenses', 'Dépenses notées (loyer, électricité…).', ['expenses']),
  ResetPart('ratings', 'Avis des clients', 'Notes et commentaires laissés par les clients.', ['ratings']),
  ResetPart('logs', 'Journal d\'activité', 'Historique « qui a fait quoi ».', ['activityLogs']),
];

class ResetService {
  static final _fs = FirebaseFirestore.instance;

  /// Supprime par paquets tous les documents d'une boutique (connexion nécessaire).
  static Future<int> _wipe(String col, String shopId, void Function(String) onStep) async {
    var n = 0;
    while (true) {
      final q = await _fs
          .collection(col)
          .where('shopId', isEqualTo: shopId)
          .limit(300)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 40));
      if (q.docs.isEmpty) break;
      final b = _fs.batch();
      for (final d in q.docs) {
        b.delete(d.reference);
      }
      await b.commit().timeout(const Duration(seconds: 60));
      n += q.docs.length;
      onStep('$col : $n supprimé(s)…');
    }
    return n;
  }

  static Future<int> _zeroStock(String shopId, void Function(String) onStep) async {
    final q = await _fs
        .collection('products')
        .where('shopId', isEqualTo: shopId)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 40));
    var n = 0;
    final docs = q.docs.where((d) => ((d.data()['stock'] as num?) ?? 0) != 0).toList();
    for (var i = 0; i < docs.length; i += 300) {
      final b = _fs.batch();
      for (final d in docs.skip(i).take(300)) {
        b.update(d.reference, {'stock': 0, 'updatedAt': FieldValue.serverTimestamp()});
        n++;
      }
      await b.commit().timeout(const Duration(seconds: 60));
      onStep('Stock : $n produit(s) remis à 0…');
    }
    return n;
  }

  /// Réinitialise les parties choisies. Renvoie le nombre d'éléments par partie.
  static Future<Map<String, int>> reset(Session s, String shopId, Set<String> keys,
      void Function(String) onStep) async {
    if (!s.isSuper) throw Exception('Réservé au Super Admin.');
    final done = <String, int>{};
    final marks = <String, int>{};
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final p in resetParts.where((p) => keys.contains(p.key))) {
      var n = 0;
      if (p.key == 'stock') n += await _zeroStock(shopId, onStep);
      for (final c in p.collections) {
        n += await _wipe(c, shopId, onStep);
      }
      done[p.title] = n;
      for (final se in p.series) {
        marks[Commerce.resetField(se)] = now;
      }
    }
    // Numéros remis à 1 sur tous les téléphones / ordinateurs de la boutique.
    if (marks.isNotEmpty) {
      try {
        await _fs.collection('shopDevices').doc(shopId).update(marks);
      } catch (_) {} // aucun appareil encore enregistré : rien à remettre à zéro
    }
    // Trace de la réinitialisation (toujours gardée).
    final dev = await Commerce.deviceId();
    final b = Commerce.batch();
    Commerce.log(b, s, shopId, 'reinitialisation', 'shop', shopId, dev, {
      'parties': [for (final e in done.entries) '${e.key} (${e.value})'],
      'jour': dayKey(DateTime.now()),
    });
    await b.commit().timeout(const Duration(seconds: 30));
    return done;
  }
}
