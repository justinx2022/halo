import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme.dart';

class Pulse {
  final Color colour;
  final bool out;
  final t0 = DateTime.now();
  Pulse(this.colour, this.out);
}

/// Glowing link between two devices. Every real message becomes a pulse travelling along it.
class LinkView extends StatefulWidget {
  final Offset from, to;
  final String route;
  final List<Pulse> pulses;
  final int? latency;
  const LinkView({super.key, required this.from, required this.to, required this.route, required this.pulses, this.latency});
  @override
  State<LinkView> createState() => _LinkViewState();
}

class _LinkViewState extends State<LinkView> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: AnimatedBuilder(animation: a, builder: (_, _) => CustomPaint(painter: _LinkPainter(widget, a.value))));
}

class _LinkPainter extends CustomPainter {
  final LinkView w;
  final double t;
  _LinkPainter(this.w, this.t);

  void _dashed(Canvas c, PathMetric m, Paint p, double on, double off) {
    for (var d = 0.0; d < m.length; d += on + off) {
      c.drawPath(m.extractPath(d, min(d + on, m.length)), p);
    }
  }

  @override
  void paint(Canvas c, Size s) {
    final f = w.from, d = w.to - w.from, n = Offset(-d.dy, d.dx) * .18;
    final path = Path()
      ..moveTo(f.dx, f.dy)
      ..cubicTo(f.dx + d.dx * .35 + n.dx, f.dy + d.dy * .35 + n.dy, f.dx + d.dx * .65 - n.dx, f.dy + d.dy * .65 - n.dy, w.to.dx, w.to.dy);
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final m = metrics.first;
    final core = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    if (w.route == 'offline') {
      _dashed(c, m, core..color = C.red.withValues(alpha: .45), 3, 9);
      return;
    }
    final slow = (w.latency ?? 0) > 150;
    final col = slow ? C.amber : w.route == 'relay' ? C.indigo : C.cyan;
    final breathe = .6 + .25 * sin(t * 2 * pi);
    c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 12
          ..color = col.withValues(alpha: .32 * breathe)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
    core.color = col.withValues(alpha: .9);
    w.route == 'relay' ? _dashed(c, m, core, 10, 6) : c.drawPath(path, core);

    final travel = 900 + (w.latency ?? 40).clamp(0, 1500) * 2;
    final now = DateTime.now();
    w.pulses.removeWhere((p) => now.difference(p.t0).inMilliseconds > travel);
    for (final p in w.pulses) {
      var k = now.difference(p.t0).inMilliseconds / travel;
      if (!p.out) k = 1 - k;
      final pos = m.getTangentForOffset(m.length * k.clamp(0, 1))!.position;
      c.drawCircle(pos, 10, Paint()
        ..color = p.colour.withValues(alpha: .55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      c.drawCircle(pos, 3, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_LinkPainter o) => true;
}
