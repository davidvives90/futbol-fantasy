import 'package:flutter/material.dart';

import 'idioma.dart';
import 'theme.dart';

/// 0067: «capturas» de las tarjetas de ayuda. Cada escena dibuja en miniatura la pantalla real de la app
/// (mismos componentes, colores y textos traducidos) con datos de ejemplo, y remarca con un círculo animado
/// el botón o el dato que explica la tarjeta. Como se dibujan en vivo, siempre están al día y en tu idioma.
Widget? escenaGuia(String? id) {
  if (id == null) return null;
  final f = _escenas[id];
  return f == null ? null : Builder(builder: f);
}

// ───────────────────────── Piezas

/// Móvil en miniatura: la pantalla se dibuja a 360 de ancho y se escala para caber.
class MarcoPantalla extends StatelessWidget {
  const MarcoPantalla({super.key, required this.titulo, required this.child, this.pestana, this.acciones = const []});
  final String titulo;
  final Widget child;

  /// Pestaña marcada en la barra inferior (0 Inicio, 1 Fantasy, 2 Liga) o null sin barra.
  final int? pestana;
  final List<IconData> acciones;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return FittedBox(
      fit: BoxFit.contain,
      child: Container(
        width: 360,
        height: 440,
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Colors.black.withValues(alpha: 0.85), width: 6),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 18, offset: Offset(0, 8))],
        ),
        clipBehavior: Clip.antiAlias,
        child: IgnorePointer(
          child: Column(children: [
            Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              color: cs.surface,
              child: Row(children: [
                Expanded(child: Text(tr(titulo), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                for (final a in acciones) Padding(padding: const EdgeInsets.only(left: 14), child: Icon(a, size: 22)),
              ]),
            ),
            Expanded(child: ClipRect(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: child))),
            if (pestana != null)
              Container(
                height: 58,
                color: cs.surfaceContainer,
                child: Row(children: [
                  for (final (i, icono, texto) in const [
                    (0, Icons.home, 'Inicio'),
                    (1, Icons.shield, 'Fantasy'),
                    (2, Icons.groups, 'Liga'),
                  ])
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
                          decoration: BoxDecoration(
                            color: i == pestana ? cs.secondaryContainer : null,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(icono, size: 20, color: i == pestana ? cs.onSecondaryContainer : cs.onSurfaceVariant),
                        ),
                        Text(tr(texto), style: t.labelSmall),
                      ]),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Círculo que late alrededor de lo importante, con una etiqueta opcional («Pulsa aquí»).
class Resaltar extends StatefulWidget {
  const Resaltar({super.key, required this.child, this.etiqueta, this.radio = 14, this.arriba = false});
  final Widget child;
  final String? etiqueta;
  final double radio;

  /// La etiqueta va encima (por defecto, debajo).
  final bool arriba;

  @override
  State<Resaltar> createState() => _ResaltarState();
}

class _ResaltarState extends State<Resaltar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const rojo = Color(0xFFF2A229); // resaltado en oro de la marca (el rojo es solo para errores)
    final etiqueta = widget.etiqueta == null
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: rojo, borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.touch_app, size: 16, color: Colors.white),
              const SizedBox(width: 4),
              Text(tr(widget.etiqueta!),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
            ]),
          );
    final anillo = AnimatedBuilder(
      animation: _c,
      builder: (_, hijo) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radio + 3),
          border: Border.all(color: rojo, width: 3),
          boxShadow: [BoxShadow(color: rojo.withValues(alpha: 0.25 + 0.35 * _c.value), blurRadius: 6 + 10 * _c.value, spreadRadius: 1 + 3 * _c.value)],
        ),
        child: hijo,
      ),
      child: widget.child,
    );
    if (etiqueta == null) return anillo;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (widget.arriba) ...[etiqueta, const SizedBox(height: 4)],
      anillo,
      if (!widget.arriba) ...[const SizedBox(height: 4), etiqueta],
    ]);
  }
}

Widget _avatar(BuildContext c, String nombre, {double r = 16}) {
  final cs = Theme.of(c).colorScheme;
  return CircleAvatar(
    radius: r,
    backgroundColor: cs.primaryContainer,
    child: Text(nombre.characters.first, style: TextStyle(color: cs.onPrimaryContainer, fontWeight: FontWeight.w700, fontSize: r * 0.8)),
  );
}

