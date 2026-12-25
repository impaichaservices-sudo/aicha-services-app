import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/crash_report.dart';

/// Super Admin : les 100 dernières erreurs survenues chez les utilisateurs.
class CrashLogsScreen extends StatefulWidget {
  const CrashLogsScreen({super.key});

  @override
  State<CrashLogsScreen> createState() => _CrashLogsScreenState();
}

class _CrashLogsScreenState extends State<CrashLogsScreen> {
  final _stream =
      CrashReport.logs.orderBy('at', descending: true).limit(100).snapshots();

  String _date(Object? v) {
    if (v is! Timestamp) return '…';
    final d = v.toDate();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}h${two(d.minute)}';
  }

  Future<void> _clear(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Tout effacer ?'),
        content: Text('${docs.length} rapports seront supprimés définitivement.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Effacer')),
        ],
      ),
    );
    if (ok != true) return;
    final b = FirebaseFirestore.instance.batch();
    for (final d in docs) {
      b.delete(d.reference);
    }
    await b.commit();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        final docs = snap.data?.docs ?? const [];
        return Scaffold(
          appBar: AppBar(
            title: const Text('Rapports de plantage'),
            actions: [
              if (docs.isNotEmpty)
                IconButton(
                  tooltip: 'Tout effacer',
                  icon: const Icon(Icons.delete_sweep_rounded),
                  onPressed: () => _clear(docs),
                ),
            ],
          ),
          body: snap.hasError
              ? Center(
                  child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Lecture impossible : ${snap.error}\n\n'
                      'Les règles Firebase sont peut-être à recopier.'),
                ))
              : !snap.hasData
                  ? const Center(child: CircularProgressIndicator())
                  : docs.isEmpty
                      ? const Center(child: Text('Aucune erreur signalée 🎉'))
                      : ListView.separated(
                          itemCount: docs.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final d = docs[i].data();
                            final fatal = d['fatal'] == true;
                            final msg = '${d['message'] ?? ''}';
                            final stack = '${d['stack'] ?? ''}';
                            return ExpansionTile(
                              leading: Icon(
                                fatal ? Icons.error_rounded : Icons.warning_amber_rounded,
                                color: fatal ? Colors.red : Colors.orange,
                              ),
                              title: Text(msg, maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: Text('${_date(d['at'])} • version ${d['version']} • '
                                  '${d['platform']}'),
                              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              children: [
                                if ('${d['where'] ?? ''}'.isNotEmpty)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text('Où : ${d['where']}',
                                        style: const TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                SelectableText('$msg\n\n$stack',
                                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () {
                                      Clipboard.setData(ClipboardData(
                                          text: '$msg\n\n$stack\n\nversion ${d['version']}'));
                                      ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('Copié : envoyez-le à Claude')));
                                    },
                                    icon: const Icon(Icons.copy_rounded),
                                    label: const Text('Copier'),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
        );
      },
    );
  }
}
