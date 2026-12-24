import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/commerce.dart';
import '../models/print_calc.dart';
import 'commerce_service.dart';
import 'docs_service.dart';
import 'offline_queue.dart';
import 'session.dart';

/// AGPRINT'CALC : tarifs d'impression, calculs, devis / factures.
class PrintService {
  static final _fs = FirebaseFirestore.instance;
  static DocumentReference<Map<String, dynamic>> pricingRef(String shopId) =>
      _fs.collection('printPricing').doc(shopId);
  static CollectionReference<Map<String, dynamic>> get calcs => _fs.collection('printCalcs');

  /// Gérer les tarifs : Super Admin, responsable, agent autorisé (sa boutique).
  static bool canTarifs(Session s, String shopId) =>
      s.isSuper || (s.isStaff && s.staff!.shopId == shopId && s.staff!.can('tarifs'));

  /// Fiche client de la caisse : seulement si l'agent a le droit (sinon tout serait refusé).
  static bool _canCustomers(Session s) => s.can('sales') || s.can('docs') || s.can('payments');

  /// Tarifs : la copie gardée sur l'appareil s'affiche tout de suite (même sans
  /// connexion), puis elle est mise à jour dès qu'Internet revient.
  static final Map<String, PrintPricing> _mem = {};

  static Stream<PrintPricing> pricing(String shopId) async* {
    var known = _mem[shopId];
    if (known == null) {
      final local = await Commerce.localGet('pricing_$shopId');
      if (local != null) known = _mem[shopId] = PrintPricing.fromMap(shopId, local);
    }
    if (known != null) yield known;
    await for (final d in pricingRef(shopId).snapshots(includeMetadataChanges: true)) {
      if (!d.exists && known != null && d.metadata.isFromCache) continue;
      final p = PrintPricing.fromDoc(shopId, d);
      if (d.exists) {
        _mem[shopId] = p;
        known = p;
        Commerce.localSet('pricing_$shopId', p.toLocal());
      }
      yield p;
    }
  }

  /// À l'ouverture de l'accueil : garde les tarifs à jour pour le travail hors connexion.
  static final Map<String, Object> _warm = {};
  static void warm(String shopId) {
    if (shopId.isEmpty || _warm.containsKey(shopId)) return;
    _warm[shopId] = pricing(shopId).listen((_) {}, onError: (_) {});
  }

  static Stream<List<Map<String, dynamic>>> history(String shopId) => pricingRef(shopId)
      .collection('history')
      .orderBy('localAt', descending: true)
      .limit(100)
      .snapshots()
      .map((q) => [for (final d in q.docs) d.data()]);

