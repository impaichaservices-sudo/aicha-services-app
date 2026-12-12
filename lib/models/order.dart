import 'package:cloud_firestore/cloud_firestore.dart';

/// Étapes du suivi, dans l'ordre (hors « annulée »).
const orderSteps = ['nouvelle', 'confirmee', 'en_cours', 'prete', 'livree'];

const orderStatusLabels = {
  'nouvelle': 'Nouvelle',
  'confirmee': 'Confirmée',
  'en_cours': 'En préparation',
  'prete': 'Prête',
  'livree': 'Livrée / retirée',
  'annulee': 'Annulée',
};

/// Message envoyé automatiquement au client quand le statut change.
const orderStatusMessages = {
  'confirmee': 'Votre commande est confirmée. Nous la préparons.',
  'en_cours': 'Votre commande est en cours de préparation.',
  'prete': 'Votre commande est prête !',
  'livree': 'Votre commande a été livrée / retirée. Merci de votre confiance ! '
      'Donnez-nous votre avis : ouvrez la commande et touchez « Donner mon avis ».',
  'annulee': 'Votre commande a été annulée.',
};

const paymentMethodLabels = {
  'especes': 'Espèces (à la livraison ou au retrait)',
  'orange': 'Orange Money',
  'moov': 'Moov Money',
  'carte': 'Carte bancaire',
};

const paymentStatusLabels = {
  'en_attente': 'Paiement en attente',
  'paye': 'Payé',
  'echec': 'Paiement échoué',
};

class OrderItem {
  final String itemId;
  final String type;
  final String name;
  final int price;
  final String unit;
  final int qty;
  final String fileUrl;
  final String fileName;
  final String note;

  const OrderItem({
    required this.itemId,
    required this.type,
    required this.name,
    required this.price,
    required this.unit,
    required this.qty,
    this.fileUrl = '',
    this.fileName = '',
    this.note = '',
  });

  bool get onQuote => price <= 0;

  Map<String, dynamic> toMap() => {
        'itemId': itemId,
        'type': type,
        'name': name,
        'price': price,
        'unit': unit,
        'qty': qty,
        'fileUrl': fileUrl,
        'fileName': fileName,
        'note': note,
      };

  factory OrderItem.fromMap(Map<String, dynamic> m) => OrderItem(
        itemId: (m['itemId'] ?? '') as String,
        type: (m['type'] ?? '') as String,
        name: (m['name'] ?? '') as String,
        price: (m['price'] as num?)?.toInt() ?? 0,
        unit: (m['unit'] ?? '') as String,
        qty: (m['qty'] as num?)?.toInt() ?? 1,
        fileUrl: (m['fileUrl'] ?? '') as String,
        fileName: (m['fileName'] ?? '') as String,
        note: (m['note'] ?? '') as String,
      );
}

/// Maquette (BAT) envoyée au client pour validation avant impression.
class OrderProof {
  final String url;
  final String name;
  final String status; // attente | validee | modifier
  final String comment;
  final int version;
  final DateTime? at;

  const OrderProof({
    required this.url,
    required this.name,
    this.status = 'attente',
    this.comment = '',
    this.version = 1,
    this.at,
  });

  bool get waiting => status == 'attente';
  bool get approved => status == 'validee';
  bool get toChange => status == 'modifier';

  static OrderProof? fromMap(Object? v) {
    if (v is! Map || '${v['url'] ?? ''}'.isEmpty) return null;
    return OrderProof(
      url: '${v['url']}',
      name: '${v['name'] ?? 'maquette'}',
      status: '${v['status'] ?? 'attente'}',
      comment: '${v['comment'] ?? ''}',
      version: (v['version'] as num?)?.toInt() ?? 1,
      at: (v['at'] as Timestamp?)?.toDate(),
    );
  }
}

class ShopOrder {
  final String id;
  final String number; // AS-00125
  final String shopId;
  final String buyerId;
  final String buyerName;
  final String phone;
  final String delivery; // 'livraison' | 'retrait'
  final String city;
  final String address;
  final String deliveryInfo;
  final List<OrderItem> items;
  final int subtotal;
  final int deliveryFee;
  final int total;
  final bool quoteNeeded;
  final int? quotedTotal;
  final String adminNote;
  final String handledByName; // agent qui a traité la commande
  final String paymentMethod;
  final String paymentStatus;
  final String status;
  final DateTime? createdAt;
  final Map<String, DateTime> statusTimes; // heure de chaque étape
  final String dueDate; // date prévue aaaa-mm-jj ('' = non fixée)
  final OrderProof? proof;

