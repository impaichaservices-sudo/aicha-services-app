import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aicha_media/aicha_media.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../config.dart';

/// Résultat d'une mesure : distances en cm (1re = largeur, 2e = hauteur).
class MeasureResult {
  final List<double> cm;
  const MeasureResult(this.cm);
  double? get width => cm.isNotEmpty ? cm[0] : null;
  double? get height => cm.length > 1 ? cm[1] : null;
}

String cmText(double v) {
  final r = (v * 10).round() / 10;
  return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(1);
}

/// Ouvre le choix : caméra (réalité augmentée) si le téléphone le permet, sinon photo + feuille A4.
Future<MeasureResult?> openMeasure(BuildContext context) async {
  final ar = await AichaMedia.arStatus();
  if (!context.mounted) return null;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Mesurer sans mètre', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 4),
          const Text('Mesure estimée : vérifiez au mètre avant une impression grand format.',
              style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 12),
          ListTile(
            enabled: ar != 'no',
            tileColor: AppConfig.green.withOpacity(0.08),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            leading: const Icon(Icons.view_in_ar_rounded, color: AppConfig.green, size: 32),
            title: const Text('Avec la caméra (point à point)', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(ar == 'yes'
                ? 'Visez le point A puis le point B, comme sur iPhone.'
                : ar == 'install'
                    ? 'Possible : le téléphone va installer « Services Google Play pour la RA » (gratuit).'
                    : 'Pas possible sur ce téléphone. Utilisez la photo avec une feuille A4.'),
            onTap: () => Navigator.pop(c, 'ar'),
          ),
          const SizedBox(height: 10),
          ListTile(
            tileColor: AppConfig.green.withOpacity(0.08),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            leading: const Icon(Icons.photo_camera_rounded, color: AppConfig.green, size: 32),
            title: const Text('Avec une photo et une feuille A4', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('Marche sur tous les téléphones et sur ordinateur.'),
            onTap: () => Navigator.pop(c, 'photo'),
          ),
        ]),
      ),
    ),
  );
  if (choice == null || !context.mounted) return null;
  if (choice == 'ar') {
    try {
      final l = await AichaMedia.measureAr();
      if (l == null || l.isEmpty) return null;
      return MeasureResult(l);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e Utilisez la photo avec une feuille A4.')));
      }
      return null;
    }
  }
  return Navigator.of(context).push<MeasureResult>(
      MaterialPageRoute(builder: (_) => const PhotoMeasureScreen()));
}

/// Bouton « Mesurer » prêt à l'emploi.
class MeasureButton extends StatelessWidget {
  final void Function(MeasureResult r) onResult;
  final String label;
  const MeasureButton({super.key, required this.onResult, this.label = 'Mesurer sans mètre'});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () async {
          final r = await openMeasure(context);
          if (r != null) onResult(r);
        },
        icon: const Icon(Icons.straighten_rounded),
        label: Text(label),
      );
}

// ---------------------------------------------------------------------------
// Mesure par photo : la feuille A4 sert de repère (perspective corrigée).

/// Transformation photo → mur (cm) à partir des 4 coins de la feuille.
class Homography {
  final List<double> h; // 8 valeurs, h[8] = 1
  Homography._(this.h);

  static Homography? fromPoints(List<Offset> src, List<Offset> dst) {
    final a = List.generate(8, (_) => List<double>.filled(9, 0));
    for (var i = 0; i < 4; i++) {
      final x = src[i].dx, y = src[i].dy, u = dst[i].dx, v = dst[i].dy;
      a[2 * i] = [x, y, 1, 0, 0, 0, -x * u, -y * u, u];
      a[2 * i + 1] = [0, 0, 0, x, y, 1, -x * v, -y * v, v];
    }
    for (var c = 0; c < 8; c++) {
      var p = c;
      for (var r = c + 1; r < 8; r++) {
        if (a[r][c].abs() > a[p][c].abs()) p = r;
      }
      if (a[p][c].abs() < 1e-12) return null;
      final t = a[c];
      a[c] = a[p];
      a[p] = t;
      for (var r = 0; r < 8; r++) {
        if (r == c) continue;
        final f = a[r][c] / a[c][c];
        for (var k = c; k < 9; k++) {
          a[r][k] -= f * a[c][k];
        }
      }
    }
    return Homography._([for (var i = 0; i < 8; i++) a[i][8] / a[i][i]]);
  }

