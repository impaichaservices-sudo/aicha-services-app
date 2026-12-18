import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config.dart';
import '../../models/print_calc.dart';
import '../../services/pdf_service.dart';
import '../../services/print_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import 'commerce_widgets.dart';
import 'docs_screen.dart';
import '../measure/measure_tool.dart';

double _num(String s) => double.tryParse(s.trim().replaceAll(' ', '').replaceAll(',', '.')) ?? 0;

/// AGPRINT'CALC : l'agent saisit seulement les dimensions et la quantité,
/// le prix est calculé avec les tarifs de la boutique.
class PrintCalcScreen extends StatefulWidget {
  final String shopId;
  const PrintCalcScreen({super.key, required this.shopId});

  @override
  State<PrintCalcScreen> createState() => _PrintCalcScreenState();
}

class _PrintCalcScreenState extends State<PrintCalcScreen> {
  final _w = TextEditingController();
  final _h = TextEditingController();
  final _q = TextEditingController(text: '1');
  String _unit = 'cm';
  String _type = '';
  bool _design = true;
  bool _transport = true;
  bool _saving = false;
  late final Stream<PrintPricing> _pricing = PrintService.pricing(widget.shopId);

  @override
  void dispose() {
    _w.dispose();
    _h.dispose();
    _q.dispose();
    super.dispose();
  }

  PrintResult _result(PrintPricing p, bool boss) => PrintResult(
        width: _num(_w.text),
        height: _num(_h.text),
        unit: _unit,
        qty: int.tryParse(_q.text.trim()) ?? 0,
        workType: p.types.containsKey(_type) ? _type : '',
        rate: p.rateFor(p.types.containsKey(_type) ? _type : ''),
        designFee: (boss && !_design) ? 0 : p.designFee,
        transportFee: (boss && !_transport) ? 0 : p.transportFee,
      );

