import 'package:cloud_firestore/cloud_firestore.dart';

/// AGPRINT'CALC — tarifs d'impression d'une boutique (document printPricing/{shopId}).
class PrintPricing {
  final String shopId;
  final int pricePerM2; // prix de vente d'un m² d'impression
  final int designFee; // conception graphique
  final int transportFee; // transport
  final Map<String, int> types; // types de travaux avec leur propre prix au m²
  final String updatedByName;
  final DateTime? updatedAt;

  const PrintPricing({
    required this.shopId,
    this.pricePerM2 = 0,
    this.designFee = 0,
    this.transportFee = 0,
    this.types = const {},
    this.updatedByName = '',
    this.updatedAt,
  });

  bool get configured => pricePerM2 > 0 || types.values.any((v) => v > 0);

  /// Prix au m² pour un type de travail ('' = tarif général).
  int rateFor(String type) => type.isEmpty ? pricePerM2 : (types[type] ?? pricePerM2);

  factory PrintPricing.fromDoc(String shopId, DocumentSnapshot<Map<String, dynamic>> d) =>
      PrintPricing.fromMap(shopId, d.data() ?? const <String, dynamic>{});

  factory PrintPricing.fromMap(String shopId, Map<String, dynamic> m) {
    final t = m['types'];
    final at = m['updatedAt'];
    return PrintPricing(
      shopId: shopId,
      pricePerM2: (m['pricePerM2'] as num?)?.toInt() ?? 0,
      designFee: (m['designFee'] as num?)?.toInt() ?? 0,
      transportFee: (m['transportFee'] as num?)?.toInt() ?? 0,
      types: t is Map
          ? t.map((k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0))
          : const {},
      updatedByName: (m['updatedByName'] ?? '') as String,
      updatedAt: at is Timestamp
          ? at.toDate()
          : (at is int ? DateTime.fromMillisecondsSinceEpoch(at) : null),
    );
  }

  /// Pour la copie gardée sur l'appareil.
  Map<String, dynamic> toLocal() => {
        ...values(),
        'updatedByName': updatedByName,
        if (updatedAt != null) 'updatedAt': updatedAt!.millisecondsSinceEpoch,
      };

  Map<String, dynamic> values() => {
        'pricePerM2': pricePerM2,
        'designFee': designFee,
        'transportFee': transportFee,
        'types': types,
      };
}

/// Résultat d'un calcul (avant ou après enregistrement).
class PrintResult {
  final double width;
  final double height;
  final String unit; // 'cm' | 'm'
  final int qty;
  final String workType;
  final int rate;
  final int designFee;
  final int transportFee;

  const PrintResult({
    required this.width,
    required this.height,
    required this.unit,
    required this.qty,
    required this.workType,
    required this.rate,
    required this.designFee,
    required this.transportFee,
  });

  double get widthCm => unit == 'm' ? width * 100 : width;
  double get heightCm => unit == 'm' ? height * 100 : height;

  /// Surface d'une pièce en m².
  double get unitArea => widthCm * heightCm / 10000;
  double get totalArea => widthCm * heightCm * qty / 10000;

  /// Même formule que dans les règles de sécurité (ne pas changer l'ordre).
  int get printPrice => (widthCm * heightCm * qty * rate / 10000).round();
  int get total => printPrice + designFee + transportFee;

  bool get valid => width > 0 && height > 0 && qty > 0;
}

String num2(double v) {
  final s = v.toStringAsFixed(2);
  return s.endsWith('.00') ? s.substring(0, s.length - 3) : (s.endsWith('0') ? s.substring(0, s.length - 1) : s);
}

/// Calcul enregistré (printCalcs/{id}) : les tarifs utilisés sont copiés dedans,
/// une modification ultérieure des tarifs ne change jamais son montant.
class PrintCalc {
  final String id;
  final String shopId;
  final String number;
  final PrintResult r;
  final String customerName;
  final String customerPhone;
  final String note;
  final String createdBy;
  final String createdByName;
  final DateTime? at;
  final String quoteId;
  final String quoteNumber;
  final String invoiceId;
  final String invoiceNumber;

  const PrintCalc({
    required this.id,
    required this.shopId,
    required this.number,
    required this.r,
    this.customerName = '',
    this.customerPhone = '',
    this.note = '',
    this.createdBy = '',
    this.createdByName = '',
    this.at,
    this.quoteId = '',
    this.quoteNumber = '',
    this.invoiceId = '',
    this.invoiceNumber = '',
  });

  factory PrintCalc.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    double n(String k) => (m[k] as num?)?.toDouble() ?? 0;
    int i(String k) => (m[k] as num?)?.toInt() ?? 0;
    String s(String k) => (m[k] ?? '').toString();
    return PrintCalc(
      id: d.id,
      shopId: s('shopId'),
      number: s('number'),
      r: PrintResult(
        width: n('width'),
        height: n('height'),
        unit: s('unit').isEmpty ? 'cm' : s('unit'),
        qty: i('qty'),
        workType: s('workType'),
        rate: i('rate'),
        designFee: i('designFee'),
        transportFee: i('transportFee'),
      ),
      customerName: s('customerName'),
      customerPhone: s('customerPhone'),
      note: s('note'),
      createdBy: s('createdBy'),
      createdByName: s('createdByName'),
      at: (m['createdAt'] as Timestamp?)?.toDate() ??
          (m['localAt'] is int ? DateTime.fromMillisecondsSinceEpoch(m['localAt'] as int) : null),
      quoteId: s('quoteId'),
      quoteNumber: s('quoteNumber'),
      invoiceId: s('invoiceId'),
      invoiceNumber: s('invoiceNumber'),
    );
  }

  /// Description pour une ligne de devis / facture.
  String get label {
    final type = r.workType.isEmpty ? 'Impression' : 'Impression ${r.workType}';
    return '$type ${num2(r.width)} x ${num2(r.height)} ${r.unit}'
        ' - ${r.qty} pièce(s) - ${num2(r.totalArea)} m²';
  }
}
