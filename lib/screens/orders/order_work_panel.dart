import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../config.dart';
import '../../models/app_user.dart';
import '../../models/chat.dart';
import '../../models/commerce.dart';
import '../../models/direct_order.dart';
import '../../models/order.dart';
import '../../models/staff.dart';
import '../../services/db.dart';
import '../../services/direct_order_service.dart';
import '../../services/file_service.dart';
import '../../services/pdf_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../../widgets/common.dart';
import '../../widgets/order_tracking.dart';
import '../../widgets/product_image.dart';
import '../commerce/docs_screen.dart';

/// Un fichier lié à la commande, d'où qu'il vienne.
class OrderFile {
  final String url;
  final String name;
  final String from; // « Article : … », « Discussion », « Équipe », « Maquette »
  const OrderFile(this.url, this.name, this.from);
}

/// Tous les fichiers connus directement par la commande (sans la discussion).
List<OrderFile> orderFiles(ShopOrder o) {
  final seen = <String>{};
  final out = <OrderFile>[];
  void add(String url, String name, String from) {
    if (url.isEmpty || !seen.add(url)) return;
    out.add(OrderFile(url, name.isEmpty ? 'fichier' : name, from));
  }

  for (final i in o.items) {
    add(i.fileUrl, i.fileName, 'Article : ${i.name}');
  }
  for (final a in o.attachments) {
    add(a['url'] ?? '', a['name'] ?? '', 'Ajouté à la commande');
  }
  final p = o.proof;
  if (p != null) add(p.url, p.name, 'Maquette v${p.version}');
  return out;
}

/// Montre les prix sur le bon de travail ? (responsable, Super Admin ou droit « paiements »)
bool seesMoney(Session s, String shopId) =>
    s.isSuper || (s.staff?.isManager ?? false) || s.can('payments') || s.can('reports');

/// Génère et ouvre le bon de travail PDF.
Future<void> openWorkOrder(BuildContext context, ShopOrder o, {List<OrderFile> files = const []}) async {
  final s = sessionOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final shop = s.shopById(o.shopId);
    final bytes = await PdfService.workOrder(o, shop,
        prices: seesMoney(s, o.shopId),
        shopName: shop.name,
        files: [for (final f in files) '${f.name} (${f.from})']);
    await PdfService.open(bytes, 'bon-travail-${o.displayNumber}');
    DirectOrders.trace(s, o, 'bon_travail', o.displayNumber);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Bon de travail impossible : ${friendlyError(e)}')));
  }
}

/// Ouvre un devis ou une facture déjà rempli avec la commande.
void openDocFromOrder(BuildContext context, ShopOrder o, String kind) {
  final lines = <DocLine>[];
  final quoted = o.quotedTotal;
  if (o.isDirect) {
    lines.add(DocLine(
      name: '${categoryLabel(o.category)} : ${o.description}'
          '${o.itemCount > 1 ? ' (quantité ${o.itemCount})' : ''}',
      price: o.total,
    ));
  } else if (o.items.any((i) => i.onQuote) && quoted != null) {
    lines.add(DocLine(name: 'Commande ${o.displayNumber} : ${o.itemsSummary}', price: quoted - o.deliveryFee));
  } else {
    for (final i in o.items) {
      final opts = i.options.values.where((v) => v.trim().isNotEmpty).join(', ');
      lines.add(DocLine(
        name: opts.isEmpty ? i.name : '${i.name} ($opts)',
        qty: i.qty,
        unit: i.unit.isEmpty ? 'unité' : i.unit,
        price: i.price,
      ));
    }
  }
  if (o.deliveryFee > 0) lines.add(DocLine(name: 'Livraison', price: o.deliveryFee));
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => DocFormScreen(
      shopId: o.shopId,
      kind: kind,
      customer: Customer(
        id: '',
        shopId: o.shopId,
        name: o.buyerName,
        phone: o.phone,
        company: o.company,
        address: [o.address, o.city].where((x) => x.trim().isNotEmpty).join(', '),
      ),
      lines: lines,
      notes: 'Commande ${o.displayNumber}',
    ),
  ));
}

/// Boutons « Faire un devis » / « Faire une facture » d'une commande.
class OrderDocButtons extends StatelessWidget {
  final ShopOrder order;
  const OrderDocButtons({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    if (!s.can('docs')) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => openDocFromOrder(context, order, 'quote'),
            icon: const Icon(Icons.request_quote_rounded),
            label: const Text('Faire un devis'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => openDocFromOrder(context, order, 'invoice'),
            icon: const Icon(Icons.receipt_long_rounded),
            label: const Text('Faire une facture'),
          ),
        ),
      ]),
    );
  }
}

