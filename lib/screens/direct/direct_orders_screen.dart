import 'package:flutter/material.dart';

import '../../config.dart';
import '../../models/direct_order.dart';
import '../../models/order.dart';
import '../../services/direct_order_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../admin/admin_orders_screen.dart';
import 'direct_order_form.dart';

/// Commandes refusées par le serveur : visibles, jamais perdues, à renvoyer.
class FailedDirectOrdersCard extends StatefulWidget {
  const FailedDirectOrdersCard({super.key});

  @override
  State<FailedDirectOrdersCard> createState() => _FailedDirectOrdersCardState();
}

class _FailedDirectOrdersCardState extends State<FailedDirectOrdersCard> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    DirectOrders.loadFailed();
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return ValueListenableBuilder<List<FailedDirectOrder>>(
      valueListenable: DirectOrders.failed,
      builder: (context, list, _) {
        if (list.isEmpty) return const SizedBox.shrink();
        final rules = list.any((x) => x.error.contains('permission'));
        return Card(
          color: const Color(0xFFFFEBEE),
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('⚠️ ${list.length} commande(s) directe(s) pas encore enregistrée(s) sur le serveur',
                  style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFC62828))),
              const SizedBox(height: 4),
              Text(rules
                  ? 'Firebase les a refusées : les règles Firebase ne sont pas à jour. '
                      'Collez les nouvelles règles dans Firebase, puis appuyez sur « Réessayer ».'
                  : 'Elles sont gardées sur ce téléphone. Appuyez sur « Réessayer ».'),
              const SizedBox(height: 6),
              for (final x in list)
                Row(children: [
                  Expanded(
                    child: Text('${x.number} · ${x.draft.customerName} · ${categoryLabel(x.draft.category)}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    tooltip: 'Supprimer de ce téléphone',
                    onPressed: _busy
                        ? null
                        : () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: const Text('Supprimer ?'),
                                content: Text('La commande ${x.number} sera effacée de ce téléphone.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non')),
                                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Oui')),
                                ],
                              ),
                            );
                            if (ok == true) await DirectOrders.dropFailed(x);
                          },
                    icon: const Icon(Icons.delete_outline),
                  ),
                ]),
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        for (final x in List.of(list)) {
                          await DirectOrders.retryFailed(s, x);
                        }
                        await Future.delayed(const Duration(seconds: 4));
                        if (mounted) setState(() => _busy = false);
                      },
                icon: const Icon(Icons.refresh),
                label: Text(_busy ? 'Envoi…' : 'Réessayer'),
              ),
            ]),
          ),
        );
      },
    );
  }
}

bool _sameDay(DateTime? a, DateTime b) =>
    a != null && a.year == b.year && a.month == b.month && a.day == b.day;

const _filters = {
  'toutes': 'Toutes',
  'jour': 'Du jour',
  'rdv_jour': 'Rendez-vous du jour',
  'attente_maquette': 'En attente de maquette',
  'attente_validation': 'En attente de validation',
  'modif': 'Modifications demandées',
  'production': 'En production',
  'retard': 'En retard',
  'prete': 'Prêtes',
  'livree': 'Livrées',
};

bool _match(ShopOrder o, String f) {
  final now = DateTime.now();
  switch (f) {
    case 'jour':
      return _sameDay(o.createdAt ?? now, now);
    case 'rdv_jour':
      return _sameDay(o.appointmentAt, now);
    case 'attente_maquette':
      return o.requiresProof && ['recue', 'rdv', 'confirmee', 'affectee', 'conception'].contains(o.status);
    case 'attente_validation':
      return o.status == 'maquette_envoyee' || o.status == 'attente_validation';
    case 'modif':
      return o.status == 'modif';
    case 'production':
      return o.status == 'production' || o.status == 'controle';
    case 'retard':
      return o.late;
    case 'prete':
      return o.status == 'prete';
    case 'livree':
      return o.status == 'livree';
    default:
      return o.status != 'annulee';
  }
}

/// Rubrique « COMMANDES DIRECTES » : indicateurs, filtres, recherche.
class DirectOrdersScreen extends StatefulWidget {
  final String shopId;
  const DirectOrdersScreen({super.key, required this.shopId});

  @override
  State<DirectOrdersScreen> createState() => _DirectOrdersScreenState();
}

