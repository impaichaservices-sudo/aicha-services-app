import 'package:flutter/material.dart';

import '../config.dart';
import '../models/order.dart';
import '../models/rating.dart';
import '../services/pdf_service.dart';
import '../services/rating_service.dart';
import '../services/session.dart';
import '../utils.dart';

// ============================ CÔTÉ CLIENT ============================

/// Carte « Donnez votre avis » dans le détail d'une commande livrée.
class RatingCard extends StatelessWidget {
  final ShopOrder order;
  const RatingCard({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ServiceRating?>(
      stream: RatingService.ofOrder(order.id),
      builder: (context, snap) {
        final r = snap.data;
        if (r != null) {
          return Card(
            color: const Color(0xFFF1F7EF),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Merci pour votre avis !',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 6),
                for (final k in ratingCriteria.keys)
                  Row(children: [
                    Expanded(child: Text(ratingCriteria[k]!)),
                    Stars(r.score(k), size: 18),
                  ]),
                if (r.comment.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('« ${r.comment} »', style: const TextStyle(fontStyle: FontStyle.italic)),
                ],
              ]),
            ),
          );
        }
        return Card(
          color: const Color(0xFFFFF8E1),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Comment s\'est passé ce service ?',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 4),
              const Text('Votre avis nous aide à mieux vous servir (30 secondes).'),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => RateServiceScreen(order: order))),
                icon: const Icon(Icons.star_rounded),
                label: const Text('Donner mon avis'),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// Étoiles (affichage).
class Stars extends StatelessWidget {
  final num value;
  final double size;
  const Stars(this.value, {super.key, this.size = 20});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            value >= i
                ? Icons.star_rounded
                : (value >= i - 0.5 ? Icons.star_half_rounded : Icons.star_outline_rounded),
            color: const Color(0xFFF9A825),
            size: size,
          ),
      ]);
}

/// Avis en trois étapes : prise en charge, qualité, délai.
class RateServiceScreen extends StatefulWidget {
  final ShopOrder order;
  const RateServiceScreen({super.key, required this.order});

  @override
  State<RateServiceScreen> createState() => _RateServiceScreenState();
}

class _RateServiceScreenState extends State<RateServiceScreen> {
  static const _questions = {
    'care': 'Comment nos agents vous ont-ils accueilli et pris en charge ?',
    'quality': 'Êtes-vous satisfait de la qualité du travail ?',
    'delay': 'Le délai de livraison vous a-t-il convenu ?',
  };
  static const _words = ['', 'Très mauvais', 'Mauvais', 'Moyen', 'Bien', 'Excellent'];

  final _scores = <String, int>{};
  final _comment = TextEditingController();
  int _step = 0;
  bool _sending = false;

