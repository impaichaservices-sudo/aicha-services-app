import 'dart:io' show File;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/web_tools.dart';
import 'offline_queue.dart';

/// Animation affichée derrière le message de fête.
enum FestiveFx { snow, fireworks, confetti, stars, petals }

/// Une fête : son message, ses couleurs, son animation et ses dates.
class Festival {
  final String id;
  final String name;
  final String emoji;

  /// Titre du message ({year} est remplacé par l'année).
  final String greeting;
  final String message;
  final List<Color> colors;
  final List<Color> fxColors;
  final FestiveFx fx;

  /// Fête dont la date suit la lune (la date peut être corrigée par le Super Admin).
  final bool lunar;

  /// Jour(s) principal(aux) de la fête pour une année donnée.
  final List<DateTime> Function(int year) day;

  /// Jours affichés avant et après le jour principal.
  final int before;
  final int after;

  const Festival({
    required this.id,
    required this.name,
    required this.emoji,
    required this.greeting,
    required this.message,
    required this.colors,
    required this.fxColors,
    required this.fx,
    required this.day,
    this.lunar = false,
    this.before = 0,
    this.after = 0,
  });

  String greetingFor(DateTime now) =>
      greeting.replaceAll('{year}', '${now.month == 12 ? now.year + 1 : now.year}');
}

// Couleurs du drapeau du Mali.
const _vert = Color(0xFF14B53A);
const _or = Color(0xFFFCD116);
const _rouge = Color(0xFFCE1126);

List<DateTime> _fixed(int y, int m, int d) => [DateTime(y, m, d)];

/// Dates approximatives des fêtes musulmanes (calendrier astronomique).
/// Elles peuvent varier d'un jour selon l'apparition de la lune : le Super
/// Admin peut corriger la date exacte dans « Fêtes et décorations ».
List<DateTime> _from(Map<int, List<int>> table, int y) {
  final v = table[y];
  if (v == null) return const [];
  return [for (var i = 0; i + 1 < v.length; i += 2) DateTime(y, v[i], v[i + 1])];
}

const _ramadanStart = {
  2026: [2, 18], 2027: [2, 8], 2028: [1, 28], 2029: [1, 16], 2030: [1, 6, 12, 26],
  2031: [12, 15],
};
const _korite = {
  2026: [3, 20], 2027: [3, 10], 2028: [2, 26], 2029: [2, 14], 2030: [2, 5],
  2031: [1, 25],
};
const _tabaski = {
  2026: [5, 27], 2027: [5, 16], 2028: [5, 5], 2029: [4, 24], 2030: [4, 13],
  2031: [4, 2],
};
const _hegire = {
  2026: [6, 16], 2027: [6, 6], 2028: [5, 25], 2029: [5, 14], 2030: [5, 3],
  2031: [4, 23],
};
const _achoura = {
  2026: [6, 25], 2027: [6, 15], 2028: [6, 3], 2029: [5, 23], 2030: [5, 12],
  2031: [5, 2],
};
const _maouloud = {
  2026: [8, 26], 2027: [8, 15], 2028: [8, 3], 2029: [7, 24], 2030: [7, 13],
  2031: [7, 2],
};

/// Date de Pâques (calcul grégorien).
List<DateTime> _easterDays(int y) => [_easter(y)];

DateTime _easter(int y) {
  final a = y % 19, b = y ~/ 100, c = y % 100, d = b ~/ 4, e = b % 4;
  final f = (b + 8) ~/ 25, g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4, k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final month = (h + l - 7 * m + 114) ~/ 31;
  final day = ((h + l - 7 * m + 114) % 31) + 1;
  return DateTime(y, month, day);
}

