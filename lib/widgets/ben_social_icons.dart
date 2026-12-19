import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';

class BENSearchIcon extends StatelessWidget {
  const BENSearchIcon({super.key,this.size=20,this.color=BenTokens.muted,this.accentColor=BenTokens.cyan});
  final double size; final Color color; final Color accentColor;
  @override Widget build(BuildContext context)=>CustomPaint(size:Size.square(size),painter:_SearchPainter(color,accentColor));
}
class BENNotificationIcon extends StatelessWidget {
  const BENNotificationIcon({super.key,this.size=21,this.color=BenTokens.muted,this.accentColor=BenTokens.cyan});
  final double size; final Color color; final Color accentColor;
  @override Widget build(BuildContext context)=>CustomPaint(size:Size.square(size),painter:_BellPainter(color,accentColor));
}
class BENDartIcon extends StatelessWidget {
  const BENDartIcon({super.key,this.size=20,this.active=false,this.color});
  final double size; final bool active; final Color? color;
  @override Widget build(BuildContext context)=>CustomPaint(size:Size.square(size),painter:_DartPainter(color??(active?BenTokens.cyanBright:BenTokens.muted)));
}
class BENFeatherIcon extends StatelessWidget {
  const BENFeatherIcon({super.key,this.size=20,this.active=false,this.color});
  final double size; final bool active; final Color? color;
  @override Widget build(BuildContext context)=>CustomPaint(size:Size.square(size),painter:_FeatherPainter(color??(active?BenTokens.cyanBright:BenTokens.muted)));
}
/// BEN paylaşım işareti: tek yönlü bir gönderme oku yerine,
/// anıların insanlar arasında bağ kurmasını anlatan üç düğümlü sembol.
class BENShareIcon extends StatelessWidget {
  const BENShareIcon({super.key, this.size = 20, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _ShareConnectionPainter(color ?? BenTokens.muted),
      );
}

class _ShareConnectionPainter extends CustomPainter {
  const _ShareConnectionPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    final line = _stroke(color, width: 1.75);
    const origin = Offset(6.6, 12);
    const upper = Offset(17.2, 5.5);
    const lower = Offset(17.2, 18.5);

    canvas.drawLine(const Offset(8.9, 10.6), const Offset(14.7, 7.0), line);
    canvas.drawLine(const Offset(8.9, 13.4), const Offset(14.7, 17.0), line);

    final nodes = [origin, upper, lower];
    for (var index = 0; index < nodes.length; index++) {
      final node = nodes[index];
      canvas.drawCircle(
        node,
        3.05,
        Paint()..color = BenTokens.ink.withValues(alpha: .92),
      );
      canvas.drawCircle(node, 3.05, line);
      canvas.drawCircle(
        node,
        1.05,
        Paint()
          ..color = index == 0 ? BenTokens.cyanBright : color,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShareConnectionPainter oldDelegate) =>
      oldDelegate.color != color;
}

class BENPinIcon extends StatelessWidget {
  const BENPinIcon({super.key,this.size=18,this.color=BenTokens.muted});
  final double size; final Color color;
  @override Widget build(BuildContext context)=>CustomPaint(size:Size.square(size),painter:_PinPainter(color));
}
Paint _stroke(Color color,{double width=1.7})=>Paint()..color=color..style=PaintingStyle.stroke..strokeWidth=width..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round;

class _SearchPainter extends CustomPainter {
  const _SearchPainter(this.color, this.accent);

  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    const lens = Offset(9.8, 9.8);
    canvas.drawCircle(lens, 6.55, _stroke(color, width: 1.65));
    canvas.drawCircle(lens, 2.25, _stroke(accent, width: 1.25));
    canvas.drawCircle(lens, .85, Paint()..color = accent);
    canvas.drawLine(
      const Offset(14.6, 14.6),
      const Offset(20.2, 20.2),
      _stroke(color, width: 1.9),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SearchPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.accent != accent;
}
class _BellPainter extends CustomPainter {
  const _BellPainter(this.color, this.accent);

  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    final outline = _stroke(color, width: 1.65);
    final bell = Path()
      ..moveTo(5.3, 17.3)
      ..cubicTo(6.5, 16, 7, 14.8, 7, 12.6)
      ..lineTo(7, 9.9)
      ..cubicTo(7, 6.7, 8.9, 4.7, 12, 4.7)
      ..cubicTo(15.1, 4.7, 17, 6.7, 17, 9.9)
      ..lineTo(17, 12.6)
      ..cubicTo(17, 14.8, 17.5, 16, 18.7, 17.3)
      ..close();

