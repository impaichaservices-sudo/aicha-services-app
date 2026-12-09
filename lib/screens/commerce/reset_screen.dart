import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../services/reset_service.dart';
import '../../services/session.dart';

/// Super Admin : remettre à zéro les ventes, la caisse et d'autres données d'une boutique.
class ResetScreen extends StatefulWidget {
  final String shopId;
  const ResetScreen({super.key, required this.shopId});

  @override
  State<ResetScreen> createState() => _ResetScreenState();
}

class _ResetScreenState extends State<ResetScreen> {
  late String _shopId = widget.shopId;
  final _keys = <String>{};
  bool _running = false;
  String _step = '';
  Map<String, int>? _done;

  Future<void> _start(Session s) async {
    final shop = s.shopById(_shopId);
    final word = TextEditingController();
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Effacement définitif'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Boutique : ${shop.name}', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final p in resetParts.where((p) => _keys.contains(p.key))) Text('• ${p.title}'),
            const SizedBox(height: 10),
            const Text('Ces données seront supprimées pour toujours. Conseil : téléchargez '
                'd\'abord les rapports PDF dont vous avez besoin.',
                style: TextStyle(color: Color(0xFFC62828))),
            const SizedBox(height: 10),
            TextField(controller: word, decoration: const InputDecoration(labelText: 'Tapez EFFACER')),
            TextField(
                controller: pass,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Votre mot de passe')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC62828)),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Effacer'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (word.text.trim().toUpperCase() != 'EFFACER') {
      messenger.showSnackBar(const SnackBar(content: Text('Mot EFFACER incorrect : rien n\'a été effacé.')));
      return;
    }
    setState(() {
      _running = true;
      _done = null;
      _step = 'Vérification du mot de passe…';
    });
    try {
      await AuthService.confirmPassword(pass.text);
      final done = await ResetService.reset(s, _shopId, Set.of(_keys), (m) {
        if (mounted) setState(() => _step = m);
      });
      if (mounted) setState(() => _done = done);
    } catch (e) {
      messenger.showSnackBar(SnackBar(
          content: Text('Arrêté : ${AuthService.message(e)}. Vérifiez la connexion et recommencez '
              '(ce qui est déjà effacé le reste).')));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    if (!s.isSuper) {
      return Scaffold(
        appBar: AppBar(title: const Text('Réinitialiser')),
        body: const Center(child: Text('Réservé au Super Admin.')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Réinitialiser les données')),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        const Card(
          color: Color(0xFFFFEBEE),
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Text(
              'Pour repartir de zéro (par exemple après les essais). Les comptes, l\'équipe, '
              'les produits, les tarifs et les réglages ne sont pas touchés. '
              'Une connexion internet est nécessaire.',
            ),
          ),
        ),
        if (s.shops.length > 1)
          DropdownButtonFormField<String>(
            value: s.shops.any((x) => x.id == _shopId) ? _shopId : null,
            decoration: const InputDecoration(labelText: 'Boutique'),
            items: [for (final x in s.shops) DropdownMenuItem(value: x.id, child: Text(x.name))],
            onChanged: _running ? null : (v) => setState(() => _shopId = v ?? _shopId),
          ),
        const SizedBox(height: 8),
        for (final p in resetParts)
          CheckboxListTile(
            value: _keys.contains(p.key),
            title: Text(p.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(p.detail),
            onChanged: _running
                ? null
                : (v) => setState(() => v == true ? _keys.add(p.key) : _keys.remove(p.key)),
          ),
        const SizedBox(height: 12),
        if (_running) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(_step),
        ] else
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC62828), minimumSize: const Size.fromHeight(52)),
            onPressed: _keys.isEmpty ? null : () => _start(s),
            icon: const Icon(Icons.delete_forever_rounded),
            label: const Text('Réinitialiser'),
          ),
        if (_done != null) ...[
          const SizedBox(height: 14),
          Card(
            color: const Color(0xFFF1F7EF),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Réinitialisation terminée',
                    style: TextStyle(fontWeight: FontWeight.w900)),
                for (final e in _done!.entries) Text('${e.key} : ${e.value} élément(s) effacé(s)'),
                const SizedBox(height: 6),
                const Text('Les numéros repartent à 1 sur chaque téléphone à sa prochaine connexion.',
                    style: TextStyle(color: Colors.black54)),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}
