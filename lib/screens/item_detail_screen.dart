import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../models/catalog_item.dart';
import '../models/order.dart';
import '../services/file_service.dart';
import '../services/auth_service.dart';
import '../services/db.dart';
import '../services/call_service.dart';
import '../services/session.dart';
import '../state/cart.dart';
import '../widgets/common.dart';
import '../widgets/product_image.dart';
import 'cart_screen.dart';
import 'chat_screen.dart';
import '../widgets/login_gate.dart';

/// Fiche service : grande image, prix, description, quantité, précisions.
class ItemDetailScreen extends StatefulWidget {
  final CatalogItem item;
  const ItemDetailScreen({super.key, required this.item});

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  final _note = TextEditingController();
  final _opt = {for (final k in itemOptionLabels.keys) k: TextEditingController()};
  bool _showOptions = false;
  String _fileUrl = '', _fileName = '';
  bool _uploading = false;
  int _qty = 1;

  CatalogItem get item => widget.item;

  @override
  void dispose() {
    _note.dispose();
    for (final c in _opt.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _attach() async {
    if (!await requireLogin(context, 'Créez un compte ou connectez-vous pour joindre un fichier à votre commande.')) return;
    if (!mounted) return;
    final s = sessionOf(context, listen: false);
    final cart = context.read<Cart>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _uploading = true);
    try {
      final up = await FileService.pickAndUpload(
        shopId: item.shopId.isEmpty ? (s.clientShopId.isEmpty ? 'main' : s.clientShopId) : item.shopId,
        conversationId: Db.orderConversationId(cart.orderId),
      );
      if (up != null) {
        setState(() {
          _fileUrl = up.url;
          _fileName = up.name;
        });
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Fichier non envoyé : $e')));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _add() {
    if (item.requiresFile && _fileUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Ce service demande un fichier : touchez « Joindre un fichier ».')));
      return;
    }
    context.read<Cart>().add(item,
        qty: _qty,
        note: _note.text.trim(),
        fileUrl: _fileUrl,
        fileName: _fileName,
        options: {
          for (final e in _opt.entries)
            if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
        });
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(
      content: Text(item.onQuote
          ? 'Demande de devis ajoutée au panier'
          : 'Ajouté au panier'),
    ));
  }

  Future<void> _ask() async {
    if (!await requireLogin(context, 'Créez un compte ou connectez-vous pour poser une question à la boutique.')) return;
    if (!mounted) return;
    final uid = AuthService.current?.uid;
    if (uid == null) return;
    final s = sessionOf(context, listen: false);
    final shopId = s.clientShopId.isEmpty ? 'main' : s.clientShopId;
    final user = await Db.userStream(uid).first;
    if (user == null || !mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(
        conversationId: Db.generalConversationId(uid),
        createIfMissing: Db.generalConversationData(user, shopId: shopId),
        title: 'Équipe ${s.teamName(shopId)}',
        asShop: false,
        me: user,
        shopId: shopId,
        aboutItem: item,
        initialText: 'Bonjour, je voudrais des informations sur cet article.',
      ),
    ));
  }

  Future<void> _call() async {
    if (!await requireLogin(context, 'Créez un compte ou connectez-vous pour appeler la boutique depuis l\'application.')) return;
    if (!mounted) return;
    final uid = AuthService.current?.uid;
    if (uid == null) return;
    final s = sessionOf(context, listen: false);
    final shopId = s.clientShopId.isEmpty ? 'main' : s.clientShopId;
    final user = await Db.userStream(uid).first;
    if (user == null || !mounted) return;
    CallService.openCall(
      context,
      conversationId: Db.generalConversationId(uid),
      createIfMissing: Db.generalConversationData(user, shopId: shopId),
      asShop: false,
      shopId: shopId,
      otherName: s.teamName(shopId),
      me: user,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cartCount = context.watch<Cart>().count;
    final maxQty = item.places > 0 ? item.placesLeft : 100000;
    final t = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: Colors.white,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 300,
            pinned: true,
            backgroundColor: Colors.white,
            actions: [
              IconButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const CartScreen(user: null))),
                icon: Badge(
                  isLabelVisible: cartCount > 0,
                  label: Text('$cartCount'),
                  child: const Icon(Icons.shopping_bag_outlined),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Hero(
                tag: 'item-${item.id}',
                child: ProductImage(item.imageUrl),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Pill(itemTypes[item.type] ?? item.type,
                        color: AppConfig.green, icon: itemTypeIcons[item.type]),
                    const SizedBox(width: 8),
                    item.canOrder
                        ? const Pill('Disponible',
                            color: AppConfig.green, icon: Icons.check_circle)
                        : Pill(item.isFull ? 'Complet' : 'Indisponible',
                            color: const Color(0xFFC62828),
                            icon: Icons.block),
                  ]),
                  const SizedBox(height: 12),
                  Text(item.name,
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 8),
                  Text(item.onQuote ? 'Prix sur devis' : item.priceLabel,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: item.onQuote
                              ? const Color(0xFFEF6C00)
                              : AppConfig.green)),
                  if (item.onQuote)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                          'Envoyez votre demande : nous vous communiquerons le prix exact.',
                          style: TextStyle(color: Colors.black54)),
                    ),
                  if (item.isTraining) ...[
                    const SizedBox(height: 16),
                    _infoRow(Icons.event_rounded, 'Date',
                        item.schedule.isEmpty ? 'À confirmer' : item.schedule),
                    if (item.places > 0) ...[
                      _infoRow(Icons.groups_rounded, 'Places', '${item.places}'),
                      _infoRow(Icons.event_seat_rounded, 'Places restantes',
                          '${item.placesLeft}'),
                    ],
                  ],
                  if (item.description.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(item.description,
                        style: t.bodyLarge?.copyWith(height: 1.4)),
                  ],
                  if (item.extraInfo.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppConfig.paleGreen,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline, color: AppConfig.green),
                          const SizedBox(width: 8),
                          Expanded(child: Text(item.extraInfo)),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Row(children: [
                    Expanded(
                      child: Text(item.isTraining ? 'Participants' : 'Quantité',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    _qtyButton(Icons.remove,
                        _qty > 1 ? () => setState(() => _qty--) : null),
                    SizedBox(
                      width: 48,
                      child: Text('$_qty',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w800)),
                    ),
                    _qtyButton(Icons.add,
                        _qty < maxQty ? () => setState(() => _qty++) : null),
                  ]),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _note,
                    maxLines: 4,
                    minLines: 3,
                    decoration: InputDecoration(
                      labelText: 'Précisions concernant votre commande',
                      alignLabelWithHint: true,
                      hintText: item.isTraining
                          ? 'Noms des participants, questions…'
                          : 'Couleur, taille, texte, noms, modèle, autres instructions…',
                    ),
                  ),
                  if (!item.isTraining) ...[
                    const SizedBox(height: 8),
                    if (!_showOptions)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _showOptions = true),
                          icon: const Icon(Icons.tune),
                          label: const Text('Préciser : dimensions, couleur, taille, texte…'),
                        ),
                      )
                    else
                      for (final e in itemOptionLabels.entries)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: TextField(
                            controller: _opt[e.key],
                            maxLines: e.key == 'texte' || e.key == 'autres' ? 3 : 1,
                            minLines: 1,
                            decoration: InputDecoration(
                              labelText: e.value,
                              hintText: e.key == 'dimensions' ? 'ex. 200 × 100 cm' : null,
                            ),
                          ),
                        ),
                  ],
                  if (item.acceptsFile || item.requiresFile) ...[
                    const SizedBox(height: 12),
                    if (_fileUrl.isNotEmpty)
                      InputChip(
                        avatar: const Icon(Icons.insert_drive_file_outlined),
                        label: Text(_fileName),
                        onDeleted: () => setState(() {
                          _fileUrl = '';
                          _fileName = '';
                        }),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: _uploading ? null : _attach,
                        icon: _uploading
                            ? const SizedBox(
                                width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.attach_file),
                        label: Text(item.requiresFile
                            ? 'Joindre un fichier (obligatoire) : logo, photo, PDF…'
                            : 'Joindre un fichier : logo, photo, PDF…'),
                      ),
                    const Text('Vous pourrez aussi envoyer d\'autres fichiers dans la discussion de la commande.',
                        style: TextStyle(color: Colors.black54, fontSize: 12.5)),
                  ],
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _ask,
                        icon: const Icon(Icons.chat_bubble_outline),
                        label: const Text('Discuter de ce service'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _call,
                      icon: const Icon(Icons.call),
                      label: const Text('Appeler'),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE6EAE4))),
          ),
          child: FilledButton.icon(
            onPressed: item.canOrder ? _add : null,
            icon: Icon(item.onQuote
                ? Icons.request_quote_outlined
                : Icons.add_shopping_cart_rounded),
            label: Text(!item.canOrder
                ? (item.isFull
                    ? (item.isTraining ? 'Formation complète' : 'Complet')
                    : 'Indisponible')
                : item.onQuote
                    ? 'Demander un devis'
                    : item.isTraining
                        ? 'Réserver ma place'
                        : 'Ajouter au panier'),
          ),
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Icon(icon, size: 20, color: AppConfig.green),
          const SizedBox(width: 8),
          Text('$label : ', style: const TextStyle(color: Colors.black54)),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  Widget _qtyButton(IconData icon, VoidCallback? onTap) => Material(
        color: onTap == null ? const Color(0xFFF0F2EE) : AppConfig.paleGreen,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon,
                color: onTap == null ? Colors.black26 : AppConfig.green),
          ),
        ),
      );
}
