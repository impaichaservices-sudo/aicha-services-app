import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config.dart';
import '../../models/catalog_item.dart';
import '../../models/commerce.dart';
import '../../services/db.dart';
import '../../services/commerce_service.dart';
import '../../services/docs_service.dart';
import '../../services/pdf_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import 'commerce_widgets.dart';
import 'customers_screen.dart' show paidByTarget;
import 'signature_screen.dart';

String _kindTitle(String kind, {bool plural = false}) =>
    kind == 'quote' ? (plural ? 'Devis' : 'Devis') : (plural ? 'Factures' : 'Facture');

/// Liste des devis ou des factures.
/// Devis et factures sur un seul écran (deux onglets).
class DocsHubScreen extends StatelessWidget {
  final String shopId;
  final int initialTab;
  const DocsHubScreen({super.key, required this.shopId, this.initialTab = 0});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        initialIndex: initialTab,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Devis et factures'),
            bottom: const TabBar(
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white60,
              indicatorColor: Color(0xFF36BE19),
              tabs: [
                Tab(icon: Icon(Icons.request_quote_rounded), text: 'Devis'),
                Tab(icon: Icon(Icons.receipt_long_rounded), text: 'Factures'),
              ],
            ),
          ),
          body: TabBarView(children: [
            DocsScreen(shopId: shopId, kind: 'quote', embedded: true),
            DocsScreen(shopId: shopId, kind: 'invoice', embedded: true),
          ]),
        ),
      );
}

class DocsScreen extends StatefulWidget {
  final String shopId;
  final String kind; // quote | invoice
  final bool embedded; // dans les onglets « Devis et factures » (sans barre de titre)
  const DocsScreen({super.key, required this.shopId, required this.kind, this.embedded = false});

  @override
  State<DocsScreen> createState() => _DocsScreenState();
}

class _DocsScreenState extends State<DocsScreen> {
  late final Stream<List<BizDoc>> _docs = Docs.listOf(widget.shopId, widget.kind);
  late final Stream<List<Payment>> _pays =
      Commerce.paymentsWhere(widget.shopId, 'targetType', 'invoice');
  String _filter = '';
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final isInv = widget.kind == 'invoice';
    final statuses = isInv ? invoiceStatus : quoteStatus;
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: Text(_kindTitle(widget.kind, plural: true))),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'doc_${widget.kind}',
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => DocFormScreen(shopId: widget.shopId, kind: widget.kind))),
        icon: const Icon(Icons.add),
        label: Text(isInv ? 'Facture' : 'Devis'),
      ),
      body: StreamBuilder<List<BizDoc>>(
        stream: _docs,
        builder: (context, ds) => StreamBuilder<List<Payment>>(
          stream: _pays,
          builder: (context, ps) {
            if (ds.hasError) return Center(child: Text(friendlyError(ds.error)));
            final all = ds.data;
            if (all == null) return const Center(child: CircularProgressIndicator());
            final paid = paidByTarget(ps.data ?? const []);
            final list = all.where((d) {
              if (_filter.isNotEmpty && d.displayStatus(paid[d.id] ?? 0) != statuses[_filter]) {
                return false;
              }
              if (_q.isEmpty) return true;
              return d.number.toLowerCase().contains(_q) ||
                  d.customer.name.toLowerCase().contains(_q) ||
                  d.customer.phone.contains(_q) ||
                  d.customer.company.toLowerCase().contains(_q);
            }).toList();
            final unpaid = isInv
                ? all
                    .where((d) => d.status == 'validee')
                    .fold<int>(0, (a, d) => a + (d.total - (paid[d.id] ?? 0)).clamp(0, d.total).toInt())
                : 0;
            return ListView(padding: const EdgeInsets.only(bottom: 90), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Numéro ou client'),
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  ChoiceChip(
                      label: const Text('Tous'),
                      selected: _filter.isEmpty,
                      onSelected: (_) => setState(() => _filter = '')),
                  for (final e in statuses.entries)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(
                          label: Text(e.value),
                          selected: _filter == e.key,
                          onSelected: (_) => setState(() => _filter = e.key)),
                    ),
                ]),
              ),
              if (unpaid > 0)
                Card(
                  margin: const EdgeInsets.all(12),
                  color: const Color(0xFFFFEBEE),
                  child: ListTile(
                    leading: const Icon(Icons.warning_amber_rounded, color: Colors.red),
                    title: Text('Factures non payées : ${fcfa(unpaid)}',
                        style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w900)),
                  ),
                ),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Rien à afficher.', style: TextStyle(color: Colors.black54))),
                ),
              for (final d in list)
                ListTile(
                  tileColor: Colors.white,
                  title: Text(d.number,
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          decoration: d.status.startsWith('annul') ? TextDecoration.lineThrough : null)),
                  subtitle: Text('${d.customer.isCompany && d.customer.company.isNotEmpty ? d.customer.company : d.customer.name} · ${shortDate(d.at)}\n${d.displayStatus(paid[d.id] ?? 0)}'),
                  isThreeLine: true,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(fcfa(d.total), style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 6),
                    PendingIcon(d.pending),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => DocDetailScreen(kind: d.kind, id: d.id))),
                ),
            ]);
          },
        ),
      ),
    );
  }
}