class _DirectOrdersScreenState extends State<DirectOrdersScreen> {
  late final Stream<List<ShopOrder>> _orders = DirectOrders.ofShop(widget.shopId);
  String _filter = 'toutes';
  String _q = '';

  Widget _kpi(String v, String label, Color c, String filter) => InkWell(
        onTap: () => setState(() => _filter = filter),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 108,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: c.withOpacity(_filter == filter ? 0.22 : 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(children: [
            Text(v, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: c)),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Commandes directes')),
      floatingActionButton: DirectOrders.canCreate(s, widget.shopId)
          ? FloatingActionButton.extended(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => DirectOrderFormScreen(shopId: widget.shopId))),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle'),
            )
          : null,
      body: StreamBuilder<List<ShopOrder>>(
        stream: _orders,
        builder: (context, snap) {
          if (snap.hasError) {
            return ListView(padding: const EdgeInsets.all(16), children: [
              const FailedDirectOrdersCard(),
              Text('La liste ne peut pas s\'afficher : ${friendlyError(snap.error)}'),
            ]);
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final now = DateTime.now();
          int n(String f) => all.where((o) => _match(o, f)).length;
          final upcoming = all.where((o) =>
              !o.isClosed && o.appointmentAt != null && o.appointmentAt!.isAfter(now)).length;
          final q = _q.toLowerCase();
          final list = all.where((o) {
            if (!_match(o, _filter)) return false;
            if (q.isEmpty) return true;
            final date = o.createdAt == null ? '' : '${o.createdAt!.day}/${o.createdAt!.month}/${o.createdAt!.year}';
            return '${o.displayNumber} ${o.buyerName} ${o.phone} ${o.assignedName} $date ${o.description}'
                .toLowerCase()
                .contains(q);
          }).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 90), children: [
            const FailedDirectOrdersCard(),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _kpi('${n('jour')}', 'reçues aujourd\'hui', AppConfig.green, 'jour'),
                const SizedBox(width: 8),
                _kpi('$upcoming', 'rendez-vous à venir', Colors.indigo, 'rdv_jour'),
                const SizedBox(width: 8),
                _kpi('${n('attente_maquette') + n('attente_validation') + n('modif')}', 'maquettes en attente',
                    const Color(0xFFF9A825), 'attente_validation'),
                const SizedBox(width: 8),
                _kpi('${n('retard')}', 'en retard', const Color(0xFFC62828), 'retard'),
                const SizedBox(width: 8),
                _kpi('${n('prete')}', 'prêtes', const Color(0xFF00897B), 'prete'),
                const SizedBox(width: 8),
                _kpi('${n('livree')}', 'livrées', Colors.blueGrey, 'livree'),
              ]),
            ),
            const SizedBox(height: 10),
            TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'N°, client, téléphone, agent, date (j/m/aaaa)…'),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final e in _filters.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${e.value} (${n(e.key)})'),
                      selected: _filter == e.key,
                      onSelected: (_) => setState(() => _filter = e.key),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            if (list.isEmpty)
              const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('Aucune commande.'))),
            for (final o in list)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AdminOrderDetailScreen(orderId: o.id, me: s.me))),
                  title: Text('${o.displayNumber} · ${o.buyerName}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text([
                    categoryLabel(o.category),
                    if (o.description.isNotEmpty) o.description,
                    if (o.assignedName.isNotEmpty) '👷 ${o.assignedName}',
                    if (o.due != null) '🚚 ${o.due!.day}/${o.due!.month} ${o.dueTime}',
                  ].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(orderStatusLabels[o.status] ?? o.status,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: o.late ? const Color(0xFFC62828) : Colors.black54)),
                      if (o.late) const Text('EN RETARD', style: TextStyle(fontSize: 11, color: Color(0xFFC62828))),
                    ],
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// Calendrier des rendez-vous et des livraisons.
class DirectCalendarScreen extends StatefulWidget {
  final String shopId;
  const DirectCalendarScreen({super.key, required this.shopId});

  @override
  State<DirectCalendarScreen> createState() => _DirectCalendarScreenState();
}

class _DirectCalendarScreenState extends State<DirectCalendarScreen> {
  late final Stream<List<ShopOrder>> _orders = DirectOrders.ofShop(widget.shopId);
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _day = DateTime.now();

