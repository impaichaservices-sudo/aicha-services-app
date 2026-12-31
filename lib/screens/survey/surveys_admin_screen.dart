import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config.dart';
import '../../models/survey.dart';
import '../../services/session.dart';
import '../../services/survey_service.dart';

/// Super Admin / responsable : liste des sondages, partage du lien, résultats.
class SurveysAdminScreen extends StatelessWidget {
  const SurveysAdminScreen({super.key});

  static Future<void> share(BuildContext context, Survey sv) async {
    final text = 'Bonjour ! AÏCHA SERVICES aimerait connaître votre avis pour mieux vous servir '
        '(1 minute) : ${Surveys.link(sv.id)}';
    final ok = await launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}'),
        mode: LaunchMode.externalApplication);
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Message copié : collez-le dans WhatsApp.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sondages clients')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SurveyFormScreen())),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nouveau sondage'),
      ),
      body: StreamBuilder<List<Survey>>(
        stream: Surveys.all(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text('Lecture impossible : vérifiez les règles Firebase.'));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final l = snap.data!;
          if (l.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Aucun sondage. Touchez « Nouveau sondage » : un modèle de satisfaction est prêt.',
                    textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              for (final sv in l)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(
                          child: Text(sv.title,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
                        Switch(value: sv.active, onChanged: (v) => Surveys.setActive(sv.id, v)),
                      ]),
                      Text(
                          '${sv.questions.length} question${sv.questions.length > 1 ? 's' : ''} • '
                          '${sv.active ? 'ouvert aux réponses' : 'fermé'}',
                          style: const TextStyle(color: AppConfig.muted, fontSize: 13)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 4, children: [
                        TextButton.icon(
                          onPressed: sv.active ? () => share(context, sv) : null,
                          icon: const Icon(Icons.share_rounded, size: 18),
                          label: const Text('Envoyer le lien'),
                        ),
                        TextButton.icon(
                          onPressed: () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => SurveyResultsScreen(survey: sv))),
                          icon: const Icon(Icons.bar_chart_rounded, size: 18),
                          label: const Text('Résultats'),
                        ),
                        TextButton.icon(
                          onPressed: () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => SurveyFormScreen(survey: sv))),
                          icon: const Icon(Icons.edit_rounded, size: 18),
                          label: const Text('Modifier'),
                        ),
                      ]),
                    ]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _QEdit {
  String id;
  String type;
  final TextEditingController label;
  final TextEditingController options;
  _QEdit(this.id, this.type, String l, List<String> o)
      : label = TextEditingController(text: l),
        options = TextEditingController(text: o.join('\n'));
}

class SurveyFormScreen extends StatefulWidget {
  final Survey? survey;
  const SurveyFormScreen({super.key, this.survey});

  @override
  State<SurveyFormScreen> createState() => _SurveyFormScreenState();
}

class _SurveyFormScreenState extends State<SurveyFormScreen> {
  late final TextEditingController _title;
  late final TextEditingController _intro;
  final List<_QEdit> _q = [];
  bool _active = true;
  bool _saving = false;
  int _seq = 0;

  String _newId() => 'q${DateTime.now().millisecondsSinceEpoch}_${_seq++}';

  @override
  void initState() {
    super.initState();
    final sv = widget.survey;
    _title = TextEditingController(text: sv?.title ?? 'Votre avis sur AÏCHA SERVICES');
    _intro = TextEditingController(
        text: sv?.intro ?? 'Une minute pour nous aider à mieux vous servir. Merci !');
    _active = sv?.active ?? true;
    if (sv != null) {
      for (final q in sv.questions) {
        _q.add(_QEdit(q.id, q.type, q.label, q.options));
      }
    } else {
      _template();
    }
  }

  void _template() {
    _q
      ..clear()
      ..addAll([
        _QEdit(_newId(), 'stars', 'Êtes-vous satisfait de la qualité de nos impressions ?', const []),
        _QEdit(_newId(), 'stars', 'Comment trouvez-vous l\'accueil de notre équipe ?', const []),
        _QEdit(_newId(), 'choice', 'Nos délais de livraison sont…',
            const ['Rapides', 'Corrects', 'Trop longs']),
        _QEdit(_newId(), 'choice', 'Nos prix sont…', const ['Abordables', 'Corrects', 'Trop chers']),
        _QEdit(_newId(), 'choice', 'Recommanderiez-vous AÏCHA SERVICES à un proche ?',
            const ['Oui', 'Peut-être', 'Non']),
        _QEdit(_newId(), 'text', 'Que devrions-nous améliorer ?', const []),
      ]);
  }

