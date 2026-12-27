import '../direct/direct_orders_screen.dart';
import 'package:flutter/material.dart';

import '../../config.dart';
import '../../models/commerce.dart';
import '../../services/commerce_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import 'commerce_widgets.dart';
import 'customers_screen.dart';
import 'docs_screen.dart';
import 'inventory_screen.dart';
import 'pos_screen.dart';
import 'print_calc_screen.dart';
import 'products_screen.dart';
import 'reset_screen.dart';
import '../reviews_screen.dart';
import '../../services/print_service.dart';
import 'reports_screen.dart';
import 'sales_screen.dart';
import 'templates_screen.dart';
import '../../widgets/share_app.dart';
import '../work_list_screen.dart';
import 'dashboard_screen.dart';
import 'finance_screens.dart';
import '../../services/finance_service.dart';
import '../../services/clock_check.dart';

/// GESTION COMMERCIALE : caisse, stock, clôtures.
class CommerceHomeScreen extends StatefulWidget {
  const CommerceHomeScreen({super.key});

  @override
  State<CommerceHomeScreen> createState() => _CommerceHomeScreenState();
}

class _CommerceHomeScreenState extends State<CommerceHomeScreen> {
  String _shopId = '';
  String _key = '';
  Stream<CashSession?>? _session;
  Stream<List<Product>>? _products;
  Stream<List<Sale>>? _todayShop;
  Stream<List<Sale>>? _mySales;
  Stream<List<CashSession>>? _oldOpen;
  String _mySalesId = '';