final festivals = <Festival>[
  Festival(
    id: 'nouvel_an',
    name: 'Nouvel An',
    emoji: '🎆',
    greeting: 'Bonne année {year} !',
    message: 'Toute l\'équipe d\'Aïcha Services vous souhaite une année pleine de santé, '
        'de réussite et de beaux projets. Merci pour votre fidélité !',
    colors: const [Color(0xFF1A237E), Color(0xFF6A1B9A)],
    fxColors: const [_or, Color(0xFFFF4081), Color(0xFF40C4FF), Colors.white],
    fx: FestiveFx.fireworks,
    day: (y) => _fixed(y, 1, 1),
    before: 2,
    after: 4,
  ),
  Festival(
    id: 'armee',
    name: 'Fête de l\'Armée (20 janvier)',
    emoji: '🇲🇱',
    greeting: 'Bonne fête de l\'Armée !',
    message: 'Hommage à nos forces armées. Aïcha Services vous souhaite une belle fête du 20 janvier.',
    colors: const [Color(0xFF0B6B26), Color(0xFF14853A)],
    fxColors: const [_vert, _or, _rouge],
    fx: FestiveFx.confetti,
    day: (y) => _fixed(y, 1, 20),
  ),
  Festival(
    id: 'femme',
    name: 'Journée de la Femme (8 mars)',
    emoji: '🌸',
    greeting: 'Bonne fête à toutes les femmes !',
    message: 'Mamans, sœurs, épouses, entrepreneures : Aïcha Services vous souhaite une très belle '
        'journée du 8 mars.',
    colors: const [Color(0xFFAD1457), Color(0xFFEC407A)],
    fxColors: const [Color(0xFFFFCDD2), Color(0xFFF8BBD0), Colors.white, Color(0xFFFFE082)],
    fx: FestiveFx.petals,
    day: (y) => _fixed(y, 3, 8),
  ),
  Festival(
    id: 'ramadan',
    name: 'Mois de Ramadan',
    emoji: '🌙',
    greeting: 'Bon Ramadan !',
    message: 'Ramadan Moubarak ! Que ce mois béni vous apporte paix, santé et bénédictions, '
        'à vous et à votre famille.',
    colors: const [Color(0xFF0B2E2A), Color(0xFF14594C)],
    fxColors: const [_or, Color(0xFFFFF59D), Colors.white],
    fx: FestiveFx.stars,
    lunar: true,
    day: (y) => _from(_ramadanStart, y),
    after: 28,
  ),
  Festival(
    id: 'korite',
    name: 'Fête du Ramadan (Korité)',
    emoji: '🌙',
    greeting: 'Bonne fête du Ramadan !',
    message: 'Sambè sambè ! Que Dieu accepte notre jeûne et nos prières, et nous accorde '
        'encore beaucoup d\'années ensemble. Bonne fête de la part d\'Aïcha Services.',
    colors: const [Color(0xFF0D5A2A), Color(0xFF1E8B09)],
    fxColors: const [_or, Color(0xFFFFF176), Colors.white],
    fx: FestiveFx.stars,
    lunar: true,
    day: (y) => _from(_korite, y),
    before: 1,
    after: 2,
  ),
  Festival(
    id: 'paques',
    name: 'Pâques',
    emoji: '🐣',
    greeting: 'Joyeuses Pâques !',
    message: 'Aïcha Services vous souhaite de joyeuses fêtes de Pâques, dans la paix et la joie.',
    colors: const [Color(0xFF7B1FA2), Color(0xFFBA68C8)],
    fxColors: const [Color(0xFFFFF59D), Color(0xFFB2EBF2), Color(0xFFF8BBD0), Colors.white],
    fx: FestiveFx.petals,
    day: _easterDays,
    before: 1,
    after: 1,
  ),
  Festival(
    id: 'travail',
    name: 'Fête du Travail (1er mai)',
    emoji: '💪',
    greeting: 'Bonne fête du Travail !',
    message: 'À tous les travailleurs et travailleuses : bonne fête du 1er mai !',
    colors: const [Color(0xFFBF360C), Color(0xFFF4511E)],
    fxColors: const [_or, Colors.white, Color(0xFFFFAB91)],
    fx: FestiveFx.confetti,
    day: (y) => _fixed(y, 5, 1),
  ),
  Festival(
    id: 'afrique',
    name: 'Journée de l\'Afrique (25 mai)',
    emoji: '🌍',
    greeting: 'Bonne fête de l\'Afrique !',
    message: 'Fiers d\'être Africains ! Aïcha Services vous souhaite une belle journée du 25 mai.',
    colors: const [Color(0xFF1B5E20), Color(0xFFF9A825)],
    fxColors: const [_vert, _or, _rouge],
    fx: FestiveFx.confetti,
    day: (y) => _fixed(y, 5, 25),
  ),
  Festival(
    id: 'tabaski',
    name: 'Tabaski (Aïd el-Kébir)',
    emoji: '🐑',
    greeting: 'Bonne fête de Tabaski !',
    message: 'Sambè sambè ! Que Dieu accepte nos sacrifices et nos prières, et apporte paix et '
        'prospérité à votre famille. Bonne fête de la part d\'Aïcha Services.',
    colors: const [Color(0xFF1B4D1B), Color(0xFF2E7D32)],
    fxColors: const [_or, Color(0xFFFFF176), Colors.white],
    fx: FestiveFx.stars,
    lunar: true,
    day: (y) => _from(_tabaski, y),
    before: 2,
    after: 3,
  ),
  Festival(
    id: 'hegire',
    name: 'Nouvel An musulman',
    emoji: '🌙',
    greeting: 'Bonne année musulmane !',
    message: 'Que cette nouvelle année de l\'Hégire vous apporte paix, santé et bénédictions.',
    colors: const [Color(0xFF102A43), Color(0xFF1E4D6B)],
    fxColors: const [_or, Colors.white],
    fx: FestiveFx.stars,
    lunar: true,
    day: (y) => _from(_hegire, y),
    after: 1,
  ),
  Festival(
    id: 'achoura',
    name: 'Achoura',
    emoji: '✨',
    greeting: 'Bonne fête d\'Achoura !',
    message: 'Aïcha Services vous souhaite une bonne fête d\'Achoura, dans la paix et le partage.',
    colors: const [Color(0xFF263238), Color(0xFF455A64)],
    fxColors: const [_or, Colors.white],
    fx: FestiveFx.stars,
    lunar: true,
    day: (y) => _from(_achoura, y),
    after: 1,
  ),
  Festival(
    id: 'maouloud',
    name: 'Maouloud',
    emoji: '🕌',
    greeting: 'Bonne fête du Maouloud !',
    message: 'En ce jour de la naissance du Prophète (PSL), Aïcha Services vous souhaite paix, '
        'bénédictions et bonheur.',
    colors: const [Color(0xFF00473E), Color(0xFF00796B)],
    fxColors: const [_or, Color(0xFFB2DFDB), Colors.white],
    fx: FestiveFx.stars,
    lunar: true,
    day: (y) => _from(_maouloud, y),
    before: 1,
    after: 1,
  ),
  Festival(
    id: 'independance',
    name: 'Fête de l\'Indépendance (22 septembre)',
    emoji: '🇲🇱',
    greeting: 'Bonne fête de l\'Indépendance !',
    message: 'Joyeux 22 Septembre ! Vive le Mali 🇲🇱. Aïcha Services vous souhaite une très '
        'belle fête de l\'Indépendance.',
    colors: const [Color(0xFF0B6B26), Color(0xFFB8860B)],
    fxColors: const [_vert, _or, _rouge],
    fx: FestiveFx.confetti,
    day: (y) => _fixed(y, 9, 22),
    before: 1,
    after: 1,
  ),
  Festival(
    id: 'noel',
    name: 'Noël',
    emoji: '🎄',
    greeting: 'Joyeux Noël !',
    message: 'Toute l\'équipe d\'Aïcha Services vous souhaite un joyeux Noël, plein de joie et '
        'de paix, entouré de ceux que vous aimez.',
    colors: const [Color(0xFFB71C1C), Color(0xFF1B5E20)],
    fxColors: const [Colors.white],
    fx: FestiveFx.snow,
    day: (y) => _fixed(y, 12, 25),
    before: 3,
    after: 1,
  ),
];