  @override
  void dispose() {
    _title.dispose();
    _intro.dispose();
    for (final q in _q) {
      q.label.dispose();
      q.options.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final qs = <SurveyQuestion>[];
    for (final e in _q) {
      final label = e.label.text.trim();
      if (label.isEmpty) continue;
      final opts = e.options.text
          .split(RegExp(r'[\n,;]'))
          .map((x) => x.trim())
          .where((x) => x.isNotEmpty)
          .take(10)
          .toList();
      if (e.type == 'choice' && opts.length < 2) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('« $label » : mettez au moins 2 choix, un par ligne.')));
        return;
      }
      qs.add(SurveyQuestion(id: e.id, type: e.type, label: label, options: opts));
    }
    if (_title.text.trim().isEmpty || qs.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Donnez un titre et au moins une question.')));
      return;
    }
    final s = sessionOf(context, listen: false);
    setState(() => _saving = true);
    try {
      final id = await Surveys.save(
        id: widget.survey?.id,
        title: _title.text,
        intro: _intro.text,
        questions: qs.take(20).toList(),
        active: _active,
        shopId: s.managedShopId ?? (s.shops.isNotEmpty ? s.shops.first.id : 'main'),
        uid: s.uid,
      );
      if (!mounted) return;
      if (widget.survey == null && _active) {
        final sv = Survey(
            id: id,
            title: _title.text.trim(),
            intro: _intro.text.trim(),
            questions: qs,
            active: true,
            createdAt: DateTime.now(),
            shopId: 'main');
        final send = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Sondage créé'),
            content: SelectableText('Lien à envoyer à vos clients :\n${Surveys.link(id)}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Plus tard')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Envoyer sur WhatsApp')),
            ],
          ),
        );
        if (send == true && mounted) await SurveysAdminScreen.share(context, sv);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Enregistrement refusé : $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer ce sondage ?'),
        content: const Text('Le sondage et toutes ses réponses seront effacés définitivement.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    await Surveys.delete(widget.survey!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.survey == null ? 'Nouveau sondage' : 'Modifier le sondage'),
        actions: [
          if (widget.survey != null)
            IconButton(tooltip: 'Supprimer', onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Titre')),
          const SizedBox(height: 12),
          TextField(
              controller: _intro,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Petit texte d\'accueil')),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _active,
            onChanged: (v) => setState(() => _active = v),
            title: const Text('Ouvert aux réponses'),
          ),
          if (widget.survey == null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(_template),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('Remettre le modèle « satisfaction client »'),
              ),
            ),
          const Divider(height: 24),
          for (var i = 0; i < _q.length; i++) _qCard(i),
          OutlinedButton.icon(
            onPressed: _q.length >= 20
                ? null
                : () => setState(() => _q.add(_QEdit(_newId(), 'stars', '', const []))),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Ajouter une question'),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Enregistrement…' : 'Enregistrer')),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _qCard(int i) {
    final q = _q[i];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(children: [
          Row(children: [
            Text('Question ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800)),
            const Spacer(),
            DropdownButton<String>(
              value: q.type,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: 'stars', child: Text('Étoiles')),
                DropdownMenuItem(value: 'choice', child: Text('Choix')),
                DropdownMenuItem(value: 'text', child: Text('Réponse libre')),
              ],
              onChanged: (v) => setState(() => q.type = v ?? q.type),
            ),
            IconButton(
              tooltip: 'Retirer',
              onPressed: () => setState(() => _q.removeAt(i)),
              icon: const Icon(Icons.close_rounded),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(children: [
              TextField(controller: q.label, decoration: const InputDecoration(labelText: 'La question')),
              if (q.type == 'choice') ...[
                const SizedBox(height: 8),
                TextField(
                  controller: q.options,
                  maxLines: 4,
                  minLines: 2,
                  decoration: const InputDecoration(labelText: 'Les choix (un par ligne)'),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class SurveyResultsScreen extends StatelessWidget {
  final Survey survey;
  const SurveyResultsScreen({super.key, required this.survey});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Résultats')),
      body: StreamBuilder<List<SurveyResponse>>(
        stream: Surveys.responses(survey.id),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text('Lecture impossible : vérifiez les règles Firebase.'));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final r = snap.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(survey.title,
                  style: const TextStyle(fontFamily: AppConfig.headFont, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('${r.length} réponse${r.length > 1 ? 's' : ''}',
                  style: const TextStyle(color: AppConfig.muted)),
              const SizedBox(height: 12),
              if (r.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Text('Pas encore de réponse. Envoyez le lien à vos clients sur WhatsApp.',
                      textAlign: TextAlign.center),
                ),
              if (r.isNotEmpty)
                for (var i = 0; i < survey.questions.length; i++) _block(i, survey.questions[i], r),
            ],
          );
        },
      ),
    );
  }

  Widget _block(int i, SurveyQuestion q, List<SurveyResponse> r) {
    final vals = r.map((x) => x.answers[q.id]).where((v) => v != null).toList();
    Widget body;
    if (q.type == 'stars') {
      final nums = vals.map((v) => v is num ? v.toDouble() : double.tryParse('$v')).whereType<double>().toList();
      final avg = nums.isEmpty ? 0.0 : nums.reduce((a, b) => a + b) / nums.length;
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(nums.isEmpty ? '—' : avg.toStringAsFixed(1).replaceAll('.', ','),
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
          const Text(' / 5', style: TextStyle(color: AppConfig.muted, fontSize: 16)),
          const SizedBox(width: 10),
          for (var n = 1; n <= 5; n++)
            Icon(n <= avg.round() ? Icons.star_rounded : Icons.star_outline_rounded,
                color: const Color(0xFFF5B301)),
        ]),
        for (var n = 5; n >= 1; n--) _bar('$n ★', nums.where((v) => v.round() == n).length, nums.length),
      ]);
    } else if (q.type == 'choice') {
      body = Column(children: [
        for (final o in q.options) _bar(o, vals.where((v) => v == o).length, vals.length),
      ]);
    } else {
      final texts = vals.map((v) => '$v').where((t) => t.trim().isNotEmpty).toList();
      body = texts.isEmpty
          ? const Text('Aucun commentaire.', style: TextStyle(color: AppConfig.muted))
          : Column(children: [
              for (final t in texts.take(100))
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFF4F6F4), borderRadius: BorderRadius.circular(12)),
                  child: Text('« $t »'),
                ),
            ]);
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${i + 1}. ${q.label}', style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          body,
        ]),
      ),
    );
  }

  Widget _bar(String label, int n, int total) {
    final p = total == 0 ? 0.0 : n / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 96, child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis)),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: p,
              minHeight: 12,
              backgroundColor: AppConfig.line,
              color: AppConfig.green,
            ),
          ),
        ),
        SizedBox(
            width: 70,
            child: Text('${(p * 100).round()} % ($n)', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
      ]),
    );
  }
}
