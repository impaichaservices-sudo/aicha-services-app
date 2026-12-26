import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color, SnackBar, Text;
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/commerce.dart';
import '../models/direct_order.dart';
import '../models/order.dart';
import '../models/staff.dart';
import '../nav.dart';
import 'commerce_service.dart';
import 'db.dart';
import 'notify_service.dart';
import 'offline_queue.dart';
import 'session.dart';

/// Une ligne de commande : produit ou prestation, quantité, prix unitaire.
class DirectLine {
  String name;
  int qty;
  int unitPrice;
  String productId; // article du stock, ou ''
  DirectLine({this.name = '', this.qty = 1, this.unitPrice = 0, this.productId = ''});

  int get total => qty * unitPrice;

  Map<String, dynamic> toJson() =>
      {'name': name, 'qty': qty, 'unitPrice': unitPrice, 'productId': productId};

  static DirectLine fromJson(Map m) => DirectLine(
        name: '${m['name'] ?? ''}',
        qty: (m['qty'] as num?)?.toInt() ?? 1,
        unitPrice: (m['unitPrice'] as num?)?.toInt() ?? 0,
        productId: '${m['productId'] ?? ''}',
      );
}

/// Une commande à créer (formulaire « Nouvelle commande directe »).
class DirectOrderDraft {
  /// Rendez-vous seul (essayage, devis, formation…), sans commande.
  bool rdvOnly = false;
  /// Produits et prestations (plusieurs lignes possibles).
  List<DirectLine> lines = [];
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

  Map<String, dynamic> toJson() => {
        'source': source, 'customerName': customerName, 'phone': phone, 'company': company,
        'address': address, 'category': category, 'description': description, 'qty': qty,
        'specs': specs, 'notes': notes, 'attachments': attachments, 'requiresProof': requiresProof,
        'received': received.millisecondsSinceEpoch, 'due': due?.millisecondsSinceEpoch,
        'dueTime': dueTime, 'appointment': appointment?.millisecondsSinceEpoch,
        'appointmentNote': appointmentNote, 'price': price, 'advance': advance,
        'payMethod': payMethod, 'delivery': delivery,
        'rdvOnly': rdvOnly, 'lines': [for (final l in lines) l.toJson()],
      };

