import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import '../models/survey.dart';

/// Sondages clients : collection surveys/{id}, réponses dans surveys/{id}/responses.
class Surveys {
  static final _fs = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get col => _fs.collection('surveys');

  /// Lien à envoyer aux clients (page légère du site, sans compte).
  static String link(String id) => 'https://aichaservices.com/sondage.html?id=$id';

  static Stream<List<Survey>> all() => col.snapshots().map((q) {
        final l = q.docs.map(Survey.fromDoc).toList();
        l.sort((a, b) => (b.createdAt ?? DateTime(2100)).compareTo(a.createdAt ?? DateTime(2100)));
        return l;
      });

  /// Le sondage actif le plus récent (pour la carte de l'accueil client).
  static Stream<Survey?> latestActive() => col.where('active', isEqualTo: true).snapshots().map((q) {
        final l = q.docs.map(Survey.fromDoc).where((s) => s.questions.isNotEmpty).toList();
        if (l.isEmpty) return null;
        l.sort((a, b) => (b.createdAt ?? DateTime(2100)).compareTo(a.createdAt ?? DateTime(2100)));
        return l.first;
      }).handleError((_) {});

  static Future<String> save({
    String? id,
    required String title,
    required String intro,
    required List<SurveyQuestion> questions,
    required bool active,
    required String shopId,
    required String uid,
  }) async {
    final data = {
      'title': title.trim(),
      'intro': intro.trim(),
      'questions': questions.map((q) => q.toMap()).toList(),
      'active': active,
      'shopId': shopId,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (id == null) {
      final ref = col.doc();
      await ref.set({...data, 'createdAt': FieldValue.serverTimestamp(), 'createdBy': uid});
      return ref.id;
    }
    await col.doc(id).update(data);
    return id;
  }

  static Future<void> setActive(String id, bool v) =>
      col.doc(id).update({'active': v, 'updatedAt': FieldValue.serverTimestamp()});

  static Future<void> delete(String id) async {
    final r = await col.doc(id).collection('responses').get();
    for (final d in r.docs) {
      await d.reference.delete();
    }
    await col.doc(id).delete();
  }

  static Stream<List<SurveyResponse>> responses(String id) =>
      col.doc(id).collection('responses').snapshots().map((q) {
        final l = q.docs.map(SurveyResponse.fromDoc).toList();
        l.sort((a, b) => (b.at ?? DateTime(2100)).compareTo(a.at ?? DateTime(2100)));
        return l;
      });

  static Future<void> submit(String id, Map<String, dynamic> answers, {String? uid, String? name}) async {
    await col.doc(id).collection('responses').add({
      'answers': answers,
      'at': FieldValue.serverTimestamp(),
      'source': 'app',
      if (uid != null && uid.isNotEmpty) 'uid': uid,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
    });
    await _markAnswered(id);
  }

  // ---- « déjà répondu » mémorisé sur le téléphone ----
  static Set<String>? _answered;

  static Future<File?> _file() async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/surveys_answered.json');
    } catch (_) {
      return null;
    }
  }

  static Future<Set<String>> answered() async {
    if (_answered != null) return _answered!;
    final f = await _file();
    try {
      if (f != null && await f.exists()) {
        _answered = (jsonDecode(await f.readAsString()) as List).map((e) => '$e').toSet();
        return _answered!;
      }
    } catch (_) {}
    return _answered = <String>{};
  }

  static Future<void> _markAnswered(String id) async {
    final s = await answered();
    s.add(id);
    final f = await _file();
    try {
      await f?.writeAsString(jsonEncode(s.toList()));
    } catch (_) {}
  }
}
