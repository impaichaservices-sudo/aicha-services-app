import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config.dart';
import '../../models/commerce.dart';
import '../../models/order.dart';
import '../../models/rating.dart';
import '../../services/commerce_service.dart';
import '../../services/db.dart';
import '../../services/rating_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../reviews_screen.dart';
import '../work_list_screen.dart';
import 'customers_screen.dart';
import 'products_screen.dart';
import 'reports_screen.dart';
import '../../models/finance.dart';
import '../../services/finance_service.dart';
import 'finance_screens.dart';

DateTime _d0(DateTime d) => DateTime(d.year, d.month, d.day);

/// Tableau de bord du responsable : les chiffres importants, en grand.
class DashboardScreen extends StatefulWidget {
  final String shopId;
  const DashboardScreen({super.key, required this.shopId});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<List<Sale>> _sales = _load();
  late final Stream<List<Product>> _products = Commerce.productsOf(widget.shopId);
  late final Stream<List<Sale>> _credit = Commerce.creditSales(widget.shopId);
  late final Stream<List<Payment>> _pays = Commerce.paymentsWhere(widget.shopId, 'targetType', 'sale');
  late final Stream<List<ShopOrder>> _orders = Db.allOrders(shopId: widget.shopId);
  late final Stream<List<Expense>> _expenses =
      Finance.expensesOf(widget.shopId, monthKey(DateTime.now()));
  late final Future<List<ServiceRating>> _ratings =
      RatingService.ofMonths(widget.shopId, [monthKey(DateTime.now())]);

  Future<List<Sale>> _load() {
    final now = DateTime.now();
    // Ce mois + le mois précédent (pour comparer)
    final from = DateTime(now.year, now.month - 1, 1);
    return Commerce.salesOfDays(widget.shopId, Commerce.daysBetween(from, now));
  }

  int _sum(Iterable<Sale> l) => l.fold(0, (a, v) => a + v.total);

  Iterable<Sale> _between(List<Sale> l, DateTime from, DateTime to) =>
      l.where((v) => !v.cancelled && !v.at.isBefore(from) && v.at.isBefore(to));

