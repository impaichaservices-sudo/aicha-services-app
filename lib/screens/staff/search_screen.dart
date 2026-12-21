import 'package:flutter/material.dart';

import '../../models/commerce.dart';
import '../../models/order.dart';
import '../../services/commerce_service.dart';
import '../../services/db.dart';
import '../../services/docs_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../admin/admin_orders_screen.dart';
import '../commerce/customers_screen.dart';
import '../commerce/docs_screen.dart';
import '../commerce/products_screen.dart';

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[éèêë]'), 'e')
    .replaceAll(RegExp(r'[àâä]'), 'a')
    .replaceAll(RegExp(r'[îï]'), 'i')
    .replaceAll(RegExp(r'[ôö]'), 'o')
    .replaceAll(RegExp(r'[ùûü]'), 'u')
    .replaceAll('ç', 'c');

String _digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

/// Recherche unique : clients, commandes, devis, factures, produits.
class StaffSearchScreen extends StatefulWidget {
  final String shopId;
  final String? ordersScope; // null = toutes les boutiques (Super Admin)
  const StaffSearchScreen({super.key, required this.shopId, this.ordersScope});

  @override
  State<StaffSearchScreen> createState() => _StaffSearchScreenState();
}

class _StaffSearchScreenState extends State<StaffSearchScreen> {
  late final Stream<List<Customer>> _customers = Commerce.customersOf(widget.shopId);
  late final Stream<List<ShopOrder>> _orders = Db.allOrders(shopId: widget.ordersScope);
  late final Stream<List<BizDoc>> _quotes = Docs.listOf(widget.shopId, 'quote');
  late final Stream<List<BizDoc>> _invoices = Docs.listOf(widget.shopId, 'invoice');
  late final Stream<List<Product>> _products = Commerce.productsOf(widget.shopId);
  String _q = '';

  bool _hit(List<String> fields) {
    if (_q.isEmpty) return false;
    final q = _norm(_q);
    final qd = _digits(_q);
    for (final f in fields) {
      if (_norm(f).contains(q)) return true;
      if (qd.length >= 3 && _digits(f).contains(qd)) return true;
    }
    return false;
  }

  void _push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  Widget _section(String title, IconData icon, Color color, List<Widget> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Text('$title (${rows.length})', style: const TextStyle(fontWeight: FontWeight.w900)),
          ]),
        ),
        ...rows.take(20),
      ]),
    );
  }

  Widget _row(String title, String sub, String trailing, VoidCallback onTap) => ListTile(
        dense: true,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Text(trailing, style: const TextStyle(fontWeight: FontWeight.w800)),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          autofocus: true,
          style: const TextStyle(color: Colors.white, fontSize: 17),
          cursorColor: Colors.white,
          decoration: const InputDecoration(
            hintText: 'Client, téléphone, n° de commande, facture, produit…',
            hintStyle: TextStyle(color: Colors.white60),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
      ),
      body: _q.length < 2
          ? const Padding(
              padding: EdgeInsets.all(28),
              child: Text(
                'Écrivez au moins 2 lettres ou chiffres.\n\nExemples : « Traoré », « 76 12 », « CMD-A12 », « FAC », « bâche ».',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black54),
              ),
            )
          : ListView(padding: const EdgeInsets.all(12), children: [
              StreamBuilder<List<Customer>>(
                stream: _customers,
                builder: (context, cs) => _section('Clients', Icons.people_alt_rounded, const Color(0xFF00838F), [
                  for (final c in cs.data ?? const <Customer>[])
                    if (_hit([c.name, c.phone, c.company]))
                      _row(c.company.isNotEmpty && c.isCompany ? c.company : c.name, c.phone, '',
                          () => _push(CustomerDetailScreen(customerId: c.id, shopId: widget.shopId))),
                ]),
              ),
              StreamBuilder<List<ShopOrder>>(
                stream: _orders,
                builder: (context, os) => _section('Commandes', Icons.receipt_long_rounded, const Color(0xFF1565C0), [
                  for (final o in os.data ?? const <ShopOrder>[])
                    if (_hit([o.displayNumber, o.buyerName, o.phone, o.itemsSummary, o.description, o.assignedName]))
                      _row(
                        '${o.displayNumber} · ${o.buyerName}',
                        '${orderStatusLabels[o.status] ?? o.status} · ${shortDate(o.createdAt)}',
                        o.amountDue == null ? '' : fcfa(o.amountDue!),
                        () => _push(AdminOrderDetailScreen(orderId: o.id, me: s.me)),
                      ),
                ]),
              ),
              if (s.can('docs') || s.can('payments') || s.can('reports'))
                StreamBuilder<List<BizDoc>>(
                  stream: _quotes,
                  builder: (context, qs) => _section('Devis', Icons.request_quote_rounded, const Color(0xFFEF6C00), [
                    for (final d in qs.data ?? const <BizDoc>[])
                      if (_hit([d.number, d.customer.name, d.customer.phone, d.customer.company]))
                        _row('${d.number} · ${d.customer.isCompany && d.customer.company.isNotEmpty ? d.customer.company : d.customer.name}',
                            shortDate(d.at), fcfa(d.total), () => _push(DocDetailScreen(kind: 'quote', id: d.id))),
                  ]),
                ),
              if (s.can('docs') || s.can('payments') || s.can('reports'))
                StreamBuilder<List<BizDoc>>(
                  stream: _invoices,
                  builder: (context, is_) => _section('Factures', Icons.description_rounded, const Color(0xFF0D47A1), [
                    for (final d in is_.data ?? const <BizDoc>[])
                      if (_hit([d.number, d.customer.name, d.customer.phone, d.customer.company]))
                        _row('${d.number} · ${d.customer.isCompany && d.customer.company.isNotEmpty ? d.customer.company : d.customer.name}',
                            shortDate(d.at), fcfa(d.total), () => _push(DocDetailScreen(kind: 'invoice', id: d.id))),
                  ]),
                ),
              StreamBuilder<List<Product>>(
                stream: _products,
                builder: (context, ps) => _section('Produits', Icons.inventory_2_rounded, const Color(0xFFEF6C00), [
                  for (final p in ps.data ?? const <Product>[])
                    if (_hit([p.name, p.ref]))
                      _row(p.name, '${p.ref} · stock ${p.stock}', fcfa(p.sellPrice),
                          () => _push(ProductDetailScreen(productId: p.id, shopId: widget.shopId))),
                ]),
              ),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Rien d\'autre ? Vérifiez l\'orthographe ou essayez le numéro de téléphone.',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.black45, fontSize: 12.5)),
              ),
            ]),
    );
  }
}