Widget _fila(BuildContext c, String nombre, String sub, {Widget? final_, Widget? delante}) => ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: delante ?? _avatar(c, nombre),
      title: Text(nombre, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(tr(sub)),
      trailing: final_,
    );

Widget _tarjeta(BuildContext c, List<Widget> hijos, {EdgeInsets? p}) => Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: p ?? const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: hijos),
      ),
    );

/// Botones Voy · Duda · No voy, como en la convocatoria.
Widget _botonesAsistencia(BuildContext c, {int elegido = -1, int resaltar = -1}) {
  final cs = Theme.of(c).colorScheme;
  final col = AppColores.of(c);
  final datos = [
    ('Voy', Icons.check_circle_outline, col.exito),
    ('Duda', Icons.help_outline, col.aviso),
    ('No voy', Icons.cancel_outlined, cs.outline),
  ];
  return Row(children: [
    for (var i = 0; i < 3; i++)
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: () {
            final (texto, icono, color) = datos[i];
            final sel = i == elegido;
            final b = Container(
              height: 60,
              decoration: BoxDecoration(
                color: sel ? color : null,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: color.withValues(alpha: sel ? 1 : 0.5)),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icono, color: sel ? Colors.white : color, size: 22),
                Text(tr(texto), style: TextStyle(color: sel ? Colors.white : color, fontWeight: FontWeight.w700)),
              ]),
            );
            return i == resaltar ? Resaltar(radio: 20, etiqueta: 'Pulsa aquí', child: b) : b;
          }(),
        ),
      ),
  ]);
}

Widget _cabeceraPartido(BuildContext c) {
  final t = Theme.of(c).textTheme;
  final cs = Theme.of(c).colorScheme;
  return Row(children: [
    Icon(Icons.event, color: cs.primary),
    const SizedBox(width: 8),
    Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${tr('Lunes')} · 21:00', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        Text('Polideportivo Norte · 8/10', style: t.bodySmall),
      ]),
    ),
  ]);
}

Widget _pestanasArriba(BuildContext c, List<String> pestanas, int elegida, {int resaltar = -1}) {
  final cs = Theme.of(c).colorScheme;
  final t = Theme.of(c).textTheme;
  return Container(
    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant))),
    child: Row(children: [
      for (var i = 0; i < pestanas.length; i++)
        Expanded(
          child: () {
            final w = Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: i == elegida ? cs.primary : Colors.transparent, width: 3)),
              ),
              child: Text(tr(pestanas[i]),
                  textAlign: TextAlign.center,
                  style: t.labelLarge?.copyWith(color: i == elegida ? cs.primary : cs.onSurfaceVariant)),
            );
            return i == resaltar ? Resaltar(radio: 6, child: w) : w;
          }(),
        ),
    ]),
  );
}

Widget _precio(BuildContext c, String valor, bool sube) {
  final col = AppColores.of(c);
  final cs = Theme.of(c).colorScheme;
  return Row(mainAxisSize: MainAxisSize.min, children: [
    Text(valor, style: const TextStyle(fontWeight: FontWeight.w700)),
    Icon(sube ? Icons.arrow_drop_up : Icons.arrow_drop_down, color: sube ? col.exito : cs.onSurfaceVariant),
  ]);
}

Widget _estrellas(int n, {double tam = 20}) => Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 5; i++) Icon(i < n ? Icons.star_rounded : Icons.star_outline_rounded, color: const Color(0xFFF2A900), size: tam),
    ]);

// ───────────────────────── Escenas

