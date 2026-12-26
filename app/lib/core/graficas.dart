import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Gráficas de la app, todas con lo mismo: valores a la izquierda, líneas de referencia y, debajo de cada partido,
/// su cifra y la fecha. Un solo color (el azul de la app). Si no caben todos, se deslizan y se ve lo último.

/// Un punto de la gráfica. [segundo] se apila encima (asistencias sobre goles).
class DatoGrafica {
  const DatoGrafica(this.valor, {this.segundo, required this.texto, this.texto2, this.pie = ''});
  final double valor;
  final double? segundo;

  /// Lo que se lee debajo: la cifra, la segunda cifra (si hay) y la fecha.
  final String texto, pie;
  final String? texto2;

  double get total => valor + (segundo ?? 0);
}

enum _Tipo { barras, linea }

class Grafica extends StatelessWidget {
  const Grafica.barras(this.datos, {super.key, this.alto = 130, this.media, this.anchoMinimo = 30, required this.eje, required this.descripcion})
      : _tipo = _Tipo.barras;
  const Grafica.linea(this.datos, {super.key, this.alto = 130, this.anchoMinimo = 46, required this.eje, required this.descripcion})
      : _tipo = _Tipo.linea,
        media = null;

  final List<DatoGrafica> datos;
  final double alto, anchoMinimo;

  /// Línea discontinua con la media.
  final double? media;

  /// Cómo se escribe un valor en el eje de la izquierda.
  final String Function(double) eje;

  /// Para quien usa lector de pantalla.
  final String descripcion;
  final _Tipo _tipo;

