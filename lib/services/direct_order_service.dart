import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/commerce.dart';
import '../models/direct_order.dart';
import '../models/order.dart';
import '../models/staff.dart';
import 'commerce_service.dart';
import 'db.dart';
import 'notify_service.dart';
import 'offline_queue.dart';
import 'session.dart';

/// Une commande à créer (formulaire « Nouvelle commande directe »).
class DirectOrderDraft {
  String source = 'boutique';
  String customerName = '';
  String phone = '';
  String company = '';
  String address = '';
  String category = 'grand_format';
  String description = '';
  int qty = 1;
  Map<String, String> specs = {};
  String notes = '';
  List<Map<String, String>> attachments = [];
  bool requiresProof = true;
  DateTime received = DateTime.now();
  DateTime? due;
  String dueTime = '';
  DateTime? appointment;
  String appointmentNote = '';
  int price = 0;
  int advance = 0;
  String payMethod = 'especes';
  String delivery = 'retrait';
}

/// Événement de l'historique (orders/{id}/events).
class OrderEvent {
  final String action;
  final String byName;
  final DateTime? at;
  final String oldValue;
  final String newValue;
  const OrderEvent(this.action, this.byName, this.at, this.oldValue, this.newValue);

  factory OrderEvent.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    return OrderEvent(
      '${m['action'] ?? ''}',
      '${m['byName'] ?? ''}',
      m['localAt'] is int ? DateTime.fromMillisecondsSinceEpoch(m['localAt'] as int) : null,
      '${m['old'] ?? ''}',
      '${m['new'] ?? ''}',
    );
  }
}

const eventLabels = {
  'creation': 'Commande créée',
  'affectation': 'Agent affecté',
  'statut': 'Changement d\'étape',
  'planning': 'Planification modifiée',
  'paiement': 'Paiement',
  'modification': 'Commande modifiée',
  'fichier': 'Fichier ajouté',
};

/// Commandes directes : création hors connexion, affectation, étapes, historique.
class DirectOrders {
  static final _fs = FirebaseFirestore.instance;

  /// Peut créer / gérer les commandes directes.
  static bool canCreate(Session s, String shopId) =>
      s.isSuper ||
      (s.isStaff && s.staff!.shopId == shopId &&
          (s.staff!.isManager || s.staff!.can('directOrders') || s.staff!.can('status')));

  static bool canAssign(Session s, String shopId) =>
      s.isSuper || (s.isStaff && s.staff!.shopId == shopId && (s.staff!.isManager || s.staff!.can('directOrders')));

  static String digits(String phone) => phone.replaceAll(RegExp(r'[^0-9]'), '');

  static CollectionReference<Map<String, dynamic>> events(String orderId) =>
      Db.orders.doc(orderId).collection('events');

  static Stream<List<OrderEvent>> history(String orderId) => events(orderId)
      .orderBy('localAt', descending: true)
      .snapshots()
      .map((q) => q.docs.map(OrderEvent.fromDoc).toList());

