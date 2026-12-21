import 'package:flutter/material.dart';

import '../config.dart';
import '../models/app_user.dart';
import '../models/direct_order.dart';
import '../models/order.dart';
import '../services/db.dart';
import '../services/file_service.dart';
import '../utils.dart';

const _stepIcons = {
  'recue': Icons.receipt_long_rounded,
  'rdv': Icons.event_available_rounded,
  'affectee': Icons.person_pin_rounded,
  'conception': Icons.brush_rounded,
  'maquette_envoyee': Icons.send_rounded,
  'attente_validation': Icons.hourglass_top_rounded,
  'maquette_validee': Icons.verified_rounded,
  'production': Icons.print_rounded,
  'controle': Icons.fact_check_rounded,
  'nouvelle': Icons.receipt_long_rounded,
  'confirmee': Icons.thumb_up_alt_rounded,
  'attente': Icons.hourglass_top_rounded,
  'attente_production': Icons.pending_actions_rounded,
  'en_cours': Icons.print_rounded,
  'termine': Icons.task_alt_rounded,
  'prete': Icons.inventory_2_rounded,
  'livree': Icons.check_circle_rounded,
};

const _stepHelp = {
  'nouvelle': 'Nous avons reçu votre commande.',
  'confirmee': 'La boutique a confirmé votre commande.',
  'attente': 'En attente de votre paiement ou de votre validation, si nécessaire.',
  'attente_production': 'Confirmée, elle attend son tour en production.',
  'en_cours': 'Réalisation en cours (conception, impression…).',
  'termine': 'Travail terminé, contrôle et emballage.',
  'prete': 'Votre commande vous attend.',
  'livree': 'Livrée ou retirée. Merci !',
};

