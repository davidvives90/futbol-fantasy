import 'package:flutter/material.dart';

import 'idioma.dart';
import 'theme.dart';

/// 0130: la tabla de cada deporte: qué columnas tiene y cuánto vale ganar, empatar y perder.
class TablaDeporte {
  const TablaDeporte(this.favor, this.contra,
      {this.empate = true, this.porcentaje = false, this.victoria = 3, this.puntosEmpate = 1, this.derrota = 0, this.porSets = false});

  /// Siglas de lo que se marca: GF y GC, PF y PC, SF y SC, CF y CC.
  final String favor, contra;
  final bool empate, porcentaje, porSets;
  final int victoria, puntosEmpate, derrota;

  static TablaDeporte de(String deporte) => switch (deporte) {
        'baloncesto' => const TablaDeporte('PF', 'PC', empate: false, victoria: 2, puntosEmpate: 0, derrota: 1),
        'voleibol' => const TablaDeporte('SF', 'SC', empate: false, puntosEmpate: 0, porSets: true),
        'balonmano' => const TablaDeporte('GF', 'GC', victoria: 2),
        'rugby' => const TablaDeporte('PF', 'PC', victoria: 4, puntosEmpate: 2),
        'beisbol' => const TablaDeporte('CF', 'CC', empate: false, porcentaje: true, victoria: 1, puntosEmpate: 0),
        'futbol_americano' => const TablaDeporte('PF', 'PC', porcentaje: true, victoria: 2),
        'ultimate' => const TablaDeporte('PF', 'PC', empate: false, puntosEmpate: 0),
        'otro' => const TablaDeporte('PF', 'PC'),
        _ => const TablaDeporte('GF', 'GC'),
      };
}

class FilaTabla {
  const FilaTabla({
    required this.id,
    required this.nombre,
    required this.pts,
    required this.pj,
    required this.g,
    required this.e,
    required this.p,
    required this.gf,
    required this.gc,
    required this.ultimos,
    this.antes,
    this.mio = false,
    this.zona,
    this.escudo,
  });
  final String id, nombre;

  /// Puntos o, donde manda, el porcentaje de victorias («75,0»).
  final String pts;
  final int pj, g, e, p, gf, gc;

  /// G, E y P, del más antiguo al más reciente.
  final String ultimos;

  /// Puesto en la jornada anterior (para la flecha).
  final int? antes;
  final bool mio;
  final Color? zona;
  final Widget? escudo;
}

/// PTS · PJ · G · E · P · a favor · en contra · DIF · racha. En el móvil cabe entera (la racha, bajo el nombre);
/// en tableta y ordenador la racha tiene su columna.
class TablaClasificacion extends StatelessWidget {
  const TablaClasificacion({super.key, required this.filas, required this.deporte, this.titulo = 'Equipo', this.onTap, this.desde = 0});
  final List<FilaTabla> filas;
  final String deporte, titulo;
  final ValueChanged<FilaTabla>? onTap;
  final int desde;