  static DirectOrderDraft fromJson(Map m) {
    DateTime? t(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
    return DirectOrderDraft()
      ..source = '${m['source'] ?? 'boutique'}'
      ..customerName = '${m['customerName'] ?? ''}'
      ..phone = '${m['phone'] ?? ''}'
      ..company = '${m['company'] ?? ''}'
      ..address = '${m['address'] ?? ''}'
      ..category = '${m['category'] ?? 'autre'}'
      ..description = '${m['description'] ?? ''}'
      ..qty = (m['qty'] as num?)?.toInt() ?? 1
      ..specs = {for (final e in ((m['specs'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'}
      ..notes = '${m['notes'] ?? ''}'
      ..attachments = [
        for (final a in (m['attachments'] as List?) ?? const [])
          {for (final e in (a as Map).entries) '${e.key}': '${e.value}'}
      ]
      ..requiresProof = m['requiresProof'] != false
      ..received = t(m['received']) ?? DateTime.now()
      ..due = t(m['due'])
      ..dueTime = '${m['dueTime'] ?? ''}'
      ..appointment = t(m['appointment'])
      ..appointmentNote = '${m['appointmentNote'] ?? ''}'
      ..price = (m['price'] as num?)?.toInt() ?? 0
      ..advance = (m['advance'] as num?)?.toInt() ?? 0
      ..payMethod = '${m['payMethod'] ?? 'especes'}'
      ..delivery = '${m['delivery'] ?? 'retrait'}'
      ..rdvOnly = m['rdvOnly'] == true
      ..lines = [for (final l in (m['lines'] as List?) ?? const []) DirectLine.fromJson(l as Map)];
  }
}

/// Commande refusée par le serveur, gardée sur le téléphone pour réessayer.
class FailedDirectOrder {
  final String id;
  final String shopId;
  final String number;
  final String error;
  final DirectOrderDraft draft;
  FailedDirectOrder(this.id, this.shopId, this.number, this.error, this.draft);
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
  'note': 'Note interne',
  'bon_travail': 'Bon de travail généré',
};

/// Commandes directes : création hors connexion, affectation, étapes, historique.
class DirectOrders {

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
  static Future<String> create(Session s, String shopId, DirectOrderDraft f,
      {String? id, String? presetNumber, bool retry = false}) async {
    final ref = id == null ? Db.orders.doc() : Db.orders.doc(id);
    final String number = presetNumber ?? await Commerce.nextNumber(s, shopId, 'CMD', 'cmd');
    final buyerId = await findAccount(shopId, f.phone);
    final custId = customerIdFor(shopId, f.phone);
    final b = Commerce.batch();
    final status = (f.rdvOnly || f.appointment != null) ? 'rdv' : 'recue';
    final lines = f.lines.where((l) => l.name.trim().isNotEmpty && l.qty > 0).toList();
    final items = lines.isNotEmpty
        ? [
            for (final l in lines)
              OrderItem(
                itemId: l.productId,
                type: 'direct',
                name: l.name.trim(),
                price: l.unitPrice,
                unit: 'pièce',
                qty: l.qty,
                fileUrl: '',
                fileName: '',
                note: '',
              ).toMap(),
          ]
        : [
            OrderItem(
              itemId: '',
              type: 'direct',
              name: f.rdvOnly
                  ? 'Rendez-vous — ${f.description}'.trim()
                  : '${categoryLabel(f.category)} — ${f.description}'.trim(),
              price: f.qty > 0 ? (f.price ~/ f.qty) : f.price,
              unit: 'pièce',
              qty: f.qty,
              fileUrl: '',
              fileName: '',
              note: f.notes,
            ).toMap(),
          ];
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
      'requiresProof': f.rdvOnly ? false : f.requiresProof,
      'kind': f.rdvOnly ? 'rdv' : 'commande',
      'items': items,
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
    // La commande part seule : si la fiche client ou le journal sont refusés,
    // la commande n'est pas perdue pour autant.
    final write = b.commit();
    SyncStatus.trackWrite(write);
    await _keepFailed(ref.id, shopId, number, f, remove: true);
    write.catchError((Object e) {
      _keepFailed(ref.id, shopId, number, f, error: '$e');
    });
    if (retry) return ref.id;
    final b2 = Commerce.batch();
    if (f.phone.isNotEmpty && (s.can('sales') || s.can('docs') || s.can('payments') || canCreate(s, shopId))) {
      Commerce.upsertCustomer(b2, shopId, f.customerName, f.phone);
    }
    final dev = await Commerce.deviceId();
    Commerce.log(b2, s, shopId, 'commande_directe', 'order', ref.id, dev,
        {'numero': number, 'client': f.customerName, 'total': f.price});
    Commerce.commit(b2);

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
      } catch (e) {
        // La commande est gardée ; seule l'avance n'a pas pu être notée.
        messengerKey.currentState?.showSnackBar(SnackBar(
          backgroundColor: const Color(0xFFE65100),
          duration: const Duration(seconds: 10),
          content: Text('Commande $number enregistrée, mais l\'avance n\'a pas été notée : '
              '${'$e'.replaceFirst('Exception: ', '')}'),
        ));
      }
    }
    NotifyService.toStaff(
      shopId: shopId,
      title: f.rdvOnly ? 'Nouveau rendez-vous $number' : 'Nouvelle commande directe $number',
      body: f.rdvOnly && f.appointment != null
          ? '${f.customerName} • ${f.appointment!.day}/${f.appointment!.month} à '
              '${f.appointment!.hour.toString().padLeft(2, '0')}:${f.appointment!.minute.toString().padLeft(2, '0')}'
          : '${f.customerName} • ${categoryLabel(f.category)}',
      data: {'type': 'order', 'orderId': ref.id},
    );
    if (buyerId.isNotEmpty) {
      NotifyService.toUser(
        uid: buyerId,
        kind: 'orders',
        title: 'AÏCHA SERVICES',
        body: f.rdvOnly
            ? 'Rendez-vous $number enregistré. Nous vous rappellerons la veille.'
            : 'Commande $number enregistrée. Suivez-la dans l\'application.',
        data: {'type': 'order', 'orderId': ref.id},
      );
    }
    return ref.id;
  }

  /// Commandes refusées par le serveur (gardées sur ce téléphone).
  static final failed = ValueNotifier<List<FailedDirectOrder>>([]);
  static const _failKey = 'direct_failed';

  static Future<void> loadFailed() async {
    final m = await Commerce.localGet(_failKey) ?? const {};
    failed.value = [
      for (final e in m.entries)
        if (e.value is Map)
          FailedDirectOrder(
            e.key,
            '${(e.value as Map)['shopId'] ?? 'main'}',
            '${(e.value as Map)['number'] ?? ''}',
            '${(e.value as Map)['error'] ?? ''}',
            DirectOrderDraft.fromJson(((e.value as Map)['draft'] as Map?) ?? const {}),
          ),
    ];
  }

  static Future<void> _keepFailed(String id, String shopId, String number, DirectOrderDraft f,
      {String error = '', bool remove = false}) async {
    try {
      final m = Map<String, dynamic>.from(await Commerce.localGet(_failKey) ?? const {});
      if (remove) {
        if (!m.containsKey(id)) return;
        m.remove(id);
      } else {
        m[id] = {'shopId': shopId, 'number': number, 'error': error, 'draft': f.toJson()};
      }
      await Commerce.localSet(_failKey, m);
      await loadFailed();
    } catch (_) {}
  }

  /// Renvoie une commande refusée (par exemple après la mise à jour des règles).
  static Future<void> retryFailed(Session s, FailedDirectOrder x) =>
      create(s, x.shopId, x.draft, id: x.id, presetNumber: x.number, retry: true);

  /// Abandonne une commande refusée (après l'avoir ressaisie, par exemple).
  static Future<void> dropFailed(FailedDirectOrder x) =>
      _keepFailed(x.id, x.shopId, x.number, x.draft, remove: true);

  /// Affecte un agent ; il reçoit une notification.
  static Future<void> assign(Session s, ShopOrder o, StaffMember m, {String note = ''}) async {
    final b = Commerce.batch();
    b.update(Db.orders.doc(o.id), {
      'assignedTo': m.uid,
      'assignedName': m.name,
      'assignedAt': FieldValue.serverTimestamp(),
      'assignNote': note,
      if (o.steps.contains('affectee') &&
          o.steps.indexOf(o.status) < o.steps.indexOf('affectee')) ...{
        'status': 'affectee',
        'statusTimes.affectee': FieldValue.serverTimestamp(),
      },
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _event(b, s, o.id, 'affectation',
        oldValue: o.assignedName, newValue: note.isEmpty ? m.name : '${m.name} — $note');
    Commerce.commit(b);
    NotifyService.toUser(
      uid: m.uid,
      kind: 'orders',
      title: 'Nouveau travail : ${o.displayNumber}',
      body: '${o.buyerName} • ${o.isDirect ? categoryLabel(o.category) : o.itemsSummary}'
          '${note.isEmpty ? '' : ' — $note'}',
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
    if (status == 'annulee') {
      NotifyService.toStaff(
        shopId: o.shopId,
        title: 'Commande annulée : ${o.displayNumber}',
        body: '${o.buyerName} • par ${s.me.name}',
        data: {'type': 'order', 'orderId': o.id},
      );
    }
    if (!o.isDirect) {
      // Commande de l'application : message dans la discussion + notification au client.
      final msg = orderStatusMessages[status];
      if (msg != null && o.buyerId.isNotEmpty) {
        Db.sendMessage(
          conversationId: Db.orderConversationId(o.id),
          createIfMissing: Db.orderConversationData(o),
          senderId: s.uid,
          senderRole: 'shop',
          senderName: s.teamName(o.shopId),
          text: 'Commande ${o.displayNumber} : $msg',
          type: 'system',
          notify: false,
        ).catchError((_) {});
        NotifyService.toUser(
          uid: o.buyerId,
          kind: 'orders',
          title: 'AÏCHA SERVICES',
          body: 'Votre commande #${o.displayNumber} : $msg',
          data: {'type': 'order', 'orderId': o.id},
        );
      }
      return;
    }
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

  /// Note interne de l'équipe (jamais visible par le client).
  static Future<void> addNote(Session s, ShopOrder o, String text) async {
    final b = Commerce.batch();
    _event(b, s, o.id, 'note', newValue: text);
    Commerce.commit(b);
  }

  /// Trace dans l'historique (ex. bon de travail généré).
  static Future<void> trace(Session s, ShopOrder o, String action, String value) async {
    final b = Commerce.batch();
    _event(b, s, o.id, action, newValue: value);
    Commerce.commit(b);
  }

  /// Encaisse une avance ou un solde (système central des paiements + historique).
  static Future<void> pay(Session s, ShopOrder o, int amount, String method) async {
    await Commerce.recordPayment(
      s: s,
      shopId: o.shopId,
      customerId: o.customerId,
      targetType: 'order',
      targetId: o.id,
      targetNumber: o.displayNumber,
      amount: amount,
      method: method,
    );
    final b = Commerce.batch();
    _event(b, s, o.id, 'paiement', newValue: '${fcfaPlain(amount)} (${directPayMethods[method] ?? method})');
    Commerce.commit(b);
    NotifyService.toStaff(
      shopId: o.shopId,
      title: 'Paiement reçu : ${o.displayNumber}',
      body: '${fcfaPlain(amount)} • ${o.buyerName} • ${s.me.name}',
      data: {'type': 'order', 'orderId': o.id},
    );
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
  // Les 400 commandes directes les plus récentes (avant : toutes, depuis le début).
  static Stream<List<ShopOrder>> ofShop(String shopId) => recentOrAll(
          Db.orders
              .where('shopId', isEqualTo: shopId)
              .where('source', whereIn: directSources.keys.toList()),
          'createdAt',
          400,
          includeMetadataChanges: true)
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