/// Création simple d'un devis ou d'une facture (ou modification d'un brouillon).
/// Un seul écran : client, lignes, total, puis un bouton qui crée et ouvre le PDF.
class DocFormScreen extends StatefulWidget {
  final String shopId;
  final String kind;
  final BizDoc? doc;
  // Pré-remplissage (depuis une commande, un client…)
  final Customer? customer;
  final List<DocLine>? lines;
  final String notes;
  const DocFormScreen({
    super.key,
    required this.shopId,
    required this.kind,
    this.doc,
    this.customer,
    this.lines,
    this.notes = '',
  });

  @override
  State<DocFormScreen> createState() => _DocFormScreenState();
}

class _LineCtl {
  final DocLine l;
  final TextEditingController name;
  final TextEditingController price;
  final TextEditingController qty;
  _LineCtl(this.l)
      : name = TextEditingController(text: l.name),
        price = TextEditingController(text: l.price == 0 ? '' : '${l.price}'),
        qty = TextEditingController(text: '${l.qty}');
}

class _DocFormScreenState extends State<DocFormScreen> {
  late final BizDoc? _d = widget.doc;
  late final Customer? _c0 = _d?.customer ?? widget.customer;
  late final _name = TextEditingController(text: _c0?.name ?? '');
  late final _phone = TextEditingController(text: _c0?.phone ?? '');
  late final _company = TextEditingController(text: _c0?.company ?? '');
  late final _address = TextEditingController(text: _c0?.address ?? '');
  late final _email = TextEditingController(text: _c0?.email ?? '');
  late final _nif = TextEditingController(text: _c0?.nif ?? '');
  late final _rccm = TextEditingController(text: _c0?.rccm ?? '');
  late bool _company0 = _c0?.isCompany ?? false; // client entreprise ?
  late final _discount = TextEditingController(text: _d == null || _d!.discount == 0 ? '' : '${_d!.discount}');
  late final _tax = TextEditingController(text: _d == null || _d!.taxRate == 0 ? '' : '${_d!.taxRate}');
  late final _notes = TextEditingController(text: _d?.notes ?? widget.notes);
  late final List<_LineCtl> _lines = [
    for (final l in _d?.lines ?? widget.lines ?? const <DocLine>[]) _LineCtl(l.copy())
  ];
  late bool _more = (_c0?.company.isNotEmpty ?? false) || (_c0?.address.isNotEmpty ?? false);

  @override
  void initState() {
    super.initState();
    if (_lines.isEmpty) _lines.add(_LineCtl(DocLine(name: '')));
    if (_d == null) {
      Docs.settings(widget.shopId).then((st) {
        if (mounted && _notes.text.isEmpty && st.conditions.isNotEmpty) {
          setState(() => _notes.text = st.conditions);
        }
      });
    }
  }

  late String _date = _d?.dueDate ??
      dayKey(DateTime.now().add(Duration(days: widget.kind == 'quote' ? 15 : 30)));
  bool _busy = false;

