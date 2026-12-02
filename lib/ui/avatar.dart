import 'package:flutter/material.dart';
import '../core/catalogue.dart';
import '../theme.dart';

/// Size of an avatar for a device class (before scaling).
Size avatarSize(String cls) => switch (cls) {
      'laptop' => const Size(180, 118),
      'phone' => const Size(66, 136),
      'tablet' => const Size(110, 150),
      'tv' => const Size(190, 124),
      'earbuds' => const Size(110, 80),
      'watch' => const Size(60, 80),
      _ => const Size(160, 130),
    };

/// Draws a device avatar from its look spec: the shape, colour and signature details of that model.
class AvatarPainter extends CustomPainter {
  final Look look;
  final Color body;
  final bool on;
  AvatarPainter(this.look, this.body, this.on);

  Paint get _edge => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = C.border;

  void _screen(Canvas c, RRect r) {
    c.drawRRect(
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: on ? const [Color(0xFF0F2C3D), Color(0xFF14203A)] : const [Color(0xFF0A0B0D), Color(0xFF0E1013)],
          ).createShader(r.outerRect));
    if (!on) return;
    final b = r.outerRect;
    final ui = Paint()..color = C.cyan.withValues(alpha: .22);
    for (var i = 0; i < 3; i++) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(b.left + b.width * .1, b.top + b.height * (.15 + i * .13), b.width * (.6 - i * .15), b.height * .06), const Radius.circular(2)), ui);
    }
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height, fill = Paint()..color = body;
    switch (look.cls) {
      case 'laptop':
        final lid = RRect.fromRectAndRadius(Rect.fromLTWH(w * .08, 0, w * .84, h * .84), Radius.circular(look.corner));
        c.drawRRect(lid, fill);
        c.drawRRect(lid, _edge);
        _screen(c, lid.deflate(w * .025));
        final base = Path()
          ..moveTo(0, h * .86)
          ..lineTo(w, h * .86)
          ..lineTo(w * .94, h)
          ..lineTo(w * .06, h)
          ..close();
        c.drawPath(base, Paint()..color = Color.lerp(body, Colors.white, .06)!);
        c.drawPath(base, _edge);
        if (look.details.contains('trackpoint')) c.drawCircle(Offset(w / 2, h * .9), 2.2, Paint()..color = const Color(0xFFE2231A));
        if (look.details.contains('reddot')) c.drawCircle(Offset(w * .86, h * .93), 1.8, Paint()..color = const Color(0xFFFF3344));
        if (look.details.contains('thinkpad')) {
          final tp = TextPainter(text: const TextSpan(text: 'ThinkPad', style: TextStyle(color: Color(0xFF6B7078), fontSize: 6.5, fontStyle: FontStyle.italic)), textDirection: TextDirection.ltr)..layout();
          tp.paint(c, Offset(w * .12, h * .945 - 4));
        }
      case 'phone' || 'tablet' || 'watch':
        final r = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(look.corner));
        c.drawRRect(r, fill);
        c.drawRRect(r, _edge);
        final bezel = look.cls == 'tablet' ? 7.0 : 3.5;
        _screen(c, RRect.fromRectAndRadius(Rect.fromLTWH(bezel, bezel, w - bezel * 2, h - bezel * 2), Radius.circular(look.corner - bezel)));
        if (look.screen == 'punch') c.drawCircle(Offset(w / 2, bezel + 7), 3, Paint()..color = const Color(0xFF050607));
      case 'tv':
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h * .86), Radius.circular(look.corner));
        c.drawRRect(r, fill);
        _screen(c, r.deflate(3));
        c.drawRect(Rect.fromLTWH(w * .35, h * .93, w * .3, h * .04), fill);
      case 'earbuds':
        final box = RRect.fromRectAndRadius(Rect.fromLTWH(w * .2, h * .45, w * .6, h * .55), const Radius.circular(18));
        c.drawRRect(box, fill);
        c.drawRRect(box, _edge);
        for (final x in [w * .28, w * .72]) {
          c.drawCircle(Offset(x, h * .2), h * .14, fill);
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 3, h * .2, 6, h * .25), const Radius.circular(3)), fill);
        }
        if (on) c.drawCircle(Offset(w / 2, h * .72), 2.5, Paint()..color = C.green);
      default:
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h * .76), Radius.circular(look.corner));
        c.drawRRect(r, fill);
        c.drawRRect(r, _edge);
        _screen(c, r.deflate(5));
        c.drawRect(Rect.fromLTWH(w * .45, h * .76, w * .1, h * .16), fill);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * .3, h * .92, w * .4, h * .08), const Radius.circular(3)), fill);
    }
  }

  @override
  bool shouldRepaint(AvatarPainter o) => o.on != on || o.body != body || o.look != look;
}
