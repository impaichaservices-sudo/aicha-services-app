import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config.dart';
import '../../models/app_user.dart';
import '../../models/commerce.dart';
import '../../models/direct_order.dart';
import '../../models/order.dart';
import '../../models/staff.dart';
import '../../services/db.dart';
import '../../services/direct_order_service.dart';
import '../../services/file_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../../widgets/order_tracking.dart';
import '../commerce/commerce_widgets.dart';
import '../orders/order_work_panel.dart';

String _dmy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Détail d'une commande directe (dans l'écran de la commande, côté équipe).
class DirectOrderPanel extends StatefulWidget {
  final ShopOrder order;
  final AppUser me;
  const DirectOrderPanel({super.key, required this.order, required this.me});

  @override
  State<DirectOrderPanel> createState() => _DirectOrderPanelState();
}

class _DirectOrderPanelState extends State<DirectOrderPanel> {
  late final Stream<List<OrderEvent>> _history = DirectOrders.history(widget.order.id);
  late final Stream<List<Payment>> _pays =
      DirectOrders.paymentsOf(widget.order.shopId, widget.order.id);
  late final Stream<List<StaffMember>> _staff = Db.allStaff(shopId: widget.order.shopId);
  bool _busy = false;

  ShopOrder get o => widget.order;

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