  int _n(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  List<DocLine> get _clean {
    final out = <DocLine>[];
    for (final c in _lines) {
      c.l
        ..name = c.name.text.trim()
        ..qty = (int.tryParse(c.qty.text.trim()) ?? 1).clamp(1, 1000000).toInt()
        ..price = int.tryParse(c.price.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      if (c.l.name.isNotEmpty) out.add(c.l);
    }
    return out;
  }

  DocTotals get _totals => DocTotals.of(_clean, _n(_discount), _n(_tax));

  Future<void> _pickCustomer() async {
    final c = await showModalBottomSheet<Customer>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CustomerPicker(shopId: widget.shopId),
    );
    if (c == null) return;
    setState(() {
      _name.text = c.name;
      _phone.text = c.phone;
      _company.text = c.company;
      _address.text = c.address;
      _email.text = c.email;
      _nif.text = c.nif;
      _rccm.text = c.rccm;
      _company0 = c.isCompany;
    });
  }

  Future<void> _fromCatalog() async {
    final l = await showModalBottomSheet<DocLine>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ArticlePicker(shopId: widget.shopId),
    );
    if (l == null) return;
    setState(() {
      // remplace la première ligne vide s'il y en a une
      final empty = _lines.indexWhere((c) => c.name.text.trim().isEmpty);
      if (empty >= 0) _lines.removeAt(empty);
      _lines.add(_LineCtl(l));
    });
  }

