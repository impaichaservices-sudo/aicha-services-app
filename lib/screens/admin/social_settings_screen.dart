import 'package:flutter/material.dart';

import '../../services/social_links.dart';
import '../../widgets/social_row.dart';

/// Super Admin : liens des réseaux sociaux affichés sur l'accueil client.
class SocialSettingsScreen extends StatefulWidget {
  const SocialSettingsScreen({super.key});

  @override
  State<SocialSettingsScreen> createState() => _SocialSettingsScreenState();
}

class _SocialSettingsScreenState extends State<SocialSettingsScreen> {
  final Map<String, TextEditingController> _c = {
    for (final k in SocialLinks.keys) k: TextEditingController(),
  };
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    SocialLinks.watch().first.then((m) {
      if (!mounted) return;
      setState(() {
        for (final k in SocialLinks.keys) {
          _c[k]!.text = m[k] ?? '';
        }
        _loaded = true;
      });
    }).catchError((Object _) {
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final m = {for (final k in SocialLinks.keys) k: SocialLinks.normalize(_c[k]!.text)};
    try {
      await SocialLinks.save(m);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Réseaux enregistrés.')));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Échec de l\'enregistrement : $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Réseaux sociaux')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('Colle le lien de chaque page. Laisse vide pour cacher le bouton.'),
                const SizedBox(height: 16),
                for (final k in SocialLinks.keys) ...[
                  TextField(
                    controller: _c[k],
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: SocialLinks.labels[k],
                      hintText: k == 'whatsapp' ? 'https://wa.me/223…' : 'https://…',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Enregistrement…' : 'Enregistrer'),
                ),
                const SizedBox(height: 24),
                const Text('Aperçu (liens enregistrés) :'),
                const SocialRow(),
              ],
            ),
    );
  }
}
