import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/shop.dart';
import '../models/shop_settings.dart';
import '../services/commerce_service.dart';
import '../services/db.dart';
import '../services/session.dart';
import '../widgets/login_gate.dart';
import 'catalog_screen.dart';

/// Boutique choisie par un visiteur sans compte (gardée sur l'appareil).
class GuestPrefs {
  static final shop = ValueNotifier<String>('');
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final m = await Commerce.localGet('guest');
      shop.value = '${m?['shopId'] ?? ''}';
    } catch (_) {}
  }

  static Future<void> setShop(String id) async {
    shop.value = id;
    try {
      await Commerce.localSet('guest', {'shopId': id});
    } catch (_) {}
  }
}

/// Visiteur sans compte : il parcourt le catalogue comme sur un site
/// marchand ; la connexion est demandée seulement pour commander ou écrire.
class GuestHomeScreen extends StatefulWidget {
  const GuestHomeScreen({super.key});

  @override
  State<GuestHomeScreen> createState() => _GuestHomeScreenState();
}

class _GuestHomeScreenState extends State<GuestHomeScreen> {
  late final Stream<List<Shop>> _shops = Db.allShops();
  late final Stream<ShopSettings> _settings = Db.settings();

  @override
  void initState() {
    super.initState();
    GuestPrefs.load();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: GuestPrefs.shop,
      builder: (context, guestShop, _) => StreamBuilder<List<Shop>>(
        stream: _shops,
        builder: (context, shopsSnap) => StreamBuilder<ShopSettings>(
          stream: _settings,
          builder: (context, setSnap) {
            final session = Session(
              uid: '',
              user: null,
              isSuper: false,
              staff: null,
              shops: (shopsSnap.data ?? const <Shop>[]).where((s) => s.active).toList(),
              settings: setSnap.data ?? const ShopSettings(),
              guestShopId: guestShop,
            );
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) context.read<SessionNotifier>().set(session);
            });
            return CatalogScreen(
              onOpenChat: () => requireLogin(
                  context, 'Créez un compte ou connectez-vous pour discuter avec la boutique.'),
            );
          },
        ),
      ),
    );
  }
}