  void _whatsapp(Session s, [String? status]) {
    final text = DirectOrders.whatsappText(o, s.shopById(o.shopId).name, status);
    launchUrl(whatsappUri(o.phone, text), mode: LaunchMode.externalApplication);
    // On ne sait pas si l'agent a vraiment envoyé : on le dit honnêtement.
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('WhatsApp ouvert : appuyez sur « Envoyer » dans WhatsApp.')));
  }

  Future<void> _advance(Session s, String next) async {
    if (next == 'livree' || next == 'production') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Passer à « ${orderStatusLabels[next]} » ?'),
          content: Text(next == 'livree'
              ? 'Le client a bien reçu sa commande ${o.displayNumber} ?'
              : 'La production va commencer pour ${o.displayNumber}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Oui')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _run(() => DirectOrders.setStatus(s, o, next), '${orderStatusLabels[next]} ✅');
    if (!mounted) return;
    if (directStatusMessages[next] != null && o.buyerId.isEmpty) {
      final send = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Prévenir le client ?'),
          content: Text('Ouvrir WhatsApp avec le message :\n« ${directStatusMessages[next]} »'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Plus tard')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('WhatsApp')),
          ],
        ),
      );
      if (send == true && mounted) _whatsapp(s, next);
    }
  }

  Future<void> _assign(Session s, List<StaffMember> team) async {
    final m = await showModalBottomSheet<StaffMember>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Agent chargé de l\'exécution',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
          for (final m in team.where((m) => m.active))
            ListTile(
              leading: const Icon(Icons.person_rounded),
              title: Text(m.name),
              trailing: m.uid == o.assignedTo ? const Icon(Icons.check, color: AppConfig.green) : null,
              onTap: () => Navigator.pop(c, m),
            ),
        ]),
      ),
    );
    if (m == null) return;
    await _run(() => DirectOrders.assign(s, o, m), '${m.name} est prévenu(e).');
  }

  Future<void> _schedule(Session s) async {
    final d = await showDatePicker(
      context: context,
      initialDate: o.due ?? DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: 'Date de livraison',
    );
    if (d == null || !mounted) return;
    final p = o.dueTime.split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: p.length == 2
          ? TimeOfDay(hour: int.tryParse(p[0]) ?? 17, minute: int.tryParse(p[1]) ?? 0)
          : const TimeOfDay(hour: 17, minute: 0),
    );
    final hm = t == null ? o.dueTime : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    await _run(() => DirectOrders.setSchedule(s, o, due: d, dueTime: hm), 'Livraison replanifiée.');
  }

  Future<void> _rdv(Session s) async {
    final d = await showDatePicker(
      context: context,
      initialDate: o.appointmentAt ?? DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: 'Rendez-vous',
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 10, minute: 0));
    final at = DateTime(d.year, d.month, d.day, t?.hour ?? 10, t?.minute ?? 0);
    await _run(() => DirectOrders.setSchedule(s, o, appointment: at), 'Rendez-vous enregistré.');
  }

  Future<void> _pay(Session s, int rest) async {
    final c = TextEditingController(text: '$rest');
    var method = 'especes';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Encaisser'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: c,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Montant', suffixText: 'FCFA'),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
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
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Encaisser')),
          ],
        ),
      ),
    );
    final v = int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    if (ok != true || v <= 0) return;
    await _run(() => DirectOrders.pay(s, o, v, method), '${fcfa(v)} encaissé.');
  }

  Future<void> _addFile(Session s) => _run(() async {
        final up = await FileService.pickAndUpload(
            shopId: o.shopId, conversationId: Db.orderConversationId(o.id));
        if (up == null) return;
        await DirectOrders.addAttachment(s, o, up.url, up.name);
      }, 'Fichier ajouté.');

  Widget _card(String title, List<Widget> children, {Widget? action}) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                  child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
              if (action != null) action,
            ]),
            const SizedBox(height: 6),
            ...children,
          ]),
        ),
      );

  Widget _line(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(k, style: const TextStyle(color: Colors.black54))),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    final canMove = s.can('status') || DirectOrders.canCreate(s, o.shopId);
    final next = o.nextStep;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OrderTimeline(order: o),
      const SizedBox(height: 12),
      if (!o.isClosed && canMove && next.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: _busy ? null : () => _advance(s, next),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text('Passer à : ${orderStatusLabels[next]}'),
            ),
            if (o.requiresProof && (o.status == 'maquette_envoyee' || o.status == 'attente_validation'))
              TextButton.icon(
                onPressed: _busy ? null : () => _run(() => DirectOrders.setStatus(s, o, 'modif')),
                icon: const Icon(Icons.edit_rounded, color: Color(0xFFC62828)),
                label: const Text('Le client demande une modification'),
              ),
            TextButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final ok = await confirm(context, 'Annuler la commande ?',
                          'La commande ${o.displayNumber} sera annulée.');
                      if (ok) await _run(() => DirectOrders.setStatus(s, o, 'annulee'));
                    },
              icon: const Icon(Icons.cancel_outlined, color: Colors.black45),
              label: const Text('Annuler la commande', style: TextStyle(color: Colors.black54)),
            ),
          ]),
        ),
      _card('Commande', [
        _line('Origine', directSources[o.source] ?? o.source),
        _line('Prestation', categoryLabel(o.category)),
        _line('Description', o.description),
        _line('Quantité', '${o.itemCount}'),
        for (final e in o.specs.entries) _line(specLabels[e.key] ?? e.key, e.value),
        if (o.notes.isNotEmpty) _line('Instructions', o.notes),
        if (o.company.isNotEmpty) _line('Entreprise', o.company),
        _line('Maquette', o.requiresProof ? 'Validation du client obligatoire' : 'Non nécessaire'),
        _line('Enregistrée par', o.createdByName),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final a in o.attachments)
            ActionChip(
              avatar: const Icon(Icons.insert_drive_file_outlined, size: 18),
              label: Text(a['name'] ?? 'fichier'),
              onPressed: () => FileService.open(a['url'] ?? '', a['name'] ?? 'fichier'),
            ),
          if (!o.isClosed)
            ActionChip(
              avatar: const Icon(Icons.attach_file_rounded, size: 18),
              label: const Text('Ajouter un fichier'),
              onPressed: _busy ? null : () => _addFile(s),
            ),
        ]),
      ]),
      _card('Planification', [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.local_shipping_rounded,
              color: o.late ? const Color(0xFFC62828) : AppConfig.green),
          title: Text(o.due == null
              ? 'Livraison non planifiée'
              : 'Livraison : ${_dmy(o.due!)}${o.dueTime.isEmpty ? '' : ' à ${o.dueTime}'}'
                  '${o.late ? ' — EN RETARD' : ''}'),
          trailing: TextButton(onPressed: _busy || o.isClosed ? null : () => _schedule(s), child: const Text('Changer')),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_available_rounded),
          title: Text(o.appointmentAt == null
              ? 'Pas de rendez-vous'
              : 'Rendez-vous : ${_dmy(o.appointmentAt!)} à ${_hm(o.appointmentAt!)}'),
          subtitle: o.appointmentNote.isEmpty ? null : Text(o.appointmentNote),
          trailing: TextButton(onPressed: _busy || o.isClosed ? null : () => _rdv(s), child: const Text('Planifier')),
        ),
      ]),
      StreamBuilder<List<StaffMember>>(
        stream: _staff,
        builder: (context, ss) => _card(
          'Agent chargé',
          [
            Text(o.assignedName.isEmpty ? 'Pas encore affectée' : '👷 ${o.assignedName}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
          action: DirectOrders.canAssign(s, o.shopId) && !o.isClosed
              ? TextButton.icon(
                  onPressed: _busy || !ss.hasData ? null : () => _assign(s, ss.data!),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(o.assignedName.isEmpty ? 'Affecter' : 'Changer'),
                )
              : null,
        ),
      ),
      StreamBuilder<List<Payment>>(
        stream: _pays,
        builder: (context, ps) {
          final list = ps.data ?? const <Payment>[];
          final paid = list.fold<int>(0, (a, p) => a + p.amount);
          final total = o.total;
          final rest = (total - paid).clamp(0, 1 << 30).toInt();
          return _card('Paiement', [
            _line('Prix total', fcfa(total)),
            _line('Déjà payé', fcfa(paid)),
            _line('Reste à payer', fcfa(rest)),
            _line('Statut', paid <= 0 ? 'Non payé' : (paid >= total ? 'Payé ✅' : 'Avance versée')),
            for (final p in list)
              Text('• ${fcfa(p.amount)} — ${directPayMethods[p.method] ?? p.method} — ${p.userName} ${timeLabel(p.at)}',
                  style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
          ],
              action: rest > 0 && (s.can('payments') || DirectOrders.canCreate(s, o.shopId))
                  ? TextButton.icon(
                      onPressed: _busy ? null : () => _pay(s, rest),
                      icon: const Icon(Icons.add_card_rounded),
                      label: const Text('Encaisser'),
                    )
                  : null);
        },
      ),
      OrderDocButtons(order: o),
      OutlinedButton.icon(
        onPressed: () => openWorkOrder(context, o, files: orderFiles(o)),
        icon: const Icon(Icons.assignment_rounded),
        label: const Text('Générer le bon de travail'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => _whatsapp(s),
        icon: const Icon(Icons.chat_rounded),
        label: const Text('Prévenir le client sur WhatsApp'),
      ),
      const SizedBox(height: 12),
      StreamBuilder<List<OrderEvent>>(
        stream: _history,
        builder: (context, hs) => _card('Historique', [
          if ((hs.data ?? const []).isEmpty) const Text('—'),
          for (final e in hs.data ?? const <OrderEvent>[])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                '${timeLabel(e.at)} · ${e.byName} — ${eventLabels[e.action] ?? e.action}'
                '${e.oldValue.isNotEmpty || e.newValue.isNotEmpty ? ' : ${e.oldValue.isEmpty ? '' : '${e.oldValue} → '}${e.newValue}' : ''}',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
        ]),
      ),
    ]);
  }
}