  Future<void> _lineMore(_LineCtl c) async {
    final unit = TextEditingController(text: c.l.unit);
    final disc = TextEditingController(text: c.l.discount == 0 ? '' : '${c.l.discount}');
    final ref = TextEditingController(text: c.l.ref);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Détails de la ligne'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: unit, decoration: const InputDecoration(labelText: 'Unité (m², pièce, page…)')),
          TextField(
              controller: disc,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Remise sur la ligne', suffixText: 'FCFA')),
          TextField(controller: ref, decoration: const InputDecoration(labelText: 'Référence (facultatif)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      c.l
        ..unit = unit.text.trim().isEmpty ? 'unité' : unit.text.trim()
        ..discount = int.tryParse(disc.text.trim()) ?? 0
        ..ref = ref.text.trim();
    });
  }

  Customer get _customer => Customer(
        id: '',
        shopId: widget.shopId,
        // Entreprise sans personne à contacter : le nom de l'entreprise sert de nom.
        name: _name.text.trim().isEmpty && _company0 ? _company.text.trim() : _name.text.trim(),
        phone: _phone.text.trim(),
        company: _company.text.trim(),
        address: _address.text.trim(),
        email: _email.text.trim(),
        type: _company0 ? 'entreprise' : 'particulier',
        nif: _company0 ? _nif.text.trim() : '',
        rccm: _company0 ? _rccm.text.trim() : '',
      );

  bool _check() {
    String? err;
    if (_company0 && _company.text.trim().isEmpty) {
      err = 'Écrivez le nom de l\'entreprise.';
    } else if (!_company0 && _name.text.trim().isEmpty) {
      err = 'Écrivez le nom du client.';
    } else if (_phone.text.trim().isEmpty) {
      err = 'Écrivez le téléphone du client.';
    } else if (_clean.isEmpty) {
      err = 'Écrivez au moins un produit (nom, quantité et prix unitaire).';
    } else if (_clean.any((l) => l.price <= 0)) {
      final l = _clean.firstWhere((l) => l.price <= 0);
      err = 'Écrivez le prix unitaire de « ${l.name} ».';
    }
    if (err != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    return err == null;
  }

  /// [finish] : devis → PDF ; facture → validée puis PDF.
  Future<void> _save({required bool finish}) async {
    if (!_check()) return;
    final isInv = widget.kind == 'invoice';
    if (finish && isInv) {
      final ok = await confirm(context, 'Créer la facture ?',
          'Total : ${fcfa(_totals.total)}.\nUne fois créée, la facture ne peut plus être modifiée '
              '(on peut l\'annuler et la refaire).');
      if (!ok || !mounted) return;
    }
    final s = sessionOf(context, listen: false);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      String id;
      if (_d == null) {
        id = await Docs.create(
          s: s,
          shopId: widget.shopId,
          kind: widget.kind,
          customer: _customer,
          lines: _clean,
          discount: _n(_discount),
          taxRate: _n(_tax),
          dueDate: _date,
          notes: _notes.text.trim(),
        );
      } else {
        id = _d!.id;
        await Docs.updateDraft(s, _d!, _customer, _clean, _n(_discount), _n(_tax), _date, _notes.text.trim());
      }
      if (finish) {
        var d = await Docs.stream(widget.kind, id)
            .firstWhere((x) => x != null)
            .timeout(const Duration(seconds: 8));
        if (isInv && d != null && d.isDraft) {
          await Docs.setStatus(s, d, 'validee');
          d = await Docs.stream(widget.kind, id)
              .firstWhere((x) => x != null && !x.isDraft)
              .timeout(const Duration(seconds: 8), onTimeout: () => d);
        }
        if (d != null) {
          final st = await Docs.settings(d.shopId);
          final bytes = await PdfService.doc(d, s.shopById(d.shopId), paid: 0, st: st);
          await PdfService.open(bytes, d.number);
        }
      }
      if (!mounted) return;
      nav.pushReplacement(MaterialPageRoute(builder: (_) => DocDetailScreen(kind: widget.kind, id: id)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final t = '$e';
      messenger.showSnackBar(SnackBar(
          content: Text(t.contains('Timeout') || t.contains('unavailable')
              ? 'Premier document sur ce téléphone : connectez-vous une fois à internet.'
              : friendlyError(e))));
    }
  }

  Widget _f(TextEditingController c, String label, {TextInputType? kb}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: kb,
          textCapitalization: kb == null ? TextCapitalization.words : TextCapitalization.none,
          decoration: InputDecoration(labelText: label),
        ),
      );

  void _qty(_LineCtl c, int delta) {
    final q = ((int.tryParse(c.qty.text.trim()) ?? 1) + delta).clamp(1, 1000000).toInt();
    setState(() => c.qty.text = '$q');
  }

  Widget _lineRow(_LineCtl c, int i) {
    final q = (int.tryParse(c.qty.text.trim()) ?? 1).clamp(1, 1000000).toInt();
    final p = int.tryParse(c.price.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final lineTotal = p * q - c.l.discount;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: const Color(0xFFF7FAF5),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 4, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: AppConfig.green,
              child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: c.name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nom du produit ou du service', isDense: true),
                onChanged: (_) => setState(() {}),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Plus',
              onSelected: (v) {
                if (v == 'more') _lineMore(c);
                if (v == 'del') {
                  setState(() {
                    _lines.remove(c);
                    if (_lines.isEmpty) _lines.add(_LineCtl(DocLine(name: '')));
                  });
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'more', child: Text('Unité, remise, référence')),
                PopupMenuItem(value: 'del', child: Text('Supprimer ce produit')),
              ],
            ),
          ]),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            // Quantité : on écrit le nombre ou on utilise – / +
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Quantité', style: TextStyle(fontSize: 12, color: Colors.black54)),
              Row(children: [
                InkWell(
                  onTap: () => _qty(c, -1),
                  child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.remove_circle_outline)),
                ),
                SizedBox(
                  width: 54,
                  child: TextField(
                    controller: c.qty,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                    decoration: const InputDecoration(isDense: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                InkWell(
                  onTap: () => _qty(c, 1),
                  child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.add_circle_outline)),
                ),
              ]),
            ]),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: c.price,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: c.l.unit == 'unité' ? 'Prix unitaire' : 'Prix par ${c.l.unit}',
                  suffixText: 'FCFA',
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            '$q × ${fcfa(p)}${c.l.discount > 0 ? ' − remise ${fcfa(c.l.discount)}' : ''} = ${fcfa(lineTotal < 0 ? 0 : lineTotal)}',
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w900, color: AppConfig.green),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _totals;
    final isQuote = widget.kind == 'quote';
    return Scaffold(
      appBar: AppBar(
          title: Text(_d == null
              ? (isQuote ? 'Nouveau devis' : 'Nouvelle facture')
              : (isQuote ? 'Modifier le devis' : 'Modifier la facture'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        // 1. Client
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Expanded(
                    child: Text('1. Client', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                TextButton.icon(
                    onPressed: _pickCustomer, icon: const Icon(Icons.person_search), label: const Text('Chercher')),
              ]),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.person_rounded), label: Text('Particulier')),
                  ButtonSegment(value: true, icon: Icon(Icons.business_rounded), label: Text('Entreprise')),
                ],
                selected: {_company0},
                onSelectionChanged: (v) => setState(() => _company0 = v.first),
              ),
              const SizedBox(height: 10),
              if (_company0) ...[
                _f(_company, 'Nom de l\'entreprise *'),
                _f(_name, 'Personne à contacter'),
                _f(_phone, 'Téléphone *', kb: TextInputType.phone),
                _f(_address, 'Adresse'),
                Row(children: [
                  Expanded(child: _f(_nif, 'NIF', kb: TextInputType.text)),
                  const SizedBox(width: 8),
                  Expanded(child: _f(_rccm, 'RCCM', kb: TextInputType.text)),
                ]),
                _f(_email, 'E-mail', kb: TextInputType.emailAddress),
              ] else ...[
                _f(_name, 'Nom et prénom *'),
                _f(_phone, 'Téléphone *', kb: TextInputType.phone),
                if (_more) ...[
                  _f(_address, 'Adresse'),
                  _f(_email, 'E-mail', kb: TextInputType.emailAddress),
                ] else
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() => _more = true),
                      child: const Text('+ Adresse, e-mail'),
                    ),
                  ),
              ],
            ]),
          ),
        ),
        // 2. Lignes
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('2. Produits et services (${_clean.length})',
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              const SizedBox(height: 8),
              for (var i = 0; i < _lines.length; i++) _lineRow(_lines[i], i),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonalIcon(
                  onPressed: _fromCatalog,
                  icon: const Icon(Icons.storefront_rounded),
                  label: const Text('Choisir dans le catalogue'),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _lines.add(_LineCtl(DocLine(name: '')))),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter un produit'),
                ),
              ]),
            ]),
          ),
        ),
        // 3. Total
        Card(
          color: const Color(0xFFEAF6E5),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SumRow('Sous-total', fcfa(t.subtotal)),
              if (t.discount > 0) SumRow('Remise', '-${fcfa(t.discount)}'),
              if (t.tax > 0) SumRow('Taxe', fcfa(t.tax)),
              SumRow('TOTAL', fcfa(t.total), bold: true),
            ]),
          ),
        ),
        Card(
          child: ExpansionTile(
            title: const Text('Options : remise, taxe, date, conditions'),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _discount,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Remise globale', suffixText: 'FCFA'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: _tax,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Taxe', suffixText: '%'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(isQuote ? 'Valable jusqu\'au ${dayLabel(_date)}' : 'Échéance : ${dayLabel(_date)}'),
                trailing: const Icon(Icons.edit_calendar),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
                    firstDate: DateTime(2025),
                    lastDate: DateTime(2035),
                  );
                  if (d != null) setState(() => _date = dayKey(d));
                },
              ),
              TextField(
                controller: _notes,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Conditions / remarques'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: _busy ? null : () => _save(finish: true),
          icon: const Icon(Icons.picture_as_pdf_rounded),
          label: Text(_busy
              ? 'Préparation…'
              : (isQuote ? 'CRÉER LE DEVIS ET LE PDF' : 'CRÉER LA FACTURE ET LE PDF')),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : () => _save(finish: false),
          child: const Text('Garder en brouillon (finir plus tard)'),
        ),
        const SizedBox(height: 30),
      ]),
    );
  }
}