  List<String> get _keys => ratingCriteria.keys.toList();

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _sending = true);
    try {
      await RatingService.submit(widget.order, _scores, _comment.text.trim());
      nav.pop();
      messenger.showSnackBar(const SnackBar(content: Text('Merci ! Votre avis a été envoyé.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = _step >= _keys.length;
    return Scaffold(
      appBar: AppBar(title: Text('Avis · commande ${widget.order.displayNumber}')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        LinearProgressIndicator(value: (_step + 1) / (_keys.length + 1)),
        const SizedBox(height: 8),
        Text('Étape ${_step + 1} sur ${_keys.length + 1}',
            style: const TextStyle(color: Colors.black54)),
        const SizedBox(height: 20),
        if (!last) ...[
          Text(ratingCriteria[_keys[_step]]!,
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
          const SizedBox(height: 6),
          Text(_questions[_keys[_step]]!, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 24),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                iconSize: 46,
                onPressed: () => setState(() => _scores[_keys[_step]] = i),
                icon: Icon(
                  (_scores[_keys[_step]] ?? 0) >= i ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: const Color(0xFFF9A825),
                ),
              ),
          ]),
          Center(
            child: Text(_words[_scores[_keys[_step]] ?? 0],
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          const SizedBox(height: 30),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: (_scores[_keys[_step]] ?? 0) == 0 ? null : () => setState(() => _step++),
            child: const Text('Suivant'),
          ),
        ] else ...[
          const Text('Un mot pour nous ? (facultatif)',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
          const SizedBox(height: 6),
          const Text('Ce qui vous a plu, ce que nous devons améliorer…'),
          const SizedBox(height: 14),
          TextField(
            controller: _comment,
            maxLines: 4,
            maxLength: 500,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          for (final k in _keys)
            Row(children: [
              Expanded(child: Text(ratingCriteria[k]!)),
              Stars(_scores[k] ?? 0, size: 18),
            ]),
          const SizedBox(height: 20),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _sending ? null : _send,
            icon: const Icon(Icons.send_rounded),
            label: const Text('Envoyer mon avis'),
          ),
        ],
        if (_step > 0)
          TextButton(
            onPressed: _sending ? null : () => setState(() => _step--),
            child: const Text('Retour'),
          ),
      ]),
    );
  }
}

// ============================ CÔTÉ BOUTIQUE ============================

/// Rapport mensuel ou annuel des avis clients, avec propositions d'amélioration.
class ReviewsReportScreen extends StatefulWidget {
  final String shopId; // '' = toutes les boutiques (Super Admin)
  const ReviewsReportScreen({super.key, required this.shopId});

  @override
  State<ReviewsReportScreen> createState() => _ReviewsReportScreenState();
}

class _ReviewsReportScreenState extends State<ReviewsReportScreen> {
  bool _year = false;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  int _yearValue = DateTime.now().year;
  late String _shopId = widget.shopId;
  Future<List<ServiceRating>>? _data;
  String? _ai;
  bool _aiBusy = false;

  List<String> get _months => _year
      ? [for (var m = 1; m <= 12; m++) monthKey(DateTime(_yearValue, m))]
      : [monthKey(_month)];

  String get _period => _year ? 'année $_yearValue' : monthLabel(monthKey(_month));

  void _load() {
    _ai = null;
    _data = RatingService.ofMonths(_shopId, _months);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _move(int delta) => setState(() {
        if (_year) {
          _yearValue += delta;
        } else {
          _month = DateTime(_month.year, _month.month + delta);
        }
        _load();
      });

  Future<void> _askAi(RatingStats st) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _aiBusy = true);
    try {
      final t = await RatingService.aiAnalysis(st, _period);
      if (mounted) setState(() => _ai = t);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  Future<void> _pdf(Session s, RatingStats st) async {
    final shop = s.shopById(_shopId.isEmpty ? (s.shops.isNotEmpty ? s.shops.first.id : 'main') : _shopId);
    final bytes = await PdfService.report(
      'Avis des clients',
      '${_shopId.isEmpty ? 'Toutes les boutiques' : shop.name} — $_period',
      shop,
      [
        ('Résumé', [
          ('Nombre d\'avis', '${st.count}'),
          ('Note générale', '${st.overall.toStringAsFixed(1)} / 5'),
          ('Clients satisfaits (4/5 ou plus)', '${(st.satisfied * 100).round()} %'),
          for (final k in ratingCriteria.keys) (ratingCriteria[k]!, '${st.avg(k).toStringAsFixed(1)} / 5'),
        ]),
        if (st.byAgent().isNotEmpty)
          ('Par agent', [
            for (final e in st.byAgent().entries)
              (e.key, '${e.value.$1.toStringAsFixed(1)} / 5  (${e.value.$2} avis)'),
          ]),
        if (_year && st.byMonth().isNotEmpty)
          ('Évolution par mois', [
            for (final e in st.byMonth().entries)
              (monthLabel(e.key), '${e.value.$1.toStringAsFixed(1)} / 5  (${e.value.$2} avis)'),
          ]),
        ('Propositions d\'amélioration', [
          for (var i = 0; i < st.suggestions().length; i++) ('${i + 1}.', st.suggestions()[i]),
        ]),
        if (_ai != null) ('Analyse détaillée (IA)', [('', _ai!)]),
        ('Derniers commentaires', [
          for (final r in st.list.where((r) => r.comment.isNotEmpty).take(40))
            ('${r.average.toStringAsFixed(1)}/5 · ${r.orderNumber}', r.comment),
        ]),
      ],
    );
    await PdfService.open(bytes, 'Avis_clients_${_period.replaceAll(' ', '_')}');
  }

  Widget _card(String title, Widget child) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            const SizedBox(height: 8),
            child,
          ]),
        ),
      );

  Widget _meter(String label, double v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
            Text('${v.toStringAsFixed(1)} / 5', style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: v / 5,
              minHeight: 10,
              color: v >= 4
                  ? AppConfig.green
                  : (v >= 3 ? const Color(0xFFF9A825) : const Color(0xFFC62828)),
              backgroundColor: const Color(0xFFE8EDE8),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Avis des clients')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (s.isSuper && s.shops.length > 1)
          DropdownButtonFormField<String>(
            value: _shopId,
            decoration: const InputDecoration(labelText: 'Boutique'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Toutes les boutiques')),
              for (final x in s.shops) DropdownMenuItem(value: x.id, child: Text(x.name)),
            ],
            onChanged: (v) => setState(() {
              _shopId = v ?? '';
              _load();
            }),
          ),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Mensuel')),
            ButtonSegment(value: true, label: Text('Annuel')),
          ],
          selected: {_year},
          onSelectionChanged: (v) => setState(() {
            _year = v.first;
            _load();
          }),
        ),
        Row(children: [
          IconButton(onPressed: () => _move(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: Text(_period,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          ),
          IconButton(onPressed: () => _move(1), icon: const Icon(Icons.chevron_right)),
        ]),
        FutureBuilder<List<ServiceRating>>(
          future: _data,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                  padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) {
              return Padding(
                  padding: const EdgeInsets.all(20), child: Text(friendlyError(snap.error!)));
            }
            final st = RatingStats(snap.data ?? const []);
            if (st.count == 0) {
              return const Padding(
                padding: EdgeInsets.all(30),
                child: Text('Aucun avis sur cette période.', textAlign: TextAlign.center),
              );
            }
            final agents = st.byAgent();
            final themes = st.complaintThemes();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _card('Résumé', Column(children: [
                Row(children: [
                  Text(st.overall.toStringAsFixed(1),
                      style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Stars(st.overall, size: 22),
                      Text('${st.count} avis · ${(st.satisfied * 100).round()} % satisfaits'),
                    ]),
                  ),
                ]),
                const SizedBox(height: 8),
                for (final k in ratingCriteria.keys) _meter(ratingCriteria[k]!, st.avg(k)),
              ])),
              _card('Propositions d\'amélioration', Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final t in st.suggestions())
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2, right: 8),
                          child: Icon(Icons.lightbulb_outline, size: 18, color: AppConfig.green),
                        ),
                        Expanded(child: Text(t)),
                      ]),
                    ),
                  const SizedBox(height: 4),
                  if (_ai == null)
                    OutlinedButton.icon(
                      onPressed: _aiBusy ? null : () => _askAi(st),
                      icon: const Icon(Icons.auto_awesome),
                      label: Text(_aiBusy ? 'Analyse en cours…' : 'Analyse détaillée par l\'IA'),
                    )
                  else ...[
                    const Divider(),
                    const Text('Analyse détaillée (IA)',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(_ai!),
                  ],
                ],
              )),
              if (agents.isNotEmpty)
                _card('Par agent', Column(children: [
                  for (final e in agents.entries)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(e.key),
                      subtitle: Text('${e.value.$2} avis'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(e.value.$1.toStringAsFixed(1),
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(width: 4),
                        Stars(e.value.$1, size: 16),
                      ]),
                    ),
                ])),
              if (_year)
                _card('Évolution par mois', Column(children: [
                  for (final e in st.byMonth().entries) _meter(
                      '${monthLabel(e.key)} (${e.value.$2} avis)', e.value.$1),
                ])),
              if (themes.isNotEmpty)
                _card('Sujets des plaintes', Column(children: [
                  for (final e in themes.entries)
                    Row(children: [
                      Expanded(child: Text(e.key)),
                      Text('${e.value} avis', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                ])),
              _card('Commentaires', Column(children: [
                for (final r in st.list.where((r) => r.comment.isNotEmpty).take(50))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Text(r.average.toStringAsFixed(1),
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: r.average >= 4
                                ? AppConfig.green
                                : (r.average >= 3 ? const Color(0xFFF9A825) : const Color(0xFFC62828)))),
                    title: Text(r.comment),
                    subtitle: Text('${r.orderNumber} · ${r.agentName.isEmpty ? '—' : r.agentName}'
                        ' · ${timeLabel(r.at)}'),
                  ),
                if (!st.list.any((r) => r.comment.isNotEmpty))
                  const Text('Aucun commentaire.'),
              ])),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: () => _pdf(s, st),
                icon: const Icon(Icons.picture_as_pdf_rounded),
                label: const Text('Rapport PDF'),
              ),
            ]);
          },
        ),
      ]),
    );
  }
}
