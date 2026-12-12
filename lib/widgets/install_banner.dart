import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../platform/web_tools.dart';

/// Site web : invitation à installer l'application (Android, iPhone ou ordinateur).
class InstallBanner extends StatefulWidget {
  const InstallBanner({super.key});

  @override
  State<InstallBanner> createState() => _InstallBannerState();
}

class _InstallBannerState extends State<InstallBanner> {
  bool _hidden = !kIsWeb || webGetItem('install_banner_hidden') == '1';

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    final ua = webUserAgent();
    final android = ua.contains('android');
    final ios = ua.contains('iphone') || ua.contains('ipad');
    final (IconData icon, String title, String text) = android
        ? (Icons.android_rounded, 'Installez l\'application Android',
            'Plus rapide, avec notifications et appels.')
        : ios
            ? (Icons.ios_share_rounded, 'Ajoutez-nous sur votre iPhone',
                'Touchez Partager ⬆️ puis « Sur l\'écran d\'accueil ».')
            : (Icons.install_desktop_rounded, 'Installez sur votre ordinateur',
                'Cliquez sur l\'icône « Installer » à droite de la barre d\'adresse.');
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F7EF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD7E2D7)),
      ),
      child: Row(children: [
        Icon(icon, color: AppConfig.green),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(text, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
          ]),
        ),
        if (android)
          FilledButton(
            onPressed: () => launchUrl(Uri.parse(AppConfig.androidApkUrl),
                webOnlyWindowName: '_self'),
            child: const Text('Télécharger'),
          ),
        IconButton(
          tooltip: 'Masquer',
          icon: const Icon(Icons.close, size: 18),
          onPressed: () {
            webSetItem('install_banner_hidden', '1');
            setState(() => _hidden = true);
          },
        ),
      ]),
    );
  }
}