/// Choisir une ligne dans le catalogue (services) ou dans les produits en stock.
class _ArticlePicker extends StatefulWidget {
  final String shopId;
  const _ArticlePicker({required this.shopId});

  @override
  State<_ArticlePicker> createState() => _ArticlePickerState();
}

class _ArticlePickerState extends State<_ArticlePicker> {
  late final Stream<List<CatalogItem>> _cat = Db.catalogItems();
  late final Stream<List<Product>> _prod = Commerce.productsOf(widget.shopId);
  String _q = '';
  bool _stock = false;

  bool _hit(String a, [String b = '']) => _q.isEmpty || a.toLowerCase().contains(_q) || b.toLowerCase().contains(_q);

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (_, scroll) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: TextField(
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Rechercher'),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Services / catalogue')),
            ButtonSegment(value: true, label: Text('Produits en stock')),
          ],
          selected: {_stock},
          onSelectionChanged: (v) => setState(() => _stock = v.first),
        ),
        Expanded(
          child: _stock
              ? StreamBuilder<List<Product>>(
                  stream: _prod,
                  builder: (context, snap) => ListView(controller: scroll, children: [
                    for (final p in (snap.data ?? const <Product>[]).where((p) => p.active && _hit(p.name, p.ref)))
                      ListTile(
                        title: Text(p.name),
                        subtitle: Text(p.ref),
                        trailing: Text(fcfa(p.sellPrice)),
                        onTap: () => Navigator.pop(
                            context, DocLine(ref: p.ref, name: p.name, unit: p.unit, price: p.sellPrice, productId: p.id)),
                      ),
                  ]),
                )
              : StreamBuilder<List<CatalogItem>>(
                  stream: _cat,
                  builder: (context, snap) => ListView(controller: scroll, children: [
                    for (final i in (snap.data ?? const <CatalogItem>[])
                        .where((i) => (i.shopId.isEmpty || i.shopId == widget.shopId) && _hit(i.name)))
                      ListTile(
                        title: Text(i.name),
                        subtitle: i.unit.isEmpty ? null : Text(i.unit),
                        trailing: Text(i.price > 0 ? fcfa(i.price) : 'sur devis'),
                        onTap: () => Navigator.pop(
                            context,
                            DocLine(
                                name: i.name,
                                unit: i.unit.isEmpty ? 'unité' : i.unit.replaceFirst(RegExp(r"^(l'|la |le |par )"), ''),
                                price: i.price)),
                      ),
                  ]),
                ),
        ),
      ]),
    );
  }
}

