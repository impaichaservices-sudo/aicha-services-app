import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aicha_media/aicha_media.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../nav.dart';
import 'db.dart';

/// État de synchronisation affiché en haut de l'application.
/// Écriture Firestore « hors connexion d'abord » : appliquée tout de suite sur
/// l'appareil, envoyée au serveur dès que la connexion revient. On n'attend
/// jamais plus de [wait] (sinon l'écran resterait bloqué sans Internet).
Future<void> syncWrite(Future<void> write,
    {Duration wait = const Duration(milliseconds: 1500)}) async {
  // Un refus rapide est renvoyé à l'écran qui a lancé l'envoi (il affiche
  // son propre message) ; un refus tardif est signalé par SyncStatus.
  var wasLate = false;
  SyncStatus.trackWrite(write, report: false);
  write.catchError((Object e) {
    if (wasLate) SyncStatus.reportRejected(e);
  });
  try {
    await write.timeout(wait);
  } on TimeoutException {
    // en attente de connexion : partira tout seul
    wasLate = true;
  }
}

/// Liste limitée aux [max] éléments les plus récents (tri sur [field]).
/// Il faut un index Firestore (firestore.indexes.json, publié par GitHub) :
/// tant qu'il n'existe pas, on retombe sur la liste complète, comme avant,
/// pour que rien ne disparaisse de l'écran.
Stream<QuerySnapshot<Map<String, dynamic>>> recentOrAll(
    Query<Map<String, dynamic>> base, String field, int max,
    {bool includeMetadataChanges = false}) {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;
  late final StreamController<QuerySnapshot<Map<String, dynamic>>> ctrl;
  void listen(Query<Map<String, dynamic>> q, {required bool limited}) {
    sub?.cancel();
    sub = q.snapshots(includeMetadataChanges: includeMetadataChanges).listen(
      ctrl.add,
      onError: (Object e) {
        if (limited && e is FirebaseException &&
            (e.code == 'failed-precondition' || e.code == 'invalid-argument')) {
          listen(base, limited: false); // index pas encore prêt
        } else {
          ctrl.addError(e);
        }
      },
    );
  }

  ctrl = StreamController<QuerySnapshot<Map<String, dynamic>>>(
    onListen: () => listen(base.orderBy(field, descending: true).limit(max), limited: true),
    onCancel: () => sub?.cancel(),
  );
  return ctrl.stream;
}

/// Lecture d'un document : serveur si possible (au plus [wait]),
/// sinon la copie gardée sur l'appareil.
Future<DocumentSnapshot<Map<String, dynamic>>> readDoc(
    DocumentReference<Map<String, dynamic>> ref,
    {Duration wait = const Duration(seconds: 4)}) async {
  try {
    return await ref.get().timeout(wait);
  } catch (_) {
    return ref.get(const GetOptions(source: Source.cache));
  }
}

/// Lecture d'une liste : serveur si possible, sinon la copie de l'appareil.
Future<QuerySnapshot<Map<String, dynamic>>> readQuery(Query<Map<String, dynamic>> q,
    {Duration wait = const Duration(seconds: 6)}) async {
  final server = q.get();
  try {
    return await server.timeout(wait);
  } on TimeoutException {
    // Connexion lente : on montre ce qui est déjà sur l'appareil, sauf si c'est vide
    // (nouvelle installation, version web) : dans ce cas on attend le serveur.
    try {
      final cached = await q.get(const GetOptions(source: Source.cache));
      if (cached.docs.isNotEmpty) return cached;
    } catch (_) {}
    try {
      return await server.timeout(const Duration(seconds: 40));
    } catch (_) {
      return q.get(const GetOptions(source: Source.cache));
    }
  } catch (e) {
    if (e is FirebaseException && e.code == 'permission-denied') {
      SyncStatus.denied.value = true; // les règles Firebase refusent la lecture
    }
    return q.get(const GetOptions(source: Source.cache));
  }
}

class SyncStatus {
  /// Nombre d'envois en attente (messages + commandes).
  static final pending = ValueNotifier<int>(0);

  /// true pendant 3 s après la fin d'une synchronisation (« Synchronisé »).
  static final justSynced = ValueNotifier<bool>(false);

  /// true si Firebase a refusé une lecture (règles pas à jour ou mal collées).
  static final denied = ValueNotifier<bool>(false);

  /// Nombre d'enregistrements refusés par le serveur depuis l'ouverture.
  static final rejected = ValueNotifier<int>(0);

  static int _writes = 0;
  static DateTime _lastAlert = DateTime(2000);

  /// Un envoi Firestore a été lancé : attendre qu'il parte vers le serveur.
  /// Si le serveur le refuse, un message rouge prévient l'utilisateur
  /// (avant, l'enregistrement disparaissait sans rien dire).
  static void trackWrite(Future<void> commit, {bool report = true}) {
    _writes++;
    _refresh();
    commit.then((_) {}, onError: (Object e) {
      if (report) reportRejected(e);
    }).whenComplete(() {
      _writes = _writes > 0 ? _writes - 1 : 0;
      _refresh(done: true);
    });
  }

  /// Le serveur a refusé un enregistrement : le dire clairement à l'écran.
  static void reportRejected(Object e) {
    final code = e is FirebaseException ? e.code : '';
    rejected.value++;
    debugPrint('Enregistrement refusé : $e');
    final now = DateTime.now();
    if (now.difference(_lastAlert) < const Duration(seconds: 5)) return;
    _lastAlert = now;
    final text = code == 'permission-denied'
        ? "⚠️ Enregistrement REFUSÉ par le serveur : vos droits ou les règles Firebase "
            "ne le permettent pas. Ce que vous venez de faire n'a pas été gardé."
        : "⚠️ Le serveur n'a pas accepté un enregistrement${code.isEmpty ? '' : ' ($code)'}. "
            "Ce que vous venez de faire n'a pas été gardé : réessayez.";
    messengerKey.currentState?.showSnackBar(SnackBar(
      backgroundColor: const Color(0xFFC62828),
      duration: const Duration(seconds: 8),
      content: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
    ));
  }

