import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config.dart';
import '../../models/commerce.dart';
import '../../models/order.dart';
import '../../services/commerce_service.dart';
import '../../services/db.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../admin/admin_orders_screen.dart';
import 'direct_order_form.dart';
import 'direct_orders_screen.dart';

/// TABLEAU DU JOUR : tout ce qu'il faut savoir ce matin, en une page.
/// Rendez-vous du jour, commandes en retard, à livrer aujourd'hui, travaux en
/// cours, argent reçu aujourd'hui et restes à payer (boutique ET application).
class DayBoardScreen extends StatefulWidget {
  final String shopId;
  const DayBoardScreen({super.key, required this.shopId});

  @override
  State<DayBoardScreen> createState() => _DayBoardScreenState();
}

class _DayBoardScreenState extends State<DayBoardScreen> {
  late final String _today = dayKey(DateTime.now());
  late final Stream<List<ShopOrder>> _orders = Db.allOrders(shopId: widget.shopId);
  late final Stream<List<Payment>> _payments =
      Commerce.paymentsWhere(widget.shopId, 'day', _today);
  late final Stream<List<Sale>> _sales = Commerce.salesOfDay(widget.shopId, _today);

  bool _sameDay(DateTime? d, DateTime n) =>
      d != null && d.year == n.year && d.month == n.month && d.day == n.day;