  @override
  Widget build(BuildContext context) {
    if (datos.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final escalaTexto = MediaQuery.textScalerOf(context).scale(10).clamp(10.0, 13.0) / 10;
    final base = Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 0) ?? const TextStyle();
    final estilo = _Estilo(
      color: cs.primary,
      suave: cs.primary.withValues(alpha: 0.35),
      rejilla: cs.outlineVariant.withValues(alpha: 0.6),
      cero: cs.outline,
      cifra: base.copyWith(fontSize: 12 * escalaTexto, fontWeight: FontWeight.w800, color: cs.onSurface),
      cifra2: base.copyWith(fontSize: 11 * escalaTexto, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
      pie: base.copyWith(fontSize: 9.5 * escalaTexto, fontWeight: FontWeight.w500, color: cs.onSurfaceVariant),
      escala: escalaTexto,
    );
    final escala = _Escala.de(datos, desdeCero: _tipo == _Tipo.barras);
    final marcas = [for (final v in escala.marcas) _texto(eje(v), estilo.pie)];
    final anchoEje = marcas.map((t) => t.width).reduce(math.max) + 8;
    final dos = datos.any((d) => d.texto2 != null);
    final conPie = datos.any((d) => d.pie.isNotEmpty);
    final abajo = (8 + 16 + (dos ? 15 : 0) + (conPie ? 14 : 0)) * escalaTexto;

    return Semantics(
      label: '$descripcion: ${[for (final d in datos) [if (d.pie.isNotEmpty) d.pie, d.texto, if (d.texto2 != null) d.texto2!].join(' ')].join(', ')}',
      child: ExcludeSemantics(
        child: SizedBox(
          height: alto + abajo + _arriba,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: anchoEje, child: CustomPaint(painter: _PintorEje(escala, marcas, alto))),
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                // Si casi caben, se aprietan un poco en vez de dejar media columna fuera
                final justo = datos.length * anchoMinimo * escalaTexto;
                // La línea siempre se ve entera, desde el principio: si no caben todas las cifras, se escriben algunas
                final ancho = _tipo == _Tipo.linea || justo <= c.maxWidth * 1.15 ? c.maxWidth : justo;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true, // se empieza viendo lo más reciente
                  child: CustomPaint(
                    size: Size(ancho, c.maxHeight),
                    painter: _PintorDatos(datos, escala, estilo, alto, _tipo, media, dos, anchoMinimo * escalaTexto),
                  ),
                );
              }),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Hueco para que la marca de más arriba no se corte.
const _arriba = 8.0;

TextPainter _texto(String s, TextStyle e) =>
    TextPainter(text: TextSpan(text: s, style: e), textDirection: TextDirection.ltr, maxLines: 1)..layout();

class _Estilo {
  const _Estilo(
      {required this.color,
      required this.suave,
      required this.rejilla,
      required this.cero,
      required this.cifra,
      required this.cifra2,
      required this.pie,
      required this.escala});
  final Color color, suave, rejilla, cero;
  final TextStyle cifra, cifra2, pie;
  final double escala;
}

/// Marcas redondas (1, 2, 5, 10…): goles de uno en uno hasta 6.
class _Escala {
  _Escala(this.min, this.max, this.paso);
  final double min, max, paso;

  factory _Escala.de(List<DatoGrafica> datos, {required bool desdeCero}) {
    var lo = datos.map((d) => math.min(d.valor, d.total)).reduce(math.min);
    var hi = datos.map((d) => math.max(d.valor, d.total)).reduce(math.max);
    if (desdeCero) {
      lo = math.min(0, lo);
      hi = math.max(1, hi);
    } else if (hi - lo < 1) {
      lo -= 1;
      hi += 1;
    }
    final paso = _redondo((hi - lo) / (hi - lo <= 6 ? 6 : 4));
    return _Escala((lo / paso).floorToDouble() * paso, (hi / paso).ceilToDouble() * paso, paso);
  }

  static double _redondo(double x) {
    if (x <= 1) return 1;
    final base = math.pow(10, (math.log(x) / math.ln10).floor()).toDouble();
    for (final m in const [1, 2, 5, 10]) {
      if (x <= m * base + 1e-9) return m * base;
    }
    return 10 * base;
  }

  List<double> get marcas => [for (var i = 0; min + i * paso <= max + 1e-6; i++) min + i * paso];
  double y(double v, double alto) => _arriba + alto * (1 - (v - min) / (max - min));
}

class _PintorEje extends CustomPainter {
  _PintorEje(this.escala, this.textos, this.alto);
  final _Escala escala;
  final List<TextPainter> textos;
  final double alto;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, v) in escala.marcas.indexed) {
      final t = textos[i];
      t.paint(canvas, Offset(size.width - 8 - t.width, escala.y(v, alto) - t.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _PintorEje old) => true;
}

class _PintorDatos extends CustomPainter {
  _PintorDatos(this.datos, this.escala, this.estilo, this.alto, this.tipo, this.media, this.dos, this.anchoCifra);
  final List<DatoGrafica> datos;
  final _Escala escala;
  final _Estilo estilo;
  final double alto;
  final _Tipo tipo;
  final double? media;
  final bool dos;
  final double anchoCifra;

  @override
  void paint(Canvas canvas, Size size) {
    final hueco = size.width / datos.length;
    double cx(int i) => hueco * (i + 0.5);
    double y(double v) => escala.y(v, alto);

    for (final v in escala.marcas) {
      canvas.drawLine(Offset(0, y(v)), Offset(size.width, y(v)), Paint()..color = v == 0 ? estilo.cero : estilo.rejilla);
    }

    if (tipo == _Tipo.barras) {
      final barra = (hueco * 0.6).clamp(3.0, 24.0);
      final r = Radius.circular(barra / 4);
      void tramo(double x, double de, double a, Color c, bool redonda) {
        if (de == a) return;
        final arriba = a > de;
        canvas.drawRRect(
            RRect.fromRectAndCorners(Rect.fromLTRB(x, math.min(y(de), y(a)), x + barra, math.max(y(de), y(a))),
                topLeft: redonda && arriba ? r : Radius.zero,
                topRight: redonda && arriba ? r : Radius.zero,
                bottomLeft: redonda && !arriba ? r : Radius.zero,
                bottomRight: redonda && !arriba ? r : Radius.zero),
            Paint()..color = c);
      }

      for (final (i, d) in datos.indexed) {
        final x = cx(i) - barra / 2, s = d.segundo ?? 0;
        tramo(x, 0, d.valor, estilo.color, s <= 0);
        tramo(x, d.valor, d.total, estilo.suave, true);
      }
      if (media != null) {
        final p = Paint()
          ..color = estilo.cero
          ..strokeWidth = 1.2;
        for (var x = 0.0; x < size.width; x += 8) {
          canvas.drawLine(Offset(x, y(media!)), Offset(math.min(x + 4, size.width), y(media!)), p);
        }
      }
    } else {
      final puntos = [for (final (i, d) in datos.indexed) Offset(cx(i), y(d.valor))];
      final linea = Path()..addPolygon(puntos, false);
      final base = _arriba + alto;
      canvas.drawPath(
        Path.from(linea)
          ..lineTo(puntos.last.dx, base)
          ..lineTo(puntos.first.dx, base)
          ..close(),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [estilo.color.withValues(alpha: 0.22), estilo.color.withValues(alpha: 0.02)],
          ).createShader(Rect.fromLTWH(0, _arriba, size.width, alto)),
      );
      canvas.drawPath(
          linea,
          Paint()
            ..color = estilo.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round);
      for (final (i, p) in puntos.indexed) {
        canvas.drawCircle(p, i == puntos.length - 1 ? 5 : (hueco < 14 ? 2 : 3.5), Paint()..color = estilo.color);
      }
    }

    // Debajo: la cifra, la segunda cifra y la fecha
    final ultimo = datos.length - 1;
    final cada = tipo == _Tipo.linea ? math.max(1, (anchoCifra / hueco).ceil()) : 1;
    // Siempre la última y la primera; entre medias, las que quepan sin pisarse
    bool seEscribe(int i) => i == 0 || ((ultimo - i) % cada == 0 && i * hueco >= anchoCifra * 0.95);
    for (final (i, d) in datos.indexed) {
      if (tipo == _Tipo.linea && !seEscribe(i)) continue;
      var arriba = _arriba + alto + 6 * estilo.escala;
      void linea(String s, TextStyle e, double salto) {
        final t = _texto(s, e);
        t.paint(canvas, Offset((cx(i) - t.width / 2).clamp(0.0, math.max(0.0, size.width - t.width)), arriba));
        arriba += salto * estilo.escala;
      }

      linea(d.texto, estilo.cifra, 16);
      if (dos) linea(d.texto2 ?? '', estilo.cifra2, 15);
      if (d.pie.isNotEmpty) linea(d.pie, estilo.pie, 14);
    }
  }

  @override
  bool shouldRepaint(covariant _PintorDatos old) => old.datos != datos || old.estilo.color != estilo.color || old.media != media;
}