String _dm(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Suivi en étapes, avec l'heure de chaque étape et la date prévue.
class OrderTimeline extends StatelessWidget {
  final ShopOrder order;
  const OrderTimeline({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    final o = order;
    if (o.status == 'annulee') {
      return const Card(
        child: ListTile(
          leading: Icon(Icons.cancel_outlined, color: Color(0xFFC62828)),
          title: Text('Commande annulée'),
        ),
      );
    }
    final steps = o.steps;
    final current = o.status == 'modif'
        ? steps.indexOf('maquette_envoyee')
        : steps.indexOf(o.status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(
              child: Text('Suivi de la commande',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            ),
            if (o.due != null)
              Chip(
                visualDensity: VisualDensity.compact,
                backgroundColor: o.late ? const Color(0xFFFFEBEE) : const Color(0xFFF1F7EF),
                avatar: Icon(Icons.event_rounded,
                    size: 16, color: o.late ? const Color(0xFFC62828) : AppConfig.green),
                label: Text(
                  o.late ? 'Prévue le ${_dm(o.due!)} (en retard)' : 'Prévue le ${_dm(o.due!)}',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          if (o.status == 'modif')
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('✏️ Modification de la maquette demandée : une nouvelle version arrive.',
                  style: TextStyle(color: Color(0xFFC62828), fontWeight: FontWeight.w700)),
            ),
          for (var i = 0; i < steps.length; i++)
            _Step(
              icon: _stepIcons[steps[i]] ?? Icons.radio_button_checked_rounded,
              title: orderStatusLabels[steps[i]] ?? steps[i],
              help: _stepHelp[steps[i]] ?? directStatusMessages[steps[i]] ?? '',
              time: (steps[i] == 'nouvelle' || steps[i] == 'recue')
                  ? o.createdAt
                  : o.statusTimes[steps[i]],
              done: i <= current,
              current: i == current,
              last: i == steps.length - 1,
            ),
        ]),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final IconData icon;
  final String title;
  final String help;
  final DateTime? time;
  final bool done;
  final bool current;
  final bool last;
  const _Step({
    required this.icon,
    required this.title,
    required this.help,
    required this.time,
    required this.done,
    required this.current,
    required this.last,
  });

  @override
  Widget build(BuildContext context) {
    final color = done ? AppConfig.green : const Color(0xFFBDC6BD);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Column(children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: done ? color : Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 2),
            ),
            child: Icon(icon, size: 17, color: done ? Colors.white : color),
          ),
          if (!last) Expanded(child: Container(width: 2, color: color)),
        ]),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                        fontWeight: current ? FontWeight.w900 : FontWeight.w700,
                        color: done ? AppConfig.black : Colors.black45,
                      )),
                ),
                if (done && time != null)
                  Text(timeLabel(time),
                      style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
              if (current)
                Text(help, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Côté client : voir la maquette et la valider / demander une modification.
class ClientProofCard extends StatefulWidget {
  final ShopOrder order;
  final AppUser me;
  const ClientProofCard({super.key, required this.order, required this.me});

  @override
  State<ClientProofCard> createState() => _ClientProofCardState();
}

class _ClientProofCardState extends State<ClientProofCard> {
  bool _busy = false;

  Future<void> _answer(bool ok) async {
    var comment = '';
    if (!ok) {
      final c = TextEditingController();
      final send = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Que faut-il modifier ?'),
          content: TextField(
            controller: c,
            maxLines: 4,
            maxLength: 500,
            autofocus: true,
            decoration: const InputDecoration(
                hintText: 'Ex. : agrandir le logo, changer la couleur, corriger le numéro…'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Envoyer')),
          ],
        ),
      );
      if (send != true || c.text.trim().isEmpty) return;
      comment = c.text.trim();
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await Db.answerProof(widget.order, ok, comment, widget.me);
      messenger.showSnackBar(SnackBar(
          content: Text(ok
              ? 'Merci ! La boutique lance l\'impression.'
              : 'Demande envoyée. Vous recevrez une nouvelle maquette.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.order.proof!;
    return Card(
      color: p.waiting ? const Color(0xFFFFF8E1) : const Color(0xFFF1F7EF),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            p.waiting
                ? '🎨 Votre maquette est prête : vérifiez-la'
                : (p.approved ? '✅ Maquette validée' : '✏️ Modification demandée'),
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          if (p.toChange && p.comment.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Votre demande : ${p.comment}'),
            const Text('La boutique prépare une nouvelle version.',
                style: TextStyle(color: Colors.black54)),
          ],
          if (p.waiting)
            const Text('Regardez bien les textes, numéros, couleurs et dimensions avant de valider.'),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => FileService.open(p.url, p.name),
            icon: const Icon(Icons.visibility_rounded),
            label: Text('Voir la maquette${p.version > 1 ? ' (version ${p.version})' : ''}'),
          ),
          if (p.waiting) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: _busy ? null : () => _answer(true),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Je valide, vous pouvez imprimer'),
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _answer(false),
              icon: const Icon(Icons.edit_rounded),
              label: const Text('Demander une modification'),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Côté boutique : date prévue et maquette.
class StaffTrackingCard extends StatefulWidget {
  final ShopOrder order;
  final AppUser me;
  final String senderName;
  const StaffTrackingCard({super.key, required this.order, required this.me, required this.senderName});

  @override
  State<StaffTrackingCard> createState() => _StaffTrackingCardState();
}

class _StaffTrackingCardState extends State<StaffTrackingCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await f();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: widget.order.due ?? now.add(const Duration(days: 2)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Date prévue pour le client',
    );
    if (d == null) return;
    await _run(
        () => Db.setDueDate(widget.order, d,
            senderId: widget.me.uid, senderName: widget.senderName),
        'Date envoyée au client.');
  }

  Future<void> _sendProof() async {
    await _run(() async {
      final up = await FileService.pickAndUpload(
        shopId: widget.order.shopId,
        conversationId: Db.orderConversationId(widget.order.id),
      );
      if (up == null) throw Exception('Aucun fichier choisi.');
      await Db.sendProof(widget.order, up.url, up.name,
          senderId: widget.me.uid, senderName: widget.senderName);
    }, 'Maquette envoyée au client.');
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final p = o.proof;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Date prévue et maquette',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.event_rounded,
                color: o.late ? const Color(0xFFC62828) : AppConfig.green),
            title: Text(o.due == null
                ? 'Aucune date prévue'
                : 'Prévue le ${_dm(o.due!)}${o.late ? ' — EN RETARD' : ''}'),
            trailing: TextButton(
                onPressed: _busy || o.isClosed ? null : _pickDate,
                child: Text(o.due == null ? 'Fixer' : 'Changer')),
          ),
          const Divider(),
          if (p == null)
            const Text('Aucune maquette envoyée.', style: TextStyle(color: Colors.black54))
          else ...[
            Row(children: [
              Icon(
                p.approved
                    ? Icons.check_circle_rounded
                    : (p.toChange ? Icons.edit_rounded : Icons.hourglass_top_rounded),
                color: p.approved
                    ? AppConfig.green
                    : (p.toChange ? const Color(0xFFC62828) : const Color(0xFFF9A825)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  p.approved
                      ? 'Validée par le client (v${p.version}) : vous pouvez imprimer.'
                      : (p.toChange
                          ? 'À modifier (v${p.version}) : ${p.comment}'
                          : 'En attente de validation du client (v${p.version}).'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ]),
            TextButton.icon(
              onPressed: () => FileService.open(p.url, p.name),
              icon: const Icon(Icons.visibility_rounded),
              label: const Text('Voir'),
            ),
          ],
          if (!o.isClosed)
            FilledButton.tonalIcon(
              onPressed: _busy ? null : _sendProof,
              icon: const Icon(Icons.upload_file_rounded),
              label: Text(p == null ? 'Envoyer la maquette au client' : 'Envoyer une nouvelle version'),
            ),
        ]),
      ),
    );
  }
}
