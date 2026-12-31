import 'package:flutter/material.dart';

import '../../config.dart';
import '../../models/survey.dart';
import '../../services/session.dart';
import '../../services/survey_service.dart';

/// Le client répond au sondage depuis l'application.
class SurveyAnswerScreen extends StatefulWidget {
  final Survey survey;
  const SurveyAnswerScreen({super.key, required this.survey});

  @override
  State<SurveyAnswerScreen> createState() => _SurveyAnswerScreenState();
}

class _SurveyAnswerScreenState extends State<SurveyAnswerScreen> {
  final Map<String, dynamic> _a = {};
  final Map<String, TextEditingController> _text = {};
  bool _sending = false;
  bool _done = false;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _complete => widget.survey.questions
      .where((q) => q.type != 'text')
      .every((q) => _a[q.id] != null);

  Future<void> _send() async {
    final s = sessionOf(context, listen: false);
    for (final e in _text.entries) {
      final t = e.value.text.trim();
      if (t.isNotEmpty) _a[e.key] = t.length > 1000 ? t.substring(0, 1000) : t;
    }
    setState(() => _sending = true);
    try {
      await Surveys.submit(widget.survey.id, Map.of(_a),
          uid: s.isGuest ? null : s.uid, name: s.isGuest ? null : s.me.name);
      if (mounted) setState(() => _done = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Envoi impossible. Vérifiez votre connexion et réessayez.')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _question(int i, SurveyQuestion q) {
    Widget body;
    switch (q.type) {
      case 'stars':
        final v = (_a[q.id] as int?) ?? 0;
        body = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var n = 1; n <= 5; n++)
            IconButton(
              iconSize: 40,
              tooltip: '$n sur 5',
              onPressed: () => setState(() => _a[q.id] = n),
              icon: Icon(n <= v ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: n <= v ? const Color(0xFFF5B301) : AppConfig.muted),
            ),
        ]);
        break;
      case 'choice':
        body = Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in q.options)
            ChoiceChip(
              label: Text(o),
              selected: _a[q.id] == o,
              onSelected: (_) => setState(() => _a[q.id] = o),
            ),
        ]);
        break;
      default:
        final c = _text.putIfAbsent(q.id, () => TextEditingController());
        body = TextField(
          controller: c,
          maxLines: 4,
          maxLength: 1000,
          decoration: const InputDecoration(hintText: 'Votre réponse (facultatif)'),
        );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${i + 1}. ${q.label}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
          const SizedBox(height: 10),
          body,
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sv = widget.survey;
    if (_done) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircleAvatar(
                  radius: 44,
                  backgroundColor: AppConfig.softGreen,
                  child: Icon(Icons.check_rounded, size: 52, color: AppConfig.green)),
              const SizedBox(height: 20),
              const Text('Merci pour votre avis !',
                  style: TextStyle(fontFamily: AppConfig.headFont, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text('Il nous aide à mieux vous servir.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppConfig.muted)),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')),
            ]),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Votre avis')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(sv.title, style: const TextStyle(fontFamily: AppConfig.headFont, fontSize: 21, fontWeight: FontWeight.w800)),
          if (sv.intro.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 8),
              child: Text(sv.intro, style: const TextStyle(color: AppConfig.muted)),
            ),
          const SizedBox(height: 8),
          for (var i = 0; i < sv.questions.length; i++) _question(i, sv.questions[i]),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: (_complete && !_sending) ? _send : null,
            child: Text(_sending ? 'Envoi…' : 'Envoyer mon avis'),
          ),
          if (!_complete)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Répondez aux questions à étoiles et à choix pour envoyer.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppConfig.muted, fontSize: 12.5)),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Carte « Donnez votre avis » de l'accueil client (cachée si déjà répondu).
class SurveyHomeCard extends StatefulWidget {
  const SurveyHomeCard({super.key});

  @override
  State<SurveyHomeCard> createState() => _SurveyHomeCardState();
}

class _SurveyHomeCardState extends State<SurveyHomeCard> {
  final _stream = Surveys.latestActive();
  Set<String> _answered = const {};

  @override
  void initState() {
    super.initState();
    Surveys.answered().then((s) {
      if (mounted) setState(() => _answered = s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    if (s.isSuper || s.isStaff) return const SizedBox.shrink();
    return StreamBuilder<Survey?>(
      stream: _stream,
      builder: (context, snap) {
        final sv = snap.data;
        if (sv == null || _answered.contains(sv.id)) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Material(
            color: AppConfig.softGreen,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () async {
                await Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => SurveyAnswerScreen(survey: sv)));
                final a = await Surveys.answered();
                if (mounted) setState(() => _answered = Set.of(a));
              },
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const CircleAvatar(
                      backgroundColor: AppConfig.green,
                      child: Icon(Icons.how_to_vote_rounded, color: Colors.white)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Donnez votre avis', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Text('${sv.title} • ${sv.questions.length} question${sv.questions.length > 1 ? 's' : ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppConfig.muted, fontSize: 13)),
                    ]),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
