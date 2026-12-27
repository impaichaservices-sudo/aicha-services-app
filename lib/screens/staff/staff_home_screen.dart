import 'package:flutter/material.dart';

import '../../models/chat.dart';
import '../../models/commerce.dart';
import '../../models/order.dart';
import '../../services/commerce_service.dart';
import '../../services/db.dart';
import '../../services/direct_order_service.dart';
import '../../services/finance_service.dart';
import '../../services/offline_queue.dart';
import '../../services/print_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../../widgets/share_app.dart';
import '../admin/admin_catalog_screen.dart';
import '../admin/admin_clients_screen.dart';
import '../admin/admin_notifications_screen.dart';
import '../admin/admin_orders_screen.dart';
import '../admin/admin_promotions_screen.dart';
import '../admin/admin_reset_screen.dart';
import '../admin/admin_screen.dart';
import '../admin/admin_settings_screen.dart';
import '../admin/admin_shops_screen.dart';
import '../admin/admin_team_screen.dart';
import '../commerce/commerce_widgets.dart';
import '../commerce/customers_screen.dart';
import '../commerce/dashboard_screen.dart';
import '../commerce/docs_screen.dart';
import '../commerce/finance_screens.dart';
import '../commerce/inventory_screen.dart';
import '../commerce/pos_screen.dart';
import '../commerce/print_calc_screen.dart';
import '../commerce/products_screen.dart';
import '../commerce/reports_screen.dart';
import '../commerce/reset_screen.dart';
import '../commerce/sales_screen.dart';
import '../commerce/templates_screen.dart';
import '../direct/direct_order_form.dart';
import '../direct/direct_orders_screen.dart';
import '../direct/day_board_screen.dart';
import '../inbox_screen.dart';
import '../reviews_screen.dart';
import '../work_list_screen.dart';
import 'search_screen.dart';

const _green = Color(0xFF1E8B09);
const _light = Color(0xFF36BE19);

/// Une fonction de l'application (tuile).
class _Fn {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final int badge;
  const _Fn(this.icon, this.label, this.color, this.onTap, {this.badge = 0});
}

/// Accueil de l'équipe (agents, responsables, Super Admin) :
/// « Aujourd'hui », recherche unique, bouton « Nouveau » et fonctions rangées en 5 sections.
class StaffHomeScreen extends StatefulWidget {
  final void Function(int tab) onGoTo; // 1 = Discussions, 2 = Commandes, 3 = Équipe
  const StaffHomeScreen({super.key, required this.onGoTo});

  @override
  State<StaffHomeScreen> createState() => _StaffHomeScreenState();
}

class _StaffHomeScreenState extends State<StaffHomeScreen> {
  String _shopId = '';
  String _key = '';
  Stream<CashSession?>? _session;
  Stream<List<ShopOrder>>? _orders;
  Stream<List<Conversation>>? _convs;
  Stream<List<Product>>? _products;
  Stream<List<Sale>>? _todayShop;
  Stream<List<Sale>>? _mySales;
  String _mySalesId = '';
  bool _busy = false;

  Stream<List<Sale>> _salesOf(CashSession c) {
    if (c.id != _mySalesId || _mySales == null) {
      _mySalesId = c.id;
      _mySales = Commerce.salesOfSession(c, mine: true);
    }
    return _mySales!;
  }

  bool _isBoss(Session s) => s.isSuper || (s.staff?.isManager ?? false);
  bool _seesShop(Session s) => _isBoss(s) || s.can('reports');
  String? _scope(Session s) => s.isSuper ? null : _shopId;

  void _setup(Session s) {
    // Un membre de l'équipe travaille toujours dans SA boutique. Au démarrage,
    // sa fiche peut arriver après le premier affichage : on corrige alors la
    // boutique retenue par défaut, sinon caisse et calcul restent vides.
    final mine = s.managedShopId;
    if (mine != null && mine.isNotEmpty && mine != _shopId) {
      _shopId = mine;
    } else if (_shopId.isEmpty) {
      _shopId = s.shops.isNotEmpty ? s.shops.first.id : 'main';
    }
    final today = dayKey(DateTime.now());
    final key = '$_shopId|${s.uid}|$today';
    if (key == _key) return;
    _key = key;
    PrintService.warm(_shopId);
    _session = Commerce.sessionStream(Commerce.sessionId(_shopId, s.uid, today));
    _orders = Db.allOrders(shopId: _scope(s));
    _convs = Db.allConversations(shopId: _scope(s), agentUid: s.agentUid);
    _products = Commerce.productsOf(_shopId);
    _todayShop = _seesShop(s) ? Commerce.salesOfDay(_shopId, today) : null;
    if (s.agentUid == null) Db.backfillAssignment(_scope(s));
  }