  Future<void> _save(Session s, PrintResult r) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Enregistrer le calcul'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Nom du client (facultatif)')),
            TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Téléphone du client (facultatif)')),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (facultatif)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Enregistrer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      final id = await PrintService.saveCalc(s, widget.shopId, r,
          customerName: name.text.trim(),
          customerPhone: phone.text.replaceAll(RegExp(r'[^0-9+]'), ''),
          note: note.text.trim());
      nav.push(MaterialPageRoute(builder: (_) => PrintCalcDetailScreen(id: id)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    final boss = PrintService.canTarifs(s, widget.shopId);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calcul impression'),
        actions: [
          IconButton(
            tooltip: 'Calculs enregistrés',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PrintCalcsScreen(shopId: widget.shopId))),
          ),
          if (boss)
            IconButton(
              tooltip: 'Tarifs',
              icon: const Icon(Icons.price_change_rounded),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => PrintPricingScreen(shopId: widget.shopId))),
            ),
        ],
      ),
      body: StreamBuilder<PrintPricing>(
        stream: _pricing,
        builder: (context, snap) {
          final p = snap.data;
          if (p == null) return const Center(child: CircularProgressIndicator());
          if (!p.configured) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.price_change_outlined, size: 56, color: Colors.black38),
                  const SizedBox(height: 12),
                  Text(
                    boss
                        ? 'Les tarifs ne sont pas encore définis. Commencez par le prix au m².'
                        : 'Les tarifs ne sont pas encore définis. Demandez au responsable de les enregistrer.',
                    textAlign: TextAlign.center,
                  ),
                  if (boss) ...[
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => PrintPricingScreen(shopId: widget.shopId))),
                      icon: const Icon(Icons.price_change_rounded),
                      label: const Text('Définir les tarifs'),
                    ),
                  ],
                ]),
              ),
            );
          }
          final r = _result(p, boss);
          return ListView(padding: const EdgeInsets.all(14), children: [
            if (p.types.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                value: p.types.containsKey(_type) ? _type : '',
                decoration: const InputDecoration(labelText: 'Type de travail'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Impression (tarif général)')),
                  for (final t in p.types.keys) DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => setState(() => _type = v ?? ''),
              ),
              const SizedBox(height: 10),
            ],
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'cm', label: Text('Centimètres (cm)')),
                ButtonSegment(value: 'm', label: Text('Mètres (m)')),
              ],
              selected: {_unit},
              onSelectionChanged: (v) => setState(() => _unit = v.first),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _w,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Largeur ($_unit)'),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('×', style: TextStyle(fontSize: 22)),
              ),
              Expanded(
                child: TextField(
                  controller: _h,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Hauteur ($_unit)'),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: MeasureButton(onResult: (r) {
                String f(double cm) => _unit == 'm' ? (cm / 100).toStringAsFixed(2) : cmText(cm);
                setState(() {
                  if (r.width != null) _w.text = f(r.width!);
                  if (r.height != null) _h.text = f(r.height!);
                });
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Dimensions remplies. Mesure estimée : vérifiez au mètre avant l\'impression.')));
              }),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _q,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantité'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              onChanged: (_) => setState(() {}),
            ),
            if (boss) ...[
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Conception graphique (${fcfa(p.designFee)})'),
                value: _design,
                onChanged: (v) => setState(() => _design = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Transport (${fcfa(p.transportFee)})'),
                value: _transport,
                onChanged: (v) => setState(() => _transport = v),
              ),
            ],
            const SizedBox(height: 10),
            _ResultCard(r: r, showRate: boss),
            const SizedBox(height: 14),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: (!r.valid || _saving) ? null : () => _save(s, r),
              icon: const Icon(Icons.save_rounded),
              label: Text(_saving ? 'Enregistrement…' : 'Enregistrer le calcul'),
            ),
            const SizedBox(height: 8),
            Text(
              boss
                  ? 'Tarifs de la boutique utilisés automatiquement. Modifiez-les avec l\'icône en haut.'
                  : 'Le prix est calculé automatiquement avec les tarifs de la boutique.',
              style: const TextStyle(color: Colors.black54, fontSize: 12.5),
            ),
          ]);
        },
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final PrintResult r;
  final bool showRate;
  const _ResultCard({required this.r, required this.showRate});

  @override
  Widget build(BuildContext context) {
    if (!r.valid) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Saisissez la largeur, la hauteur et la quantité.'),
        ),
      );
    }
    return Card(
      color: const Color(0xFFF1F7EF),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SumRow('Dimensions', '${num2(r.width)} × ${num2(r.height)} ${r.unit}'),
          SumRow('Quantité', '${r.qty}'),
          SumRow('Surface totale', '${num2(r.totalArea)} m²', bold: true),
          const Divider(),
          const Text('PRIX FINAL', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.black54)),
          Text(fcfa(r.total),
              style: const TextStyle(
                  fontSize: 32, fontWeight: FontWeight.w900, color: AppConfig.green)),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Voir le détail du calcul'),
              children: [
                SumRow('Surface d\'une pièce', '${num2(r.unitArea)} m²'),
                if (showRate) SumRow('Prix au m²', fcfa(r.rate)),
                SumRow('Impression', fcfa(r.printPrice)),
                SumRow('Conception graphique', fcfa(r.designFee)),
                SumRow('Transport', fcfa(r.transportFee)),
                SumRow('Montant total', fcfa(r.total), bold: true),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// Tarifs de la boutique (Super Admin, responsable, agent autorisé).
class PrintPricingScreen extends StatefulWidget {
  final String shopId;
  const PrintPricingScreen({super.key, required this.shopId});

  @override
  State<PrintPricingScreen> createState() => _PrintPricingScreenState();
}

class _PrintPricingScreenState extends State<PrintPricingScreen> {
  PrintPricing? _old;
  final _m2 = TextEditingController();
  final _design = TextEditingController();
  final _transport = TextEditingController();
  final List<(TextEditingController, TextEditingController)> _types = [];
  bool _saving = false;
  late final Stream<PrintPricing> _pricing = PrintService.pricing(widget.shopId);
  late final Stream<List<Map<String, dynamic>>> _history = PrintService.history(widget.shopId);

  void _fill(PrintPricing p) {
    _old = p;
    _m2.text = p.pricePerM2 == 0 ? '' : '${p.pricePerM2}';
    _design.text = '${p.designFee}';
    _transport.text = '${p.transportFee}';
    _types
      ..clear()
      ..addAll([
        for (final e in p.types.entries)
          (TextEditingController(text: e.key), TextEditingController(text: '${e.value}')),
      ]);
  }

  int _int(TextEditingController c) =>
      int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Future<void> _save(Session s) async {
    final old = _old ?? PrintPricing(shopId: widget.shopId);
    final types = <String, int>{
      for (final t in _types)
        if (t.$1.text.trim().isNotEmpty) t.$1.text.trim(): _int(t.$2),
    };
    final now = PrintPricing(
      shopId: widget.shopId,
      pricePerM2: _int(_m2),
      designFee: _int(_design),
      transportFee: _int(_transport),
      types: types,
    );
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await PrintService.savePricing(s, old, now);
      _old = now;
      messenger.showSnackBar(const SnackBar(content: Text('Tarifs enregistrés.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _money(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: label, suffixText: 'FCFA'),
      );

  String _desc(Map? v) {
    if (v == null) return '—';
    final t = v['types'];
    final types = t is Map && t.isNotEmpty
        ? ' · ${t.entries.map((e) => '${e.key} ${fcfa((e.value as num).toInt())}').join(', ')}'
        : '';
    return 'm² ${fcfa((v['pricePerM2'] as num? ?? 0).toInt())} · conception '
        '${fcfa((v['designFee'] as num? ?? 0).toInt())} · transport '
        '${fcfa((v['transportFee'] as num? ?? 0).toInt())}$types';
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    if (!PrintService.canTarifs(s, widget.shopId)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Tarifs impression')),
        body: const Center(child: Text('Vous n\'avez pas la permission de gérer les tarifs.')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text('Tarifs · ${s.shopById(widget.shopId).name}')),
      body: StreamBuilder<PrintPricing>(
        stream: _pricing,
        builder: (context, snap) {
          if (snap.data == null) return const Center(child: CircularProgressIndicator());
          if (_old == null) _fill(snap.data!);
          return ListView(padding: const EdgeInsets.all(14), children: [
            _money(_m2, 'Prix de vente d\'un m² d\'impression'),
            const SizedBox(height: 8),
            _money(_design, 'Frais de conception graphique (0 = offert)'),
            const SizedBox(height: 8),
            _money(_transport, 'Frais de transport (0 = pas de transport)'),
            const SizedBox(height: 18),
            const Text('Types de travaux avec un prix au m² particulier (facultatif)',
                style: TextStyle(fontWeight: FontWeight.w800)),
            for (var i = 0; i < _types.length; i++)
              Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                      controller: _types[i].$1,
                      decoration: const InputDecoration(labelText: 'Type (ex. Bâche)')),
                ),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: _money(_types[i].$2, 'Prix au m²')),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => _types.removeAt(i)),
                ),
              ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                    () => _types.add((TextEditingController(), TextEditingController()))),
                icon: const Icon(Icons.add),
                label: const Text('Ajouter un type de travail'),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: _saving ? null : () => _save(s),
              icon: const Icon(Icons.save_rounded),
              label: const Text('Enregistrer les tarifs'),
            ),
            const SizedBox(height: 22),
            const Text('Historique des modifications',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            StreamBuilder<List<Map<String, dynamic>>>(
              stream: _history,
              builder: (context, hs) {
                final list = hs.data ?? const [];
                if (list.isEmpty) {
                  return const Padding(
                      padding: EdgeInsets.all(8), child: Text('Aucune modification.'));
                }
                return Column(children: [
                  for (final h in list)
                    Card(
                      child: ListTile(
                        title: Text('${h['userName'] ?? ''} · ${timeLabel(h['localAt'] is int ? DateTime.fromMillisecondsSinceEpoch(h['localAt'] as int) : null)}'),
                        subtitle: Text('Avant : ${_desc(h['old'] as Map?)}\nAprès : ${_desc(h['new'] as Map?)}'),
                        isThreeLine: true,
                      ),
                    ),
                ]);
              },
            ),
          ]);
        },
      ),
    );
  }
}

