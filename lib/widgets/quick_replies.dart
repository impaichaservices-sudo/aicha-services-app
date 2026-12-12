import 'package:flutter/material.dart';

import '../services/commerce_service.dart';

/// Réponses toutes prêtes pour l'équipe (modifiables, gardées sur l'appareil).
const defaultQuickReplies = [
  'Bonjour 👋 Merci de nous avoir contactés. Comment pouvons-nous vous aider ?',
  'Pouvez-vous nous envoyer votre logo ou votre maquette (photo ou PDF) ?',
  'Quelles dimensions et quelle quantité souhaitez-vous ?',
  'Votre devis est prêt, vous pouvez le voir dans votre commande.',
  'Votre maquette est prête : ouvrez la commande pour la valider.',
  'Votre commande est en cours d\'impression.',
  'Votre commande est prête ✅ Vous pouvez passer la récupérer.',
  'Nous sommes ouverts du lundi au samedi. À bientôt !',
  'Merci pour votre confiance 🙏',
];

class QuickReplies {
  static Future<List<String>> load() async {
    final m = await Commerce.localGet('quick_replies');
    final l = m?['list'];
    return l is List ? l.map((e) => '$e').toList() : List.of(defaultQuickReplies);
  }

  static Future<void> save(List<String> l) => Commerce.localSet('quick_replies', {'list': l});
}

/// Feuille du bas : toucher une réponse la met dans la zone de texte.
Future<String?> pickQuickReply(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _QuickSheet(),
    );

class _QuickSheet extends StatefulWidget {
  const _QuickSheet();

  @override
  State<_QuickSheet> createState() => _QuickSheetState();
}

class _QuickSheetState extends State<_QuickSheet> {
  List<String>? _list;
  bool _edit = false;

  @override
  void initState() {
    super.initState();
    QuickReplies.load().then((l) => mounted ? setState(() => _list = l) : null);
  }

  Future<void> _add() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Nouvelle réponse rapide'),
        content: TextField(controller: c, maxLines: 4, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Ajouter')),
        ],
      ),
    );
    if (ok != true || c.text.trim().isEmpty) return;
    setState(() => _list = [...?_list, c.text.trim()]);
    await QuickReplies.save(_list!);
  }

  @override
  Widget build(BuildContext context) {
    final l = _list;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              const Expanded(
                child: Text('Réponses rapides',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              ),
              TextButton(
                onPressed: () => setState(() => _edit = !_edit),
                child: Text(_edit ? 'Terminé' : 'Modifier'),
              ),
            ]),
          ),
          Expanded(
            child: l == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(children: [
                    for (var i = 0; i < l.length; i++)
                      ListTile(
                        leading: const Icon(Icons.bolt_rounded, color: Color(0xFFF9A825)),
                        title: Text(l[i]),
                        trailing: _edit
                            ? IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  setState(() => l.removeAt(i));
                                  await QuickReplies.save(l);
                                },
                              )
                            : null,
                        onTap: _edit ? null : () => Navigator.pop(context, l[i]),
                      ),
                    if (_edit)
                      ListTile(
                        leading: const Icon(Icons.add),
                        title: const Text('Ajouter une réponse'),
                        onTap: _add,
                      ),
                  ]),
          ),
        ]),
      ),
    );
  }
}
