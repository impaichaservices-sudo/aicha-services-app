import 'package:flutter/material.dart';

import '../../config.dart';
import '../../models/commerce.dart';
import '../../models/direct_order.dart';
import '../../services/commerce_service.dart';
import '../../services/db.dart';
import '../../services/direct_order_service.dart';
import '../../services/file_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../admin/admin_orders_screen.dart';
import '../measure/measure_tool.dart';

int _int(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
String _hm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
String _dmy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Une ligne du formulaire : produit / prestation, quantité, prix unitaire.
class _LineCtrl {
  final name = TextEditingController();
  final qty = TextEditingController(text: '1');
  final price = TextEditingController();
  String productId = '';
  void dispose() {
    name.dispose();
    qty.dispose();
    price.dispose();
  }
}

/// « NOUVELLE COMMANDE DIRECTE » : client venu en boutique, appel, WhatsApp…
/// ou rendez-vous seul (essayage, devis, formation…).
class DirectOrderFormScreen extends StatefulWidget {
  final String shopId;
  final bool rdvOnly;
  const DirectOrderFormScreen({super.key, required this.shopId, this.rdvOnly = false});

  @override
  State<DirectOrderFormScreen> createState() => _DirectOrderFormScreenState();
}

class _DirectOrderFormScreenState extends State<DirectOrderFormScreen> {
  final _f = DirectOrderDraft();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _company = TextEditingController();
  final _address = TextEditingController();
  final _desc = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _notes = TextEditingController();
  final _price = TextEditingController();
  final _advance = TextEditingController();
  final _rdvNote = TextEditingController();
  final _spec = <String, TextEditingController>{};
  final _lines = <_LineCtrl>[];
  bool _priceEdited = false; // prix total modifié à la main (remise)
  late final Stream<List<Customer>> _customers = Commerce.customersOf(widget.shopId);
  late final Stream<List<Product>> _products = Commerce.productsOf(widget.shopId);
  late final String _uploadId = Db.orders.doc().id; // identifiant choisi d'avance (fichiers)
  bool _saving = false;
  bool _uploading = false;
  String _account = ''; // compte de l'application trouvé

  @override
  void initState() {
    super.initState();
    _f.rdvOnly = widget.rdvOnly;
    if (_f.rdvOnly) {
      _f.source = 'rdv';
      _f.requiresProof = false;
    } else {
      _f.due = DateTime.now().add(const Duration(days: 2));
      _f.dueTime = '17:00';
    }
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  int get _linesTotal =>
      _lines.fold(0, (t, l) => t + (_int(l.qty.text) == 0 ? 0 : _int(l.qty.text)) * _int(l.price.text));

  /// Le prix total suit les lignes, sauf s'il a été modifié à la main.
  void _syncPrice() {
    if (_lines.isNotEmpty && !_priceEdited) _price.text = '$_linesTotal';
    setState(() {});
  }

  void _addLine({String name = '', int price = 0, String productId = ''}) {
    final l = _LineCtrl()..productId = productId;
    l.name.text = name;
    if (price > 0) l.price.text = '$price';
    setState(() => _lines.add(l));
    _syncPrice();
  }

  Future<void> _pickProduct(List<Product> all) async {
    final p = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ProductPicker(all: all),
    );
    if (p != null) _addLine(name: p.name, price: p.sellPrice, productId: p.id);
  }

  TextEditingController _specCtrl(String k) => _spec.putIfAbsent(k, () => TextEditingController());

  Future<void> _checkAccount() async {
    final p = _phone.text.trim();
    if (DirectOrders.digits(p).length < 8) {
      setState(() => _account = '');
      return;
    }
    final uid = await DirectOrders.findAccount(widget.shopId, p);
    if (mounted) setState(() => _account = uid);
  }

  Future<void> _pickCustomer(List<Customer> all) async {
    final c = await showModalBottomSheet<Customer>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CustomerPicker(all: all),
    );
    if (c == null) return;
    setState(() {
      _name.text = c.name;
      _phone.text = c.phone;
    });
    _checkAccount();
  }

  Future<void> _addFile() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _uploading = true);
    try {
      final up = await FileService.pickAndUpload(
          shopId: widget.shopId, conversationId: Db.orderConversationId(_uploadId));
      if (up != null) setState(() => _f.attachments.add({'url': up.url, 'name': up.name}));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<DateTime?> _date(DateTime? init, {DateTime? first}) => showDatePicker(
        context: context,
        initialDate: init ?? DateTime.now(),
        firstDate: first ?? DateTime.now().subtract(const Duration(days: 365)),
        lastDate: DateTime.now().add(const Duration(days: 365)),
      );

  Future<TimeOfDay?> _time(String hm) {
    final p = hm.split(':');
    return showTimePicker(
      context: context,
      initialTime: p.length == 2
          ? TimeOfDay(hour: int.tryParse(p[0]) ?? 9, minute: int.tryParse(p[1]) ?? 0)
          : const TimeOfDay(hour: 9, minute: 0),
    );
  }

  Future<void> _save(Session s) async {
    final messenger = ScaffoldMessenger.of(context);
    final hasLines = _lines.any((l) => l.name.text.trim().isNotEmpty);
    final missing = [
      if (_name.text.trim().isEmpty) 'nom du client',
      if (DirectOrders.digits(_phone.text).length < 8) 'téléphone',
      if (_f.rdvOnly && _desc.text.trim().isEmpty) 'motif du rendez-vous',
      if (_f.rdvOnly && _f.appointment == null) 'date et heure du rendez-vous',
      if (!_f.rdvOnly && _desc.text.trim().isEmpty && !hasLines) 'description ou au moins un produit',
      if (!_f.rdvOnly && _f.due == null) 'date de livraison',
      if (!_f.rdvOnly && _f.dueTime.isEmpty) 'heure de livraison',
    ];
    if (missing.isNotEmpty) {
      messenger.showSnackBar(SnackBar(content: Text('À remplir : ${missing.join(', ')}.')));
      return;
    }
    final price = _int(_price.text);
    final advance = _int(_advance.text);
    if (advance > price && price > 0) {
      messenger.showSnackBar(const SnackBar(content: Text('L\'avance dépasse le prix total.')));
      return;
    }
    _f
      ..customerName = _name.text.trim()
      ..phone = _phone.text.trim()
      ..company = _company.text.trim()
      ..address = _address.text.trim()
      ..description = _desc.text.trim()
      ..qty = _int(_qty.text) == 0 ? 1 : _int(_qty.text)
      ..notes = _notes.text.trim()
      ..price = price
      ..advance = advance
      ..appointmentNote = _rdvNote.text.trim()
      ..lines = [
        for (final l in _lines)
          if (l.name.text.trim().isNotEmpty)
            DirectLine(
              name: l.name.text.trim(),
              qty: _int(l.qty.text) == 0 ? 1 : _int(l.qty.text),
              unitPrice: _int(l.price.text),
              productId: l.productId,
            ),
      ]
      ..specs = {
        for (final k in directCategories[_f.category]!.fields)
          if ((_spec[k]?.text.trim() ?? '').isNotEmpty) k: _spec[k]!.text.trim(),
      };
    setState(() => _saving = true);
    try {
      final id = await DirectOrders.create(s, widget.shopId, _f, id: _uploadId);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
          content: Text(_f.rdvOnly
              ? 'Rendez-vous enregistré ✅'
              : 'Commande enregistrée ✅ (envoyée dès que la connexion est là).')));
      Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => AdminOrderDetailScreen(orderId: id, me: s.me)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _section(String title, IconData icon, List<Widget> children) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, color: AppConfig.green),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            ]),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );

  /// Rendez-vous seul : motif, date et heure, observations.
  Widget _rdvSection() => _section('Rendez-vous', Icons.event_available_rounded, [
        TextField(
          controller: _desc,
          decoration: const InputDecoration(
              labelText: 'Motif *', hintText: 'Essayage, devis, prise de mesures, formation…'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () async {
            final d = await _date(_f.appointment, first: DateTime.now().subtract(const Duration(days: 1)));
            if (d == null || !mounted) return;
            final t = await _time('10:00');
            setState(() => _f.appointment = DateTime(d.year, d.month, d.day, t?.hour ?? 10, t?.minute ?? 0));
          },
          icon: const Icon(Icons.event_rounded),
          label: Text(_f.appointment == null
              ? 'Date et heure du rendez-vous *'
              : 'Le ${_dmy(_f.appointment!)} à ${_hm(TimeOfDay.fromDateTime(_f.appointment!))}'),
        ),
        TextField(
          controller: _rdvNote,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Observations (facultatif)'),
        ),
        const SizedBox(height: 6),
        const Text('Le client avec un compte reçoit un rappel la veille.',
            style: TextStyle(fontSize: 12.5, color: Colors.black54)),
      ]);

  /// Produits et prestations : plusieurs lignes, quantité et prix unitaire.
  Widget _linesSection() => _section('Produits et prestations', Icons.inventory_2_rounded, [
        for (var i = 0; i < _lines.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 5,
                child: TextField(
                  controller: _lines[i].name,
                  decoration: InputDecoration(labelText: 'Article ${i + 1}', isDense: true),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 56,
                child: TextField(
                  controller: _lines[i].qty,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Qté', isDense: true),
                  onChanged: (_) => _syncPrice(),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _lines[i].price,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Prix unit.', isDense: true),
                  onChanged: (_) => _syncPrice(),
                ),
              ),
              IconButton(
                tooltip: 'Retirer',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  final l = _lines.removeAt(i);
                  l.dispose();
                  _syncPrice();
                },
              ),
            ]),
          ),
        if (_lines.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: Text('Total des lignes : ${fcfa(_linesTotal)}',
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: () => _addLine(),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Ajouter une ligne'),
          ),
          StreamBuilder<List<Product>>(
            stream: _products,
            builder: (context, ps) => OutlinedButton.icon(
              onPressed: (ps.data ?? const []).isEmpty ? null : () => _pickProduct(ps.data!),
              icon: const Icon(Icons.inventory_rounded),
              label: const Text('Choisir dans le stock'),
            ),
          ),
        ]),
        if (_lines.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Facultatif : sans ligne, décrivez simplement le travail plus bas.',
                style: TextStyle(fontSize: 12.5, color: Colors.black54)),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    final cat = directCategories[_f.category]!;
    final price = _int(_price.text);
    final advance = _int(_advance.text);
    return Scaffold(
      appBar: AppBar(title: Text(_f.rdvOnly ? 'Nouveau rendez-vous' : 'Nouvelle commande directe')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (!_f.rdvOnly) _section('Origine', Icons.call_received_rounded, [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in directSources.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: _f.source == e.key,
                onSelected: (_) => setState(() => _f.source = e.key),
              ),
          ]),
        ]),
        _section('Client', Icons.person_rounded, [
          StreamBuilder<List<Customer>>(
            stream: _customers,
            builder: (context, cs) => Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: (cs.data ?? const []).isEmpty ? null : () => _pickCustomer(cs.data!),
                icon: const Icon(Icons.search),
                label: const Text('Chercher un client déjà enregistré'),
              ),
            ),
          ),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nom et prénom *')),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Téléphone *'),
            onChanged: (_) => _checkAccount(),
          ),
          if (_account.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('✅ Ce client a un compte : il suivra sa commande dans l\'application.',
                  style: TextStyle(color: AppConfig.green, fontWeight: FontWeight.w700)),
            ),
          TextField(controller: _company, decoration: const InputDecoration(labelText: 'Entreprise (facultatif)')),
          TextField(controller: _address, decoration: const InputDecoration(labelText: 'Adresse (facultatif)')),
          if (!_f.rdvOnly) ...[
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'retrait', label: Text('Retrait en boutique')),
                ButtonSegment(value: 'livraison', label: Text('Livraison')),
              ],
              selected: {_f.delivery},
              onSelectionChanged: (v) => setState(() => _f.delivery = v.first),
            ),
          ],
        ]),
        if (_f.rdvOnly) _rdvSection(),
        if (!_f.rdvOnly) _linesSection(),
        if (!_f.rdvOnly) _section('Commande', Icons.design_services_rounded, [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in directCategories.entries)
              ChoiceChip(
                label: Text(e.value.label),
                selected: _f.category == e.key,
                onSelected: (_) => setState(() {
                  _f.category = e.key;
                  _f.requiresProof = e.value.proof;
                }),
              ),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _desc,
            maxLines: 3,
            decoration: InputDecoration(
                labelText: _lines.isEmpty ? 'Description détaillée *' : 'Description du travail (facultatif)'),
          ),
          if (_lines.isEmpty)
            TextField(
              controller: _qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantité'),
            ),
          for (final k in cat.fields)
            TextField(
              controller: _specCtrl(k),
              decoration: InputDecoration(
                labelText: specLabels[k],
                suffixIcon: k == 'dimensions'
                    ? IconButton(
                        tooltip: 'Mesurer sans mètre',
                        icon: const Icon(Icons.straighten_rounded, color: AppConfig.green),
                        onPressed: () async {
                          final r = await openMeasure(context);
                          if (r == null || r.width == null) return;
                          setState(() => _specCtrl(k).text = r.height == null
                              ? '${cmText(r.width!)} cm'
                              : '${cmText(r.width!)} × ${cmText(r.height!)} cm (mesure estimée)');
                        },
                      )
                    : null,
              ),
            ),
          TextField(
            controller: _notes,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Instructions particulières'),
          ),
          const SizedBox(height: 8),
          if (cat.proof)
            const Text('🎨 Maquette obligatoire : le client devra la valider avant la production.',
                style: TextStyle(fontWeight: FontWeight.w700))
          else
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Une maquette doit être validée par le client'),
              value: _f.requiresProof,
              onChanged: (v) => setState(() => _f.requiresProof = v),
            ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final a in _f.attachments)
              InputChip(
                label: Text(a['name'] ?? 'fichier'),
                onDeleted: () => setState(() => _f.attachments.remove(a)),
              ),
            ActionChip(
              avatar: _uploading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.attach_file_rounded),
              label: const Text('Fichier / photo de référence'),
              onPressed: _uploading ? null : _addFile,
            ),
          ]),
        ]),
        if (!_f.rdvOnly) _section('Planification (obligatoire)', Icons.event_rounded, [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.call_received_rounded),
            title: Text('Reçue le ${_dmy(_f.received)} à ${_hm(TimeOfDay.fromDateTime(_f.received))}'),
          ),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final d = await _date(_f.due, first: DateTime.now().subtract(const Duration(days: 1)));
                  if (d != null) setState(() => _f.due = d);
                },
                icon: const Icon(Icons.local_shipping_rounded),
                label: Text(_f.due == null ? 'Date de livraison *' : 'Livraison : ${_dmy(_f.due!)}'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () async {
                final t = await _time(_f.dueTime);
                if (t != null) setState(() => _f.dueTime = _hm(t));
              },
              child: Text(_f.dueTime.isEmpty ? 'Heure *' : _f.dueTime),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final d = await _date(_f.appointment, first: DateTime.now().subtract(const Duration(days: 1)));
                  if (d == null || !mounted) return;
                  final t = await _time('10:00');
                  setState(() => _f.appointment =
                      DateTime(d.year, d.month, d.day, t?.hour ?? 10, t?.minute ?? 0));
                },
                icon: const Icon(Icons.event_available_rounded),
                label: Text(_f.appointment == null
                    ? 'Rendez-vous avec le client (facultatif)'
                    : 'RDV : ${_dmy(_f.appointment!)} ${_hm(TimeOfDay.fromDateTime(_f.appointment!))}'),
              ),
            ),
            if (_f.appointment != null)
              IconButton(
                onPressed: () => setState(() => _f.appointment = null),
                icon: const Icon(Icons.close),
              ),
          ]),
          if (_f.appointment != null)
            TextField(controller: _rdvNote, decoration: const InputDecoration(labelText: 'Observations du rendez-vous')),
        ]),
        if (!_f.rdvOnly) _section('Paiement', Icons.payments_rounded, [
          TextField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Prix total',
              suffixText: 'FCFA',
              helperText: _lines.isEmpty
                  ? null
                  : (_priceEdited
                      ? 'Modifié à la main (total des lignes : ${fcfa(_linesTotal)})'
                      : 'Calculé à partir des lignes — modifiable pour une remise'),
            ),
            onChanged: (_) => setState(() => _priceEdited = _lines.isNotEmpty),
          ),
          TextField(
            controller: _advance,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Avance reçue', suffixText: 'FCFA'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, children: [
            for (final e in directPayMethods.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: _f.payMethod == e.key,
                onSelected: (_) => setState(() => _f.payMethod = e.key),
              ),
          ]),
          const SizedBox(height: 8),
          Text(
            'Reste à payer : ${fcfa((price - advance).clamp(0, 1 << 30).toInt())} · '
            '${advance <= 0 ? 'Non payé' : (advance >= price ? 'Payé' : 'Avance versée')}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          if (advance > 0)
            const Text('L\'avance est enregistrée dans votre journée de caisse.',
                style: TextStyle(fontSize: 12.5, color: Colors.black54)),
        ]),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          onPressed: _saving ? null : () => _save(s),
          icon: const Icon(Icons.save_rounded),
          label: Text(_saving
              ? 'Enregistrement…'
              : (_f.rdvOnly ? 'ENREGISTRER LE RENDEZ-VOUS' : 'ENREGISTRER LA COMMANDE')),
        ),
        const SizedBox(height: 30),
      ]),
    );
  }
}

class _CustomerPicker extends StatefulWidget {
  final List<Customer> all;
  const _CustomerPicker({required this.all});

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final l = widget.all
        .where((c) => _q.isEmpty || '${c.name} ${c.phone}'.toLowerCase().contains(_q))
        .take(60)
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Nom ou téléphone'),
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final c in l)
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(c.name.isEmpty ? c.phone : c.name),
                  subtitle: Text(c.phone),
                  onTap: () => Navigator.pop(context, c),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _ProductPicker extends StatefulWidget {
  final List<Product> all;
  const _ProductPicker({required this.all});

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final l = widget.all
        .where((p) => _q.isEmpty || '${p.name} ${p.ref} ${p.category}'.toLowerCase().contains(_q))
        .take(80)
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Chercher un article'),
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final p in l)
                ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(p.name),
                  subtitle: Text('Stock : ${p.stock} ${p.unit}'),
                  trailing: Text(fcfa(p.sellPrice), style: const TextStyle(fontWeight: FontWeight.w800)),
                  onTap: () => Navigator.pop(context, p),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
