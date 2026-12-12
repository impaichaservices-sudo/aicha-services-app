import 'package:cloud_firestore/cloud_firestore.dart';

/// Catégories de dépenses de la boutique.
const expenseCategories = {
  'loyer': ('Loyer', 0xFF6D4C41),
  'electricite': ('Électricité', 0xFFF9A825),
  'eau': ('Eau', 0xFF0288D1),
  'telephone': ('Téléphone / Internet', 0xFF5E35B1),
  'encre': ('Encre et consommables', 0xFF00897B),
  'papier': ('Papier et supports', 0xFF558B2F),
  'transport': ('Transport', 0xFF3949AB),
  'salaires': ('Salaires', 0xFFD81B60),
  'entretien': ('Entretien / réparation', 0xFF757575),
  'taxes': ('Impôts et taxes', 0xFF8E24AA),
  'autre': ('Autre', 0xFF455A64),
};

/// Dépense (charges) : expenses/{id}.
class Expense {
  final String id;
  final String shopId;
  final int amount;
  final String category;
  final String note;
  final String day; // aaaa-mm-jj
  final String month; // aaaa-mm
  final String byName;
  final String byUid;

  const Expense({
    required this.id,
    required this.shopId,
    required this.amount,
    required this.category,
    this.note = '',
    required this.day,
    required this.month,
    this.byName = '',
    this.byUid = '',
  });

  String get label => expenseCategories[category]?.$1 ?? 'Autre';

  factory Expense.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    return Expense(
      id: d.id,
      shopId: '${m['shopId'] ?? ''}',
      amount: (m['amount'] as num?)?.toInt() ?? 0,
      category: '${m['category'] ?? 'autre'}',
      note: '${m['note'] ?? ''}',
      day: '${m['day'] ?? ''}',
      month: '${m['month'] ?? ''}',
      byName: '${m['byName'] ?? ''}',
      byUid: '${m['byUid'] ?? ''}',
    );
  }
}

/// Objectifs de ventes du mois : goals/{shopId}_{aaaa-mm}, champ goals {uid: montant}.
class MonthGoals {
  final String shopId;
  final String month;
  final Map<String, int> goals;
  const MonthGoals(this.shopId, this.month, this.goals);

  int of(String uid) => goals[uid] ?? 0;

  factory MonthGoals.fromDoc(String shopId, String month, DocumentSnapshot<Map<String, dynamic>> d) {
    final g = d.data()?['goals'];
    return MonthGoals(shopId, month, {
      if (g is Map)
        for (final e in g.entries) '${e.key}': (e.value as num?)?.toInt() ?? 0,
    });
  }
}
