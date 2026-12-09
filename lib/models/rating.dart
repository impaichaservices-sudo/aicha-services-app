import 'package:cloud_firestore/cloud_firestore.dart';

/// Les trois critères notés par le client (1 à 5 étoiles).
const ratingCriteria = {
  'care': 'Prise en charge par nos agents',
  'quality': 'Qualité du service',
  'delay': 'Délai de livraison',
};

const ratingShort = {'care': 'Accueil', 'quality': 'Qualité', 'delay': 'Délai'};

/// Avis d'un client sur une commande terminée (ratings/{orderId}).
class ServiceRating {
  final String id;
  final String shopId;
  final String orderNumber;
  final String clientId;
  final String clientName;
  final String agentName;
  final Map<String, int> scores;
  final String comment;
  final DateTime? at;
  final String month; // aaaa-mm

  const ServiceRating({
    required this.id,
    required this.shopId,
    this.orderNumber = '',
    this.clientId = '',
    this.clientName = '',
    this.agentName = '',
    required this.scores,
    this.comment = '',
    this.at,
    this.month = '',
  });

  int score(String k) => scores[k] ?? 0;
  double get average =>
      ratingCriteria.keys.map(score).fold<int>(0, (a, b) => a + b) / ratingCriteria.length;

  factory ServiceRating.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    return ServiceRating(
      id: d.id,
      shopId: '${m['shopId'] ?? 'main'}',
      orderNumber: '${m['orderNumber'] ?? ''}',
      clientId: '${m['clientId'] ?? ''}',
      clientName: '${m['clientName'] ?? ''}',
      agentName: '${m['agentName'] ?? ''}',
      scores: {for (final k in ratingCriteria.keys) k: (m[k] as num?)?.toInt() ?? 0},
      comment: '${m['comment'] ?? ''}',
      at: (m['createdAt'] as Timestamp?)?.toDate() ??
          (m['localAt'] is int ? DateTime.fromMillisecondsSinceEpoch(m['localAt'] as int) : null),
      month: '${m['month'] ?? ''}',
    );
  }
}

String monthKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

const monthNames = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'
];

String monthLabel(String key) {
  final p = key.split('-');
  if (p.length != 2) return key;
  final m = int.tryParse(p[1]) ?? 1;
  return '${monthNames[(m - 1).clamp(0, 11)]} ${p[0]}';
}

/// Résultats d'une période.
class RatingStats {
  final List<ServiceRating> list;
  RatingStats(this.list);

  int get count => list.length;
  double avg(String k) {
    final v = list.where((r) => r.score(k) > 0).map((r) => r.score(k)).toList();
    return v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  }

  double get overall {
    if (list.isEmpty) return 0;
    return list.map((r) => r.average).reduce((a, b) => a + b) / list.length;
  }

  /// Part des clients satisfaits (moyenne ≥ 4).
  double get satisfied =>
      list.isEmpty ? 0 : list.where((r) => r.average >= 4).length / list.length;

  /// Nombre d'avis par nombre d'étoiles pour un critère.
  Map<int, int> distribution(String k) {
    final out = {for (var i = 1; i <= 5; i++) i: 0};
    for (final r in list) {
      final s = r.score(k);
      if (s >= 1 && s <= 5) out[s] = out[s]! + 1;
    }
    return out;
  }