  static const _days = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
  static const _months = [
    'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
    'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'
  ];

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Calendrier')),
      body: StreamBuilder<List<ShopOrder>>(
        stream: _orders,
        builder: (context, snap) {
          final all = (snap.data ?? const <ShopOrder>[]).where((o) => o.status != 'annulee').toList();
          List<ShopOrder> rdv(DateTime d) => all.where((o) => _sameDay(o.appointmentAt, d)).toList();
          List<ShopOrder> liv(DateTime d) => all.where((o) => _sameDay(o.due, d) && !o.isClosed).toList();
          final first = DateTime(_month.year, _month.month, 1);
          final daysIn = DateTime(_month.year, _month.month + 1, 0).day;
          final offset = first.weekday - 1;
          final cells = offset + daysIn;
          final dayRdv = rdv(_day);
          final dayLiv = liv(_day);
          return ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              IconButton(
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text('${_months[_month.month - 1]} ${_month.year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              ),
              IconButton(
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ]),
            Row(children: [
              for (final d in _days)
                Expanded(child: Center(child: Text(d, style: const TextStyle(fontWeight: FontWeight.w700)))),
            ]),
            const SizedBox(height: 4),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 0.9,
              children: [
                for (var i = 0; i < ((cells + 6) ~/ 7) * 7; i++)
                  if (i < offset || i >= cells)
                    const SizedBox.shrink()
                  else
                    Builder(builder: (_) {
                      final d = DateTime(_month.year, _month.month, i - offset + 1);
                      final r = rdv(d).length;
                      final l = liv(d).length;
                      final late = liv(d).any((o) => o.late);
                      final sel = _sameDay(_day, d);
                      final today = _sameDay(DateTime.now(), d);
                      return InkWell(
                        onTap: () => setState(() => _day = d),
                        child: Container(
                          margin: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: sel ? AppConfig.green.withOpacity(0.15) : null,
                            borderRadius: BorderRadius.circular(8),
                            border: today ? Border.all(color: AppConfig.green) : null,
                          ),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text('${d.day}', style: TextStyle(fontWeight: sel ? FontWeight.w900 : FontWeight.w500)),
                            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              if (r > 0) const Icon(Icons.circle, size: 7, color: Colors.indigo),
                              if (l > 0)
                                Icon(Icons.circle, size: 7, color: late ? const Color(0xFFC62828) : const Color(0xFFF9A825)),
                            ]),
                          ]),
                        ),
                      );
                    }),
              ],
            ),
            const SizedBox(height: 6),
            const Row(children: [
              Icon(Icons.circle, size: 9, color: Colors.indigo),
              Text(' rendez-vous   '),
              Icon(Icons.circle, size: 9, color: Color(0xFFF9A825)),
              Text(' livraison   '),
              Icon(Icons.circle, size: 9, color: Color(0xFFC62828)),
              Text(' en retard'),
            ]),
            const Divider(height: 24),
            Text('${_day.day} ${_months[_day.month - 1]} ${_day.year}',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            if (dayRdv.isEmpty && dayLiv.isEmpty)
              const Padding(padding: EdgeInsets.all(12), child: Text('Rien de prévu ce jour-là.')),
            for (final o in dayRdv)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.event_available_rounded, color: Colors.indigo),
                  title: Text('RDV ${o.appointmentAt!.hour.toString().padLeft(2, '0')}:${o.appointmentAt!.minute.toString().padLeft(2, '0')} · ${o.buyerName}'),
                  subtitle: Text('${o.displayNumber} · ${categoryLabel(o.category)}'
                      '${o.appointmentNote.isEmpty ? '' : ' · ${o.appointmentNote}'}'),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AdminOrderDetailScreen(orderId: o.id, me: s.me))),
                ),
              ),
            for (final o in dayLiv)
              Card(
                child: ListTile(
                  leading: Icon(Icons.local_shipping_rounded,
                      color: o.late ? const Color(0xFFC62828) : const Color(0xFFF9A825)),
                  title: Text('Livraison ${o.dueTime} · ${o.buyerName}'),
                  subtitle: Text('${o.displayNumber} · ${orderStatusLabels[o.status] ?? o.status}'
                      '${o.late ? ' · EN RETARD' : ''}'),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AdminOrderDetailScreen(orderId: o.id, me: s.me))),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