  void _push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  void _orders_(Session s, String filter) =>
      _push(AdminOrdersScreen(me: s.me, shopId: _scope(s), initialFilter: filter));

  // ---------- Caisse / vente ----------
  Future<void> _sell(Session s, CashSession? c) async {
    if (c != null && c.closed) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Votre journée est déjà clôturée. Revenez demain pour vendre.')));
      return;
    }
    if (c != null) {
      _push(PosScreen(shopId: _shopId, session: c));
      return;
    }
    final f = await askAmount(context,
        title: 'Ouvrir la caisse du jour',
        label: 'Argent dans la caisse au départ',
        hint: '0 si la caisse est vide',
        initial: 0);
    if (f == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await Commerce.openSession(s, _shopId, f);
      final id = Commerce.sessionId(_shopId, s.uid, dayKey(DateTime.now()));
      final opened =
          await Commerce.sessionStream(id).firstWhere((x) => x != null).timeout(const Duration(seconds: 8));
      if (mounted && opened != null) _push(PosScreen(shopId: _shopId, session: opened));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Caisse ouverte. Touchez encore « Vendre ».')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- Bouton « Nouveau » ----------
  Future<void> _newSheet(Session s, CashSession? c) async {
    final actions = <_Fn>[
      if (s.can('sales')) _Fn(Icons.add_shopping_cart_rounded, 'Vente', _green, () => _sell(s, c)),
      if (DirectOrders.canCreate(s, _shopId))
        _Fn(Icons.add_task_rounded, 'Commande', const Color(0xFF1565C0),
            () => _push(DirectOrderFormScreen(shopId: _shopId))),
      if (s.can('docs'))
        _Fn(Icons.request_quote_rounded, 'Devis', const Color(0xFFEF6C00),
            () => _push(DocFormScreen(shopId: _shopId, kind: 'quote'))),
      if (s.can('docs'))
        _Fn(Icons.receipt_long_rounded, 'Facture', const Color(0xFF0D47A1),
            () => _push(DocFormScreen(shopId: _shopId, kind: 'invoice'))),
      _Fn(Icons.straighten_rounded, 'Calcul impression', const Color(0xFF00897B),
          () => _push(PrintCalcScreen(shopId: _shopId))),
      if (s.can('sales') || s.can('docs') || s.can('payments'))
        _Fn(Icons.person_add_alt_1_rounded, 'Client', const Color(0xFF00838F),
            () => _push(CustomerFormScreen(shopId: _shopId))),
      if (Finance.canExpenses(s, _shopId))
        _Fn(Icons.payments_rounded, 'Dépense', const Color(0xFFE65100), () => _push(ExpensesScreen(shopId: _shopId))),
    ];
    final pick = await showModalBottomSheet<_Fn>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Que voulez-vous faire ?', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 8,
              childAspectRatio: 0.82,
              children: [for (final a in actions) _tile(a, onTap: () => Navigator.pop(c, a))],
            ),
          ]),
        ),
      ),
    );
    pick?.onTap();
  }

  // ---------- Widgets ----------
  Widget _tile(_Fn f, {VoidCallback? onTap}) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap ?? f.onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Badge(
            isLabelVisible: f.badge > 0,
            label: Text(f.badge > 99 ? '99+' : '${f.badge}'),
            backgroundColor: const Color(0xFFD32F2F),
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: f.color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(f.icon, color: f.color, size: 28),
            ),
          ),
          const SizedBox(height: 6),
          Text(f.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.15)),
        ]),
      );

  Widget _section(String title, List<_Fn> fns) {
    if (fns.isEmpty) return const SizedBox.shrink();
    final w = MediaQuery.of(context).size.width;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(title.toUpperCase(),
              style: const TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w900, letterSpacing: 1.1, color: Colors.black54)),
        ),
        GridView.count(
          crossAxisCount: (w / 95).floor().clamp(4, 8),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 6,
          childAspectRatio: 0.78,
          children: [for (final f in fns) _tile(f)],
        ),
      ]),
    );
  }

  Widget _kpi(String value, String label, IconData icon, Color color, VoidCallback onTap, {bool alert = false}) =>
      InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 128,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: alert ? color.withOpacity(0.10) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: alert ? color.withOpacity(0.5) : const Color(0xFFE3E8E1)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 8),
            Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: alert ? color : Colors.black87)),
            Text(label, maxLines: 2, style: const TextStyle(fontSize: 12, color: Colors.black54, height: 1.2)),
          ]),
        ),
      );

  Widget _hero(Session s) {
    final shop = s.shopById(_shopId);
    final now = DateTime.now();
    const days = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
    const months = [
      'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
      'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'
    ];
    final role = s.isSuper ? 'Super Admin' : ((s.staff?.isManager ?? false) ? 'Responsable' : 'Agent');
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [_green, _light], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(greetUser(s.me.name),
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
        Text('${days[now.weekday - 1]} ${now.day} ${months[now.month - 1]} · $role',
            style: const TextStyle(color: Colors.white70)),
        if (s.isSuper && s.shops.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final x in s.shops)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(x.name),
                      selected: x.id == _shopId,
                      selectedColor: Colors.white,
                      backgroundColor: Colors.white24,
                      labelStyle: TextStyle(
                          color: x.id == _shopId ? _green : Colors.white, fontWeight: FontWeight.w700),
                      onSelected: (_) => setState(() {
                        _shopId = x.id;
                        _key = '';
                      }),
                    ),
                  ),
              ]),
            ),
          )
        else
          Text('🏪 ${shop.name}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        if (_todayShop != null)
          StreamBuilder<List<Sale>>(
            stream: _todayShop,
            builder: (context, ts) {
              final sum = DaySummary.of(ts.data ?? const <Sale>[]);
              return InkWell(
                onTap: () => _push(DashboardScreen(shopId: _shopId)),
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Ventes de la boutique aujourd\'hui',
                            style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                        Text(fcfa(sum.total),
                            style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)),
                        Text('${sum.count} vente(s) · encaissé ${fcfa(sum.collected)}'
                            '${sum.credit > 0 ? ' · crédit ${fcfa(sum.credit)}' : ''}',
                            style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                      ]),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.white),
                  ]),
                ),
              );
            },
          ),
        const SizedBox(height: 12),
        InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: () => _push(StaffSearchScreen(shopId: _shopId, ordersScope: _scope(s))),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(30)),
            child: const Row(children: [
              Icon(Icons.search, color: Colors.black45),
              SizedBox(width: 8),
              Expanded(
                child: Text('Rechercher un client, une commande, une facture…',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.black45)),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _cash(Session s, CashSession? c) {
    final closed = c != null && c.closed;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Row(children: [
        Expanded(
          flex: 3,
          child: SizedBox(
            height: 58,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: closed ? Colors.grey : _green,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: _busy || closed ? null : () => _sell(s, c),
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 26),
              label: Text(closed ? 'Journée clôturée' : 'VENDRE',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c == null ? 'Caisse fermée' : (closed ? 'Clôturée' : 'Caisse ouverte'),
                style: TextStyle(fontWeight: FontWeight.w800, color: c == null || closed ? Colors.black54 : _green)),
            if (c != null)
              StreamBuilder<List<Sale>>(
                stream: _salesOf(c),
                builder: (context, ss) {
                  final sum = DaySummary.of(ss.data ?? const <Sale>[]);
                  return Text('${sum.count} vente(s) · ${fcfa(sum.total)}',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15));
                },
              ),
            if (c != null)
              Wrap(spacing: 4, children: [
                InkWell(
                  onTap: () => _push(SalesScreen(session: c, mine: true)),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: Text('Mes ventes', style: TextStyle(color: Color(0xFF1565C0), fontWeight: FontWeight.w700)),
                  ),
                ),
                const Text('·'),
                InkWell(
                  onTap: () => _push(ClosureScreen(session: c, mine: true)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(closed ? 'Ma clôture' : 'Clôturer',
                        style: const TextStyle(color: Color(0xFFB71C1C), fontWeight: FontWeight.w700)),
                  ),
                ),
              ])
            else
              const Text('Elle s\'ouvre à la 1re vente', style: TextStyle(fontSize: 12, color: Colors.black45)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    _setup(s);
    final boss = _isBoss(s);
    final seesShop = _seesShop(s);
    final canSell = s.can('sales');
    return StreamBuilder<CashSession?>(
      stream: _session,
      builder: (context, cs) {
        final cash = cs.data;
        return Scaffold(
          backgroundColor: const Color(0xFFF1F4F1),
          appBar: AppBar(
            title: const Text('AÏCHA SERVICES'),
            automaticallyImplyLeading: false,
            actions: [
              IconButton(
                tooltip: 'Rechercher',
                onPressed: () => _push(StaffSearchScreen(shopId: _shopId, ordersScope: _scope(s))),
                icon: const Icon(Icons.search),
              ),
              InboxBell(uid: s.uid, staff: true, shopId: _scope(s), seenAt: s.user?.staffSeenAt),
              IconButton(
                tooltip: 'Toutes les fonctions',
                onPressed: () => _push(const AdminScreen()),
                icon: const Icon(Icons.apps_rounded),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'staff_new',
            backgroundColor: _green,
            foregroundColor: Colors.white,
            onPressed: () => _newSheet(s, cash),
            icon: const Icon(Icons.add, size: 28),
            label: const Text('Nouveau', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
          body: StreamBuilder<List<ShopOrder>>(
            stream: _orders,
            builder: (context, os) => StreamBuilder<List<Conversation>>(
              stream: _convs,
              builder: (context, cvs) => StreamBuilder<List<Product>>(
                stream: _products,
                builder: (context, ps) {
                  final orders = os.data ?? const <ShopOrder>[];
                  final open = orders.where((o) => !o.isClosed).toList();
                  final now = DateTime.now();
                  final nouvelles =
                      open.where((o) => o.status == 'nouvelle' || o.status == 'recue' || o.status == 'rdv').length;
                  final late = open.where((o) => o.late).length;
                  final today = open.where((o) => o.dueToday).length;
                  final ready = open.where((o) => o.status == 'prete').length;
                  final devis = open.where((o) => o.quoteNeeded && o.quotedTotal == null).length;
                  final rdv = open
                      .where((o) =>
                          o.appointmentAt != null &&
                          o.appointmentAt!.year == now.year &&
                          o.appointmentAt!.month == now.month &&
                          o.appointmentAt!.day == now.day)
                      .length;
                  final mine = open.where((o) => o.assignedTo == s.uid).length;
                  final unread = (cvs.data ?? const <Conversation>[]).fold<int>(0, (a, c) => a + c.unreadForShop);
                  final low = (ps.data ?? const <Product>[]).where((p) => p.lowStock).length;
                  final work = sortWork(orders);
                  final urgent = work.where((o) => o.late || o.dueToday || (o.proof?.toChange ?? false)).length;

                  final kpis = <Widget>[
                    _kpi('$nouvelles', 'Nouvelles\ncommandes', Icons.fiber_new_rounded, const Color(0xFF1565C0),
                        () => _orders_(s, 'nouvelles'), alert: nouvelles > 0),
                    _kpi('$late', 'En retard', Icons.warning_amber_rounded, const Color(0xFFC62828),
                        () => _orders_(s, 'retard'), alert: late > 0),
                    _kpi('$today', 'À livrer\naujourd\'hui', Icons.local_shipping_rounded, const Color(0xFFEF6C00),
                        () => _orders_(s, 'aujourdhui'), alert: today > 0),
                    _kpi('$ready', 'Prêtes\nà remettre', Icons.inventory_2_rounded, const Color(0xFF00897B),
                        () => _orders_(s, 'pretes')),
                    _kpi('$unread', 'Messages\nnon lus', Icons.forum_rounded, const Color(0xFF6A1B9A),
                        () => widget.onGoTo(1), alert: unread > 0),
                    _kpi('$rdv', 'Rendez-vous\naujourd\'hui', Icons.event_available_rounded, const Color(0xFF3949AB),
                        () => _push(DirectCalendarScreen(shopId: _shopId))),
                    if (devis > 0)
                      _kpi('$devis', 'Prix à\nfixer', Icons.request_quote_rounded, const Color(0xFFEF6C00),
                          () => _orders_(s, 'devis'), alert: true),
                    if (low > 0)
                      _kpi('$low', 'Stock\nfaible', Icons.trending_down_rounded, const Color(0xFFC62828),
                          () => _push(ProductsScreen(shopId: _shopId, lowOnly: true)), alert: true),
                  ];

                  return ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 100), children: [
                    _hero(s),
                    if (canSell) _cash(s, cash),
                    const SizedBox(height: 18),
                    const Padding(
                      padding: EdgeInsets.only(left: 4, bottom: 8),
                      child: Text('Aujourd\'hui', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                    ),
                    SizedBox(
                      height: 128,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: kpis.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (_, i) => kpis[i],
                      ),
                    ),
                    const SizedBox(height: 14),
                    ValueListenableBuilder<bool>(
                      valueListenable: SyncStatus.denied,
                      builder: (context, denied, _) => !denied
                          ? const SizedBox.shrink()
                          : Card(
                              color: const Color(0xFFFFEBEE),
                              margin: const EdgeInsets.only(bottom: 12),
                              child: ListTile(
                                leading: const Icon(Icons.gpp_bad_rounded, color: Color(0xFFC62828), size: 32),
                                title: const Text('Firebase refuse d\'afficher certaines données',
                                    style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFC62828))),
                                subtitle: const Text(
                                    'Vos données ne sont pas perdues. Les règles Firebase ne sont pas à jour : '
                                    'recollez-les en entier depuis la page « Codes à copier », puis publiez.'),
                                trailing: IconButton(
                                  onPressed: () => SyncStatus.denied.value = false,
                                  icon: const Icon(Icons.close),
                                ),
                              ),
                            ),
                    ),
                    const FailedDirectOrdersCard(),
                    if (!boss) MyGoalCard(shopId: _shopId),
                    const SizedBox(height: 4),
                    _section('Commandes', [
                      if (DirectOrders.canCreate(s, _shopId) || s.can('status'))
                        _Fn(Icons.today_rounded, 'Tableau du jour', const Color(0xFF111111),
                            () => _push(DayBoardScreen(shopId: _shopId))),
                      if (DirectOrders.canCreate(s, _shopId))
                        _Fn(Icons.event_available_rounded, 'Nouveau RDV', const Color(0xFF3949AB),
                            () => _push(DirectOrderFormScreen(shopId: _shopId, rdvOnly: true))),
                      _Fn(Icons.receipt_long_rounded, 'Commandes', const Color(0xFF1565C0),
                          () => _orders_(s, 'a_traiter'), badge: nouvelles),
                      _Fn(Icons.task_alt_rounded, 'Mes travaux', const Color(0xFFE65100),
                          () => _push(WorkListScreen(shopId: _scope(s), me: s.me)),
                          badge: urgent > 0 ? urgent : mine),
                      _Fn(Icons.calendar_month_rounded, 'Calendrier', const Color(0xFF3949AB),
                          () => _push(DirectCalendarScreen(shopId: _shopId))),
                      _Fn(Icons.forum_rounded, 'Messages', const Color(0xFF6A1B9A), () => widget.onGoTo(1),
                          badge: unread),
                      if (DirectOrders.canCreate(s, _shopId) || s.can('status'))
                        _Fn(Icons.storefront_rounded, 'Suivi boutique', _green,
                            () => _push(DirectOrdersScreen(shopId: _shopId))),
                      _Fn(Icons.groups_rounded, 'Équipe', _light, () => widget.onGoTo(3)),
                    ]),
                    _section('Ventes et documents', [
                      if (s.can('docs'))
                        _Fn(Icons.description_rounded, 'Devis et factures', const Color(0xFF0D47A1),
                            () => _push(DocsHubScreen(shopId: _shopId))),
                      _Fn(Icons.straighten_rounded, 'Calcul impression', const Color(0xFF00897B),
                          () => _push(PrintCalcScreen(shopId: _shopId))),
                      if (canSell)
                        _Fn(Icons.event_note_rounded, 'Mes journées', const Color(0xFF5D4037),
                            () => _push(ClosuresScreen(shopId: _shopId, all: false))),
                      if (canSell || s.can('payments') || boss)
                        _Fn(Icons.notifications_active_rounded, 'Relance crédits', const Color(0xFFC62828),
                            () => _push(CreditsScreen(shopId: _shopId))),
                    ]),
                    _section('Clients', [
                      if (canSell || s.can('docs') || s.can('payments') || seesShop)
                        _Fn(Icons.people_alt_rounded, 'Clients et crédits', const Color(0xFF00838F),
                            () => _push(CustomersScreen(shopId: _shopId))),
                      if (s.can('clients'))
                        _Fn(Icons.phone_android_rounded, 'Inscrits à l\'appli', const Color(0xFF1565C0),
                            () => _push(AdminClientsScreen(me: s.me, shopId: _scope(s)))),
                      if (seesShop)
                        _Fn(Icons.reviews_rounded, 'Avis clients', const Color(0xFFF9A825),
                            () => _push(ReviewsReportScreen(shopId: s.isSuper ? '' : _shopId))),
                      _Fn(Icons.install_mobile_rounded, 'Envoyer l\'appli', const Color(0xFF2E7D32),
                          () => sendAppByWhatsApp(context)),
                    ]),
                    if (canSell || s.can('stock') || s.can('products'))
                      _section('Stock', [
                        _Fn(Icons.inventory_2_rounded, 'Produits et stock', const Color(0xFFEF6C00),
                            () => _push(ProductsScreen(shopId: _shopId)), badge: low),
                        if (s.can('stock'))
                          _Fn(Icons.fact_check_rounded, 'Inventaire', const Color(0xFF37474F),
                              () => _push(InventoryScreen(shopId: _shopId))),
                      ]),
                    _section('Gestion', [
                      if (seesShop)
                        _Fn(Icons.dashboard_rounded, 'Tableau de bord', const Color(0xFF1B5E20),
                            () => _push(DashboardScreen(shopId: _shopId))),
                      if (seesShop)
                        _Fn(Icons.insights_rounded, 'Rapports', const Color(0xFF2E7D32),
                            () => _push(ReportsScreen(shopId: _shopId))),
                      if (Finance.canExpenses(s, _shopId) || s.can('reports'))
                        _Fn(Icons.payments_rounded, 'Dépenses', const Color(0xFFE65100),
                            () => _push(ExpensesScreen(shopId: _shopId))),
                      if (seesShop)
                        _Fn(Icons.flag_rounded, 'Objectifs', const Color(0xFF6A1B9A),
                            () => _push(GoalsScreen(shopId: _shopId))),
                      if (seesShop)
                        _Fn(Icons.history_rounded, 'Clôtures équipe', const Color(0xFF6A1B9A),
                            () => _push(ClosuresScreen(shopId: _shopId, all: true))),
                      if (PrintService.canTarifs(s, _shopId))
                        _Fn(Icons.price_change_rounded, 'Tarifs impression', const Color(0xFF00897B),
                            () => _push(PrintPricingScreen(shopId: _shopId))),
                      if (s.can('catalog'))
                        _Fn(Icons.grid_view_rounded, 'Catalogue', const Color(0xFF1565C0),
                            () => _push(AdminCatalogScreen(shopId: _scope(s)))),
                      if (s.can('promos'))
                        _Fn(Icons.local_offer_rounded, 'Offres', const Color(0xFFD81B60),
                            () => _push(AdminPromotionsScreen(shopId: _scope(s)))),
                      if (s.can('promos'))
                        _Fn(Icons.campaign_rounded, 'Notifier les clients', const Color(0xFF5E35B1),
                            () => _push(AdminNotificationsScreen(shopId: _scope(s)))),
                      if (boss)
                        _Fn(Icons.badge_rounded, 'Agents et droits', const Color(0xFF00695C),
                            () => _push(AdminTeamScreen(shopId: _scope(s)))),
                      if (boss)
                        _Fn(Icons.design_services_rounded, 'Modèles documents', const Color(0xFF6A1B9A),
                            () => _push(TemplatesScreen(shopId: _shopId))),
                      if (boss)
                        _Fn(Icons.manage_search_rounded, 'Journal d\'activité', const Color(0xFF37474F),
                            () => _push(ActivityScreen(shopId: _shopId))),
                      if (boss)
                        _Fn(Icons.settings_rounded, 'Réglages', const Color(0xFF455A64),
                            () => _push(AdminSettingsScreen(shopId: _scope(s)))),
                      if (s.isSuper)
                        _Fn(Icons.store_mall_directory_rounded, 'Boutiques', _green,
                            () => _push(const AdminShopsScreen())),
                      if (s.isSuper)
                        _Fn(Icons.lock_reset_rounded, 'Mots de passe', const Color(0xFF455A64),
                            () => _push(AdminResetScreen(me: s.me))),
                      if (s.isSuper)
                        _Fn(Icons.restart_alt_rounded, 'Réinitialiser', const Color(0xFFC62828),
                            () => _push(ResetScreen(shopId: _shopId))),
                    ]),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: Text(
                        'Sans internet, tout continue de marcher : les opérations sont envoyées '
                        'automatiquement au retour de la connexion.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black45, fontSize: 12),
                      ),
                    ),
                  ]);
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