  /// Moyenne par agent (au moins un avis).
  Map<String, (double, int)> byAgent() {
    final g = <String, List<ServiceRating>>{};
    for (final r in list) {
      g.putIfAbsent(r.agentName.isEmpty ? 'Non attribué' : r.agentName, () => []).add(r);
    }
    final out = {
      for (final e in g.entries)
        e.key: (e.value.map((r) => r.average).reduce((a, b) => a + b) / e.value.length,
            e.value.length)
    };
    return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1)));
  }

  /// Moyenne générale par mois (pour voir l'évolution sur l'année).
  Map<String, (double, int)> byMonth() {
    final g = <String, List<ServiceRating>>{};
    for (final r in list) {
      g.putIfAbsent(r.month, () => []).add(r);
    }
    final keys = g.keys.toList()..sort();
    return {
      for (final k in keys)
        k: (g[k]!.map((r) => r.average).reduce((a, b) => a + b) / g[k]!.length, g[k]!.length)
    };
  }

  /// Mots qui reviennent dans les commentaires des avis faibles.
  static const _themes = {
    'retard / attente': ['retard', 'lent', 'attente', 'attendu', 'tard', 'long', 'délai', 'delai'],
    'accueil / politesse': ['accueil', 'impoli', 'politesse', 'répond', 'repond', 'ignor', 'mal reçu'],
    'qualité / finition': ['qualité', 'qualite', 'flou', 'couleur', 'erreur', 'abîm', 'abim', 'mauvais', 'finition', 'tache'],
    'prix': ['cher', 'prix', 'coût', 'cout', 'tarif'],
    'communication': ['appel', 'message', 'informé', 'informe', 'nouvelle', 'joindre'],
  };

  Map<String, int> complaintThemes() {
    final out = <String, int>{};
    for (final r in list.where((r) => r.average < 4 && r.comment.isNotEmpty)) {
      final c = r.comment.toLowerCase();
      for (final t in _themes.entries) {
        if (t.value.any(c.contains)) out[t.key] = (out[t.key] ?? 0) + 1;
      }
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  /// Propositions d'amélioration calculées sur place (sans Internet).
  List<String> suggestions() {
    if (list.isEmpty) return const ['Pas encore d\'avis sur cette période.'];
    final out = <String>[];
    final crit = ratingCriteria.keys.toList()..sort((a, b) => avg(a).compareTo(avg(b)));
    final weakest = crit.first;
    final w = avg(weakest);
    if (w < 4) {
      switch (weakest) {
        case 'delay':
          out.add('Le délai est le point le plus faible (${w.toStringAsFixed(1)}/5). '
              'Donnez au client une date de livraison réaliste dès la commande, et prévenez-le '
              'par message à chaque étape (« en cours », « prête »).');
          out.add('Repérez les travaux qui prennent du retard chaque matin et traitez-les en premier.');
        case 'care':
          out.add('La prise en charge est le point le plus faible (${w.toStringAsFixed(1)}/5). '
              'Fixez une règle : répondre à chaque client dans les 10 minutes, saluer et '
              'reformuler la demande avant de commencer.');
          out.add('Faites une courte réunion d\'équipe sur l\'accueil et partagez les commentaires des clients.');
        default:
          out.add('La qualité est le point le plus faible (${w.toStringAsFixed(1)}/5). '
              'Ajoutez un contrôle avant livraison : couleurs, dimensions, fautes, finition.');
          out.add('Envoyez un aperçu (BAT) au client avant d\'imprimer les gros travaux.');
      }
    } else {
      out.add('Les trois notes sont bonnes (4/5 ou plus). Continuez et demandez aux clients '
          'satisfaits de recommander la boutique.');
    }
    final themes = complaintThemes();
    if (themes.isNotEmpty) {
      final t = themes.entries.first;
      out.add('Sujet qui revient le plus dans les plaintes : « ${t.key} » (${t.value} avis).');
    }
    final agents = byAgent().entries.where((e) => e.value.$2 >= 3).toList();
    if (agents.length >= 2) {
      final best = agents.first;
      final last = agents.last;
      if (best.value.$1 - last.value.$1 >= 0.7) {
        out.add('${best.key} a les meilleurs avis (${best.value.$1.toStringAsFixed(1)}/5). '
            'Demandez-lui de partager sa façon de faire avec ${last.key} '
            '(${last.value.$1.toStringAsFixed(1)}/5).');
      }
    }
    if (satisfied < 0.8) {
      out.add('Seulement ${(satisfied * 100).round()} % de clients satisfaits : rappelez les '
          'clients mécontents pour comprendre et proposer un geste commercial.');
    }
    if (count < 10) {
      out.add('Peu d\'avis ($count). Encouragez les clients à noter après chaque livraison.');
    }
    return out;
  }

  /// Résumé envoyé à l'IA (sans nom ni téléphone de client).
  String summary(String period) {
    final b = StringBuffer('Période : $period. Nombre d\'avis : $count. ');
    for (final k in ratingCriteria.keys) {
      b.write('${ratingCriteria[k]} : ${avg(k).toStringAsFixed(1)}/5. ');
    }
    b.write('Clients satisfaits : ${(satisfied * 100).round()} %. ');
    final a = byAgent();
    if (a.isNotEmpty) {
      b.write('Par agent : ${a.entries.map((e) => '${e.key} ${e.value.$1.toStringAsFixed(1)}/5 (${e.value.$2} avis)').join(', ')}.');
    }
    return b.toString();
  }
}
