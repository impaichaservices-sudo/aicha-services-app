import 'package:flutter/material.dart';

import '../../config.dart';
import '../../models/commerce.dart';
import '../../models/finance.dart';
import '../../models/rating.dart';
import '../../models/staff.dart';
import '../../services/commerce_service.dart';
import '../../services/db.dart';
import '../../services/finance_service.dart';
import '../../services/session.dart';
import '../../utils.dart';
import 'reports_screen.dart';

int _int(String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

/// Sélecteur de mois ‹ décembre 2026 ›.
class _MonthBar extends StatelessWidget {
  final DateTime month;
  final ValueChanged<DateTime> onChanged;
  const _MonthBar(this.month, this.onChanged);

  @override
  Widget build(BuildContext context) => Row(children: [
        IconButton(
          onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(monthLabel(monthKey(month)),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        ),
        IconButton(
          onPressed: () => onChanged(DateTime(month.year, month.month + 1)),
          icon: const Icon(Icons.chevron_right),
        ),
      ]);
}

// ============================ DÉPENSES ============================

class ExpensesScreen extends StatefulWidget {
  final String shopId;
  const ExpensesScreen({super.key, required this.shopId});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late Stream<List<Expense>> _list = Finance.expensesOf(widget.shopId, monthKey(_month));

  void _setMonth(DateTime m) => setState(() {
        _month = m;
        _list = Finance.expensesOf(widget.shopId, monthKey(m));
      });

  Future<void> _add(Session s) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    var cat = 'electricite';
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Nouvelle dépense'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                decoration: const InputDecoration(labelText: 'Montant', suffixText: 'FCFA'),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in expenseCategories.entries)
                  ChoiceChip(
                    label: Text(e.value.$1),
                    selected: cat == e.key,
                    onSelected: (_) => set(() => cat = e.key),
                  ),
              ]),
              TextField(
                controller: note,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Détail (facultatif)'),
              ),
              TextButton.icon(
                onPressed: () async {
                  final p = await showDatePicker(
                    context: d,
                    initialDate: date,
                    firstDate: DateTime(date.year - 1),
                    lastDate: DateTime.now(),
                  );
                  if (p != null) set(() => date = p);
                },
                icon: const Icon(Icons.event_rounded),
                label: Text('Date : ${date.day}/${date.month}/${date.year}'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final v = _int(amount.text);
    final messenger = ScaffoldMessenger.of(context);
    if (v <= 0) {
      messenger.showSnackBar(const SnackBar(content: Text('Montant manquant.')));
      return;
    }
    try {
      await Finance.addExpense(s, widget.shopId, v, cat, note.text.trim(), date);
      messenger.showSnackBar(SnackBar(content: Text('Dépense de ${fcfa(v)} enregistrée.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    final can = Finance.canExpenses(s, widget.shopId);
    return Scaffold(
      appBar: AppBar(title: const Text('Dépenses')),
      floatingActionButton: can
          ? FloatingActionButton.extended(
              onPressed: () => _add(s),
              icon: const Icon(Icons.add),
              label: const Text('Dépense'),
            )
          : null,
      body: StreamBuilder<List<Expense>>(
        stream: _list,
        builder: (context, snap) {
          final list = snap.data ?? const <Expense>[];
          final total = list.fold<int>(0, (a, e) => a + e.amount);
          final byCat = <String, int>{};
          for (final e in list) {
            byCat[e.label] = (byCat[e.label] ?? 0) + e.amount;
          }
          final cats = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 90), children: [
            _MonthBar(_month, _setMonth),
            Card(
              color: const Color(0xFFFFF3E0),
              child: ListTile(
                leading: const Icon(Icons.payments_rounded, color: Color(0xFFE65100)),
                title: Text('Total : ${fcfa(total)}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                subtitle: Text('${list.length} dépense(s)'),
              ),
            ),
            if (snap.hasError) Text(friendlyError(snap.error)),
            if (cats.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Bars([for (final c in cats) (c.key, c.value)],
                      color: const Color(0xFFE65100)),
                ),
              ),
            if (list.isEmpty && snap.hasData)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Aucune dépense ce mois-ci.', textAlign: TextAlign.center),
              ),
            for (final e in list)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Color(expenseCategories[e.category]?.$2 ?? 0xFF455A64),
                    child: const Icon(Icons.receipt_rounded, color: Colors.white, size: 18),
                  ),
                  title: Text(e.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text([
                    e.day.split('-').reversed.join('/'),
                    if (e.note.isNotEmpty) e.note,
                    if (e.byName.isNotEmpty) e.byName,
                  ].join(' · ')),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(fcfa(e.amount), style: const TextStyle(fontWeight: FontWeight.w900)),
                    if (s.isSuper || (s.staff?.isManager ?? false) || e.byUid == s.uid)
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () async {
                          final ok = await confirmDelete(context, '${e.label} : ${fcfa(e.amount)}');
                          if (ok) await Finance.deleteExpense(e.id);
                        },
                      ),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

Future<bool> confirmDelete(BuildContext context, String what) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer cette dépense ?'),
        content: Text(what),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    ) ??
    false;

// ============================ OBJECTIFS ============================

/// Ventes d'un mois par agent (uid -> total).
Future<Map<String, int>> salesByAgent(String shopId, DateTime month, {String? onlyAgent}) async {
  final from = DateTime(month.year, month.month, 1);
  final end = DateTime(month.year, month.month + 1, 0);
  final now = DateTime.now();
  final to = end.isAfter(now) ? now : end;
  if (to.isBefore(from)) return {};
  final list = await Commerce.salesOfDays(shopId, Commerce.daysBetween(from, to), agentId: onlyAgent);
  final out = <String, int>{};
  for (final v in list.where((v) => !v.cancelled)) {
    out[v.agentId] = (out[v.agentId] ?? 0) + v.total;
  }
  return out;
}

class GoalsScreen extends StatefulWidget {
  final String shopId;
  const GoalsScreen({super.key, required this.shopId});

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late final Stream<List<StaffMember>> _staff = Db.allStaff(shopId: widget.shopId);
  late Stream<MonthGoals> _goals = Finance.goalsOf(widget.shopId, monthKey(_month));
  late Future<Map<String, int>> _sales = salesByAgent(widget.shopId, _month);

  void _setMonth(DateTime m) => setState(() {
        _month = m;
        _goals = Finance.goalsOf(widget.shopId, monthKey(m));
        _sales = salesByAgent(widget.shopId, m);
      });

  Future<void> _edit(Session s, List<StaffMember> team, MonthGoals g) async {
    final ctrl = {for (final m in team) m.uid: TextEditingController(text: g.of(m.uid) == 0 ? '' : '${g.of(m.uid)}')};
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Objectifs · ${monthLabel(monthKey(_month))}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final m in team)
              TextField(
                controller: ctrl[m.uid],
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: m.name, suffixText: 'FCFA'),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Enregistrer')),
        ],
      ),
    );
    if (ok != true) return;
    final goals = {
      for (final e in ctrl.entries)
        if (_int(e.value.text) > 0) e.key: _int(e.value.text),
    };
    await Finance.setGoals(s, widget.shopId, monthKey(_month), goals);
  }

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Objectifs des agents')),
      body: StreamBuilder<List<StaffMember>>(
        stream: _staff,
        builder: (context, ss) => StreamBuilder<MonthGoals>(
          stream: _goals,
          builder: (context, gs) => FutureBuilder<Map<String, int>>(
            future: _sales,
            builder: (context, fs) {
              final team = (ss.data ?? const <StaffMember>[]).where((m) => m.active).toList();
              final g = gs.data ?? MonthGoals(widget.shopId, monthKey(_month), const {});
              final sales = fs.data ?? const <String, int>{};
              final totalGoal = g.goals.values.fold<int>(0, (a, b) => a + b);
              final totalSold = team.fold<int>(0, (a, m) => a + (sales[m.uid] ?? 0));
              return ListView(padding: const EdgeInsets.all(12), children: [
                _MonthBar(_month, _setMonth),
                if (totalGoal > 0)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: GoalBar(label: 'Toute l\'équipe', sold: totalSold, goal: totalGoal),
                    ),
                  ),
                for (final m in team)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: GoalBar(label: m.name, sold: sales[m.uid] ?? 0, goal: g.of(m.uid)),
                    ),
                  ),
                if (team.isEmpty && ss.hasData)
                  const Padding(padding: EdgeInsets.all(20), child: Text('Aucun agent dans cette boutique.')),
                const SizedBox(height: 8),
                if (Finance.canGoals(s, widget.shopId) && team.isNotEmpty)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: () => _edit(s, team, g),
                    icon: const Icon(Icons.flag_rounded),
                    label: const Text('Fixer les objectifs du mois'),
                  ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

/// Barre de progression d'un objectif.
class GoalBar extends StatelessWidget {
  final String label;
  final int sold;
  final int goal;
  const GoalBar({super.key, required this.label, required this.sold, required this.goal});

  @override
  Widget build(BuildContext context) {
    final p = goal <= 0 ? 0.0 : sold / goal;
    final color = p >= 1
        ? AppConfig.green
        : (p >= 0.6 ? const Color(0xFFF9A825) : const Color(0xFFE65100));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800))),
        Text(goal <= 0 ? 'pas d\'objectif' : '${(p * 100).round()} %',
            style: TextStyle(fontWeight: FontWeight.w900, color: goal <= 0 ? Colors.black45 : color)),
      ]),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LinearProgressIndicator(
          value: goal <= 0 ? 0 : p.clamp(0.0, 1.0),
          minHeight: 12,
          color: color,
          backgroundColor: const Color(0xFFE8EDE8),
        ),
      ),
      const SizedBox(height: 4),
      Text(goal <= 0
          ? 'Vendu : ${fcfa(sold)}'
          : (p >= 1
              ? 'Vendu : ${fcfa(sold)} / ${fcfa(goal)} — objectif atteint 🎉'
              : 'Vendu : ${fcfa(sold)} / ${fcfa(goal)} — reste ${fcfa(goal - sold)}'),
          style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
    ]);
  }
}

