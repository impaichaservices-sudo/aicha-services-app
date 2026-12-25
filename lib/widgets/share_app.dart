import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../utils.dart';

/// Message d'invitation à installer l'application.
String appInviteText([String name = '']) =>
    'Bonjour${name.isEmpty ? '' : ' $name'} 👋\n'
    'Retrouvez ${AppConfig.shortName} dans votre téléphone : catalogue, commandes, '
    'suivi en direct et discussion avec la boutique.\n\n'
    '📲 Android, iPhone ou ordinateur :\n'
    '${AppConfig.downloadPageUrl}';

/// Ouvre WhatsApp avec l'invitation. Sans numéro : on le demande
/// (laisser vide pour choisir le contact dans WhatsApp).
Future<void> sendAppByWhatsApp(BuildContext context,
    {String phone = '', String name = ''}) async {
  var to = phone;
  if (to.isEmpty) {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Envoyer l\'application'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: c,
            keyboardType: TextInputType.phone,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Numéro WhatsApp du client',
              hintText: 'ex. 76 00 00 00',
            ),
          ),
          const SizedBox(height: 8),
          const Text('Laissez vide pour choisir le contact dans WhatsApp.',
              style: TextStyle(fontSize: 12.5, color: Colors.black54)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(d, true),
            icon: const Icon(Icons.send_rounded),
            label: const Text('WhatsApp'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    to = c.text.trim();
  }
  final text = appInviteText(name);
  final uri = to.replaceAll(RegExp(r'\D'), '').isEmpty
      ? Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}')
      : whatsappUri(to, text);
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