class _CustomerPicker extends StatefulWidget {
  final String shopId;
  const _CustomerPicker({required this.shopId});

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  late final Stream<List<Customer>> _s = Commerce.customersOf(widget.shopId);
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (_, scroll) => Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Rechercher un client'),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Customer>>(
            stream: _s,
            builder: (context, snap) {
              final list = (snap.data ?? const <Customer>[])
                  .where((c) => _q.isEmpty || c.name.toLowerCase().contains(_q) || c.phone.contains(_q))
                  .toList();
              return ListView(controller: scroll, children: [
                for (final c in list)
                  ListTile(
                    title: Text(c.name),
                    subtitle: Text(c.phone),
                    onTap: () => Navigator.pop(context, c),
                  ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

/// Fiche d'un devis / d'une facture et ses actions.
class DocDetailScreen extends StatefulWidget {
  final String kind;
  final String id;
  const DocDetailScreen({super.key, required this.kind, required this.id});

  @override
  State<DocDetailScreen> createState() => _DocDetailScreenState();
}

class _DocDetailScreenState extends State<DocDetailScreen> {
  late final Stream<BizDoc?> _doc = Docs.stream(widget.kind, widget.id);
  Stream<List<Payment>>? _pays;
  bool _busy = false;

  Future<void> _run(Future<void> Function() f, String done) async {
    setState(() => _busy = true);
    try {
      await f();
      if (mounted && done.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pdf(BizDoc d, int paid) => _run(() async {
        final s = sessionOf(context, listen: false);
        final st = await Docs.settings(d.shopId);
        final bytes = await PdfService.doc(d, s.shopById(d.shopId), paid: paid, st: st);
        await PdfService.open(bytes, d.number);
      }, '');

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return StreamBuilder<BizDoc?>(
      stream: _doc,
      builder: (context, ds) {
        final d = ds.data;
        if (d == null) {
          return Scaffold(
              appBar: AppBar(title: Text(_kindTitle(widget.kind))),
              body: const Center(child: CircularProgressIndicator()));
        }
        _pays ??= Commerce.paymentsWhere(d.shopId, 'targetId', d.id);
        return StreamBuilder<List<Payment>>(
          stream: d.isInvoice ? _pays : null,
          builder: (context, ps) {
            final pays = ps.data ?? const <Payment>[];
            final paid = pays.fold<int>(0, (a, p) => a + p.amount);
            final remaining = d.total - paid;
            final canDocs = s.can('docs');
            final canCancel = s.isSuper || (s.staff?.isManager ?? false) || s.can('docCancel');
            final actions = <Widget>[
              FilledButton.icon(
                onPressed: _busy ? null : () => _pdf(d, paid),
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('PDF (voir, partager, imprimer)'),
              ),
            ];
            if (canDocs && d.isDraft) {
              actions.add(OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => DocFormScreen(shopId: d.shopId, kind: d.kind, doc: d))),
                icon: const Icon(Icons.edit),
                label: const Text('Modifier'),
              ));
            }
            final signable = canDocs && !d.signed &&
                (d.isDraft || (d.isInvoice && d.status == 'validee') || (!d.isInvoice && d.status != 'annule'));
            if (signable) {
              actions.add(OutlinedButton.icon(
                onPressed: () async {
                  final png = await Navigator.of(context).push<String>(MaterialPageRoute(
                      builder: (_) => SignatureScreen(title: 'Signer ${d.number}')));
                  if (png == null) return;
                  await _run(() => Docs.sign(s, d, png), 'Document signé.');
                },
                icon: const Icon(Icons.draw),
                label: const Text('Signer'),
              ));
            }
            if (canDocs && !d.isInvoice) {
              void st(String status, String label, IconData icon) => actions.add(OutlinedButton.icon(
                    onPressed: () => _run(() => Docs.setStatus(s, d, status), 'Devis : $label.'),
                    icon: Icon(icon),
                    label: Text(label),
                  ));
              if (d.status == 'brouillon') st('envoye', 'Marquer envoyé', Icons.send);
              if (d.status == 'brouillon' || d.status == 'envoye') {
                st('accepte', 'Accepté par le client', Icons.thumb_up);
                st('refuse', 'Refusé', Icons.thumb_down);
                st('expire', 'Expiré', Icons.timer_off);
              }
              if (d.status == 'accepte') {
                actions.add(FilledButton.icon(
                  onPressed: () => _run(() async {
                    final id = await Docs.convert(s, d);
                    if (!mounted || !context.mounted) return;
                    Navigator.of(context).pushReplacement(MaterialPageRoute(
                        builder: (_) => DocDetailScreen(kind: 'invoice', id: id)));
                  }, ''),
                  icon: const Icon(Icons.receipt_long),
                  label: const Text('Transformer en facture'),
                ));
              }
              if (!['converti', 'annule', 'refuse'].contains(d.status)) {
                st('annule', 'Annuler le devis', Icons.cancel_outlined);
              }
            }
            if (canDocs && d.isInvoice && d.isDraft) {
              actions.add(FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1565C0)),
                onPressed: () async {
                  final ok = await confirm(context, 'Valider ${d.number} ?',
                      'Une facture validée ne peut plus être modifiée. Pour la corriger, '
                      'il faudra l\'annuler et en créer une nouvelle.');
                  if (ok) await _run(() => Docs.setStatus(s, d, 'validee'), 'Facture validée.');
                },
                icon: const Icon(Icons.verified),
                label: const Text('Valider la facture'),
              ));
            }
            if (d.isInvoice && d.status == 'validee' && remaining > 0 && s.can('payments')) {
              actions.add(FilledButton.icon(
                onPressed: () async {
                  final r = await askPayment(context, remaining, d.number);
                  if (r == null) return;
                  await _run(
                      () => Commerce.recordPayment(
                            s: s,
                            shopId: d.shopId,
                            customerId: customerIdFor(d.shopId, d.customer.phone),
                            targetType: 'invoice',
                            targetId: d.id,
                            targetNumber: d.number,
                            amount: r.$1,
                            method: r.$2,
                          ),
                      'Paiement enregistré.');
                },
                icon: const Icon(Icons.payments),
                label: const Text('Enregistrer un paiement'),
              ));
            }
            if (d.isInvoice && d.status == 'validee' && canCancel) {
              actions.add(OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () async {
                  final reason = await askText(context, 'Annuler et corriger ${d.number}',
                      'Motif (obligatoire)');
                  if (reason == null || reason.isEmpty) return;
                  await _run(() async {
                    final id = await Docs.correct(s, d, reason);
                    if (!mounted || !context.mounted) return;
                    Navigator.of(context).pushReplacement(MaterialPageRoute(
                        builder: (_) => DocDetailScreen(kind: 'invoice', id: id)));
                  }, 'Facture annulée ; nouvelle facture créée en brouillon.');
                },
                icon: const Icon(Icons.restart_alt),
                label: const Text('Annuler et créer une facture corrigée'),
              ));
            }
            return Scaffold(
              appBar: AppBar(title: Text('${d.title} ${d.number}')),
              body: ListView(padding: const EdgeInsets.all(12), children: [
                Card(
                  color: d.status.startsWith('annul') ? const Color(0xFFFFEBEE) : const Color(0xFFF1F7EF),
                  child: ListTile(
                    title: Text(d.displayStatus(paid),
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                    subtitle: Text([
                      'Créé par ${d.createdByName} · ${shortDate(d.at)}',
                      if (d.fromQuote.isNotEmpty) 'Devis d\'origine : ${d.fromQuote}',
                      if (d.replaces.isNotEmpty) 'Remplace : ${d.replaces}',
                      if (d.cancelReason.isNotEmpty) 'Motif : ${d.cancelReason}',
                      if (d.signed) 'Signé par ${d.signature['byName'] ?? ''}',
                    ].join('\n')),
                    trailing: PendingIcon(d.pending),
                  ),
                ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(d.customer.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      if (d.customer.company.isNotEmpty) Text(d.customer.company),
                      Text(d.customer.phone),
                      if (d.customer.address.isNotEmpty) Text(d.customer.address),
                      if (d.customer.nif.isNotEmpty) Text('NIF : ${d.customer.nif}'),
                      if (d.customer.rccm.isNotEmpty) Text('RCCM : ${d.customer.rccm}'),
                      const Divider(),
                      for (final l in d.lines)
                        SumRow('${l.qty} ${l.unit} × ${l.name}', fcfa(l.total)),
                      const Divider(),
                      SumRow('Sous-total', fcfa(d.subtotal)),
                      if (d.discount > 0) SumRow('Remise', '-${fcfa(d.discount)}'),
                      if (d.taxRate > 0) SumRow('Taxe (${d.taxRate} %)', fcfa(d.tax)),
                      SumRow('TOTAL', fcfa(d.total), bold: true),
                      if (d.isInvoice && paid > 0) ...[
                        SumRow('Payé', fcfa(paid), color: AppConfig.green),
                        SumRow('Reste à payer', fcfa(remaining < 0 ? 0 : remaining),
                            bold: true, color: remaining > 0 ? Colors.red : AppConfig.green),
                      ],
                      if (d.dueDate.isNotEmpty)
                        SumRow(d.isInvoice ? 'Échéance' : 'Valable jusqu\'au', dayLabel(d.dueDate)),
                      if (d.notes.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(d.notes, style: const TextStyle(color: Colors.black54)),
                        ),
                    ]),
                  ),
                ),
                for (final a in actions)
                  Padding(padding: const EdgeInsets.only(top: 8), child: a),
                if (pays.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 16, 4, 4),
                    child: Text('Paiements', style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                  for (final p in pays)
                    ListTile(
                      dense: true,
                      title: Text('${fcfa(p.amount)} · ${payMethods[p.method] ?? p.method}'),
                      subtitle: Text('${timeLabel(p.at)} · ${p.userName}'),
                      trailing: PendingIcon(p.pending),
                    ),
                ],
                const SizedBox(height: 40),
              ]),
            );
          },
        );
      },
    );
  }
}