  Offset map(Offset p) {
    final w = h[6] * p.dx + h[7] * p.dy + 1;
    return Offset((h[0] * p.dx + h[1] * p.dy + h[2]) / w, (h[3] * p.dx + h[4] * p.dy + h[5]) / w);
  }

  double distance(Offset a, Offset b) => (map(a) - map(b)).distance;
}

class PhotoMeasureScreen extends StatefulWidget {
  const PhotoMeasureScreen({super.key});

  @override
  State<PhotoMeasureScreen> createState() => _PhotoMeasureScreenState();
}

class _PhotoMeasureScreenState extends State<PhotoMeasureScreen> {
  static const _cornerNames = ['en haut à gauche', 'en haut à droite', 'en bas à droite', 'en bas à gauche'];
  Uint8List? _bytes;
  Size _imgSize = Size.zero;
  final _corners = <Offset>[]; // en pixels de la photo
  final _points = <Offset>[]; // paires A-B
  bool _upright = true; // feuille debout (21 × 29,7)
  final _zoom = TransformationController();

  Homography? get _h {
    if (_corners.length < 4) return null;
    final w = _upright ? 21.0 : 29.7, hh = _upright ? 29.7 : 21.0;
    return Homography.fromPoints(_corners, [Offset.zero, Offset(w, 0), Offset(w, hh), Offset(0, hh)]);
  }

  List<double> get _distances {
    final h = _h;
    if (h == null) return const [];
    return [for (var i = 0; i + 1 < _points.length; i += 2) h.distance(_points[i], _points[i + 1])];
  }

  Future<void> _pick(ImageSource src) async {
    final f = await ImagePicker().pickImage(source: src, maxWidth: 2400, imageQuality: 90);
    if (f == null) return;
    final b = await f.readAsBytes();
    final codec = await ui.instantiateImageCodec(b);
    final img = (await codec.getNextFrame()).image;
    setState(() {
      _bytes = b;
      _imgSize = Size(img.width.toDouble(), img.height.toDouble());
      _corners.clear();
      _points.clear();
      _zoom.value = Matrix4.identity();
    });
  }

  void _tap(Offset local, double factor) {
    final p = local * factor;
    setState(() {
      if (_corners.length < 4) {
        _corners.add(p);
      } else {
        _points.add(p);
      }
    });
  }

  void _undo() => setState(() {
        if (_points.isNotEmpty) {
          _points.removeLast();
        } else if (_corners.isNotEmpty) {
          _corners.removeLast();
        }
      });

  String get _hint {
    if (_corners.length < 4) {
      return 'Touchez le coin de la feuille ${_cornerNames[_corners.length]} (${_corners.length + 1}/4). '
          'Zoomez avec deux doigts pour être précis.';
    }
    final n = _points.length;
    if (n % 2 == 1) return 'Touchez la fin de la mesure (point B).';
    final what = n == 0 ? 'la largeur' : (n == 2 ? 'la hauteur' : 'une autre mesure');
    return 'Mesurez $what : touchez le début (point A), puis la fin (point B).';
  }