Festival? festivalById(String id) {
  for (final f in festivals) {
    if (f.id == id) return f;
  }
  return null;
}

/// Réglages du Super Admin (document settings/festive).
class FestiveConfig {
  /// 'auto' (selon la date), 'off' (rien) ou l'id d'une fête à afficher.
  final String mode;

  /// Messages personnalisés : id de la fête → texte.
  final Map<String, String> messages;

  /// Dates corrigées : 'id_année' → 'AAAA-MM-JJ' (fêtes qui suivent la lune).
  final Map<String, String> dates;

  /// Fêtes désactivées.
  final Set<String> disabled;

  const FestiveConfig({
    this.mode = 'auto',
    this.messages = const {},
    this.dates = const {},
    this.disabled = const <String>{},
  });

  factory FestiveConfig.fromMap(Map<String, dynamic>? d) {
    d ??= const {};
    Map<String, String> strMap(Object? v) => v is Map
        ? v.map((k, val) => MapEntry('$k', '${val ?? ''}'))
        : <String, String>{};
    return FestiveConfig(
      mode: (d['mode'] ?? 'auto').toString(),
      messages: strMap(d['messages']),
      dates: strMap(d['dates']),
      disabled: d['disabled'] is List ? (d['disabled'] as List).map((e) => '$e').toSet() : <String>{},
    );
  }

