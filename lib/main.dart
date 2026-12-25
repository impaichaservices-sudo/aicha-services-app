import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config.dart';
import 'firebase_options.dart';
import 'nav.dart';
import 'screens/guest_home_screen.dart';
import 'screens/home_screen.dart';
import 'services/auth_service.dart';
import 'services/crash_report.dart';
import 'services/notify_service.dart';
import 'services/session.dart';
import 'state/cart.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!DefaultFirebaseOptions.isConfigured) {
    runApp(const _NotConfiguredApp());
    return;
  }
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  CrashReport.init(); // erreurs envoyées au Super Admin
  // Données gardées sur le téléphone : l'application marche sans connexion.
  FirebaseFirestore.instance.settings =
      const Settings(persistenceEnabled: true, cacheSizeBytes: 200 * 1024 * 1024);
  if (!AppConfig.isWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
  }
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => Cart()),
        ChangeNotifierProvider(create: (_) => SessionNotifier()),
      ],
      child: const ShopApp(),
    ),
  );
}

ThemeData _theme() => buildTheme();

class ShopApp extends StatelessWidget {
  const ShopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: messengerKey,
      title: AppConfig.shortName,
      debugShowCheckedModeBanner: false,
      theme: _theme(),
      // Site web : s'adapte à toutes les tailles d'écran (téléphone, tablette,
      // ordinateur). Sur très grand écran, le contenu reste centré et lisible.
      builder: AppConfig.isWeb
          ? (context, child) => LayoutBuilder(
                builder: (context, c) => c.maxWidth <= 1280
                    ? child!
                    : ColoredBox(
                        color: const Color(0xFFE3EAE3),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1280),
                            child: Material(elevation: 2, child: child),
                          ),
                        ),
                      ),
              )
          : null,
      home: StreamBuilder<User?>(
        stream: AuthService.changes,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          final user = snap.data;
          if (user == null) return const GuestHomeScreen();
          return HomeScreen(key: ValueKey(user.uid), uid: user.uid);
        },
      ),
    );
  }
}

class _NotConfiguredApp extends StatelessWidget {
  const _NotConfiguredApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: _theme(),
      home: const Scaffold(
        body: Padding(
          padding: EdgeInsets.all(24),
          child: Center(
            child: Text(
              'Firebase n\'est pas configuré.\n\n'
              'Ajoutez les secrets FIREBASE_* dans GitHub '
              '(voir le README), puis relancez la compilation.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