  Widget _big(String label, int value, int before, String vs) {
    final diff = before == 0 ? null : ((value - before) * 100 / before).round();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(fcfa(value),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          ),
          if (diff != null)
            Text('${diff >= 0 ? '▲' : '▼'} ${diff.abs()} % $vs',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: diff >= 0 ? AppConfig.green : const Color(0xFFC62828))),
        ]),
      ),
    );
  }

  Widget _alert(IconData icon, String title, String value, Color color, VoidCallback onTap) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          onTap: onTap,
          leading: CircleAvatar(
            backgroundColor: color.withOpacity(0.12),
            child: Icon(icon, color: color),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(value, style: TextStyle(fontWeight: FontWeight.w900, color: color, fontSize: 16)),
            const Icon(Icons.chevron_right),
          ]),
        ),
      );

  Widget _section(String title, Widget child) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            const SizedBox(height: 10),
            child,
          ]),
        ),
      );

  void _push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tableau de bord'),
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            onPressed: () => setState(() => _sales = _load()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<Sale>>(
        future: _sales,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(friendlyError(snap.error)));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final now = DateTime.now();
          final today = _d0(now);
          final tomorrow = today.add(const Duration(days: 1));
          final yesterday = today.subtract(const Duration(days: 1));
          final week = today.subtract(Duration(days: today.weekday - 1));
          final lastWeek = week.subtract(const Duration(days: 7));
          final month = DateTime(now.year, now.month, 1);
          final lastMonth = DateTime(now.year, now.month - 1, 1);
          // Comparaison à date égale (ex. du 1er au 11 des deux mois)
          final lastMonthSameDay = DateTime(now.year, now.month - 1, now.day + 1);
          final tSales = _between(all, today, tomorrow).toList();
          final mSales = _between(all, month, tomorrow).toList();
          final days14 = [
            for (var i = 13; i >= 0; i--) today.subtract(Duration(days: i)),
          ];
          return StreamBuilder<List<Product>>(
            stream: _products,
            builder: (context, ps) {
              final products = ps.data ?? const <Product>[];
              final cost = {for (final p in products) p.id: p.buyPrice};
              var profit = 0;
              var withCost = true;
              for (final v in mSales) {
                var lines = 0;
                for (final l in v.lines) {
                  final c = cost[l.productId] ?? 0;
                  if (c <= 0 && l.trackStock) withCost = false;
                  lines += l.price * l.qty;
                  profit += (l.price - c) * l.qty;
                }
                final disc = lines - v.total; // remises
                if (disc > 0) profit -= disc;
              }
              final top = <String, int>{};
              final agents = <String, int>{};
              for (final v in mSales) {
                for (final l in v.lines) {
                  top[l.name] = (top[l.name] ?? 0) + l.price * l.qty;
                }
                agents[v.agentName.isEmpty ? '—' : v.agentName] =
                    (agents[v.agentName.isEmpty ? '—' : v.agentName] ?? 0) + v.total;
              }
              List<(String, int)> best(Map<String, int> m, int n) =>
                  (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
                      .take(n)
                      .map((e) => (e.key, e.value))
                      .toList();
              final low = products.where((p) => p.lowStock).length;
              return ListView(padding: const EdgeInsets.all(12), children: [
                Text(s.shopById(widget.shopId).name,
                    style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: _big('Aujourd\'hui', _sum(tSales),
                          _sum(_between(all, yesterday, today)), 'vs hier')),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _big('Cette semaine', _sum(_between(all, week, tomorrow)),
                          _sum(_between(all, lastWeek, lastWeek.add(Duration(days: today.weekday)))),
                          'vs sem. dernière')),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: _big('Ce mois', _sum(mSales),
                          _sum(_between(all, lastMonth, lastMonthSameDay)), 'vs mois dernier')),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('Bénéfice du mois',
                              style: TextStyle(color: Colors.black54, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(fcfa(profit),
                                style: const TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.w900, color: AppConfig.green)),
                          ),
                          Text(withCost ? 'estimé (prix d\'achat)' : 'estimé · prix d\'achat incomplets',
                              style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
                        ]),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                StreamBuilder<List<Expense>>(
                  stream: _expenses,
                  builder: (context, es) {
                    final spent = (es.data ?? const <Expense>[]).fold<int>(0, (a, e) => a + e.amount);
                    final net = profit - spent;
                    return Card(
                      margin: EdgeInsets.zero,
                      color: net >= 0 ? const Color(0xFFF1F7EF) : const Color(0xFFFFEBEE),
                      child: ListTile(
                        onTap: () => _push(ExpensesScreen(shopId: widget.shopId)),
                        title: Text('Bénéfice net du mois : ${fcfa(net)}',
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: net >= 0 ? AppConfig.green : const Color(0xFFC62828))),
                        subtitle: Text('Bénéfice ${fcfa(profit)} − dépenses ${fcfa(spent)}'
                            '${spent == 0 ? ' (notez vos dépenses)' : ''}'),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                      _mini('${tSales.length}', 'ventes aujourd\'hui'),
                      _mini('${mSales.length}', 'ventes ce mois'),
                      _mini(mSales.isEmpty ? '—' : fcfa(_sum(mSales) ~/ mSales.length), 'panier moyen'),
                    ]),
                  ),
                ),
                const Text('À surveiller',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 6),
                StreamBuilder<List<Sale>>(
                  stream: _credit,
                  builder: (context, cs) => StreamBuilder<List<Payment>>(
                    stream: _pays,
                    builder: (context, pp) {
                      final paid = paidByTarget(pp.data ?? const []);
                      var owed = 0;
                      final who = <String>{};
                      for (final v in cs.data ?? const <Sale>[]) {
                        final r = v.due - (paid[v.id] ?? 0);
                        if (r > 0) {
                          owed += r;
                          who.add(customerIdFor(widget.shopId, v.customerPhone));
                        }
                      }
                      return _alert(Icons.account_balance_wallet_rounded,
                          'Crédits clients (${who.length})', fcfa(owed),
                          owed > 0 ? const Color(0xFFC62828) : AppConfig.green,
                          () => _push(CreditsScreen(shopId: widget.shopId)));
                    },
                  ),
                ),
                StreamBuilder<List<ShopOrder>>(
                  stream: _orders,
                  builder: (context, os) {
                    final work = sortWork(os.data ?? const <ShopOrder>[]);
                    final late = work.where((o) => o.late).length;
                    return _alert(Icons.task_alt_rounded,
                        late > 0 ? 'Commandes en retard' : 'Commandes à faire',
                        late > 0 ? '$late' : '${work.length}',
                        late > 0 ? const Color(0xFFC62828) : const Color(0xFFE65100),
                        () => _push(WorkListScreen(shopId: widget.shopId, me: s.me)));
                  },
                ),
                _alert(Icons.inventory_2_rounded, 'Produits en stock bas', '$low',
                    low > 0 ? const Color(0xFFF9A825) : AppConfig.green,
                    () => _push(ProductsScreen(shopId: widget.shopId, lowOnly: true))),
                FutureBuilder<List<ServiceRating>>(
                  future: _ratings,
                  builder: (context, rs) {
                    final st = RatingStats(rs.data ?? const []);
                    return _alert(Icons.star_rounded, 'Avis clients du mois (${st.count})',
                        st.count == 0 ? '—' : '${st.overall.toStringAsFixed(1)} / 5',
                        st.count == 0 || st.overall >= 4 ? AppConfig.green : const Color(0xFFF9A825),
                        () => _push(ReviewsReportScreen(shopId: widget.shopId)));
                  },
                ),
                const SizedBox(height: 6),
                _section(
                  'Ventes des 14 derniers jours',
                  Bars([
                    for (final d in days14)
                      ('${d.day}/${d.month}${d == today ? ' (auj.)' : ''}',
                          _sum(_between(all, d, d.add(const Duration(days: 1))))),
                  ]),
                ),
                _section('Meilleurs articles du mois',
                    Bars(best(top, 5), color: const Color(0xFF00897B))),
                _section('Objectifs des agents',
                    TextButton.icon(
                      onPressed: () => _push(GoalsScreen(shopId: widget.shopId)),
                      icon: const Icon(Icons.flag_rounded),
                      label: const Text('Voir la progression de chaque agent'),
                    )),
                _section('Ventes par agent ce mois',
                    Bars(best(agents, 10), color: const Color(0xFF1565C0))),
                const Text('Les chiffres comptent les ventes de la caisse (hors annulées).',
                    style: TextStyle(color: Colors.black54, fontSize: 12)),
              ]);
            },
          );
        },
      ),
    );
  }

  Widget _mini(String v, String l) => Column(children: [
        Text(v, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
        Text(l, style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
      ]);
}

/// Clients qui doivent de l'argent, avec rappel WhatsApp en un toucher.
class CreditsScreen extends StatefulWidget {
  final String shopId;
  const CreditsScreen({super.key, required this.shopId});

  @override
  State<CreditsScreen> createState() => _CreditsScreenState();
}

class _Debt {
  final String key;
  String name;
  String phone;
  int amount = 0;
  DateTime oldest;
  final List<String> numbers = [];
  _Debt(this.key, this.name, this.phone, this.oldest);
  int get days => DateTime.now().difference(oldest).inDays;
}

class _CreditsScreenState extends State<CreditsScreen> {
  late final Stream<List<Sale>> _credit = Commerce.creditSales(widget.shopId);
  late final Stream<List<Payment>> _pays = Commerce.paymentsWhere(widget.shopId, 'targetType', 'sale');
  Map<String, dynamic> _reminded = {};

  @override
  void initState() {
    super.initState();
    Commerce.localGet('rappels_${widget.shopId}').then((m) {
      if (mounted && m != null) setState(() => _reminded = m);
    });
  }

  Future<void> _remind(Session s, _Debt d) async {
    final shop = s.shopById(widget.shopId);
    final text = 'Bonjour ${d.name.isEmpty ? '' : d.name} 🙏\n'
        'Petit rappel de ${shop.name} : il reste *${fcfa(d.amount)}* à régler '
        '(achat${d.numbers.length > 1 ? 's' : ''} ${d.numbers.take(3).join(', ')} '
        'depuis le ${d.oldest.day}/${d.oldest.month}/${d.oldest.year}).\n'
        'Vous pouvez passer en boutique ou nous répondre ici. Merci pour votre confiance !';
    await launchUrl(whatsappUri(d.phone, text), mode: LaunchMode.externalApplication);
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() => _reminded = {..._reminded, d.key: now});
    await Commerce.localSet('rappels_${widget.shopId}', _reminded);
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Relance des crédits')),
      body: StreamBuilder<List<Sale>>(
        stream: _credit,
        builder: (context, cs) => StreamBuilder<List<Payment>>(
          stream: _pays,
          builder: (context, pp) {
            if (!cs.hasData) return const Center(child: CircularProgressIndicator());
            final paid = paidByTarget(pp.data ?? const []);
            final debts = <String, _Debt>{};
            for (final v in cs.data!) {
              final r = v.due - (paid[v.id] ?? 0);
              if (r <= 0) continue;
              final k = customerIdFor(widget.shopId, v.customerPhone);
              final d = debts.putIfAbsent(k, () => _Debt(k, v.customerName, v.customerPhone, v.at));
              d.amount += r;
              d.numbers.add(v.number);
              if (v.at.isBefore(d.oldest)) d.oldest = v.at;
              if (d.name.isEmpty) d.name = v.customerName;
            }
            final list = debts.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
            final total = list.fold<int>(0, (a, d) => a + d.amount);
            if (list.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(30),
                  child: Text('Aucun crédit en cours 👏', style: TextStyle(fontSize: 18)),
                ),
              );
            }
            return ListView(padding: const EdgeInsets.all(12), children: [
              Card(
                color: const Color(0xFFFFEBEE),
                child: ListTile(
                  leading: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFFC62828)),
                  title: Text('À encaisser : ${fcfa(total)}',
                      style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFC62828))),
                  subtitle: Text('${list.length} client(s) · '
                      '${list.where((d) => d.days > 30).length} depuis plus de 30 jours'),
                ),
              ),
              for (final d in list)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(
                          child: Text(d.name.isEmpty ? d.phone : d.name,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
                        Text(fcfa(d.amount),
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, color: Color(0xFFC62828), fontSize: 16)),
                      ]),
                      Text('${d.phone} · depuis ${d.days} jour${d.days > 1 ? 's' : ''}'
                          '${d.days > 30 ? ' ⚠️' : ''}',
                          style: TextStyle(
                              color: d.days > 30 ? const Color(0xFFC62828) : Colors.black54)),
                      if (_reminded[d.key] is int)
                        Text('Relancé le ${timeLabel(DateTime.fromMillisecondsSinceEpoch(_reminded[d.key] as int))}',
                            style: const TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: d.phone.isEmpty ? null : () => _remind(s, d),
                            icon: const Icon(Icons.chat_rounded),
                            label: const Text('Rappel WhatsApp'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) =>
                                  CustomerDetailScreen(customerId: d.key, shopId: widget.shopId))),
                          child: const Text('Fiche'),
                        ),
                      ]),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      ),
    );
  }
}