  Map<String, dynamic> toMap() => {
        'mode': mode,
        'messages': messages,
        'dates': dates,
        'disabled': disabled.toList(),
      };

  String messageOf(Festival f) {
    final m = messages[f.id]?.trim() ?? '';
    return m.isEmpty ? f.message : m;
  }

  /// Jour(s) de la fête cette année (date corrigée si le Super Admin l'a fixée).
  List<DateTime> daysOf(Festival f, int year) {
    final fixed = dates['${f.id}_$year'];
    if (fixed != null && fixed.isNotEmpty) {
      final p = DateTime.tryParse(fixed);
      if (p != null) return [DateTime(p.year, p.month, p.day)];
    }
    return f.day(year);
  }

  /// Prochain jour de la fête à partir d'aujourd'hui (pour l'écran de réglages).
  DateTime? nextDay(Festival f, [DateTime? now]) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    for (final y in [n.year, n.year + 1, n.year + 2]) {
      for (final d in daysOf(f, y)) {
        if (!d.add(Duration(days: f.after)).isBefore(today)) return d;
      }
    }
    return null;
  }
}

class Festive {
  static DocumentReference<Map<String, dynamic>> get doc =>
      FirebaseFirestore.instance.collection('settings').doc('festive');

  static Stream<FestiveConfig> config() =>
      doc.snapshots().map((d) => FestiveConfig.fromMap(d.data()));

  static Future<void> save(FestiveConfig c) => syncWrite(doc.set(c.toMap()));

  /// Fête à afficher maintenant (la plus courte qui contient la date du jour :
  /// une fête d'un jour passe avant le mois de Ramadan).
  static Festival? current(FestiveConfig c, [DateTime? now]) {
    if (c.mode == 'off') return null;
    if (c.mode != 'auto') return festivalById(c.mode);
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    Festival? best;
    var bestLen = 1 << 30;
    for (final f in festivals) {
      if (c.disabled.contains(f.id)) continue;
      // L'année d'avant compte aussi (Nouvel An qui commence fin décembre).
      for (final y in [n.year - 1, n.year, n.year + 1]) {
        for (final d in c.daysOf(f, y)) {
        final from = d.subtract(Duration(days: f.before));
        final to = d.add(Duration(days: f.after));
        if (!today.isBefore(from) && !today.isAfter(to)) {
          final len = f.before + f.after;
          if (len < bestLen) {
            best = f;
            bestLen = len;
          }
        }
        }
      }
    }
    return best;
  }

  // ---------- Message d'accueil montré une seule fois par fête ----------

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/fetes_vues.txt');
  }

  /// true si le message de cette fête n'a pas encore été montré cette année.
  static Future<bool> shouldGreet(Festival f) async {
    final key = '${f.id}_${DateTime.now().year}';
    try {
      final raw = kIsWeb ? (webGetItem('aicha_fetes') ?? '') : await _readFile();
      return !raw.split(',').contains(key);
    } catch (_) {
      return true;
    }
  }

  static Future<void> markGreeted(Festival f) async {
    final key = '${f.id}_${DateTime.now().year}';
    try {
      final raw = kIsWeb ? (webGetItem('aicha_fetes') ?? '') : await _readFile();
      final list = raw.split(',').where((e) => e.isNotEmpty).toList()..add(key);
      final value = list.skip(list.length > 40 ? list.length - 40 : 0).join(',');
      if (kIsWeb) {
        webSetItem('aicha_fetes', value);
      } else {
        await (await _file()).writeAsString(value);
      }
    } catch (_) {}
  }

  static Future<String> _readFile() async {
    final f = await _file();
    return await f.exists() ? await f.readAsString() : '';
  }
}