  static void _event(WriteBatch b, Session s, String orderId, String action,
      {String oldValue = '', String newValue = ''}) {
    b.set(events(orderId).doc(), {
      'action': action,
      'by': s.uid,
      'byName': s.me.name,
      'old': oldValue,
      'new': newValue,
      'orderId': orderId,
      'at': FieldValue.serverTimestamp(),
      'localAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Un compte de l'application avec ce numéro ? (sinon '')
  static Future<String> findAccount(String shopId, String phone) async {
    final d = digits(phone);
    if (d.length < 8) return '';
    final local = d.length > 8 ? d.substring(d.length - 8) : d;
    final variants = {local, '223$local', '+223$local', d}.toList();
    try {
      final q = await readQuery(Db.users
          .where('phone', whereIn: variants)
          .where('shopId', isEqualTo: shopId)
          .limit(1));
      return q.docs.isEmpty ? '' : q.docs.first.id;
    } catch (_) {
      return '';
    }
  }

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Crée la commande (marche sans connexion). Renvoie son identifiant.
  static Future<String> create(Session s, String shopId, DirectOrderDraft f, {String? id}) async {
    final ref = id == null ? Db.orders.doc() : Db.orders.doc(id);
    final number = await Commerce.nextNumber(s, shopId, 'CMD', 'cmd');
    final buyerId = await findAccount(shopId, f.phone);
    final custId = customerIdFor(shopId, f.phone);
    final b = Commerce.batch();
    final status = f.appointment != null ? 'rdv' : 'recue';
    b.set(ref, {
      'shopId': shopId,
      'number': number,
      'source': f.source,
      'buyerId': buyerId,
      'buyerName': f.customerName,
      'phone': f.phone,
      'company': f.company,
      'customerId': custId,
      'delivery': f.delivery,
      'city': '',
      'address': f.address,
      'deliveryInfo': '',
      'category': f.category,
      'description': f.description,
      'specs': f.specs,
      'notes': f.notes,
      'attachments': f.attachments,
      'requiresProof': f.requiresProof,
      'items': [
        OrderItem(
          itemId: '',
          type: 'direct',
          name: '${categoryLabel(f.category)} — ${f.description}'.trim(),
          price: f.qty > 0 ? (f.price ~/ f.qty) : f.price,
          unit: 'pièce',
          qty: f.qty,
          fileUrl: '',
          fileName: '',
          note: f.notes,
        ).toMap(),
      ],
      'subtotal': f.price,
      'deliveryFee': 0,
      'total': f.price,
      'quoteNeeded': false,
      'quotedTotal': f.price,
      'paymentMethod': f.payMethod,
      'paymentStatus': f.advance <= 0 ? 'en_attente' : (f.advance >= f.price ? 'paye' : 'partiel'),
      'status': status,
      'statusTimes': {status: FieldValue.serverTimestamp()},
      'receivedAt': f.received.millisecondsSinceEpoch,
      'dueDate': f.due == null ? '' : _key(f.due!),
      'dueTime': f.dueTime,
      if (f.appointment != null) 'appointmentAt': f.appointment!.millisecondsSinceEpoch,
      'appointmentNote': f.appointmentNote,
      'assignedTo': '',
      'assignedName': '',
      'createdBy': s.uid,
      'createdByName': s.me.name,
      'createdAt': FieldValue.serverTimestamp(),
      'localAt': DateTime.now().millisecondsSinceEpoch,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _event(b, s, ref.id, 'creation', newValue: '$number · ${f.customerName} · ${fcfaPlain(f.price)}');
    if (f.phone.isNotEmpty && (s.can('sales') || s.can('docs') || s.can('payments') || canCreate(s, shopId))) {
      Commerce.upsertCustomer(b, shopId, f.customerName, f.phone);
    }
    final dev = await Commerce.deviceId();
    Commerce.log(b, s, shopId, 'commande_directe', 'order', ref.id, dev,
        {'numero': number, 'client': f.customerName, 'total': f.price});
    Commerce.commit(b);

    // Avance : un vrai paiement de la caisse (pas de double comptage).
    if (f.advance > 0) {
      try {
        await Commerce.recordPayment(
          s: s,
          shopId: shopId,
          customerId: custId,
          targetType: 'order',
          targetId: ref.id,
          targetNumber: number,
          amount: f.advance,
          method: f.payMethod,
        );
      } catch (_) {}
    }
    NotifyService.toStaff(
      shopId: shopId,
      title: 'Nouvelle commande directe $number',
      body: '${f.customerName} • ${categoryLabel(f.category)}',
      data: {'type': 'order', 'orderId': ref.id},
    );
    if (buyerId.isNotEmpty) {
      NotifyService.toUser(
        uid: buyerId,
        kind: 'orders',
        title: 'AÏCHA SERVICES',
        body: 'Commande $number enregistrée. Suivez-la dans l\'application.',
        data: {'type': 'order', 'orderId': ref.id},
      );
    }
    return ref.id;
  }

  /// Affecte un agent ; il reçoit une notification.
  static Future<void> assign(Session s, ShopOrder o, StaffMember m) async {
    final b = Commerce.batch();
    b.update(Db.orders.doc(o.id), {
      'assignedTo': m.uid,
      'assignedName': m.name,
      if (o.steps.contains('affectee') &&
          o.steps.indexOf(o.status) < o.steps.indexOf('affectee')) ...{
        'status': 'affectee',
        'statusTimes.affectee': FieldValue.serverTimestamp(),
      },
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _event(b, s, o.id, 'affectation', oldValue: o.assignedName, newValue: m.name);
    Commerce.commit(b);
    NotifyService.toUser(
      uid: m.uid,
      kind: 'orders',
      title: 'Nouveau travail : ${o.displayNumber}',
      body: '${o.buyerName} • ${categoryLabel(o.category)}',
      data: {'type': 'order', 'orderId': o.id},
    );
  }

  /// Passe à une étape (avec historique). Le client qui a un compte est prévenu.
  static Future<void> setStatus(Session s, ShopOrder o, String status) async {
    final b = Commerce.batch();
    b.update(Db.orders.doc(o.id), {
      'status': status,
      'statusTimes.$status': FieldValue.serverTimestamp(),
      'handledBy': s.uid,
      'handledByName': s.me.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _event(b, s, o.id, 'statut',
        oldValue: orderStatusLabels[o.status] ?? o.status,
        newValue: orderStatusLabels[status] ?? status);
    Commerce.commit(b);
    if (o.buyerId.isNotEmpty && directStatusMessages[status] != null) {
      NotifyService.toUser(
        uid: o.buyerId,
        kind: 'orders',
        title: 'AÏCHA SERVICES',
        body: 'Commande ${o.displayNumber} : ${directStatusMessages[status]}',
        data: {'type': 'order', 'orderId': o.id},
      );
    }
  }

  /// Date / heure de livraison et rendez-vous.
  static Future<void> setSchedule(Session s, ShopOrder o,
      {DateTime? due, String? dueTime, DateTime? appointment, String? note}) async {
    final b = Commerce.batch();
    b.update(Db.orders.doc(o.id), {
      if (due != null) 'dueDate': _key(due),
      if (dueTime != null) 'dueTime': dueTime,
      if (appointment != null) 'appointmentAt': appointment.millisecondsSinceEpoch,
      if (note != null) 'appointmentNote': note,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _event(b, s, o.id, 'planning',
        oldValue: [
          if (o.dueDate.isNotEmpty) 'livraison ${o.dueDate} ${o.dueTime}',
          if (o.appointmentAt != null) 'rdv ${o.appointmentAt}',
        ].join(' · '),
        newValue: [
          if (due != null) 'livraison ${_key(due)} ${dueTime ?? ''}',
          if (appointment != null) 'rdv $appointment',
        ].join(' · '));
    Commerce.commit(b);
  }

  /// Ajoute un fichier (déjà envoyé dans les blobs) à la commande.
  static Future<void> addAttachment(Session s, ShopOrder o, String url, String name) async {
    final b = Commerce.batch();
    b.update(Db.orders.doc(o.id), {
      'attachments': FieldValue.arrayUnion([
        {'url': url, 'name': name}
      ]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _event(b, s, o.id, 'fichier', newValue: name);
    Commerce.commit(b);
  }

  /// Paiements liés à la commande (avance et soldes).
  static Stream<List<Payment>> paymentsOf(String shopId, String orderId) =>
      Commerce.payments
          .where('shopId', isEqualTo: shopId)
          .where('targetType', isEqualTo: 'order')
          .where('targetId', isEqualTo: orderId)
          .snapshots(includeMetadataChanges: true)
          .map((x) => x.docs.map(Payment.fromDoc).toList()..sort((a, b) => b.at.compareTo(a.at)));

  /// Commandes directes d'une boutique (cache + serveur).
  static Stream<List<ShopOrder>> ofShop(String shopId) => Db.orders
      .where('shopId', isEqualTo: shopId)
      .where('source', whereIn: directSources.keys.toList())
      .snapshots(includeMetadataChanges: true)
      .map((q) {
        final l = q.docs.map(ShopOrder.fromDoc).toList();
        l.sort((a, b) => (b.createdAt ?? DateTime(2100)).compareTo(a.createdAt ?? DateTime(2100)));
        return l;
      });

  /// Message WhatsApp pour le client (lien prérempli ; l'agent confirme l'envoi).
  static String whatsappText(ShopOrder o, String shopName, [String? status]) {
    final st = status ?? o.status;
    final msg = directStatusMessages[st] ?? (orderStatusLabels[st] ?? '');
    final due = o.due == null
        ? ''
        : '\nLivraison prévue : ${o.due!.day.toString().padLeft(2, '0')}/${o.due!.month.toString().padLeft(2, '0')}'
            '${o.dueTime.isEmpty ? '' : ' à ${o.dueTime}'}';
    return 'Bonjour ${o.buyerName} 👋\n$shopName — commande ${o.displayNumber}\n$msg$due';
  }
}

String fcfaPlain(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '$b FCFA';
}
