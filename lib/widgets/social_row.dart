import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/social_links.dart';

/// « Suivez-nous » : une rangée de boutons vers les réseaux de la boutique.
class SocialRow extends StatelessWidget {
  const SocialRow({super.key});

  static const _icons = {
    'facebook': Icons.facebook,
    'tiktok': Icons.tiktok,
    'instagram': Icons.camera_alt_rounded,
    'youtube': Icons.smart_display_rounded,
    'whatsapp': Icons.chat_rounded,
  };

  static const _colors = {
    'facebook': Color(0xFF1877F2),
    'tiktok': Color(0xFF111111),
    'instagram': Color(0xFFD62976),
    'youtube': Color(0xFFE62117),
    'whatsapp': Color(0xFF25D366),
  };

  Future<void> _open(BuildContext context, String url) async {
    final uri = Uri.tryParse(SocialLinks.normalize(url));
    if (uri == null) return;
    var ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) ok = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Impossible d\'ouvrir le lien.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, String>>(
      stream: SocialLinks.watch(),
      initialData: {
        for (final k in SocialLinks.keys) k: SocialLinks.defaults[k]!,
      },
      builder: (context, snap) {
        final links = snap.data ?? const {};
        final shown = SocialLinks.keys.where((k) => (links[k] ?? '').isNotEmpty).toList();
        if (shown.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
          child: Column(children: [
            const Text('Suivez-nous',
                style: TextStyle(
                    fontFamily: AppConfig.headFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppConfig.black)),
            const SizedBox(height: 4),
            const Text('Nos réalisations et nos offres, chaque semaine',
                style: TextStyle(color: AppConfig.muted, fontSize: 12.5)),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 14,
              runSpacing: 10,
              children: [
                for (final k in shown)
                  Semantics(
                    button: true,
                    label: SocialLinks.labels[k],
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Material(
                        color: _colors[k],
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _open(context, links[k]!),
                          child: SizedBox(
                            width: 50,
                            height: 50,
                            child: Icon(_icons[k], color: Colors.white, size: 26),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(SocialLinks.labels[k]!,
                          style: const TextStyle(fontSize: 11.5, color: AppConfig.muted)),
                    ]),
                  ),
              ],
            ),
          ]),
        );
      },
    );
  }
}
