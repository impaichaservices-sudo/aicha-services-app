import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/app_user.dart';
import '../../models/order.dart';
import '../../services/db.dart';
import '../../services/call_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../../widgets/common.dart';
import '../../widgets/order_card.dart';
import '../../widgets/price_check.dart';
import '../../services/notify_service.dart';
import '../chat_screen.dart';
import '../../widgets/order_tracking.dart';
import '../direct/direct_order_panel.dart';
import '../orders/order_work_panel.dart';

const _adminFilters = {
  'a_traiter': 'À traiter',
  'miennes': 'Mes commandes',
  'nouvelles': 'Nouvelles',
  'retard': 'En retard',
  'aujourdhui': 'À livrer aujourd\'hui',
  'directes': 'Directes (boutique, tél., WhatsApp)',
  'application': 'Depuis l\'application',
  'confirmees': 'Confirmées',
  'en_cours': 'En cours',
  'pretes': 'Prêtes',
  'devis': 'Devis à faire',
  'terminees': 'Livrées / retirées',
  'annulees': 'Annulées',
  'toutes': 'Toutes',
};

bool _match(ShopOrder o, String f, [String me = '']) {
  switch (f) {
    case 'a_traiter':
      return !o.isClosed;
    case 'miennes':
      return o.assignedTo == me && me.isNotEmpty;
    case 'nouvelles':
      return o.status == 'nouvelle' || o.status == 'recue' || o.status == 'rdv';
    case 'confirmees':
      return o.status == 'confirmee';
    case 'retard':
      return o.late;
    case 'aujourdhui':
      return o.dueToday && !o.isClosed;
    case 'directes':
      return o.isDirect && o.status != 'annulee';
    case 'application':
      return !o.isDirect && o.status != 'annulee';
    case 'en_cours':
      return const ['attente', 'attente_production', 'en_cours', 'termine', 'production', 'controle',
        'conception', 'maquette_envoyee', 'attente_validation', 'modif', 'maquette_validee', 'affectee']
          .contains(o.status);
    case 'annulees':
      return o.status == 'annulee';
    case 'pretes':
      return o.status == 'prete';
    case 'devis':
      return o.quoteNeeded && o.quotedTotal == null && !o.isClosed;
    case 'terminees':
      return o.status == 'livree';
  }
  return true;
}

/// Gestion → Commandes.
class AdminOrdersScreen extends StatefulWidget {
  final AppUser me;
  final String initialFilter;
  final String? shopId; // null = toutes les boutiques (Super Admin)
  const AdminOrdersScreen(
      {super.key, required this.me, this.initialFilter = 'a_traiter', this.shopId});

  @override
  State<AdminOrdersScreen> createState() => _AdminOrdersScreenState();
}