  /// Enregistre les nouveaux tarifs + une ligne d'historique (anciennes / nouvelles valeurs).
  static Future<void> savePricing(Session s, PrintPricing old, PrintPricing now) async {
    final dev = await Commerce.deviceId();
    final b = Commerce.batch();
    final h = pricingRef(now.shopId).collection('history').doc();
    b.set(h, {
      'userId': s.uid,
      'userName': s.me.name,
      'old': old.values(),
      'new': now.values(),
      'at': FieldValue.serverTimestamp(),
      'localAt': DateTime.now().millisecondsSinceEpoch,
    });
    b.set(pricingRef(now.shopId), {
      'shopId': now.shopId,
      ...now.values(),
      'lastChangeId': h.id,
      'updatedBy': s.uid,
      'updatedByName': s.me.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    Commerce.log(b, s, now.shopId, 'modification_tarifs', 'printPricing', now.shopId, dev,
        {'ancien': old.values(), 'nouveau': now.values()});
    Commerce.commit(b);
    _mem[now.shopId] = now;
    await Commerce.localSet('pricing_${now.shopId}', now.toLocal());
  }

  static Stream<List<PrintCalc>> calcsOf(String shopId) =>
      recentOrAll(calcs.where('shopId', isEqualTo: shopId), 'at', 200).map((q) {
        final l = [for (final d in q.docs) PrintCalc.fromDoc(d)];
        l.sort((a, b) => (b.at ?? DateTime(2100)).compareTo(a.at ?? DateTime(2100)));
        return l;
      });

  static Stream<PrintCalc?> calcStream(String id) =>
      calcs.doc(id).snapshots().map((d) => d.exists ? PrintCalc.fromDoc(d) : null);

  /// Enregistre un calcul avec une copie des tarifs utilisés.
  static Future<String> saveCalc(Session s, String shopId, PrintResult r,
      {String customerName = '', String customerPhone = '', String note = ''}) async {
    final number = await Commerce.nextNumber(s, shopId, 'CAL', 'calc');
    final dev = await Commerce.deviceId();
    final b = Commerce.batch();
    final ref = calcs.doc();
    b.set(ref, {
      'shopId': shopId,
      'number': number,
      'width': r.width,
      'height': r.height,
      'unit': r.unit,
      'widthCm': r.widthCm,
      'heightCm': r.heightCm,
      'qty': r.qty,
      'workType': r.workType,
      'rate': r.rate,
      'designFee': r.designFee,
      'transportFee': r.transportFee,
      'area': r.totalArea,
      'printPrice': r.printPrice,
      'total': r.total,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'customerId': customerIdFor(shopId, customerPhone),
      'note': note,
      'quoteId': '',
      'quoteNumber': '',
      'invoiceId': '',
      'invoiceNumber': '',
      'createdBy': s.uid,
      'createdByName': s.me.name,
      'deviceId': dev,
      'day': dayKey(DateTime.now()),
      'createdAt': FieldValue.serverTimestamp(),
      'localAt': DateTime.now().millisecondsSinceEpoch,
    });
    if (customerPhone.isNotEmpty && _canCustomers(s)) {
      Commerce.upsertCustomer(b, shopId, customerName, customerPhone);
    }
    Commerce.log(b, s, shopId, 'calcul_impression', 'printCalc', ref.id, dev,
        {'numero': number, 'total': r.total});
    Commerce.commit(b);
    return ref.id;
  }

  static Future<void> setCustomer(Session s, PrintCalc c, String name, String phone) async {
    final b = Commerce.batch();
    b.update(calcs.doc(c.id), {
      'customerName': name,
      'customerPhone': phone,
      'customerId': customerIdFor(c.shopId, phone),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (phone.isNotEmpty && _canCustomers(s)) Commerce.upsertCustomer(b, c.shopId, name, phone);
    Commerce.commit(b);
  }

  /// Lignes du devis / de la facture : impression, conception, transport.
  static List<DocLine> linesOf(PrintCalc c) => [
        DocLine(name: c.label, qty: 1, unit: 'forfait', price: c.r.printPrice),
        if (c.r.designFee > 0)
          DocLine(name: 'Conception graphique', qty: 1, unit: 'forfait', price: c.r.designFee),
        if (c.r.transportFee > 0)
          DocLine(name: 'Transport', qty: 1, unit: 'forfait', price: c.r.transportFee),
      ];

  /// Transforme le calcul en devis ('quote') ou facture ('invoice') brouillon.
  static Future<String> toDoc(Session s, PrintCalc c, String kind) async {
    final b = Commerce.batch();
    final customer = Customer(
      id: customerIdFor(c.shopId, c.customerPhone),
      shopId: c.shopId,
      name: c.customerName,
      phone: c.customerPhone,
    );
    final id = await Docs.create(
      s: s,
      shopId: c.shopId,
      kind: kind,
      customer: customer,
      lines: linesOf(c),
      discount: 0,
      taxRate: 0,
      dueDate: '',
      notes: c.note.isEmpty ? 'Calcul ${c.number}' : '${c.note}\nCalcul ${c.number}',
      batch: b,
    );
    b.update(calcs.doc(c.id), {
      if (kind == 'quote') 'quoteId': id else 'invoiceId': id,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    Commerce.commit(b);
    return id;
  }
}