final Map<String, WidgetBuilder> _escenas = {
  // Inicio
  'inicio_partido': (c) => MarcoPantalla(titulo: 'Inicio', pestana: 0, child: Column(children: [
        const SizedBox(height: 6),
        _tarjeta(c, [_cabeceraPartido(c), const SizedBox(height: 12), _botonesAsistencia(c, resaltar: 0)]),
        _tarjeta(c, [_fila(c, 'Jueves · 20:30', 'Liga del barrio · 5/10')]),
      ])),
  'inicio_pendiente': (c) => MarcoPantalla(titulo: 'Inicio', pestana: 0, child: Column(children: [
        const SizedBox(height: 6),
        Resaltar(
          etiqueta: 'Lo pendiente',
          child: Card(
            margin: EdgeInsets.zero,
            color: Theme.of(c).colorScheme.tertiaryContainer,
            child: Column(children: [
              _fila(c, tr('Vota a tus compañeros'), 'Partido del lunes', delante: const Icon(Icons.star_rounded), final_: const Icon(Icons.chevron_right)),
              _fila(c, tr('Tienes pagos pendientes'), '6,00 €', delante: const Icon(Icons.payments_outlined), final_: const Icon(Icons.chevron_right)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        _tarjeta(c, [_cabeceraPartido(c)]),
      ])),
  'inicio_ligas': (c) => MarcoPantalla(titulo: 'Inicio', pestana: 0, child: Column(children: [
        const SizedBox(height: 8),
        Resaltar(
          etiqueta: 'Elige la liga',
          child: Wrap(spacing: 6, children: [
            Chip(label: Text(tr('Todas mis ligas')), backgroundColor: Theme.of(c).colorScheme.secondaryContainer),
            const Chip(avatar: CircleAvatar(backgroundColor: Color(0xFF1565C0)), label: Text('Lunes')),
            const Chip(avatar: CircleAvatar(backgroundColor: Color(0xFFD9822B)), label: Text('Jueves')),
          ]),
        ),
        const SizedBox(height: 10),
        _tarjeta(c, [_fila(c, 'Lunes · 21:00', 'Polideportivo Norte · 8/10', delante: const CircleAvatar(radius: 6, backgroundColor: Color(0xFF1565C0)))]),
        _tarjeta(c, [_fila(c, 'Jueves · 20:30', 'Campo del barrio · 5/10', delante: const CircleAvatar(radius: 6, backgroundColor: Color(0xFFD9822B)))]),
      ])),

  // Convocatoria
  'partido_voy': (c) => MarcoPantalla(titulo: 'Partido', acciones: const [Icons.share], child: Column(children: [
        const SizedBox(height: 6),
        _tarjeta(c, [_cabeceraPartido(c), const SizedBox(height: 12), _botonesAsistencia(c, resaltar: 0)]),
        _fila(c, 'Pepe', 'Fijo', final_: Icon(Icons.check_circle, color: AppColores.of(c).exito)),
        _fila(c, 'Luis', 'Fijo', final_: Icon(Icons.help, color: AppColores.of(c).aviso)),
      ])),
  'partido_espera': (c) => MarcoPantalla(titulo: 'Partido', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 6),
        Text('${tr('Convocados')} 10/10', style: Theme.of(c).textTheme.titleSmall),
        _fila(c, 'Pepe', 'Fijo', final_: Icon(Icons.check_circle, color: AppColores.of(c).exito)),
        _fila(c, 'Marta', 'Fijo', final_: Icon(Icons.check_circle, color: AppColores.of(c).exito)),
        const Divider(),
        Resaltar(
          etiqueta: 'Lista de espera',
          child: Column(children: [
            _fila(c, 'Álex', '1.º suplente', final_: const Icon(Icons.hourglass_top)),
            _fila(c, 'Dani', '2.º suplente', final_: const Icon(Icons.hourglass_top)),
          ]),
        ),
      ])),
  'partido_equipos': (c) {
    final col = AppColores.of(c);
    Widget equipo(String nombre, Color color, List<String> j, String pct) => Expanded(
          child: Card(
            margin: const EdgeInsets.all(3),
            child: Column(children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(6),
                color: color,
                child: Text('${tr(nombre)} · $pct', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
              for (final n in j) Padding(padding: const EdgeInsets.all(5), child: Text(n)),
            ]),
          ),
        );
    return MarcoPantalla(titulo: 'Equipos', child: Column(children: [
      const SizedBox(height: 6),
      Resaltar(
        etiqueta: 'Equipos igualados',
        child: Row(children: [
          equipo('Blancos', col.equipo1, const ['Pepe', 'Luis', 'Marta', 'Álex', 'Sara'], '51 %'),
          equipo('Color', col.equipo2, const ['Dani', 'Carlos', 'Javi', 'Nico', 'Iván'], '49 %'),
        ]),
      ),
    ]));
  },
  'partido_compartir': (c) => MarcoPantalla(titulo: 'Partido', acciones: const [Icons.share], child: Stack(children: [
        Column(children: [
          const SizedBox(height: 6),
          _tarjeta(c, [_cabeceraPartido(c)]),
          _fila(c, 'Pepe', 'Fijo'),
          _fila(c, 'Luis', 'Fijo'),
        ]),
        const Positioned(right: 0, top: 0, child: Resaltar(radio: 20, etiqueta: 'Compartir', child: Padding(padding: EdgeInsets.all(6), child: Icon(Icons.share)))),
      ])),

  // Después del partido
  'post_resultado': (c) {
    final t = Theme.of(c).textTheme;
    final col = AppColores.of(c);
    return MarcoPantalla(titulo: 'Resultado', child: Column(children: [
      const SizedBox(height: 10),
      Resaltar(
        etiqueta: 'Pon el resultado',
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          CircleAvatar(backgroundColor: col.equipo1, radius: 10),
          const SizedBox(width: 8),
          Text('5 - 3', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(width: 8),
          CircleAvatar(backgroundColor: col.equipo2, radius: 10),
        ]),
      ),
      const SizedBox(height: 10),
      _fila(c, 'Pepe', '⚽ ⚽', final_: const Icon(Icons.add_circle_outline)),
      _fila(c, 'Marta', '⚽ 👟', final_: const Icon(Icons.add_circle_outline)),
    ]));
  },
  'post_estrellas': (c) => MarcoPantalla(titulo: 'Valoraciones', child: Column(children: [
        const SizedBox(height: 6),
        _fila(c, 'Pepe', 'Delantero', final_: Resaltar(radio: 8, etiqueta: 'Toca las estrellas', child: _estrellas(4))),
        _fila(c, 'Luis', 'Defensa', final_: _estrellas(3)),
        _fila(c, 'Marta', 'Centro', final_: _estrellas(5)),
      ])),
  'post_mvp': (c) {
    Widget puesto(String n, String nombre, double alto, Color color, {bool res = false}) {
      final w = Column(mainAxisAlignment: MainAxisAlignment.end, children: [
        _avatar(c, nombre, r: 20),
        Text(nombre, style: const TextStyle(fontWeight: FontWeight.w700)),
        Container(
          width: 70,
          height: alto,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.vertical(top: Radius.circular(8))),
          child: Text(n, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
        ),
      ]);
      return res ? Resaltar(radio: 10, etiqueta: 'MVP', arriba: true, child: w) : w;
    }

    return MarcoPantalla(titulo: 'Top 3', child: Center(
      child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        puesto('2', 'Luis', 80, const Color(0xFF90A4AE)),
        const SizedBox(width: 8),
        puesto('1', 'Marta', 120, const Color(0xFFF2A900), res: true),
        const SizedBox(width: 8),
        puesto('3', 'Pepe', 56, const Color(0xFFB87333)),
      ]),
    ));
  },
  'post_puntos': (c) => MarcoPantalla(titulo: 'Tus puntos', child: Column(children: [
        const SizedBox(height: 6),
        for (final (txt, p) in const [('Jugar', '+2'), ('Ganar', '+3'), ('Goles', '+4'), ('Nota de los compañeros', '+3'), ('MVP', '+3')])
          _fila(c, tr(txt), '', delante: const Icon(Icons.add_circle_outline, size: 20), final_: Text(p, style: const TextStyle(fontWeight: FontWeight.w700))),
        const Divider(),
        Resaltar(child: _fila(c, tr('Total'), '', delante: const Icon(Icons.emoji_events), final_: const Text('15', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)))),
      ])),

  // Clasificación
  'clasif_rankings': (c) => MarcoPantalla(titulo: 'Clasificación', pestana: 2, child: Column(children: [
        _pestanasArriba(c, const ['Puntos', 'Goles', 'MVP'], 0, resaltar: 1),
        for (final (i, n, p) in const [(1, 'Marta', '86'), (2, 'Pepe', '79'), (3, 'Luis', '71'), (4, 'Dani', '64')])
          _fila(c, n, '', delante: Text('$i', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), final_: Text(p, style: const TextStyle(fontWeight: FontWeight.w700))),
      ])),
  'clasif_ideal': (c) => MarcoPantalla(titulo: 'Equipo ideal', acciones: const [Icons.share], child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(color: const Color(0xFF2E7D32), borderRadius: BorderRadius.circular(16)),
        child: Stack(children: [
          for (final (x, y, n) in const [(0.5, 0.12, 'Marta'), (0.2, 0.42, 'Pepe'), (0.8, 0.42, 'Luis'), (0.35, 0.72, 'Dani'), (0.65, 0.72, 'Álex')])
            Align(
              alignment: Alignment(x * 2 - 1, y * 2 - 1),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                n == 'Marta' ? Resaltar(radio: 22, child: _avatar(c, n, r: 20)) : _avatar(c, n, r: 20),
                Text(n, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ]),
            ),
        ]),
      )),
  'clasif_cara': (c) => MarcoPantalla(titulo: 'Ficha de Pepe', child: Column(children: [
        const SizedBox(height: 6),
        _pestanasArriba(c, const ['Resumen', 'Cara a cara', 'Logros'], 1, resaltar: 1),
        _fila(c, 'Marta', '6 G · 2 E · 4 P', final_: const Text('+2', style: TextStyle(fontWeight: FontWeight.w700))),
        _fila(c, 'Luis', '3 G · 1 E · 7 P', final_: const Text('-4', style: TextStyle(fontWeight: FontWeight.w700))),
      ])),
  'clasif_palmares': (c) => MarcoPantalla(titulo: 'Palmarés', child: Column(children: [
        const SizedBox(height: 6),
        Resaltar(child: _fila(c, tr('Campeón'), '2025-26 · Marta', delante: const Icon(Icons.emoji_events, color: Color(0xFFF2A900), size: 30))),
        _fila(c, tr('Pichichi'), 'Pepe · 24 ⚽', delante: const Icon(Icons.sports_soccer, size: 28)),
        _fila(c, 'MVP', 'Luis · 9 ⭐', delante: const Icon(Icons.star_rounded, color: Color(0xFFF2A900), size: 28)),
      ])),

  // Fantasy
  'fantasy_equipo': (c) => MarcoPantalla(titulo: 'Fantasy', pestana: 1, child: Column(children: [
        _pestanasArriba(c, const ['Mi equipo', 'Mercado', 'Actividad'], 0),
        const SizedBox(height: 6),
        Resaltar(
          etiqueta: 'Tu dinero',
          child: _tarjeta(c, [
            Row(children: [
              const Icon(Icons.account_balance_wallet_outlined),
              const SizedBox(width: 8),
              Text(tr('Saldo'), style: const TextStyle(fontWeight: FontWeight.w600)),
              const Spacer(),
              const Text('42 M', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ]),
          ]),
        ),
        _fila(c, 'Marta', 'Centro', final_: _precio(c, '68 M', true)),
        _fila(c, 'Pepe', 'Delantero', final_: _precio(c, '55 M', false)),
      ])),
  'fantasy_mercado': (c) => MarcoPantalla(titulo: 'Fantasy', pestana: 1, child: Column(children: [
        _pestanasArriba(c, const ['Mi equipo', 'Mercado', 'Actividad'], 1),
        _fila(c, 'Dani', 'Defensa', final_: Row(mainAxisSize: MainAxisSize.min, children: [
          _precio(c, '40 M', true),
          const SizedBox(width: 8),
          Resaltar(
            radio: 16,
            etiqueta: 'Fichar',
            child: FilledButton(onPressed: () {}, child: Text(tr('Fichar'))),
          ),
        ])),
        _fila(c, 'Álex', 'Portero', final_: _precio(c, '35 M', false)),
        _fila(c, 'Sara', 'Delantera', final_: _precio(c, '61 M', true)),
      ])),
  'fantasy_alineacion': (c) => MarcoPantalla(titulo: 'Alineación', child: Column(children: [
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFF2E7D32), borderRadius: BorderRadius.circular(16)),
            child: Stack(children: [
              for (final (x, y, n) in const [(0.5, 0.15, 'Sara'), (0.25, 0.5, 'Marta'), (0.75, 0.5, 'Pepe'), (0.5, 0.85, 'Álex')])
                Align(
                  alignment: Alignment(x * 2 - 1, y * 2 - 1),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _avatar(c, n, r: 18),
                    Text(n, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ]),
                ),
            ]),
          ),
        ),
        Resaltar(
          etiqueta: 'Banquillo',
          arriba: true,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [_avatar(c, 'Dani'), const SizedBox(width: 8), _avatar(c, 'Luis')]),
        ),
        const SizedBox(height: 8),
      ])),
  'fantasy_puntos': (c) => MarcoPantalla(titulo: 'Clasificación Fantasy', child: Column(children: [
        const SizedBox(height: 6),
        _fila(c, 'Sara (C)', 'Capitán · x2', final_: const Text('+18', style: TextStyle(fontWeight: FontWeight.w800))),
        _fila(c, 'Marta', '', final_: const Text('+12', style: TextStyle(fontWeight: FontWeight.w700))),
        _fila(c, 'Pepe', '', final_: const Text('+9', style: TextStyle(fontWeight: FontWeight.w700))),
        const Divider(),
        Resaltar(child: _fila(c, tr('Jornada'), '+39 pts', delante: const Icon(Icons.trending_up), final_: const Text('+3,9 M', style: TextStyle(fontWeight: FontWeight.w800)))),
      ])),
  'fantasy_vender': (c) => MarcoPantalla(titulo: 'Pepe', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 10),
        Center(child: _avatar(c, 'Pepe', r: 34)),
        const SizedBox(height: 6),
        Center(child: _precio(c, '55 M', true)),
        const SizedBox(height: 14),
        Resaltar(radio: 20, etiqueta: 'Vender', child: FilledButton.icon(onPressed: () {}, icon: const Icon(Icons.sell), label: Text(tr('Vender')))),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: () {}, icon: const Icon(Icons.gavel), label: Text(tr('Subastar'))),
        OutlinedButton.icon(onPressed: () {}, icon: const Icon(Icons.lock_outline), label: Text(tr('Cláusula'))),
      ])),

  // Porra
  'porra_1x2': (c) {
    final cs = Theme.of(c).colorScheme;
    Widget celda(String s, String cuota, {bool res = false}) {
      final w = Container(
        width: 90,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          Text(s, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          Text(cuota),
        ]),
      );
      return res ? Resaltar(etiqueta: 'Pulsa aquí', child: w) : w;
    }

    return MarcoPantalla(titulo: 'Porra', child: Column(children: [
      const SizedBox(height: 10),
      _tarjeta(c, [_cabeceraPartido(c)]),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, crossAxisAlignment: CrossAxisAlignment.start, children: [
        celda('1', '1,8', res: true),
        celda('X', '4,0'),
        celda('2', '2,3'),
      ]),
    ]));
  },
  'porra_bote': (c) => MarcoPantalla(titulo: 'Porra', child: Column(children: [
        const SizedBox(height: 8),
        Resaltar(
          etiqueta: 'El bote',
          child: Card(
            margin: EdgeInsets.zero,
            color: const Color(0xFFF2A900),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                const Icon(Icons.savings, size: 36, color: Colors.white),
                const SizedBox(width: 12),
                Text('120 M', style: Theme.of(c).textTheme.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _fila(c, tr('Pleno'), '70 %', delante: const Icon(Icons.gps_fixed)),
        _fila(c, '1-X-2', '30 %', delante: const Icon(Icons.check_circle_outline)),
      ])),
  'porra_publico': (c) => MarcoPantalla(titulo: 'Porra', child: Column(children: [
        const SizedBox(height: 6),
        Resaltar(
          etiqueta: 'Todos lo ven',
          child: Column(children: [
            _fila(c, 'Pepe', '3-2 · 1', final_: const Icon(Icons.visibility)),
            _fila(c, 'Marta', '2-2 · X', final_: const Icon(Icons.visibility)),
          ]),
        ),
        _fila(c, 'Luis', '1-3 · 2', final_: const Icon(Icons.visibility)),
      ])),
  'porra_cuotas': (c) => MarcoPantalla(titulo: 'Porra', child: Column(children: [
        const SizedBox(height: 6),
        _fila(c, tr('Gana Blancos'), '', delante: const Text('1', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), final_: const Text('1,8')),
        _fila(c, tr('Empate'), '', delante: const Text('X', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), final_: const Text('4,0')),
        _fila(c, tr('Gana Color'), '', delante: const Text('2', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            final_: const Resaltar(radio: 8, etiqueta: 'Cuota', child: Padding(padding: EdgeInsets.all(4), child: Text('2,3', style: TextStyle(fontWeight: FontWeight.w800))))),
      ])),
  'porra_cabeza': (c) => MarcoPantalla(titulo: 'Porra', child: Column(children: [
        const SizedBox(height: 10),
        Resaltar(child: _fila(c, tr('Máximo por partido'), '20 M', delante: const Icon(Icons.health_and_safety_outlined, size: 28))),
        _fila(c, tr('Solo mayores de 18'), '', delante: const Icon(Icons.verified_user_outlined, size: 28)),
        _fila(c, tr('Sin dinero real'), '', delante: const Icon(Icons.money_off, size: 28)),
      ])),

  // Pagos
  'caja_cuentas': (c) => MarcoPantalla(titulo: 'Pagos', child: Column(children: [
        const SizedBox(height: 6),
        _fila(c, 'Pepe', '', final_: Text('-6,00 €', style: TextStyle(color: AppColores.of(c).aviso, fontWeight: FontWeight.w700))),
        Resaltar(child: _fila(c, 'Luis', '', final_: Text('-12,00 €', style: TextStyle(color: AppColores.of(c).aviso, fontWeight: FontWeight.w700)))),
        _fila(c, 'Marta', '', final_: Text(tr('Al día'), style: TextStyle(color: AppColores.of(c).exito, fontWeight: FontWeight.w700))),
      ])),
  'caja_pagado': (c) => MarcoPantalla(titulo: 'Pagos', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 10),
        _tarjeta(c, [
          Text(tr('Tienes pagos pendientes'), style: Theme.of(c).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('6,00 €', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Resaltar(radio: 20, etiqueta: 'Pulsa aquí', child: FilledButton.icon(onPressed: () {}, icon: const Icon(Icons.check), label: Text(tr('Ya he pagado')))),
        ]),
      ])),
  'caja_recordatorios': (c) => MarcoPantalla(titulo: 'Convocatoria y cobro', child: Column(children: [
        const SizedBox(height: 6),
        Resaltar(
          child: SwitchListTile(value: true, onChanged: (_) {}, title: Text(tr('Recordar deudas')), subtitle: Text(tr('Cada semana'))),
        ),
        _fila(c, tr('Bizum'), '600 000 000', delante: const Icon(Icons.phone_android)),
      ])),
  'caja_bote': (c) {
    final cs = Theme.of(c).colorScheme;
    Widget objetivo(String n, double llevamos, double meta, {bool res = false}) {
      final w = _tarjeta(c, [
        Row(children: [
          Expanded(child: Text(n, style: const TextStyle(fontWeight: FontWeight.w700))),
          Text('${(100 * llevamos / meta).round()} %', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: llevamos / meta, minHeight: 10, color: cs.tertiary),
        ),
        const SizedBox(height: 4),
        Text(trf('Llevamos {a} de {b}', {'a': '${llevamos.toStringAsFixed(2).replaceAll('.', ',')} €', 'b': '${meta.toStringAsFixed(0)} €'}),
            style: Theme.of(c).textTheme.bodySmall),
      ]);
      return res ? Resaltar(etiqueta: 'Objetivo', child: w) : w;
    }

    return MarcoPantalla(titulo: 'Pagos', child: Column(children: [
      _pestanasArriba(c, const ['Mis pagos', 'Bote'], 1),
      const SizedBox(height: 8),
      Card(
        margin: EdgeInsets.zero,
        color: cs.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Icon(Icons.savings_outlined, size: 30, color: cs.onTertiaryContainer),
            const SizedBox(width: 10),
            Text('63,50 €', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: cs.onTertiaryContainer)),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      objetivo(tr('Balón nuevo'), 28.5, 35, res: true),
      objetivo(tr('Petos'), 0, 25),
    ]));
  },
  'caja_desglose': (c) {
    final col = AppColores.of(c);
    Widget fila(String a, String b, {bool f = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(child: Text(a, style: TextStyle(fontWeight: f ? FontWeight.w700 : FontWeight.w400))),
            Text(b, style: TextStyle(fontWeight: f ? FontWeight.w800 : FontWeight.w500, color: color)),
          ]),
        );
    return MarcoPantalla(titulo: 'Resultado', child: Column(children: [
      const SizedBox(height: 8),
      _tarjeta(c, [
        Text(tr('Cuentas del partido'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 6),
        fila(tr('Coste del campo'), '60,00 €'),
        fila(trf('{n} invitados × {p}', {'n': 2, 'p': '5,00 €'}), '10,00 €'),
        fila(trf('Resto entre {n} fijos', {'n': 8}), '6,25 €'),
        Resaltar(child: fila(tr('Redondeado a'), '6,50 €', f: true)),
        const Divider(),
        fila(tr('Al bote del equipo'), '+2,00 €', f: true, color: col.exito),
      ]),
    ]));
  },
};
