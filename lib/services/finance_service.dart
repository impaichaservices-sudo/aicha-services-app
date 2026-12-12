import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/commerce.dart';
import '../models/finance.dart';
import '../models/rating.dart';
import 'offline_queue.dart';
import 'session.dart';

/// Dépenses de la boutique et objectifs des agents.
class Finance {
  static final _fs = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get expenses => _fs.collection('expenses');
  static CollectionReference<Map<String, dynamic>> get goals => _fs.collection('goals');

  /// Peut noter les dépenses : Super Admin, responsable ou agent avec la permission.
  static bool canExpenses(Session s, String shopId) =>
      s.isSuper ||
      (s.isStaff && s.staff!.shopId == shopId && (s.staff!.isManager || s.staff!.can('expenses')));

  static bool canGoals(Session s, String shopId) =>
      s.isSuper || (s.isStaff && s.staff!.shopId == shopId && s.staff!.isManager);

  static Stream<List<Expense>> expensesOf(String shopId, String month) => expenses
      .where('shopId', isEqualTo: shopId)
      .where('month', isEqualTo: month)
      .snapshots(includeMetadataChanges: true)
      .map((q) => q.docs.map(Expense.fromDoc).toList()..sort((a, b) => b.day.compareTo(a.day)));

  /// Enregistrée tout de suite sur l'appareil (marche sans connexion).
  static Future<void> addExpense(Session s, String shopId, int amount, String category,
      String note, DateTime date) {
    return syncWrite(expenses.doc().set({
      'shopId': shopId,
      'amount': amount,
      'category': category,
      'note': note,
      'day': dayKey(date),
      'month': monthKey(date),
      'byUid': s.uid,
      'byName': s.me.name,
      'createdAt': FieldValue.serverTimestamp(),
    }));
  }

  static Future<void> deleteExpense(String id) => syncWrite(expenses.doc(id).delete());

  static DocumentReference<Map<String, dynamic>> goalsRef(String shopId, String month) =>
      goals.doc('${shopId}_$month');

  static Stream<MonthGoals> goalsOf(String shopId, String month) => goalsRef(shopId, month)
      .snapshots()
      .map((d) => MonthGoals.fromDoc(shopId, month, d));

  static Future<void> setGoals(Session s, String shopId, String month, Map<String, int> g) =>
      syncWrite(goalsRef(shopId, month).set({
        'shopId': shopId,
        'month': month,
        'goals': g,
        'by': s.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      }));
}