  const ShopOrder({
    this.id = '',
    this.number = '',
    this.shopId = 'main',
    required this.buyerId,
    required this.buyerName,
    required this.phone,
    required this.delivery,
    required this.city,
    required this.address,
    this.deliveryInfo = '',
    required this.items,
    required this.subtotal,
    required this.deliveryFee,
    required this.total,
    required this.quoteNeeded,
    this.quotedTotal,
    this.adminNote = '',
    this.handledByName = '',
    required this.paymentMethod,
    this.paymentStatus = 'en_attente',
    this.status = 'nouvelle',
    this.createdAt,
    this.statusTimes = const {},
    this.dueDate = '',
    this.proof,
  });

  DateTime? get due => dueDate.isEmpty ? null : DateTime.tryParse(dueDate);

  /// En retard : date prévue dépassée et pas encore prête.
  bool get late {
    final d = due;
    if (d == null || isClosed || status == 'prete') return false;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).isAfter(d);
  }

  bool get dueToday {
    final d = due;
    if (d == null) return false;
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  /// Étape suivante du suivi ('' si terminée).
  String get nextStep {
    final i = orderSteps.indexOf(status);
    if (i < 0 || i >= orderSteps.length - 1) return '';
    return orderSteps[i + 1];
  }

  bool get isOnlinePayment => paymentMethod != 'especes';
  bool get isDelivery => delivery == 'livraison';
  bool get isClosed => status == 'livree' || status == 'annulee';
  int get itemCount => items.fold(0, (s, i) => s + i.qty);

  /// Montant à payer, ou null si le devis n'est pas encore prêt.
  int? get amountDue => quotedTotal ?? (quoteNeeded ? null : total);

  bool get canPay =>
      isOnlinePayment &&
      paymentStatus != 'paye' &&
      status != 'annulee' &&
      amountDue != null;

  String get shortId => id.length >= 6 ? id.substring(0, 6).toUpperCase() : id;

  /// Numéro affiché : AS-00125 (ou l'identifiant court pour les anciennes).
  String get displayNumber => number.isNotEmpty ? number : shortId;

  String get itemsSummary => items.isEmpty
      ? ''
      : items.length == 1
      ? items.first.name
      : '${items.first.name} + ${items.length - 1} autre${items.length > 2 ? 's' : ''}';

  Map<String, dynamic> toNewMap() => {
        'shopId': shopId,
        'buyerId': buyerId,
        'buyerName': buyerName,
        'phone': phone,
        'delivery': delivery,
        'city': city,
        'address': address,
        'deliveryInfo': deliveryInfo,
        'items': items.map((i) => i.toMap()).toList(),
        'subtotal': subtotal,
        'deliveryFee': deliveryFee,
        'total': total,
        'quoteNeeded': quoteNeeded,
        'adminNote': '',
        'paymentMethod': paymentMethod,
        'paymentStatus': 'en_attente',
        'status': 'nouvelle',
        'createdAt': FieldValue.serverTimestamp(),
      };

  factory ShopOrder.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? <String, dynamic>{};
    final rawItems = (d['items'] as List?) ?? const [];
    return ShopOrder(
      id: doc.id,
      number: (d['number'] ?? '') as String,
      shopId: (d['shopId'] ?? 'main') as String,
      buyerId: (d['buyerId'] ?? '') as String,
      buyerName: (d['buyerName'] ?? '') as String,
      phone: (d['phone'] ?? '') as String,
      delivery: (d['delivery'] ?? 'retrait') as String,
      city: (d['city'] ?? '') as String,
      address: (d['address'] ?? '') as String,
      deliveryInfo: (d['deliveryInfo'] ?? '') as String,
      items: rawItems
          .map((e) => OrderItem.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      subtotal: (d['subtotal'] as num?)?.toInt() ?? 0,
      deliveryFee: (d['deliveryFee'] as num?)?.toInt() ?? 0,
      total: (d['total'] as num?)?.toInt() ?? 0,
      quoteNeeded: (d['quoteNeeded'] ?? false) as bool,
      quotedTotal: (d['quotedTotal'] as num?)?.toInt(),
      adminNote: (d['adminNote'] ?? '') as String,
      handledByName: (d['handledByName'] ?? '') as String,
      paymentMethod: (d['paymentMethod'] ?? 'especes') as String,
      paymentStatus: (d['paymentStatus'] ?? 'en_attente') as String,
      status: (d['status'] ?? 'nouvelle') as String,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
      statusTimes: {
        if (d['statusTimes'] is Map)
          for (final e in (d['statusTimes'] as Map).entries)
            if (e.value is Timestamp) '${e.key}': (e.value as Timestamp).toDate(),
      },
      dueDate: (d['dueDate'] ?? '') as String,
      proof: OrderProof.fromMap(d['proof']),
    );
  }
}