class _AdminOrdersScreenState extends State<AdminOrdersScreen> {
  late final Stream<List<ShopOrder>> _orders = Db.allOrders(shopId: widget.shopId);
  late String _filter = widget.initialFilter;
  String _query = '';
  String _shop = ''; // filtre boutique (Super Admin)

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Commandes clients')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Rechercher (numéro, client, téléphone)',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
        ),
        if (widget.shopId == null && sessionOf(context).shops.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: const Text('Toutes les boutiques'),
                    selected: _shop.isEmpty,
                    onSelected: (_) => setState(() => _shop = ''),
                  ),
                ),
                for (final sh in sessionOf(context).shops)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(sh.name),
                      selected: _shop == sh.id,
                      onSelected: (_) => setState(() => _shop = sh.id),
                    ),
                  ),
              ],
            ),
          ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            children: [
              for (final f in _adminFilters.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f.value),
                    selected: _filter == f.key,
                    onSelected: (_) => setState(() => _filter = f.key),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<ShopOrder>>(
            stream: _orders,
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(child: Text(friendlyError(snap.error), textAlign: TextAlign.center));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final list = snap.data!.where((o) {
                if (_shop.isNotEmpty && o.shopId != _shop) return false;
                if (!_match(o, _filter, widget.me.uid)) return false;
                if (_query.isEmpty) return true;
                return o.displayNumber.toLowerCase().contains(_query) ||
                    o.buyerName.toLowerCase().contains(_query) ||
                    o.phone.contains(_query);
              }).toList();
              if (list.isEmpty) {
                return const EmptyState(
                    icon: Icons.inbox_outlined, title: 'Aucune commande ici');
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (_, i) => OrderCard(
                  order: list[i],
                  adminView: true,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        AdminOrderDetailScreen(orderId: list[i].id, me: widget.me),
                  )),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Détail d'une commande côté équipe : statut, devis, client, discussion.
class AdminOrderDetailScreen extends StatelessWidget {
  final String orderId;
  final AppUser me;
  const AdminOrderDetailScreen({super.key, required this.orderId, required this.me});

  Future<void> _setQuote(BuildContext context, ShopOrder o) async {
    final amount = TextEditingController(
        text: (o.quotedTotal ?? (o.total > 0 ? o.total : '')).toString());
    final note = TextEditingController(text: o.adminNote);
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Prix final'),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: amount,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                  labelText: 'Montant total (livraison comprise)',
                  suffixText: 'FCFA'),
              validator: (v) {
                final n = int.tryParse(v ?? '');
                if (n == null || n <= 0) return 'Montant invalide';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: 'Message au client (facultatif)'),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () {
                if (key.currentState!.validate()) Navigator.pop(ctx, true);
              },
              child: const Text('Envoyer')),
        ],
      ),
    );
    if (ok != true) return;
    final value = int.parse(amount.text);
    if (!context.mounted) return;
    final team = sessionOf(context, listen: false).teamName(o.shopId);
    await Db.setQuote(o.id, value, note.text.trim(),
        agentId: me.uid, agentName: me.name);
    NotifyService.toUser(
      uid: o.buyerId,
      kind: 'orders',
      title: team,
      body: 'Votre devis #${o.displayNumber} est prêt : ${fcfa(value)}',
      data: {'type': 'order', 'orderId': o.id},
    );
    await Db.sendMessage(
      conversationId: Db.orderConversationId(o.id),
      createIfMissing: Db.orderConversationData(o),
      senderId: me.uid,
      senderRole: 'shop',
      senderName: team,
      type: 'system',
      notify: false,
      text: 'Commande ${o.displayNumber} : prix final ${fcfa(value)}'
          '${note.text.trim().isEmpty ? '' : ' — ${note.text.trim()}'}',
    );
  }

  void _chat(BuildContext context, ShopOrder o) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(
        conversationId: Db.orderConversationId(o.id),
        createIfMissing: Db.orderConversationData(o),
        title: '${o.buyerName} • #${o.displayNumber}',
        subtitle: o.itemsSummary,
        asShop: true,
        me: me,
        clientPhone: o.phone,
        shopId: o.shopId,
        orderId: o.id,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ShopOrder?>(
      stream: Db.orderStream(orderId),
      builder: (context, snap) {
        final o = snap.data;
        final session = sessionOf(context);
        return Scaffold(
          appBar: AppBar(
              title: Text(o == null ? 'Commande' : '#${o.displayNumber}')),
          body: o == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                child: Text(o.buyerName,
                                    style: const TextStyle(
                                        fontSize: 18, fontWeight: FontWeight.w800)),
                              ),
                              Pill(orderStatusLabels[o.status] ?? o.status,
                                  color: statusColor(o.status)),
                            ]),
                            if (session.shops.isNotEmpty)
                              Text('🏪 ${session.shopById(o.shopId).name}'),
                            Text('📞 ${o.phone}'),
                            Text(o.isDelivery
                                ? '📍 Livraison : ${o.address}, ${o.city}'
                                : '🏪 Retrait en boutique'),
                            if (o.deliveryInfo.isNotEmpty) Text('ℹ️ Instructions : ${o.deliveryInfo}'),
                            Text('🗓 ${shortDate(o.createdAt)}',
                                style: const TextStyle(color: Colors.black54)),
                            const SizedBox(height: 12),
                            StatusProgress(status: o.status),
                            const SizedBox(height: 12),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              if (o.buyerId.isNotEmpty)
                              FilledButton.icon(
                                onPressed: () => _chat(context, o),
                                icon: const Icon(Icons.chat_bubble_rounded),
                                label: Text('Discussion #${o.displayNumber}'),
                              ),
                              if (o.buyerId.isNotEmpty)
                              FilledButton.tonalIcon(
                                onPressed: () => CallService.openCall(
                                  context,
                                  conversationId: Db.orderConversationId(o.id),
                                  createIfMissing: Db.orderConversationData(o),
                                  asShop: true,
                                  shopId: o.shopId,
                                  otherName: o.buyerName,
                                  me: me,
                                ),
                                icon: const Icon(Icons.wifi_calling_3),
                                label: const Text('Appeler par Internet'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    launchUrl(Uri.parse('tel:${o.phone}')),
                                icon: const Icon(Icons.call),
                                label: const Text('Appeler (numéro)'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => launchUrl(whatsappUri(o.phone),
                                    mode: LaunchMode.externalApplication),
                                icon: const Icon(Icons.chat),
                                label: const Text('WhatsApp'),
                              ),
                            ]),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (o.isDirect) ...[
                      DirectOrderPanel(order: o, me: me),
                      const SizedBox(height: 12),
                    ],
                    if (!o.isDirect)
                      OrderWorkPanel(
                        order: o,
                        me: me,
                        priceAction: !o.isClosed &&
                                session.can('quotes') &&
                                (o.quoteNeeded || o.quotedTotal != null)
                            ? FilledButton.tonalIcon(
                                onPressed: () => _setQuote(context, o),
                                icon: const Icon(Icons.request_quote),
                                label: Text(o.quotedTotal == null
                                    ? 'Fixer le prix final'
                                    : 'Modifier le prix final'),
                              )
                            : null,
                      ),
                    if (!o.isDirect) ...[
                      const Text('Maquette (BAT) et vérification du prix',
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                      const SizedBox(height: 6),
                      StaffTrackingCard(
                          order: o, me: me, senderName: session.teamName(o.shopId)),
                      const SizedBox(height: 12),
                      PriceCheck(order: o),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
        );
      },
    );
  }
}
