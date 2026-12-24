import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config.dart';
import '../services/festive.dart';

/// Couche animée : neige, feux d'artifice, confettis, étoiles ou pétales.
class FestiveFxLayer extends StatefulWidget {
  final FestiveFx fx;
  final List<Color> colors;
  final int count;
  const FestiveFxLayer({super.key, required this.fx, required this.colors, this.count = 36});

  @override
  State<FestiveFxLayer> createState() => _FestiveFxLayerState();
}

class _FestiveFxLayerState extends State<FestiveFxLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 60))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _FxPainter(widget.fx, widget.colors, widget.count, _c.value * 60),
          ),
        ),
      ),
    );
  }
}

class _FxPainter extends CustomPainter {
  final FestiveFx fx;
  final List<Color> colors;
  final int count;
  final double t; // secondes

  _FxPainter(this.fx, this.colors, this.count, this.t);

  // Nombre pseudo-aléatoire stable pour la particule i.
  double _r(int i, int k) {
    final x = math.sin(i * 12.9898 + k * 78.233) * 43758.5453;
    return x - x.floorToDouble();
  }

  Color _col(int i) => colors.isEmpty ? Colors.white : colors[i % colors.length];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    switch (fx) {
      case FestiveFx.snow:
        _falling(canvas, size, speed: 18, drift: 14, draw: (c, p, i, s) {
          c.drawCircle(p, 1.5 + _r(i, 3) * 2.5,
              Paint()..color = Colors.white.withOpacity(0.55 + _r(i, 4) * 0.4));
        });
      case FestiveFx.confetti:
        _falling(canvas, size, speed: 34, drift: 22, draw: (c, p, i, s) {
          c.save();
          c.translate(p.dx, p.dy);
          c.rotate(t * (1 + _r(i, 5) * 3) + i);
          c.drawRect(Rect.fromCenter(center: Offset.zero, width: 6, height: 3.5),
              Paint()..color = _col(i));
          c.restore();
        });
      case FestiveFx.petals:
        _falling(canvas, size, speed: 20, drift: 26, draw: (c, p, i, s) {
          c.save();
          c.translate(p.dx, p.dy);
          c.rotate(math.sin(t + i) * 0.9);
          c.drawOval(Rect.fromCenter(center: Offset.zero, width: 9, height: 5),
              Paint()..color = _col(i).withOpacity(0.85));
          c.restore();
        });
      case FestiveFx.stars:
        for (var i = 0; i < count; i++) {
          final p = Offset(_r(i, 1) * size.width, _r(i, 2) * size.height);
          final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * (1.2 + _r(i, 3) * 2) + i));
          _star(canvas, p, 2 + _r(i, 4) * 3.5, _col(i).withOpacity(tw));
        }
      case FestiveFx.fireworks:
        const period = 2.6;
        for (var b = 0; b < 4; b++) {
          final local = (t + b * 0.7) % period / period; // 0 → 1
          final cycle = ((t + b * 0.7) / period).floor();
          final cx = (0.12 + _r(cycle * 4 + b, 1) * 0.76) * size.width;
          final cy = (0.15 + _r(cycle * 4 + b, 2) * 0.45) * size.height;
          final col = _col(cycle + b);
          final radius = local * size.height * 0.42;
          final alpha = (1 - local).clamp(0.0, 1.0);
          for (var k = 0; k < 14; k++) {
            final a = k / 14 * math.pi * 2;
            final p = Offset(cx + math.cos(a) * radius, cy + math.sin(a) * radius + local * local * 10);
            canvas.drawCircle(p, 2.2, Paint()..color = col.withOpacity(alpha));
          }
        }
    }
  }

  void _falling(Canvas canvas, Size size,
      {required double speed,
      required double drift,
      required void Function(Canvas c, Offset p, int i, Size s) draw}) {
    for (var i = 0; i < count; i++) {
      final h = size.height + 20;
      final v = speed * (0.6 + _r(i, 1) * 0.8);
      final y = ((_r(i, 2) * h + t * v) % h) - 10;
      final x = _r(i, 3) * size.width + math.sin(t * 0.8 + i) * drift * _r(i, 6);
      draw(canvas, Offset(x, y), i, size);
    }
  }

  void _star(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var k = 0; k < 10; k++) {
      final a = -math.pi / 2 + k * math.pi / 5;
      final rr = k.isEven ? r : r * 0.45;
      final p = Offset(c.dx + math.cos(a) * rr, c.dy + math.sin(a) * rr);
      if (k == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _FxPainter old) => old.t != t || old.fx != fx;
}

