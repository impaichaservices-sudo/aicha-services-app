import 'package:flutter/material.dart';

import '../../services/festive.dart';
import '../../utils.dart';
import '../../widgets/festive_banner.dart';

/// Super Admin : messages et décorations de fête de l'accueil client.
class FestiveSettingsScreen extends StatefulWidget {
  const FestiveSettingsScreen({super.key});

  @override
  State<FestiveSettingsScreen> createState() => _FestiveSettingsScreenState();
}

class _FestiveSettingsScreenState extends State<FestiveSettingsScreen> {
  FestiveConfig? _cfg;
  final Map<String, TextEditingController> _msg = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    Festive.config().first.then((c) {
      if (!mounted) return;
      setState(() {
        _cfg = c;
        for (final f in festivals) {
          _msg[f.id] = TextEditingController(text: c.messageOf(f));
        }
      });
    }).catchError((Object e) {
      if (mounted) setState(() => _cfg = const FestiveConfig());
    });
  }

  @override
  void dispose() {
    for (final c in _msg.values) {
      c.dispose();
    }
    super.dispose();
  }

  FestiveConfig _edited() {
    final c = _cfg!;
    final messages = <String, String>{};
    for (final f in festivals) {
      final t = _msg[f.id]?.text.trim() ?? '';
      if (t.isNotEmpty && t != f.message) messages[f.id] = t;
    }
    return FestiveConfig(mode: c.mode, messages: messages, dates: c.dates, disabled: c.disabled);
  }

  void _set({String? mode, Map<String, String>? dates, Set<String>? disabled}) {
    final c = _edited();
    setState(() => _cfg = FestiveConfig(
          mode: mode ?? c.mode,
          messages: c.messages,
          dates: dates ?? c.dates,
          disabled: disabled ?? c.disabled,
        ));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Festive.save(_edited());
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Fêtes enregistrées ✅')));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Future<void> _pickDate(Festival f) async {
    final c = _edited();
    final next = c.nextDay(f) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: next,
      firstDate: DateTime(DateTime.now().year - 1),
      lastDate: DateTime(DateTime.now().year + 3),
      helpText: f.id == 'ramadan' ? 'Premier jour du Ramadan' : 'Jour de la fête',
    );
    if (picked == null) return;
    final dates = Map<String, String>.from(c.dates)
      ..['${f.id}_${picked.year}'] =
          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    _set(dates: dates);
  }

  void _resetDate(Festival f, int year) {
    final dates = Map<String, String>.from(_edited().dates)..remove('${f.id}_$year');
    _set(dates: dates);
  }

  @override
  Widget build(BuildContext context) {
    final c = _cfg;
    return Scaffold(
      appBar: AppBar(title: const Text('Fêtes et décorations')),
      bottomNavigationBar: c == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_rounded),
                  label: Text(_saving ? 'Enregistrement…' : 'Enregistrer'),
                ),
              ),
            ),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              const Text(
                'Pendant chaque fête, l\'accueil des clients affiche une carte décorée avec vos vœux. '
                'La grande carte de vœux s\'ouvre une seule fois par fête sur chaque téléphone.',
              ),
              const SizedBox(height: 16),
              _modeCard(c),
              const SizedBox(height: 16),
              _nowCard(c),
              const SizedBox(height: 20),
              const Text('Toutes les fêtes',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              const Text('Les dates des fêtes musulmanes sont approximatives (± 1 jour selon la lune) : '
                  'corrigez-les dès que la date officielle est annoncée.',
                  style: TextStyle(color: Colors.black54)),
              const SizedBox(height: 8),
              for (final f in festivals) _festivalTile(c, f),
              const SizedBox(height: 40),
            ]),
    );
  }

  Widget _modeCard(FestiveConfig c) {
    final forced = c.mode != 'auto' && c.mode != 'off';
    return Card(
      child: Column(children: [
        RadioListTile<String>(
          value: 'auto',
          groupValue: forced ? 'force' : c.mode,
          onChanged: (_) => _set(mode: 'auto'),
          title: const Text('Automatique', style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: const Text('La bonne fête s\'affiche toute seule, selon la date.'),
        ),
        RadioListTile<String>(
          value: 'force',
          groupValue: forced ? 'force' : c.mode,
          onChanged: (_) => _set(mode: festivals.first.id),
          title: const Text('Afficher une fête précise', style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: forced
              ? DropdownButton<String>(
                  isExpanded: true,
                  value: c.mode,
                  items: [
                    for (final f in festivals)
                      DropdownMenuItem(value: f.id, child: Text('${f.emoji}  ${f.name}')),
                  ],
                  onChanged: (v) => _set(mode: v),
                )
              : const Text('Par exemple pour tester, ou si la date a changé.'),
        ),
        RadioListTile<String>(
          value: 'off',
          groupValue: forced ? 'force' : c.mode,
          onChanged: (_) => _set(mode: 'off'),
          title: const Text('Désactivé', style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: const Text('Aucune décoration de fête.'),
        ),
      ]),
    );
  }

  Widget _nowCard(FestiveConfig c) {
    final e = _edited();
    final f = Festive.current(e);
    if (f == null) {
      return const Card(
        child: ListTile(
          leading: Icon(Icons.event_available_rounded),
          title: Text('Aucune fête aujourd\'hui'),
          subtitle: Text('Les clients voient l\'accueil normal.'),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Ce que voient les clients aujourd\'hui',
          style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      FestiveCard(
        festival: f,
        message: e.messageOf(f),
        onTap: () => showFestiveGreeting(context, f, e.messageOf(f)),
      ),
    ]);
  }

  Widget _festivalTile(FestiveConfig c, Festival f) {
    final next = c.nextDay(f);
    final on = !c.disabled.contains(f.id);
    final fixed = next != null && c.dates.containsKey('${f.id}_${next.year}');
    return Card(
      child: ExpansionTile(
        leading: Text(f.emoji, style: const TextStyle(fontSize: 28)),
        title: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(next == null
            ? 'Date à fixer'
            : 'Prochaine date : ${_date(next)}${f.lunar ? (fixed ? ' (corrigée)' : ' (approximative)') : ''}'),
        trailing: Switch(
          value: on,
          onChanged: (v) {
            final d = Set<String>.from(c.disabled);
            v ? d.remove(f.id) : d.add(f.id);
            _set(disabled: d);
          },
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          TextField(
            controller: _msg[f.id],
            maxLines: 4,
            maxLength: 400,
            decoration: InputDecoration(
              labelText: 'Message : ${f.greetingFor(DateTime.now())}',
              border: const OutlineInputBorder(),
            ),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () => showFestiveGreeting(context, f, _msg[f.id]!.text.trim().isEmpty
                  ? f.message
                  : _msg[f.id]!.text.trim()),
              icon: const Icon(Icons.visibility_rounded),
              label: const Text('Aperçu'),
            ),
            OutlinedButton.icon(
              onPressed: () => _msg[f.id]!.text = f.message,
              icon: const Icon(Icons.restart_alt_rounded),
              label: const Text('Message d\'origine'),
            ),
            if (f.lunar)
              OutlinedButton.icon(
                onPressed: () => _pickDate(f),
                icon: const Icon(Icons.edit_calendar_rounded),
                label: const Text('Corriger la date'),
              ),
            if (f.lunar && fixed)
              TextButton(
                onPressed: () => _resetDate(f, next!.year),
                child: const Text('Date automatique'),
              ),
          ]),
        ],
      ),
    );
  }
}