  @override
  Widget build(BuildContext context) {
    final d = _distances;
    return Scaffold(
      appBar: AppBar(title: const Text('Mesure par photo')),
      body: _bytes == null ? _intro() : _work(d),
      bottomNavigationBar: _bytes == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  OutlinedButton.icon(
                    onPressed: _corners.isEmpty ? null : _undo,
                    icon: const Icon(Icons.undo),
                    label: const Text('Annuler'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      onPressed: d.isEmpty ? null : () => Navigator.pop(context, MeasureResult(d)),
                      icon: const Icon(Icons.check),
                      label: const Text('Utiliser ces mesures'),
                    ),
                  ),
                ]),
              ),
            ),
    );
  }

  Widget _intro() => ListView(padding: const EdgeInsets.all(20), children: [
        const Icon(Icons.description_outlined, size: 70, color: AppConfig.green),
        const SizedBox(height: 10),
        const Text('Comment faire', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
        const SizedBox(height: 8),
        const Text('1. Collez une feuille A4 bien à plat sur le mur à mesurer, au milieu de la zone.\n'
            '2. Reculez et prenez la photo bien en face, avec toute la zone visible.\n'
            '3. Touchez les 4 coins de la feuille, puis le début et la fin de chaque mesure.\n\n'
            'La mesure n\'est juste que sur le même mur que la feuille. '
            'Précision : quelques cm sur 3 m. Vérifiez au mètre avant une grande impression.'),
        const SizedBox(height: 20),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => _pick(ImageSource.camera),
          icon: const Icon(Icons.photo_camera),
          label: const Text('Prendre la photo'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => _pick(ImageSource.gallery),
          icon: const Icon(Icons.photo_library),
          label: const Text('Choisir une photo'),
        ),
      ]);

  Widget _work(List<double> d) => Column(children: [
        Container(
          width: double.infinity,
          color: const Color(0xFFEAF6E5),
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_hint, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (_corners.length == 4)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  ChoiceChip(
                    label: const Text('Feuille debout'),
                    selected: _upright,
                    onSelected: (_) => setState(() => _upright = true),
                  ),
                  ChoiceChip(
                    label: const Text('Feuille couchée'),
                    selected: !_upright,
                    onSelected: (_) => setState(() => _upright = false),
                  ),
                  for (var i = 0; i < d.length; i++)
                    Chip(
                      backgroundColor: Colors.white,
                      label: Text('${i == 0 ? 'Largeur' : i == 1 ? 'Hauteur' : 'Mesure ${i + 1}'} : ${cmText(d[i])} cm',
                          style: const TextStyle(fontWeight: FontWeight.w900, color: AppConfig.green)),
                    ),
                ]),
              ),
          ]),
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final fit = (box.maxWidth / _imgSize.width) < (box.maxHeight / _imgSize.height)
                ? box.maxWidth / _imgSize.width
                : box.maxHeight / _imgSize.height;
            final shown = Size(_imgSize.width * fit, _imgSize.height * fit);
            return InteractiveViewer(
              transformationController: _zoom,
              maxScale: 8,
              child: Center(
                child: SizedBox(
                  width: shown.width,
                  height: shown.height,
                  child: GestureDetector(
                    onTapUp: (t) => _tap(t.localPosition, 1 / fit),
                    child: AnimatedBuilder(
                      animation: _zoom,
                      builder: (context, _) => Stack(fit: StackFit.expand, children: [
                        Image.memory(_bytes!, fit: BoxFit.fill, gaplessPlayback: true),
                        CustomPaint(
                          painter: _MarksPainter(
                            corners: [for (final c in _corners) c * fit],
                            points: [for (final p in _points) p * fit],
                            labels: [for (final v in d) '${cmText(v)} cm'],
                            scale: _zoom.value.getMaxScaleOnAxis(),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ]);
}

class _MarksPainter extends CustomPainter {
  final List<Offset> corners;
  final List<Offset> points;
  final List<String> labels;
  final double scale;
  _MarksPainter({required this.corners, required this.points, required this.labels, required this.scale});

  @override
  void paint(Canvas canvas, Size size) {
    final k = 1 / scale;
    final sheet = Paint()
      ..color = const Color(0xFF1565C0)
      ..strokeWidth = 2 * k
      ..style = PaintingStyle.stroke;
    final fill = Paint()..color = const Color(0xFF1565C0);
    if (corners.length > 1) {
      final path = Path()..moveTo(corners[0].dx, corners[0].dy);
      for (final c in corners.skip(1)) {
        path.lineTo(c.dx, c.dy);
      }
      if (corners.length == 4) path.close();
      canvas.drawPath(path, sheet);
    }
    for (final c in corners) {
      canvas.drawCircle(c, 5 * k, fill);
    }
    final line = Paint()
      ..color = const Color(0xFFFF6F00)
      ..strokeWidth = 3 * k;
    final dot = Paint()..color = const Color(0xFFFF6F00);
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(points[i], 6 * k, dot);
      if (i % 2 == 1) {
        final a = points[i - 1], b = points[i];
        canvas.drawLine(a, b, line);
        final idx = i ~/ 2;
        if (idx < labels.length) {
          final tp = TextPainter(
            text: TextSpan(
              text: ' ${labels[idx]} ',
              style: TextStyle(
                  fontSize: 15 * k,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  backgroundColor: const Color(0xFFFF6F00)),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          final m = (a + b) / 2;
          tp.paint(canvas, m - Offset(tp.width / 2, tp.height / 2));
        }
      }
    }
  }

  @override
  bool shouldRepaint(_MarksPainter old) => true;
}
