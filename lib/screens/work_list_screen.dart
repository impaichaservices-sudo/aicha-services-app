import 'package:flutter/material.dart';

import '../config.dart';
import '../models/app_user.dart';
import '../models/order.dart';
import '../services/db.dart';
import '../services/direct_order_service.dart';
import '../services/session.dart';
import '../utils.dart';
import 'admin/admin_orders_screen.dart';

/// Ordre de priorité : à modifier, en retard, pour aujourd'hui, nouvelles, puis le reste.
int _rank(ShopOrder o) {
  if ((o.proof?.toChange ?? false) || o.status == 'modif') return 0;
  if (o.late) return 1;
  if (o.dueToday) return 2;
  if (o.status == 'nouvelle' || o.status == 'recue' || o.status == 'rdv') return 3;
  if (o.proof?.approved ?? false) return 4;
  return 5;
}

List<ShopOrder> sortWork(List<ShopOrder> all) {
  final l = all.where((o) => !o.isClosed).toList();
  l.sort((a, b) {
    final r = _rank(a).compareTo(_rank(b));
    if (r != 0) return r;
    final da = a.due ?? DateTime(2100);
    final db = b.due ?? DateTime(2100);
    final d = da.compareTo(db);
    if (d != 0) return d;
    return (a.createdAt ?? DateTime(2100)).compareTo(b.createdAt ?? DateTime(2100));
  });
  return l;
}

/// « Mes travaux » : une seule liste des commandes à faire, la plus urgente en haut,
/// et un gros bouton pour passer à l'étape suivante.
class WorkListScreen extends StatefulWidget {
  final String? shopId;
  final AppUser me;
  const WorkListScreen({super.key, required this.shopId, required this.me});

  @override
  State<WorkListScreen> createState() => _WorkListScreenState();
}

class _WorkListScreenState extends State<WorkListScreen> {
  late final Stream<List<ShopOrder>> _orders = Db.allOrders(shopId: widget.shopId);
  final _busy = <String>{};
  bool _mine = true; // agent : seulement ses commandes + celles sans agent

  Future<void> _advance(Session s, ShopOrder o) async {
    final next = o.nextStep;
    if (next.isEmpty) return;
    if (next == 'livree' || (next == 'en_cours' && (o.proof?.waiting ?? false))) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(next == 'livree' ? 'Commande livrée ?' : 'Maquette pas encore validée'),
          content: Text(next == 'livree'
              ? 'Le client a bien reçu ou retiré la commande ${o.displayNumber} ?'
              : 'Le client n\'a pas encore validé la maquette. Lancer quand même ?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Oui')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy.add(o.id));
    try {
      if (o.isDirect) {
        await DirectOrders.setStatus(s, o, next);
      } else {
        await Db.setOrderStatus(o, next,
            senderId: widget.me.uid, senderName: s.teamName(o.shopId), agentName: widget.me.name);
      }
      messenger.showSnackBar(SnackBar(
          content: Text('${o.displayNumber} : ${orderStatusLabels[next]}'
              '${o.buyerId.isEmpty ? '' : ' — client prévenu dans l\'application.'}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy.remove(o.id));
    }
  }

  Widget _chip(String text, Color color, IconData icon) => Container(
        margin: const EdgeInsets.only(right: 6, top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w700)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    final canMove = s.can('status') || s.can('directOrders');
    final isAgent = !s.isSuper && !(s.staff?.isManager ?? false);
    return Scaffold(
      appBar: AppBar(title: const Text('Mes travaux')),
      body: StreamBuilder<List<ShopOrder>>(
        stream: _orders,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(friendlyError(snap.error)));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = sortWork(snap.data!.where((o) =>
                  !isAgent || !_mine || o.assignedTo.isEmpty || o.assignedTo == widget.me.uid)
              .toList());
          final toggle = isAgent
              ? SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Seulement mes travaux et ceux sans agent'),
                  value: _mine,
                  onChanged: (v) => setState(() => _mine = v),
                )
              : const SizedBox.shrink();
          if (list.isEmpty) {
            return ListView(padding: const EdgeInsets.all(12), children: [
              toggle,
              const Padding(
                padding: EdgeInsets.all(30),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.task_alt_rounded, size: 64, color: AppConfig.green),
                  SizedBox(height: 10),
                  Text('Tout est à jour 👏', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  Text('Aucune commande en attente.'),
                ]),
              ),
            ]);
          }
          final late = list.where((o) => o.late).length;
          final today = list.where((o) => o.dueToday).length;
          return ListView(padding: const EdgeInsets.all(12), children: [
            toggle,
            Row(children: [
              Expanded(child: _Count('${list.length}', 'à faire', AppConfig.green)),
              const SizedBox(width: 8),
              Expanded(child: _Count('$today', 'pour aujourd\'hui', const Color(0xFFF9A825))),
              const SizedBox(width: 8),
              Expanded(child: _Count('$late', 'en retard', const Color(0xFFC62828))),
            ]),
            const SizedBox(height: 10),
            for (final o in list)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: _rank(o) <= 1 ? const Color(0xFFC62828) : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AdminOrderDetailScreen(orderId: o.id, me: widget.me))),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Text('#${o.displayNumber}',
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(o.buyerName,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        Text(orderStatusLabels[o.status] ?? o.status,
                            style: const TextStyle(color: Colors.black54, fontSize: 12.5)),
                      ]),
                      const SizedBox(height: 2),
                      Text(o.itemsSummary, maxLines: 2, overflow: TextOverflow.ellipsis),
                      Wrap(children: [
                        if (o.late)
                          _chip('En retard', const Color(0xFFC62828), Icons.warning_amber_rounded),
                        if (o.dueToday)
                          _chip('Pour aujourd\'hui', const Color(0xFFF9A825), Icons.today_rounded),
                        if (o.due != null && !o.late && !o.dueToday)
                          _chip('Prévue le ${o.due!.day}/${o.due!.month}', Colors.blueGrey, Icons.event_rounded),
                        if (o.proof?.toChange ?? false)
                          _chip('Maquette à modifier', const Color(0xFFC62828), Icons.edit_rounded),
                        if (o.proof?.waiting ?? false)
                          _chip('Maquette envoyée', Colors.blueGrey, Icons.hourglass_top_rounded),
                        if (o.proof?.approved ?? false)
                          _chip('Maquette validée', AppConfig.green, Icons.check_circle_rounded),
                        if (o.isDelivery) _chip('Livraison', Colors.indigo, Icons.local_shipping_rounded),
                        if (o.status == 'modif')
                          _chip('Modification demandée', const Color(0xFFC62828), Icons.edit_rounded),
                        if (o.assignedName.isNotEmpty)
                          _chip(o.assignedName, Colors.teal, Icons.person_rounded),
                        if (o.isDirect && o.due != null && o.dueTime.isNotEmpty)
                          _chip('à ${o.dueTime}', Colors.blueGrey, Icons.schedule_rounded),
                      ]),
                      if (canMove && o.nextStep.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                          onPressed: _busy.contains(o.id) ? null : () => _advance(s, o),
                          icon: const Icon(Icons.arrow_forward_rounded),
                          label: Text('Passer à : ${orderStatusLabels[o.nextStep]}'),
                        ),
                      ],
                    ]),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class _Count extends StatelessWidget {
  final String value;
  final String label;
  final Color color;
  const _Count(this.value, this.label, this.color);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(children: [
          Text(value, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: color)),
          Text(label, style: const TextStyle(fontSize: 12)),
        ]),
      );
}