/// Fiche complète d'une commande client (application), côté équipe :
/// contenu, fichiers, finances, suivi de production, affectation, notes, historique.
class OrderWorkPanel extends StatefulWidget {
  final ShopOrder order;
  final AppUser me;
  final Widget? priceAction; // bouton « Fixer le prix final » (devis)
  const OrderWorkPanel({super.key, required this.order, required this.me, this.priceAction});

  @override
  State<OrderWorkPanel> createState() => _OrderWorkPanelState();
}

class _OrderWorkPanelState extends State<OrderWorkPanel> {
  late final Stream<List<OrderEvent>> _history = DirectOrders.history(widget.order.id);
  late final Stream<List<Payment>> _pays = DirectOrders.paymentsOf(widget.order.shopId, widget.order.id);
  late final Stream<List<StaffMember>> _staff = Db.allStaff(shopId: widget.order.shopId);
  late final Stream<List<ChatMessage>> _chat = Db.messages(Db.orderConversationId(widget.order.id));
  final _note = TextEditingController();
  bool _busy = false;

  ShopOrder get o => widget.order;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, [String? done]) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await f();
      if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(String title, IconData icon, List<Widget> children, {Widget? action}) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, color: AppConfig.green, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
              if (action != null) action,
            ]),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );

  Widget _line(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(k, style: const TextStyle(color: Colors.black54))),
          Expanded(
              child: Text(v,
                  style: TextStyle(fontWeight: bold ? FontWeight.w900 : FontWeight.w600, fontSize: bold ? 16 : 14))),
        ]),
      );

  // ---------- Statut ----------
  Future<void> _status(Session s, String st) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Passer à « ${orderStatusLabels[st]} » ?'),
        content: Text(o.buyerId.isEmpty
            ? 'Commande ${o.displayNumber}.'
            : 'Le client sera prévenu dans la discussion et par notification.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Oui')),
        ],
      ),
    );
    if (ok == true) await _run(() => DirectOrders.setStatus(s, o, st), '${orderStatusLabels[st]} ✅');
  }

  // ---------- Affectation ----------
  Future<void> _assign(Session s, List<StaffMember> team) async {
    StaffMember? pick;
    final note = TextEditingController(text: o.assignNote);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Affecter à un agent'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final m in team.where((m) => m.active))
                    RadioListTile<String>(
                      value: m.uid,
                      groupValue: pick?.uid ?? o.assignedTo,
                      title: Text(m.name),
                      onChanged: (_) => set(() => pick = m),
                    ),
                ]),
              ),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Instructions internes (facultatif)'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Affecter')),
          ],
        ),
      ),
    );
    StaffMember? m = pick;
    if (m == null) {
      for (final x in team) {
        if (x.uid == o.assignedTo) m = x;
      }
    }
    final agent = m;
    if (ok != true || agent == null) return;
    await _run(() => DirectOrders.assign(s, o, agent, note: note.text.trim()), '${agent.name} est prévenu(e).');
  }

  // ---------- Paiement ----------
  Future<void> _pay(Session s, int rest) async {
    final c = TextEditingController(text: rest > 0 ? '$rest' : '');
    var method = 'especes';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Enregistrer un paiement'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Montant reçu', suffixText: 'FCFA'),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in directPayMethods.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: method == e.key,
                  onSelected: (_) => set(() => method = e.key),
                ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );
    final v = int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    if (ok != true || v <= 0) return;
    await _run(() => DirectOrders.pay(s, o, v, method), '${fcfa(v)} enregistré dans la caisse.');
  }

  // ---------- Fichiers ----------
  Future<void> _open(OrderFile f) =>
      _run(() => FileService.open(f.url, f.name));

  Future<void> _save(OrderFile f) => _run(() async {
        if (kIsWeb) {
          await FileService.open(f.url, f.name);
          return;
        }
        await FileService.localPath(f.url, f.name);
      }, kIsWeb ? null : 'Gardé sur ce téléphone : il s\'ouvrira même sans connexion.');

  Future<void> _addFile(Session s) => _run(() async {
        final up = await FileService.pickAndUpload(shopId: o.shopId, conversationId: Db.orderConversationId(o.id));
        if (up == null) return;
        await DirectOrders.addAttachment(s, o, up.url, up.name);
      }, 'Fichier ajouté à la commande.');

  Widget _fileTile(OrderFile f) {
    final image = FileService.kindOf(f.name) == 'image';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: const Color(0xFFF7FAF5),
      child: ListTile(
        onTap: () => image ? _preview(f) : _open(f),
        leading: image
            ? SizedBox(
                width: 52,
                height: 52,
                child: FutureBuilder<Uint8List>(
                  future: FileService.load(f.url),
                  builder: (_, b) => (b.data?.isNotEmpty ?? false)
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(b.data!, fit: BoxFit.cover),
                        )
                      : const Icon(Icons.image_outlined, size: 32),
                ),
              )
            : Icon(f.name.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_rounded : Icons.insert_drive_file_rounded,
                size: 36, color: const Color(0xFF1565C0)),
        title: Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(f.from, style: const TextStyle(fontSize: 12)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: 'Ouvrir / partager', onPressed: _busy ? null : () => _open(f), icon: const Icon(Icons.open_in_new)),
          IconButton(
              tooltip: 'Garder sur le téléphone',
              onPressed: _busy ? null : () => _save(f),
              icon: const Icon(Icons.download_rounded)),
        ]),
      ),
    );
  }

  void _preview(OrderFile f) {
    showDialog(
      context: context,
      builder: (c) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
          ),
          Flexible(
            child: FutureBuilder<Uint8List>(
              future: FileService.load(f.url),
              builder: (_, b) => !b.hasData
                  ? const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())
                  : InteractiveViewer(maxScale: 6, child: Image.memory(b.data!)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: FilledButton.icon(
              onPressed: () {
                Navigator.pop(c);
                _open(f);
              },
              icon: const Icon(Icons.share),
              label: const Text('Ouvrir pour partager ou imprimer'),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    final canMove = s.can('status') || s.can('directOrders');
    final canPay = s.can('payments') || s.can('status') || s.can('directOrders');
    final base = orderFiles(o);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // ---------- Contenu ----------
      _card('Contenu de la commande', Icons.shopping_bag_rounded, [
        for (final i in o.items)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF7FAF5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE0E8DC)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: i.imageUrl.isNotEmpty
                    ? ProductImage(i.imageUrl, size: 64)
                    : Container(
                        width: 64,
                        height: 64,
                        color: AppConfig.green.withOpacity(0.1),
                        child: const Icon(Icons.design_services_rounded, color: AppConfig.green)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                  Text(
                    i.onQuote
                        ? 'Quantité : ${i.qty} • sur devis'
                        : '${i.qty} × ${fcfa(i.price)}${i.unit.isEmpty ? '' : ' (${i.unit})'} = ${fcfa(i.lineTotal)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final e in i.options.entries)
                    Text('${itemOptionLabels[e.key] ?? e.key} : ${e.value}'),
                  if (i.note.isNotEmpty)
                    Text('📝 ${i.note}', style: const TextStyle(color: Colors.black87)),
                  if (i.fileName.isNotEmpty)
                    TextButton.icon(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                      onPressed: () => _open(OrderFile(i.fileUrl, i.fileName, i.name)),
                      icon: const Icon(Icons.attach_file, size: 18),
                      label: Text(i.fileName, overflow: TextOverflow.ellipsis),
                    ),
                ]),
              ),
            ]),
          ),
        if (o.deliveryInfo.isNotEmpty) _line('Instructions', o.deliveryInfo),
      ]),

      // ---------- Fichiers ----------
      StreamBuilder<List<ChatMessage>>(
        stream: _chat,
        builder: (context, cs) {
          final seen = {for (final f in base) f.url};
          final fromChat = <OrderFile>[
            for (final m in cs.data ?? const <ChatMessage>[])
              if (m.fileUrl.isNotEmpty && seen.add(m.fileUrl))
                OrderFile(m.fileUrl, m.fileName,
                    'Discussion • ${m.senderRole == 'client' ? 'client' : m.senderName}'),
          ];
          final all = [...base, ...fromChat];
          return _card(
            'Fichiers (${all.length})',
            Icons.folder_open_rounded,
            [
              if (all.isEmpty)
                const Text('Aucun fichier pour l\'instant.', style: TextStyle(color: Colors.black54)),
              for (final f in all) _fileTile(f),
              if (cs.hasError)
                const Text('Les fichiers de la discussion ne sont visibles que par l\'agent de la discussion.',
                    style: TextStyle(fontSize: 12, color: Colors.black54)),
            ],
            action: o.isClosed
                ? null
                : TextButton.icon(
                    onPressed: _busy ? null : () => _addFile(s),
                    icon: const Icon(Icons.add),
                    label: const Text('Ajouter'),
                  ),
          );
        },
      ),

      // ---------- Finances ----------
      StreamBuilder<List<Payment>>(
        stream: _pays,
        builder: (context, ps) {
          final list = ps.data ?? const <Payment>[];
          final paidList = list.fold<int>(0, (a, p) => a + p.amount);
          final paid = paidList > o.paid ? paidList : o.paid;
          final due = o.amountDue;
          final discount = due == null ? 0 : (o.subtotal + o.deliveryFee - due);
          final rest = due == null ? null : (due - paid).clamp(0, 1 << 30).toInt();
          return _card('Informations financières', Icons.payments_rounded, [
            _line('Sous-total', fcfa(o.subtotal)),
            if (o.deliveryFee > 0) _line('Livraison', fcfa(o.deliveryFee)),
            if (discount > 0) _line('Remise', '- ${fcfa(discount)}'),
            _line('Montant total', due == null ? 'Devis à faire' : fcfa(due), bold: true),
            _line('Total payé', fcfa(paid)),
            _line('Reste à payer', rest == null ? '—' : fcfa(rest), bold: true),
            if (o.paymentMethod.isNotEmpty)
              _line('Paiement prévu', paymentMethodLabels[o.paymentMethod] ?? o.paymentMethod),
            if (list.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text('Historique des paiements', style: TextStyle(fontWeight: FontWeight.w800)),
              for (final p in list)
                Text('• ${fcfa(p.amount)} — ${directPayMethods[p.method] ?? p.method} — ${p.userName} ${timeLabel(p.at)}',
                    style: const TextStyle(fontSize: 12.5)),
            ],
            if (widget.priceAction != null) ...[const SizedBox(height: 8), widget.priceAction!],
            if (canPay && !o.isClosed) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy ? null : () => _pay(s, rest ?? 0),
                icon: const Icon(Icons.add_card_rounded),
                label: const Text('ENREGISTRER UN PAIEMENT'),
              ),
            ],
          ]);
        },
      ),

      // ---------- Suivi de production ----------
      _card('Suivi de production', Icons.precision_manufacturing_rounded, [
        OrderTimeline(order: o),
        if (canMove && !o.isClosed) ...[
          const SizedBox(height: 10),
          if (o.nextStep.isNotEmpty)
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: _busy ? null : () => _status(s, o.nextStep),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text('Passer à : ${orderStatusLabels[o.nextStep]}'),
            ),
          const SizedBox(height: 8),
          const Text('Ou choisir un autre statut :', style: TextStyle(color: Colors.black54, fontSize: 12.5)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final st in [...appOrderSteps, 'annulee'])
              if (st != o.status && st != o.nextStep)
                ActionChip(
                  avatar: Icon(Icons.circle, size: 11, color: statusColor(st)),
                  label: Text(orderStatusLabels[st] ?? st),
                  onPressed: _busy ? null : () => _status(s, st),
                ),
          ]),
        ],
      ]),

      // ---------- Affectation ----------
      StreamBuilder<List<StaffMember>>(
        stream: _staff,
        builder: (context, ss) => _card(
          'Affectation',
          Icons.engineering_rounded,
          [
            _line('Agent responsable', o.assignedName.isEmpty ? 'Pas encore affectée' : o.assignedName),
            if (o.assignedAt != null) _line('Affectée le', timeLabel(o.assignedAt)),
            if (o.assignNote.isNotEmpty) _line('Instructions', o.assignNote),
          ],
          action: DirectOrders.canAssign(s, o.shopId) && !o.isClosed
              ? TextButton.icon(
                  onPressed: _busy || !ss.hasData ? null : () => _assign(s, ss.data!),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(o.assignedName.isEmpty ? 'Affecter' : 'Réaffecter'),
                )
              : null,
        ),
      ),

      OrderDocButtons(order: o),

      // ---------- Bon de travail ----------
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => openWorkOrder(context, o, files: base),
        icon: const Icon(Icons.assignment_rounded),
        label: const Text('GÉNÉRER LE BON DE TRAVAIL'),
      ),
      const SizedBox(height: 12),

      // ---------- Notes internes + historique ----------
      StreamBuilder<List<OrderEvent>>(
        stream: _history,
        builder: (context, hs) {
          final all = hs.data ?? const <OrderEvent>[];
          final notes = all.where((e) => e.action == 'note').toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _card('Notes internes (équipe seulement)', Icons.sticky_note_2_rounded, [
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('${timeLabel(n.at)} · ${n.byName} : ${n.newValue}'),
                ),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _note,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(hintText: 'Écrire une note pour l\'équipe…', isDense: true),
                  ),
                ),
                IconButton(
                  onPressed: () {
                    final t = _note.text.trim();
                    if (t.isEmpty) return;
                    _note.clear();
                    _run(() => DirectOrders.addNote(s, o, t));
                  },
                  icon: const Icon(Icons.send_rounded, color: AppConfig.green),
                ),
              ]),
            ]),
            _card('Historique', Icons.history_rounded, [
              if (all.where((e) => e.action != 'note').isEmpty)
                const Text('Les changements de statut, affectations et paiements apparaîtront ici.',
                    style: TextStyle(color: Colors.black54)),
              for (final e in all.where((e) => e.action != 'note'))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    '${timeLabel(e.at)} · ${e.byName} — ${eventLabels[e.action] ?? e.action}'
                    '${e.oldValue.isNotEmpty || e.newValue.isNotEmpty ? ' : ${e.oldValue.isEmpty ? '' : '${e.oldValue} → '}${e.newValue}' : ''}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
            ]),
          ]);
        },
      ),
    ]);
  }
}