  @override
  Widget build(BuildContext context) {
    final d = TablaDeporte.de(deporte);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final col = AppColores.of(context);
    final escala = MediaQuery.textScalerOf(context).scale(10) / 10;
    final grandes = filas.any((f) => f.gf > 99 || f.gc > 99);

    return LayoutBuilder(builder: (context, c) {
      final ancho = c.maxWidth >= 600;
      double w(double x) => x * escala * (ancho ? 1.35 : 1);
      final cols = <(String, double, String Function(FilaTabla), bool)>[
        (d.porcentaje ? '%' : tr('PTS'), d.porcentaje ? 38 : 30, (f) => f.pts, true),
        (tr('PJ'), 24, (f) => '${f.pj}', false),
        (tr('G'), 22, (f) => '${f.g}', false),
        if (d.empate) (tr('E'), 22, (f) => '${f.e}', false),
        (tr('P'), 22, (f) => '${f.p}', false),
        (tr(d.favor), grandes ? 34 : 26, (f) => '${f.gf}', false),
        (tr(d.contra), grandes ? 34 : 26, (f) => '${f.gc}', false),
        (tr('DIF'), grandes ? 40 : 34, (f) => '${f.gf - f.gc > 0 ? '+' : ''}${f.gf - f.gc}', false),
      ];
      final puesto = ancho ? 62.0 * escala : 32.0 * escala;
      final racha = ancho ? 128.0 * escala : 0.0;
      final fijo = puesto + racha + cols.fold(0.0, (s, x) => s + w(x.$2)) + 12;
      // Con letra muy grande o pantallas muy estrechas se desliza, antes que cortar nombres
      final total = c.maxWidth - fijo < 92 * escala ? fijo + 92 * escala : c.maxWidth;
      final estilo = ancho ? t.bodyMedium : t.bodySmall?.copyWith(fontSize: 13, color: cs.onSurface);

      Widget bolas(String u, double s) => Row(mainAxisSize: MainAxisSize.min, children: [
            for (final x in u.split(''))
              Container(
                width: s,
                height: s,
                margin: EdgeInsets.only(right: ancho ? 3 : 2),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    shape: BoxShape.circle, color: switch (x) { 'G' => col.exito, 'E' => cs.onSurfaceVariant, _ => col.aviso }),
                child: Text(tr(x),
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontSize: s * 0.6, height: 1, fontWeight: FontWeight.w800, color: cs.surface)),
              ),
          ]);

      Widget flecha(int pos, FilaTabla f) {
        final dif = f.antes == null ? 0 : f.antes! - pos;
        if (dif == 0) return const SizedBox.shrink();
        return Text('${dif > 0 ? '▲' : '▼'}${dif.abs()}',
            semanticsLabel: dif > 0 ? trf('sube {n}', {'n': dif}) : trf('baja {n}', {'n': -dif}),
            style: TextStyle(fontSize: 11, height: 1.1, fontWeight: FontWeight.w700, color: dif > 0 ? col.exito : col.aviso));
      }

      final tabla = SizedBox(
        width: total,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            color: cs.surfaceContainerHighest,
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              SizedBox(width: puesto),
              Expanded(child: Text(tr(titulo), style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w700))),
              for (final (n, x, _, fuerte) in cols)
                SizedBox(
                  width: w(x),
                  child: Text(n,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: t.labelSmall?.copyWith(color: fuerte ? cs.onSurface : cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
                ),
              if (ancho)
                SizedBox(
                  width: racha,
                  child: Text(tr('Racha'),
                      textAlign: TextAlign.center,
                      style: t.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
                ),
              const SizedBox(width: 4),
            ]),
          ),
          for (final (i, f) in filas.indexed)
            InkWell(
              onTap: onTap == null ? null : () => onTap!(f),
              child: Container(
                constraints: BoxConstraints(minHeight: ancho ? 56 : 62),
                padding: const EdgeInsets.fromLTRB(0, 6, 4, 6),
                decoration: BoxDecoration(
                  color: f.mio ? cs.primary.withValues(alpha: 0.06) : null,
                  border: Border(
                    top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
                    left: BorderSide(color: f.zona ?? Colors.transparent, width: 4),
                  ),
                ),
                child: Row(children: [
                  SizedBox(
                    width: puesto,
                    child: ancho
                        ? Row(children: [
                            const SizedBox(width: 10),
                            Text('${desde + i + 1}', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            const SizedBox(width: 6),
                            flecha(i + 1, f),
                          ])
                        : Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('${desde + i + 1}', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            flecha(i + 1, f),
                          ]),
                  ),
                  if (ancho && f.escudo != null) ...[f.escudo!, const SizedBox(width: 10)],
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(f.nombre,
                            style: t.bodyMedium?.copyWith(height: 1.2, fontWeight: f.mio ? FontWeight.w800 : FontWeight.w600)),
                        if (!ancho && f.ultimos.isNotEmpty)
                          Padding(padding: const EdgeInsets.only(top: 4), child: bolas(f.ultimos, 16)),
                      ]),
                    ),
                  ),
                  for (final (_, x, v, fuerte) in cols)
                    SizedBox(
                      width: w(x),
                      child: Text(v(f),
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: fuerte ? t.titleSmall?.copyWith(fontWeight: FontWeight.w800) : estilo),
                    ),
                  if (ancho) SizedBox(width: racha, child: Center(child: bolas(f.ultimos, 20))),
                ]),
              ),
            ),
        ]),
      );
      return Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: total > c.maxWidth ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: tabla) : tabla,
      );
    });
  }
}

/// «Los 5 últimos…» al pie de una tabla.
class PieTabla extends StatelessWidget {
  const PieTabla({super.key, this.antes, this.extra});
  final String? antes;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (extra != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: extra),
          Text([if (antes != null) antes!, tr('Racha: sus 5 últimos partidos, el más reciente a la derecha.')].join(' '),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      );
}

/// Las iniciales de un equipo sobre un color fijo.
class EscudoIniciales extends StatelessWidget {
  const EscudoIniciales(this.nombre, {super.key, this.tamano = 32});
  final String nombre;
  final double tamano;
  static const _colores = [0xFF1F4E79, 0xFF8A4B12, 0xFF2E6B60, 0xFF6A4C93, 0xFF7A1F2B, 0xFF3F4A5A, 0xFF16204A, 0xFF5B5B14];

  @override
  Widget build(BuildContext context) {
    final p = nombre.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2).map((x) => x.characters.first.toUpperCase()).join();
    final h = nombre.codeUnits.fold(0, (a, b) => (a * 31 + b) & 0xFFFF);
    return ExcludeSemantics(
      child: Container(
        width: tamano,
        height: tamano,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Color(_colores[h % _colores.length]), borderRadius: BorderRadius.circular(tamano * 0.3)),
        child: Text(p,
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: tamano * 0.38, height: 1, fontWeight: FontWeight.w800, color: Colors.white)),
      ),
    );
  }
}