/// Carte de fête (couleurs, animation, message).
class FestiveCard extends StatelessWidget {
  final Festival festival;
  final String message;
  final bool big;
  final VoidCallback? onTap;
  const FestiveCard({
    super.key,
    required this.festival,
    required this.message,
    this.big = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final f = festival;
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: f.colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(children: [
            Positioned.fill(
                child: FestiveFxLayer(fx: f.fx, colors: f.fxColors, count: big ? 60 : 34)),
            Padding(
              padding: EdgeInsets.all(big ? 24 : 16),
              child: big ? _bigContent(context) : _smallContent(context),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _smallContent(BuildContext context) {
    final f = festival;
    return Row(children: [
      Text(f.emoji, style: const TextStyle(fontSize: 46)),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.greetingFor(DateTime.now()),
              style: const TextStyle(
                  color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900, height: 1.1)),
          const SizedBox(height: 6),
          Text(message,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white.withOpacity(0.92), fontSize: 13, height: 1.3)),
          const SizedBox(height: 6),
          Text('— L\'équipe ${AppConfig.shopName}',
              style: TextStyle(
                  color: Colors.white.withOpacity(0.85),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontStyle: FontStyle.italic)),
        ]),
      ),
    ]);
  }

  Widget _bigContent(BuildContext context) {
    final f = festival;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(f.emoji, style: const TextStyle(fontSize: 76)),
      const SizedBox(height: 12),
      Text(f.greetingFor(DateTime.now()),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, height: 1.1)),
      const SizedBox(height: 14),
      Text(message,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white.withOpacity(0.95), fontSize: 16, height: 1.4)),
      const SizedBox(height: 14),
      Text('— L\'équipe ${AppConfig.shopName}',
          style: TextStyle(
              color: Colors.white.withOpacity(0.9),
              fontWeight: FontWeight.w800,
              fontStyle: FontStyle.italic)),
    ]);
  }
}

/// Grande carte de vœux, en plein écran.
Future<void> showFestiveGreeting(BuildContext context, Festival f, String message) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.6),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        FestiveCard(festival: f, message: message, big: true),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: f.colors.first,
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14)),
          onPressed: () => Navigator.pop(ctx),
          icon: const Text('🙏', style: TextStyle(fontSize: 18)),
          label: const Text('Merci, bonne fête à vous aussi !',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ]),
    ),
  );
}

/// Bandeau de fête de l'accueil client : affiché seulement pendant une fête.
/// La grande carte de vœux s'ouvre une fois par fête et par an sur l'appareil.
class FestiveBanner extends StatefulWidget {
  const FestiveBanner({super.key});

  @override
  State<FestiveBanner> createState() => _FestiveBannerState();
}

class _FestiveBannerState extends State<FestiveBanner> {
  final Stream<FestiveConfig> _config = Festive.config();
  String _greeted = '';

  void _maybeGreet(Festival f, String message) {
    if (_greeted == f.id) return;
    _greeted = f.id;
    Festive.shouldGreet(f).then((show) {
      if (!show || !mounted) return;
      Festive.markGreeted(f);
      Future.delayed(const Duration(milliseconds: 900), () {
        if (mounted) showFestiveGreeting(context, f, message);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<FestiveConfig>(
      stream: _config,
      builder: (context, snap) {
        final cfg = snap.data ?? const FestiveConfig();
        final f = snap.hasData ? Festive.current(cfg) : Festive.current(const FestiveConfig());
        if (f == null) return const SizedBox.shrink();
        final message = cfg.messageOf(f);
        if (snap.hasData) _maybeGreet(f, message);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: FestiveCard(
            festival: f,
            message: message,
            onTap: () => showFestiveGreeting(context, f, message),
          ),
        );
      },
    );
  }
}
