import 'package:flutter/material.dart';

import '../../core/idioma.dart';
import '../../core/tabla_clasificacion.dart';
import 'datos_estadisticas.dart';

/// 0130: la clasificación de la liga. En una pachanga los equipos cambian cada semana, así que es de jugadores:
/// puntos por ganar y empatar, y los goles de su equipo cuando jugó. La misma dentro y en el enlace público.
class TablaLigaPuestos extends StatelessWidget {
  const TablaLigaPuestos({super.key, required this.datos, required this.periodo, required this.nombre, this.yo, this.escudo, this.onTap});
  final DatosEstadisticas datos;
  final int? periodo;
  final String? Function(String id) nombre;
  final Widget Function(String id)? escudo;
  final String? yo;
  final ValueChanged<String>? onTap;

  int _pts(Resumen r) {
    final d = TablaDeporte.de(datos.deporte);
    return r.ganados * d.victoria + r.empatados * d.puntosEmpate + r.perdidos * d.derrota;
  }

  double _pct(Resumen r) {
    final n = r.ganados + r.empatados + r.perdidos;
    return n == 0 ? 0 : 100 * (r.ganados + r.empatados / 2) / n;
  }

  List<(String, Resumen)> _orden(List<PartidoJugado> en, {required bool conImportado}) {
    final pct = TablaDeporte.de(datos.deporte).porcentaje;
    final l = [
      for (final id in datos.jugadores)
        if (nombre(id) != null) (id, Resumen(datos.filasDe(id, en), en.length, datos.duracion, conImportado ? datos.importado[id] : null))
    ].where((x) => x.$2.jugados > 0).toList();
    return l
      ..sort((a, b) {
        for (final c in [
          if (pct) _pct(b.$2).compareTo(_pct(a.$2)),
          _pts(b.$2).compareTo(_pts(a.$2)),
          (b.$2.golesFavor - b.$2.golesContra).compareTo(a.$2.golesFavor - a.$2.golesContra),
          b.$2.golesFavor.compareTo(a.$2.golesFavor),
        ]) {
          if (c != 0) return c;
        }
        return compararNombres(nombre(a.$1)!, nombre(b.$1)!);
      });
  }

  @override
  Widget build(BuildContext context) {
    final d = TablaDeporte.de(datos.deporte);
    final en = datos.ultimos(periodo);
    final ahora = _orden(en, conImportado: periodo == null);
    final antes = en.length < 2
        ? const <String, int>{}
        : {for (final (i, x) in _orden(en.sublist(1), conImportado: periodo == null).indexed) x.$1: i + 1};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: TablaClasificacion(
          titulo: 'Jugador',
          deporte: datos.deporte,
          onTap: onTap == null ? null : (f) => onTap!(f.id),
          filas: [
            for (final (id, r) in ahora)
              FilaTabla(
                id: id,
                nombre: nombre(id)!,
                pts: d.porcentaje ? _pct(r).toStringAsFixed(0) : '${_pts(r)}',
                pj: r.jugados,
                g: r.ganados,
                e: r.empatados,
                p: r.perdidos,
                gf: r.golesFavor,
                gc: r.golesContra,
                ultimos: r.filas.take(5).map((f) => f.resultado).toList().reversed.join(),
                antes: antes[id],
                mio: id == yo,
                escudo: escudo?.call(id),
              ),
          ],
        ),
      ),
      PieTabla(
        antes: [
          if (d.porcentaje)
            tr('Ordenada por porcentaje de victorias.')
          else if (d.empate)
            trf('{g} puntos por partido ganado y {e} por empate.', {'g': d.victoria, 'e': d.puntosEmpate})
          else if (d.derrota > 0)
            trf('{g} puntos por partido ganado y {p} por perdido.', {'g': d.victoria, 'p': d.derrota})
          else
            trf('{g} puntos por partido ganado.', {'g': d.victoria}),
          trf('{f} y {c}: lo que marcó y encajó su equipo cuando jugó.', {'f': tr(d.favor), 'c': tr(d.contra)}),
        ].join(' '),
      ),
    ]);
  }
}