/// Sur l'accueil de l'agent : son objectif du mois.
class MyGoalCard extends StatefulWidget {
  final String shopId;
  const MyGoalCard({super.key, required this.shopId});

  @override
  State<MyGoalCard> createState() => _MyGoalCardState();
}

class _MyGoalCardState extends State<MyGoalCard> {
  final _month = DateTime(DateTime.now().year, DateTime.now().month);
  late final Stream<MonthGoals> _goals = Finance.goalsOf(widget.shopId, monthKey(_month));
  Future<Map<String, int>>? _sales;

  @override
  Widget build(BuildContext context) {
    final s = sessionOf(context);
    _sales ??= salesByAgent(widget.shopId, _month, onlyAgent: s.uid);
    return StreamBuilder<MonthGoals>(
      stream: _goals,
      builder: (context, gs) {
        final goal = gs.data?.of(s.uid) ?? 0;
        if (goal <= 0) return const SizedBox.shrink();
        return FutureBuilder<Map<String, int>>(
          future: _sales,
          builder: (context, fs) => Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: GoalBar(
                  label: '🎯 Mon objectif de ${monthLabel(monthKey(_month)).split(' ').first}',
                  sold: fs.data?[s.uid] ?? 0,
                  goal: goal),
            ),
          ),
        );
      },
    );
  }
}