  Stream<List<Sale>> _salesOf(CashSession c) {
    if (c.id != _mySalesId || _mySales == null) {
      _mySalesId = c.id;
      _mySales = Commerce.salesOfSession(c, mine: true);
    }
    return _mySales!;
  }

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
    _oldOpen = Commerce.myOldOpenSessions(s, _shopId);
    ClockCheck.check();
    _products = Commerce.productsOf(_shopId);
    _todayShop = _seesShop(s) ? Commerce.salesOfDay(_shopId, today) : null;
  }

  bool _seesShop(Session s) =>
      s.isSuper || (s.staff?.isManager ?? false) || s.can('reports');

  Future<void> _open(Session s) async {
    final f = await askAmount(context,
        title: 'Ouvrir la caisse du jour',
        label: 'Fond de caisse (espèces au départ)',
        initial: 0);
    if (f == null) return;
    await Commerce.openSession(s, _shopId, f);
  }

  Future<void> _quick(BuildContext context) async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.request_quote_rounded, color: Color(0xFFEF6C00), size: 32),
            title: const Text('Devis', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('Proposition de prix pour le client'),
            onTap: () => Navigator.pop(c, 'quote'),
          ),
          ListTile(
            leading: const Icon(Icons.receipt_long_rounded, color: Color(0xFF1565C0), size: 32),
            title: const Text('Facture', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('Document final à payer'),
            onTap: () => Navigator.pop(c, 'invoice'),
          ),
          const SizedBox(height: 12),
        ]),
      ),
    );
    if (kind != null) _push(DocFormScreen(shopId: _shopId, kind: kind));
  }

  void _push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  Widget _tile(IconData icon, String title, String sub, VoidCallback onTap,
      {Color color = AppConfig.green, int badge = 0}) {
    return Card(
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: color),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(sub),
        trailing: badge > 0
            ? Badge(
                label: Text('$badge'),
                backgroundColor: Colors.red,
                child: const Icon(Icons.chevron_right))
            : const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }

  /// Journées des jours précédents jamais clôturées : à clôturer en priorité.
  Widget _oldSessions() {
    return StreamBuilder<List<CashSession>>(
      stream: _oldOpen,
      builder: (context, snap) {
        final list = snap.data ?? const <CashSession>[];
        return Column(children: [
          for (final c in list)
            Card(
              color: const Color(0xFFFFEBEE),
              child: ListTile(
                leading: const Icon(Icons.lock_clock_rounded, color: Color(0xFFC62828), size: 32),
                title: Text('Journée du ${dayLabel(c.day)} pas clôturée',
                    style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFC62828))),
                subtitle: const Text('Touchez pour compter la caisse et clôturer cette journée.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _push(ClosureScreen(session: c, mine: true)),
              ),
            ),
        ]);
      },
    );
  }

  Widget _mySession(Session s) {
    return StreamBuilder<CashSession?>(
      stream: _session,
      builder: (context, snap) {
        final c = snap.data;
        if (snap.connectionState == ConnectionState.waiting && c == null) {
          return const Card(child: Padding(padding: EdgeInsets.all(20), child: LinearProgressIndicator()));
        }
        if (c == null) {
          return Card(
            color: const Color(0xFFF1F7EF),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Ma caisse aujourd\'hui',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                const SizedBox(height: 4),
                const Text('Journée non ouverte. Ouvrez la caisse pour commencer à vendre.'),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => _open(s),
                  icon: const Icon(Icons.point_of_sale_rounded),
                  label: const Text('Ouvrir la caisse'),
                ),
              ]),
            ),
          );
        }
        return StreamBuilder<List<Sale>>(
          stream: _salesOf(c),
          builder: (context, ss) {
            final sum = DaySummary.of(ss.data ?? const <Sale>[]);
            return Card(
              color: c.closed ? const Color(0xFFEFEFEF) : const Color(0xFFF1F7EF),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                          c.closed ? 'Journée clôturée' : 'Ma caisse aujourd\'hui',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                    ),
                    PendingIcon(c.pending),
                  ]),
                  const SizedBox(height: 6),
                  SumRow('${sum.count} vente(s)', fcfa(sum.total), bold: true),
                  SumRow('Encaissé', fcfa(sum.collected)),
                  if (sum.credit > 0) SumRow('Crédit', fcfa(sum.credit), color: Colors.red),
                  const SizedBox(height: 10),
                  if (!c.closed)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      onPressed: () => _push(PosScreen(shopId: _shopId, session: c)),
                      icon: const Icon(Icons.add_shopping_cart_rounded),
                      label: const Text('NOUVELLE VENTE',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                    ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _push(SalesScreen(session: c, mine: true)),
                        child: const Text('Mes ventes'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _push(ClosureScreen(session: c, mine: true)),
                        child: Text(c.closed ? 'Voir la clôture' : 'Clôturer'),
                      ),
                    ),
                  ]),
                ]),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    _setup(s);
    final shop = s.shopById(_shopId);
    final canSell = s.can('sales');
    final seesShop = _seesShop(s);
    return Scaffold(
      appBar: AppBar(title: const Text('Gestion commerciale')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (s.isSuper && s.shops.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DropdownButtonFormField<String>(
              value: s.shops.any((x) => x.id == _shopId) ? _shopId : null,
              decoration: const InputDecoration(labelText: 'Boutique'),
              items: [
                for (final x in s.shops) DropdownMenuItem(value: x.id, child: Text(x.name)),
              ],
              onChanged: (v) => setState(() {
                _shopId = v ?? _shopId;
                _key = '';
              }),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('${shop.name} · ${dayLabel(dayKey(DateTime.now()))}',
                style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w600)),
          ),
        if (seesShop)
          StreamBuilder<List<Sale>>(
            stream: _todayShop,
            builder: (context, ts) {
              final sum = DaySummary.of(ts.data ?? const <Sale>[]);
              return Card(
                color: const Color(0xFF13261A),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Boutique aujourd\'hui',
                        style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(fcfa(sum.total),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)),
                    Text('${sum.count} vente(s) · encaissé ${fcfa(sum.collected)}'
                        '${sum.credit > 0 ? ' · crédit ${fcfa(sum.credit)}' : ''}',
                        style: const TextStyle(color: Colors.white70)),
                  ]),
                ),
              );
            },
          ),
        const ClockWarning(),
        if (canSell) _oldSessions(),
        if (canSell) _mySession(s),
        const SizedBox(height: 6),
        StreamBuilder<List<Product>>(
          stream: _products,
          builder: (context, ps) {
            final list = ps.data ?? const <Product>[];
            final low = list.where((p) => p.lowStock).length;
            return Column(children: [
              if (low > 0)
                Card(
                  color: const Color(0xFFFFEBEE),
                  child: ListTile(
                    leading: const Icon(Icons.warning_amber_rounded, color: Colors.red),
                    title: Text('STOCK FAIBLE : $low produit(s)',
                        style: const TextStyle(
                            color: Colors.red, fontWeight: FontWeight.w900)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _push(ProductsScreen(shopId: _shopId, lowOnly: true)),
                  ),
                ),
              _tile(Icons.inventory_2_rounded, 'Produits et stock',
                  '${list.length} produit(s)', () => _push(ProductsScreen(shopId: _shopId)),
                  badge: low),
            ]);
          },
        ),
        if (canSell || s.can('docs') || s.can('payments') || seesShop)
          _tile(Icons.people_alt_rounded, 'Clients et crédits',
              'Fiches clients, ventes à crédit, paiements',
              () => _push(CustomersScreen(shopId: _shopId)),
              color: const Color(0xFF00838F)),
        if (s.isSuper || (s.staff?.isManager ?? false) || s.can('reports'))
          _tile(Icons.dashboard_rounded, 'Tableau de bord',
              'Chiffres du jour, de la semaine, du mois, bénéfice, alertes',
              () => _push(DashboardScreen(shopId: _shopId)),
              color: const Color(0xFF1B5E20)),
        if (s.can('sales') || s.can('payments') || s.isSuper || (s.staff?.isManager ?? false))
          _tile(Icons.notifications_active_rounded, 'Relance des crédits',
              'Clients qui doivent de l\'argent, rappel WhatsApp en un toucher',
              () => _push(CreditsScreen(shopId: _shopId)),
              color: const Color(0xFFC62828)),
        if (Finance.canExpenses(s, _shopId) || s.can('reports'))
          _tile(Icons.payments_rounded, 'Dépenses',
              'Loyer, électricité, encre… pour connaître le vrai bénéfice',
              () => _push(ExpensesScreen(shopId: _shopId)),
              color: const Color(0xFFE65100)),
        if (s.isSuper || (s.staff?.isManager ?? false) || s.can('reports'))
          _tile(Icons.flag_rounded, 'Objectifs des agents',
              'Objectif de ventes du mois et progression de chacun',
              () => _push(GoalsScreen(shopId: _shopId)),
              color: const Color(0xFF6A1B9A)),
        _tile(Icons.storefront_rounded, 'Commandes directes',
            'Boutique, téléphone, WhatsApp : suivi, maquettes, retards, chiffres',
            () => _push(DirectOrdersScreen(shopId: _shopId)),
            color: const Color(0xFF1E8B09)),
        _tile(Icons.calendar_month_rounded, 'Calendrier',
            'Rendez-vous et livraisons du mois, retards en rouge',
            () => _push(DirectCalendarScreen(shopId: _shopId)),
            color: const Color(0xFF3949AB)),
        _tile(Icons.task_alt_rounded, 'Travaux à faire',
            'Commandes triées par urgence, étape suivante en un toucher',
            () => _push(WorkListScreen(shopId: s.isSuper ? null : _shopId, me: s.me)),
            color: const Color(0xFFE65100)),
        _tile(Icons.straighten_rounded, 'Calcul impression (AGPRINT\'CALC)',
            'Dimensions et quantité → prix automatique, devis, facture',
            () => _push(PrintCalcScreen(shopId: _shopId)),
            color: const Color(0xFF00897B)),
        if (PrintService.canTarifs(s, _shopId))
          _tile(Icons.price_change_rounded, 'Tarifs impression',
              'Prix au m², conception, transport, types de travaux',
              () => _push(PrintPricingScreen(shopId: _shopId)),
              color: const Color(0xFF00897B)),
        if (s.can('docs'))
          _tile(Icons.note_add_rounded, 'Faire un devis ou une facture',
              'En 1 minute : client, lignes, et le PDF est prêt à envoyer',
              () => _quick(context),
              color: const Color(0xFFF57C00)),
        if (s.can('docs'))
          _tile(Icons.request_quote_rounded, 'Devis', 'Créer, envoyer, transformer en facture',
              () => _push(DocsScreen(shopId: _shopId, kind: 'quote')),
              color: const Color(0xFFEF6C00)),
        if (s.can('docs'))
          _tile(Icons.receipt_long_rounded, 'Factures', 'Valider, signer, encaisser, PDF',
              () => _push(DocsScreen(shopId: _shopId, kind: 'invoice')),
              color: const Color(0xFF1565C0)),
        if (s.can('stock'))
          _tile(Icons.fact_check_rounded, 'Inventaire',
              'Compter le stock et corriger les écarts',
              () => _push(InventoryScreen(shopId: _shopId)),
              color: const Color(0xFF1565C0)),
        if (seesShop)
          _tile(Icons.insights_rounded, 'Tableau de bord et rapports',
              'Ventes, stock, caisse, agents · graphiques et PDF',
              () => _push(ReportsScreen(shopId: _shopId)),
              color: const Color(0xFF2E7D32)),
        if (seesShop)
          _tile(Icons.history_rounded, 'Historique des clôtures',
              'Journées de toute l\'équipe, par date',
              () => _push(ClosuresScreen(shopId: _shopId, all: true)),
              color: const Color(0xFF6A1B9A)),
        if (canSell)
          _tile(Icons.event_note_rounded, 'Mes journées', 'Mes clôtures précédentes',
              () => _push(ClosuresScreen(shopId: _shopId, all: false)),
              color: const Color(0xFFEF6C00)),
        if (s.isSuper || (s.staff?.isManager ?? false)) ...[
          _tile(Icons.design_services_rounded, 'Modèles de documents',
              'Présentation des devis et factures, informations légales, IA',
              () => _push(TemplatesScreen(shopId: _shopId)),
              color: const Color(0xFF6A1B9A)),
          _tile(Icons.manage_search_rounded, 'Journal d\'activité',
              'Qui a fait quoi, et quand', () => _push(ActivityScreen(shopId: _shopId)),
              color: const Color(0xFF37474F)),
        ],
        _tile(Icons.install_mobile_rounded, 'Envoyer l\'application à un client',
            'Par WhatsApp : lien de téléchargement et boutique en ligne',
            () => sendAppByWhatsApp(context),
            color: const Color(0xFF2E7D32)),
        if (s.isSuper || (s.staff?.isManager ?? false) || s.can('reports'))
          _tile(Icons.reviews_rounded, 'Avis des clients',
              'Notes, rapport mensuel / annuel et améliorations',
              () => _push(ReviewsReportScreen(shopId: s.isSuper ? '' : _shopId)),
              color: const Color(0xFFF9A825)),
        if (s.isSuper)
          _tile(Icons.restart_alt_rounded, 'Réinitialiser les données',
              'Repartir de zéro : ventes, caisse, factures, stock…',
              () => _push(ResetScreen(shopId: _shopId)),
              color: const Color(0xFFC62828)),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Sans internet, tout continue de marcher : les opérations sont gardées sur le '
            'téléphone (icône nuage orange) et envoyées automatiquement au retour de la connexion.',
            style: TextStyle(color: Colors.black54, fontSize: 12.5),
          ),
        ),
      ]),
    );
  }
}


/// Avertissement si la date ou l'heure du téléphone est fausse.
class ClockWarning extends StatelessWidget {
  const ClockWarning({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration?>(
      valueListenable: ClockCheck.offset,
      builder: (context, _, __) {
        if (!ClockCheck.wrong) return const SizedBox.shrink();
        final real = ClockCheck.realNow;
        String two(int n) => n.toString().padLeft(2, '0');
        final realText = '${two(real.day)}/${two(real.month)}/${real.year} à ${two(real.hour)}h${two(real.minute)}';
        return Card(
          color: const Color(0xFFFFEBEE),
          child: ListTile(
            leading: const Icon(Icons.schedule_rounded, color: Color(0xFFC62828), size: 32),
            title: const Text('La date ou l\'heure du téléphone est fausse',
                style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFC62828))),
            subtitle: Text('Il est en réalité le $realText. Corrigez-la dans Paramètres → '
                'Date et heure (activez « Date et heure automatiques »), sinon les ventes '
                'seront rangées au mauvais jour.'),
          ),
        );
      },
    );
  }
}
