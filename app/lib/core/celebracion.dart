import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 0070: pequeñas celebraciones. Confeti por encima de la pantalla (sin bloquear toques) y vibración.
/// [grande]: MVP, porra ganada… · pequeña: al apuntarte.
class Celebracion {
  static Future<void> confeti(BuildContext context, {bool grande = true}) async {
    HapticFeedback.heavyImpact();
    if (MediaQuery.of(context).disableAnimations) return; // respeta «reducir animaciones»
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late OverlayEntry e;
    e = OverlayEntry(builder: (_) => IgnorePointer(child: _Confeti(grande: grande, alTerminar: () => e.remove())));
    overlay.insert(e);
  }

  /// Solo una vez por [clave] en este móvil (p. ej. «mvp_<partido>»).
  static Future<void> unaVez(BuildContext context, String clave, {bool grande = true}) async {
    final p = await SharedPreferences.getInstance();
    final k = 'celebrado_$clave';
    if (p.getBool(k) ?? false) return;
    await p.setBool(k, true);
    if (context.mounted) await confeti(context, grande: grande);
  }
}

class _Confeti extends StatefulWidget {
  const _Confeti({required this.grande, required this.alTerminar});
  final bool grande;
  final VoidCallback alTerminar;

  @override
  State<_Confeti> createState() => _ConfetiState();
}

class _Particula {
  _Particula(math.Random r, bool grande)
      : x = r.nextDouble(),
        vx = (r.nextDouble() - 0.5) * (grande ? 0.9 : 0.5),
        vy = -(0.6 + r.nextDouble() * (grande ? 0.9 : 0.5)),
        giro = r.nextDouble() * math.pi,
        vgiro = (r.nextDouble() - 0.5) * 12,
        tam = 5 + r.nextDouble() * 6,
        color = _colores[r.nextInt(_colores.length)],
        redonda = r.nextBool();
  final double x, vx, vy, giro, vgiro, tam;
  final Color color;
  final bool redonda;

  static const _colores = [
    Color(0xFFF2A229), // oro
    Color(0xFF1E3A5F), // azul noche
    Color(0xFF2E7D4F), // verde
    Color(0xFF9DC1E8), // azul cielo
    Color(0xFFD9822B), // naranja
    Colors.white,
  ];
}

class _ConfetiState extends State<_Confeti> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.grande ? 2600 : 1400),
  )
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.alTerminar();
    })
    ..forward();
  late final List<_Particula> _p = List.generate(widget.grande ? 90 : 28, (_) => _Particula(_r, widget.grande));
  final _r = math.Random();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => CustomPaint(size: Size.infinite, painter: _Pintor(_p, _c.value, widget.grande)),
      );
}

class _Pintor extends CustomPainter {
  _Pintor(this.p, this.t, this.grande);
  final List<_Particula> p;
  final double t;
  final bool grande;

  @override
  void paint(Canvas canvas, Size size) {
    final pincel = Paint();
    // Salen desde abajo (grande) o desde el centro (pequeña), suben y caen con gravedad
    final origenY = grande ? size.height * 0.95 : size.height * 0.55;
    for (final q in p) {
      final x = size.width * (grande ? q.x : 0.5 + (q.x - 0.5) * 0.3) + q.vx * size.width * t;
      final y = origenY + q.vy * size.height * t + 1.4 * size.height * t * t;
      final opacidad = (1 - t).clamp(0.0, 1.0);
      pincel.color = q.color.withValues(alpha: opacidad);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(q.giro + q.vgiro * t);
      if (q.redonda) {
        canvas.drawCircle(Offset.zero, q.tam / 2, pincel);
      } else {
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: q.tam, height: q.tam * 0.5), pincel);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Pintor old) => old.t != t;
}

/// Número que cuenta desde 0 hasta [valor] (marcadores, puntos).
class NumeroAnimado extends StatelessWidget {
  const NumeroAnimado(this.valor, {super.key, this.style, this.duracion = const Duration(milliseconds: 900)});
  final int valor;
  final TextStyle? style;
  final Duration duracion;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: valor.toDouble()),
        duration: MediaQuery.of(context).disableAnimations ? Duration.zero : duracion,
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => Text('${v.round()}', style: style),
      );
}