/// Calculs enregistrés.
class PrintCalcsScreen extends StatefulWidget {
  final String shopId;
  const PrintCalcsScreen({super.key, required this.shopId});

  @override
  State<PrintCalcsScreen> createState() => _PrintCalcsScreenState();
}

class _PrintCalcsScreenState extends State<PrintCalcsScreen> {
  late final Stream<List<PrintCalc>> _calcs = PrintService.calcsOf(widget.shopId);
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Calculs enregistrés')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: 'Client, numéro…'),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<PrintCalc>>(
            stream: _calcs,
            builder: (context, snap) {
              final list = (snap.data ?? const <PrintCalc>[])
                  .where((c) =>
                      _q.isEmpty ||
                      '${c.number} ${c.customerName} ${c.customerPhone}'.toLowerCase().contains(_q))
                  .toList();
              if (snap.data == null) return const Center(child: CircularProgressIndicator());
              if (list.isEmpty) return const Center(child: Text('Aucun calcul.'));
              return ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final c = list[i];
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: ListTile(
                      title: Text(c.customerName.isEmpty ? c.number : '${c.customerName} · ${c.number}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${num2(c.r.width)}×${num2(c.r.height)} ${c.r.unit} · '
                          '${c.r.qty} pce · ${timeLabel(c.at)}'),
                      trailing: Text(fcfa(c.r.total),
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => PrintCalcDetailScreen(id: c.id))),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Un calcul : client, devis, facture, PDF, partage, impression.
class PrintCalcDetailScreen extends StatefulWidget {
  final String id;
  const PrintCalcDetailScreen({super.key, required this.id});

  @override
  State<PrintCalcDetailScreen> createState() => _PrintCalcDetailScreenState();
}

class _PrintCalcDetailScreenState extends State<PrintCalcDetailScreen> {
  late final Stream<PrintCalc?> _calc = PrintService.calcStream(widget.id);
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _askCustomer(Session s, PrintCalc c) async {
    final name = TextEditingController(text: c.customerName);
    final phone = TextEditingController(text: c.customerPhone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Client'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Nom du client')),
          TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Téléphone')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return false;
    await PrintService.setCustomer(
        s, c, name.text.trim(), phone.text.replaceAll(RegExp(r'[^0-9+]'), ''));
    return true;
  }

  Future<void> _toDoc(Session s, PrintCalc c, String kind) async {
    var calc = c;
    if (calc.customerName.isEmpty) {
      if (!await _askCustomer(s, calc)) return;
      calc = await PrintService.calcStream(c.id)
              .firstWhere((x) => x != null && x.customerName.isNotEmpty)
              .timeout(const Duration(seconds: 5), onTimeout: () => c) ??
          c;
      if (calc.customerName.isEmpty) return;
    }
    if (!mounted) return;
    final ok = await confirm(
        context,
        kind == 'quote' ? 'Créer un devis ?' : 'Créer une facture ?',
        'Un brouillon sera créé pour ${calc.customerName} : ${fcfa(calc.r.total)}. '
            'Vous pourrez le vérifier avant de le valider.');
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    await _run(() async {
      final id = await PrintService.toDoc(s, calc, kind);
      nav.push(MaterialPageRoute(builder: (_) => DocDetailScreen(kind: kind, id: id)));
    });
  }

  String _shareText(PrintCalc c, String shopName) {
    final r = c.r;
    return [
      '$shopName — Calcul ${c.number}',
      if (r.workType.isNotEmpty) 'Travail : ${r.workType}',
      'Dimensions : ${num2(r.width)} × ${num2(r.height)} ${r.unit}',
      'Quantité : ${r.qty}',
      'Surface totale : ${num2(r.totalArea)} m²',
      'Impression : ${fcfa(r.printPrice)}',
      if (r.designFee > 0) 'Conception : ${fcfa(r.designFee)}',
      if (r.transportFee > 0) 'Transport : ${fcfa(r.transportFee)}',
      'PRIX FINAL : ${fcfa(r.total)}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Calcul')),
      body: StreamBuilder<PrintCalc?>(
        stream: _calc,
        builder: (context, snap) {
          final c = snap.data;
          if (c == null) return const Center(child: CircularProgressIndicator());
          final r = c.r;
          final shop = s.shopById(c.shopId);
          final boss = PrintService.canTarifs(s, c.shopId);
          return ListView(padding: const EdgeInsets.all(14), children: [
            Text(c.number, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            Text('${timeLabel(c.at)} · ${c.createdByName}',
                style: const TextStyle(color: Colors.black54)),
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(c.customerName.isEmpty ? 'Aucun client' : c.customerName),
                subtitle: c.customerPhone.isEmpty ? null : Text(c.customerPhone),
                trailing: const Icon(Icons.edit_outlined),
                onTap: _busy ? null : () => _run(() async => _askCustomer(s, c)),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(children: [
                  if (r.workType.isNotEmpty) SumRow('Type de travail', r.workType),
                  SumRow('Dimensions', '${num2(r.width)} × ${num2(r.height)} ${r.unit}'),
                  SumRow('Quantité', '${r.qty}'),
                  SumRow('Surface totale', '${num2(r.totalArea)} m²'),
                  const Divider(),
                  if (boss) SumRow('Prix au m² (au moment du calcul)', fcfa(r.rate)),
                  SumRow('Impression', fcfa(r.printPrice)),
                  SumRow('Conception graphique', fcfa(r.designFee)),
                  SumRow('Transport', fcfa(r.transportFee)),
                  const Divider(),
                  SumRow('PRIX FINAL', fcfa(r.total), bold: true, color: AppConfig.green),
                ]),
              ),
            ),
            if (c.note.isNotEmpty)
              Padding(padding: const EdgeInsets.all(6), child: Text('Note : ${c.note}')),
            const SizedBox(height: 8),
            if (s.can('docs')) ...[
              if (c.quoteId.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => DocDetailScreen(kind: 'quote', id: c.quoteId))),
                  icon: const Icon(Icons.request_quote_rounded),
                  label: const Text('Voir le devis'),
                )
              else
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _toDoc(s, c, 'quote'),
                  icon: const Icon(Icons.request_quote_rounded),
                  label: const Text('Transformer en devis'),
                ),
              const SizedBox(height: 6),
              if (c.invoiceId.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => DocDetailScreen(kind: 'invoice', id: c.invoiceId))),
                  icon: const Icon(Icons.receipt_long_rounded),
                  label: const Text('Voir la facture'),
                )
              else
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _toDoc(s, c, 'invoice'),
                  icon: const Icon(Icons.receipt_long_rounded),
                  label: const Text('Transformer en facture'),
                ),
              const SizedBox(height: 6),
            ],
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        final bytes = await PdfService.printCalc(c, shop, details: boss);
                        await PdfService.open(bytes, 'Calcul_${c.number}');
                      }),
              icon: const Icon(Icons.picture_as_pdf_rounded),
              label: const Text('PDF / Imprimer'),
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: () {
                final text = Uri.encodeComponent(_shareText(c, shop.name));
                final phone = c.customerPhone.replaceAll(RegExp(r'[^0-9]'), '');
                final to = phone.isEmpty ? '' : (phone.length == 8 ? '223$phone' : phone);
                launchUrl(Uri.parse('https://wa.me/$to?text=$text'),
                    mode: LaunchMode.externalApplication);
              },
              icon: const Icon(Icons.share_rounded),
              label: const Text('Partager par WhatsApp'),
            ),
            const SizedBox(height: 10),
            const Text(
              'Les tarifs utilisés sont gardés dans ce calcul : un changement de tarif '
              'ne modifie jamais son montant.',
              style: TextStyle(color: Colors.black54, fontSize: 12.5),
            ),
          ]);
        },
      ),
    );
  }
}