  String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  void _open(Session s, ShopOrder o) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => AdminOrderDetailScreen(orderId: o.id, me: s.me)));

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Tableau du jour')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet(
          context: context,
          showDragHandle: true,
          builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Icon(Icons.add_task_rounded, color: AppConfig.green),
                title: const Text('Nouvelle commande'),
                subtitle: const Text('Client venu en boutique, appel, WhatsApp'),
                onTap: () {
                  Navigator.pop(c);
                  Navigator.push(context,
                      MaterialPageRoute(builder: (_) => DirectOrderFormScreen(shopId: widget.shopId)));
                },
              ),
              ListTile(
                leading: const Icon(Icons.event_available_rounded, color: AppConfig.green),
                title: const Text('Nouveau rendez-vous'),
                subtitle: const Text('Essayage, devis, prise de mesures, formation'),
                onTap: () {
                  Navigator.pop(c);
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => DirectOrderFormScreen(shopId: widget.shopId, rdvOnly: true)));
                },
              ),
              const SizedBox(height: 8),
            ]),
          ),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Ajouter'),
      ),
      body: StreamBuilder<List<ShopOrder>>(
        stream: _orders,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
                child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Impossible d\'afficher le tableau : ${friendlyError(snap.error)}'),
            ));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final open = snap.data!.where((o) => !o.isClosed).toList();
          final rdv = open.where((o) => _sameDay(o.appointmentAt, now)).toList()
            ..sort((a, b) => a.appointmentAt!.compareTo(b.appointmentAt!));
          final late = open.where((o) => o.late).toList();
          final dueToday = open.where((o) => !o.late && _sameDay(o.due, now)).toList();
          final ready = open.where((o) => o.status == 'prete').toList();
          final work = open
              .where((o) => o.status != 'prete' && o.status != 'rdv' && !o.late && !_sameDay(o.due, now))
              .toList()
            ..sort((a, b) => (a.dueAt ?? DateTime(2100)).compareTo(b.dueAt ?? DateTime(2100)));
          final owing = open.where((o) => (o.remaining ?? 0) > 0).toList()
            ..sort((a, b) => (b.remaining ?? 0).compareTo(a.remaining ?? 0));
          final totalOwed = owing.fold<int>(0, (t, o) => t + (o.remaining ?? 0));

          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
            _money(totalOwed, owing.length),
            const SizedBox(height: 12),
            Row(children: [
              _count('RDV', rdv.length, Icons.event_available_rounded, const Color(0xFF3949AB)),
              const SizedBox(width: 8),
              _count('En retard', late.length, Icons.warning_amber_rounded, const Color(0xFFC62828)),
              const SizedBox(width: 8),
              _count('Prêtes', ready.length, Icons.check_circle_rounded, AppConfig.green),
            ]),
            _block('Rendez-vous d\'aujourd\'hui', Icons.event_available_rounded, const Color(0xFF3949AB),
                rdv, (o) => '${_hm(o.appointmentAt!)} · ${o.buyerName}',
                (o) => o.description.isEmpty ? o.displayNumber : '${o.description} · ${o.phone}', s,
                empty: 'Aucun rendez-vous aujourd\'hui.',
                wa: (o) => 'Bonjour ${o.buyerName}, ${AppConfig.shopName} vous rappelle votre rendez-vous '
                    'aujourd\'hui à ${_hm(o.appointmentAt!)}. À tout à l\'heure !'),
            _block('En retard', Icons.warning_amber_rounded, const Color(0xFFC62828), late,
                (o) => '${o.displayNumber} · ${o.buyerName}',
                (o) => 'Prévue le ${o.dueDate} · ${orderStatusLabels[o.status] ?? o.status}', s),
            _block('À livrer aujourd\'hui', Icons.local_shipping_rounded, const Color(0xFFEF6C00), dueToday,
                (o) => '${o.dueTime.isEmpty ? '' : '${o.dueTime} · '}${o.displayNumber} · ${o.buyerName}',
                (o) => orderStatusLabels[o.status] ?? o.status, s),
            _block('Prêtes : prévenir le client', Icons.notifications_active_rounded, AppConfig.green, ready,
                (o) => '${o.displayNumber} · ${o.buyerName}',
                (o) => (o.remaining ?? 0) > 0 ? 'Reste à payer : ${fcfa(o.remaining!)}' : 'Payée', s,
                wa: (o) => 'Bonjour ${o.buyerName}, votre commande ${o.displayNumber} est prête chez '
                    '${AppConfig.shopName}. '
                    '${(o.remaining ?? 0) > 0 ? 'Reste à payer : ${fcfa(o.remaining!)}. ' : ''}'
                    'Merci de votre confiance !'),
            _block('Travaux en cours', Icons.construction_rounded, const Color(0xFF455A64), work,
                (o) => '${o.displayNumber} · ${o.buyerName}',
                (o) => '${orderStatusLabels[o.status] ?? o.status}'
                    '${o.dueDate.isEmpty ? '' : ' · pour le ${o.dueDate}'}'
                    '${o.assignedName.isEmpty ? '' : ' · ${o.assignedName}'}', s),
            _block('Restes à payer', Icons.account_balance_wallet_rounded, const Color(0xFF6A1B9A),
                owing.take(15).toList(), (o) => '${o.displayNumber} · ${o.buyerName}',
                (o) => 'Reste ${fcfa(o.remaining!)} sur ${fcfa(o.amountDue ?? 0)}', s),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => DirectCalendarScreen(shopId: widget.shopId))),
              icon: const Icon(Icons.calendar_month_rounded),
              label: const Text('Voir le calendrier'),
            ),
          ]);
        },
      ),
    );
  }

  Widget _money(int owed, int nOwed) {
    return Card(
      color: const Color(0xFF111111),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: StreamBuilder<List<Payment>>(
          stream: _payments,
          builder: (context, ps) => StreamBuilder<List<Sale>>(
            stream: _sales,
            builder: (context, ss) {
              final known = ps.hasData || ss.hasData;
              final pays = (ps.data ?? const <Payment>[]).fold<int>(0, (t, p) => t + p.amount);
              final sales = (ss.data ?? const <Sale>[])
                  .where((v) => !v.cancelled)
                  .fold<int>(0, (t, v) => t + v.paid);
              return Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Reçu aujourd\'hui', style: TextStyle(color: Color(0xFFBFC6C0))),
                    const SizedBox(height: 4),
                    Text(known ? fcfa(pays + sales) : '—',
                        style: const TextStyle(
                            color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                    if (known)
                      Text('Ventes ${fcfa(sales)} · avances et soldes ${fcfa(pays)}',
                          style: const TextStyle(color: Color(0xFFBFC6C0), fontSize: 12)),
                  ]),
                ),
                Container(width: 1, height: 52, color: const Color(0xFF3A3F3B)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Reste à encaisser', style: TextStyle(color: Color(0xFFBFC6C0))),
                    const SizedBox(height: 4),
                    Text(fcfa(owed),
                        style: const TextStyle(
                            color: Color(0xFF7BE05F), fontSize: 22, fontWeight: FontWeight.w900)),
                    Text('$nOwed commande(s)',
                        style: const TextStyle(color: Color(0xFFBFC6C0), fontSize: 12)),
                  ]),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  Widget _count(String label, int n, IconData icon, Color color) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            child: Row(children: [
              Icon(icon, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$n', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                  Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _block(String title, IconData icon, Color color, List<ShopOrder> list,
      String Function(ShopOrder) line1, String Function(ShopOrder) line2, Session s,
      {String? empty, String Function(ShopOrder)? wa}) {
    if (list.isEmpty && empty == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
              child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          if (list.isNotEmpty)
            Text('${list.length}', style: TextStyle(fontWeight: FontWeight.w900, color: color)),
        ]),
        const SizedBox(height: 6),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: Text(empty!, style: const TextStyle(color: Colors.black54)),
          ),
        for (final o in list)
          Card(
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              title: Text(line1(o), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(line2(o)),
              trailing: wa == null || o.phone.isEmpty
                  ? const Icon(Icons.chevron_right)
                  : IconButton(
                      tooltip: 'Prévenir sur WhatsApp',
                      icon: const Icon(Icons.chat_rounded, color: Color(0xFF1E8B09)),
                      onPressed: () => launchUrl(whatsappUri(o.phone, wa(o)),
                          mode: LaunchMode.externalApplication),
                    ),
              onTap: () => _open(s, o),
            ),
          ),
      ]),
    );
  }
}