    canvas.drawPath(bell, outline);
    canvas.drawLine(const Offset(5.3, 17.3), const Offset(18.7, 17.3), outline);
    canvas.drawArc(
      Rect.fromCenter(
        center: const Offset(12, 18.8),
        width: 4.2,
        height: 3,
      ),
      0,
      3.1415926,
      false,
      _stroke(accent, width: 1.45),
    );
    canvas.drawLine(
      const Offset(12, 2.5),
      const Offset(12, 3.6),
      _stroke(accent, width: 1.5),
    );
    canvas.drawCircle(
      const Offset(12, 20.1),
      .8,
      Paint()..color = accent,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BellPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.accent != accent;
}
class _DartPainter extends CustomPainter {
  const _DartPainter(this.color); final Color color;
  @override void paint(Canvas c,Size s){c.save();c.scale(s.width/24,s.height/24);final p=_stroke(color,width:1.55);c.drawCircle(const Offset(12.2,11.8),7.25,p);c.drawCircle(const Offset(12.2,11.8),2.25,p);c.drawLine(const Offset(4,20),const Offset(11,12.8),_stroke(color,width:1.8));final tip=Path()..moveTo(10.2,10)..lineTo(15.1,8.8)..lineTo(13.7,13.6)..close();c.drawPath(tip,_stroke(color,width:1.35));final flight=Path()..moveTo(4,20)..lineTo(3.5,16.2)..lineTo(7.4,18)..close();c.drawPath(flight,_stroke(color,width:1.45));c.restore();}
  @override bool shouldRepaint(covariant _DartPainter o)=>o.color!=color;
}
class _FeatherPainter extends CustomPainter {
  const _FeatherPainter(this.color); final Color color;
  @override void paint(Canvas c,Size s){c.save();c.scale(s.width/24,s.height/24);final p=_stroke(color,width:1.55);final feather=Path()..moveTo(4,20)..cubicTo(6.2,13.8,11.5,5.2,20.1,3.2)..cubicTo(21.1,11.7,16.4,19,4,20)..close();c.drawPath(feather,p);c.drawLine(const Offset(4.2,19.6),const Offset(18.9,4.2),p);c.drawLine(const Offset(8.1,15.5),const Offset(7.4,11.8),p);c.drawLine(const Offset(11.4,12),const Offset(10.9,8.4),p);c.drawLine(const Offset(14.5,8.8),const Offset(15.7,6.2),p);c.restore();}
  @override bool shouldRepaint(covariant _FeatherPainter o)=>o.color!=color;
}
class _PinPainter extends CustomPainter {
  const _PinPainter(this.color); final Color color;
  @override void paint(Canvas c,Size s){
    c.save();
    c.scale(s.width/24,s.height/24);
    final p=_stroke(color,width:1.8);
    final head=Path()
      ..moveTo(15.8,3.2)
      ..lineTo(20.8,8.2)
      ..lineTo(17.1,9.1)
      ..lineTo(13.1,13.1)
      ..lineTo(12.2,17.0)
      ..lineTo(7.0,11.8)
      ..lineTo(10.9,10.9)
      ..lineTo(14.9,6.9)
      ..close();
    c.drawPath(head,p);
    c.drawLine(const Offset(9.1,14.0),const Offset(3.8,19.3),p);
    c.drawLine(const Offset(3.8,19.3),const Offset(3.8,21.0),p);
    c.restore();
  }
  @override bool shouldRepaint(covariant _PinPainter o)=>o.color!=color;
}