  static void _refresh({bool done = false}) {
    final before = pending.value;
    pending.value = _writes + OfflineQueue.count;
    if (done && before > 0 && pending.value == 0) {
      justSynced.value = true;
      Timer(const Duration(seconds: 3), () => justSynced.value = false);
    }
  }

  static void refresh() => _refresh(done: true);
}

/// Commandes préparées sans connexion : enregistrées sur le téléphone,
/// envoyées automatiquement dès que la connexion revient.
class OfflineQueue {
  static List<Map<String, dynamic>> _orders = [];
  static bool _loaded = false;
  static bool _flushing = false;
  static Timer? _timer;

  static int get count => _orders.length;

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/commandes_en_attente.json');
  }

  static Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final list = jsonDecode(await f.readAsString()) as List;
        _orders = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {
      _orders = [];
    }
    SyncStatus.refresh();
  }

  static Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode(_orders), flush: true);
    } catch (_) {}
  }

  /// Ne garde que des valeurs simples (texte, nombres, listes, cartes).
  static dynamic _plain(dynamic v) {
    if (v is Map) {
      final out = <String, dynamic>{};
      v.forEach((k, x) {
        if (x is FieldValue) return;
        out[k.toString()] = _plain(x);
      });
      return out;
    }
    if (v is List) return v.map(_plain).toList();
    if (v is Timestamp) return v.toDate().toIso8601String();
    if (v is DateTime) return v.toIso8601String();
    return v;
  }

  static Future<void> addOrder({
    required String orderId,
    required Map<String, dynamic> data,
    required Map<String, int> bookings,
    required String shopCode,
  }) async {
    await _load();
    _orders.add({
      'orderId': orderId,
      'data': _plain(data),
      'bookings': bookings,
      'shopCode': shopCode,
      'savedAt': DateTime.now().toIso8601String(),
    });
    await _save();
    SyncStatus.refresh();
    start();
  }

  /// Relance l'envoi toutes les 30 s tant qu'il reste des commandes.
  static void start() {
    _load().then((_) {
      flush();
      _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => flush());
    });
  }

  static Future<void> flush() async {
    await _load();
    if (_flushing || _orders.isEmpty) return;
    _flushing = true;
    try {
      for (final q in List<Map<String, dynamic>>.from(_orders)) {
        try {
          final number = await Db.createOrderFromMap(
            orderId: q['orderId'] as String,
            data: Map<String, dynamic>.from(q['data'] as Map),
            bookings: Map<String, int>.from(
                (q['bookings'] as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt()))),
            shopCode: (q['shopCode'] ?? '') as String,
          ).timeout(const Duration(seconds: 20));
          _orders.remove(q);
          await _save();
          messengerKey.currentState?.showSnackBar(SnackBar(
              content: Text('Commande $number envoyée ✅ (synchronisée)')));
        } catch (_) {
          break; // toujours pas de connexion : on réessaiera
        }
      }
    } finally {
      _flushing = false;
      SyncStatus.refresh();
    }
  }
}

/// Bandeau en bas de l'écran : connexion Internet et synchronisation.
///  - rouge « Pas de connexion Internet » quand le réseau est coupé ;
///  - orange « Synchronisation en attente » tant que des envois attendent ;
///  - vert « Connexion rétablie » / « Synchronisé » pendant 3 s.
class SyncBanner extends StatefulWidget {
  const SyncBanner({super.key});

  @override
  State<SyncBanner> createState() => _SyncBannerState();
}

class _SyncBannerState extends State<SyncBanner> {
  static bool _watching = false;
  bool _wasOffline = false;
  bool _backOnline = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (!_watching && !kIsWeb) {
      _watching = true;
      AichaMedia.watchNetwork();
    }
    AichaMedia.online.addListener(_onNet);
  }

  void _onNet() {
    final on = AichaMedia.online.value;
    if (!on) {
      _wasOffline = true;
    } else if (_wasOffline) {
      _wasOffline = false;
      _backOnline = true;
      _t?.cancel();
      _t = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _backOnline = false);
      });
      OfflineQueue.flush();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _t?.cancel();
    AichaMedia.online.removeListener(_onNet);
    super.dispose();
  }

  Widget _bar(Color bg, Color fg, IconData icon, String text) => Material(
        color: bg,
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            child: Row(children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(text,
                    style: TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700, color: fg)),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: SyncStatus.pending,
      builder: (_, n, __) => ValueListenableBuilder<bool>(
        valueListenable: SyncStatus.justSynced,
        builder: (_, synced, __) {
          final on = AichaMedia.online.value;
          if (!on) {
            return _bar(const Color(0xFFC62828), Colors.white, Icons.wifi_off_rounded,
                n > 0
                    ? 'Pas de connexion Internet • $n envoi(s) en attente'
                    : 'Pas de connexion Internet • vos envois partiront au retour du réseau');
          }
          if (n > 0) {
            return _bar(const Color(0xFFFFF4E5), const Color(0xFF8A5200),
                Icons.cloud_upload_outlined, 'Synchronisation en attente ($n)…');
          }
          if (_backOnline || synced) {
            return _bar(const Color(0xFFEAF6E5), const Color(0xFF1E8B09),
                Icons.wifi_rounded,
                _backOnline ? 'Connexion rétablie ✅' : 'Synchronisé ✅');
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }
}
