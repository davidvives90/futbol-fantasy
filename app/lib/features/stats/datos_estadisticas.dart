import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase.dart';
import '../../core/utils.dart';

/// 0099: todo lo jugado en la liga, partido a partido. La app calcula los últimos N o todo.
class FilaPartido {
  FilaPartido(Map<String, dynamic> m)
      : partidoId = m['p'] as String,
        miembroId = m['m'] as String,
        goles = toInt(m['g']),
        asistencias = toInt(m['a']),
        victorias = toInt(m['v']),
        empates = toInt(m['e']),
        derrotas = toInt(m['d']),
        golesFavor = toInt(m['gf']),
        golesContra = toInt(m['gc']),
        puntos = toDouble(m['pts']) ?? 0,
        mvp = (m['mvp'] ?? false) as bool,
        nota = toDouble(m['nota']),
        jugadas = {
          for (final e in ((m['j'] as Map?) ?? const {}).entries) '${e.key}': toInt(e.value),
        };
  final String partidoId, miembroId;
  final int goles, asistencias, victorias, empates, derrotas;
  /// 0130: lo que marcó y encajó su equipo.
  final int golesFavor, golesContra;
  final double puntos;
  final bool mvp;
  final double? nota;
  /// 0101: jugadas de su deporte (canasta, rebote…), si no es fútbol.
  final Map<String, int> jugadas;

  /// G / E / P del partido (con varios encuentros, el balance).
  String get resultado => victorias > derrotas ? 'G' : (derrotas > victorias ? 'P' : 'E');
}

class PartidoJugado {
  PartidoJugado(this.id, this.fecha);
  final String id;
  final DateTime fecha;
}

/// Totales importados de antes de usar la app (solo cuentan en «Todo»).
class Importado {
  Importado(Map<String, dynamic> m)
      : partidos = toInt(m['n']),
        goles = toInt(m['g']),
        asistencias = toInt(m['a']),
        victorias = toInt(m['v']),
        empates = toInt(m['e']),
        derrotas = toInt(m['d']),
        mvps = toInt(m['mvp']);
  final int partidos, goles, asistencias, victorias, empates, derrotas, mvps;
}

class DatosEstadisticas {
  DatosEstadisticas(Map<String, dynamic> m)
      : duracion = toInt(m['duracion'], 60),
        unidad = (m['unidad'] as String?) ?? 'goles',
        deporte = (m['deporte'] as String?) ?? 'futbol',
        partidos = [
          for (final x in (m['partidos'] as List? ?? const []))
            PartidoJugado(x['id'] as String, DateTime.parse(x['fecha'] as String).toLocal()),
        ],
        filas = [for (final x in (m['filas'] as List? ?? const [])) FilaPartido(Map<String, dynamic>.from(x as Map))],
        importado = {
          for (final x in (m['importado'] as List? ?? const []))
            (x as Map)['m'] as String: Importado(Map<String, dynamic>.from(x)),
        };

  final int duracion;
  /// 0101: goles · puntos · carreras (lo que suma al marcador en su deporte).
  final String unidad, deporte;
  /// Del más reciente al más antiguo.
  final List<PartidoJugado> partidos;
  final List<FilaPartido> filas;
  final Map<String, Importado> importado;

  late final Map<String, Map<String, FilaPartido>> _porMiembro = () {
    final r = <String, Map<String, FilaPartido>>{};
    for (final f in filas) {
      (r[f.miembroId] ??= {})[f.partidoId] = f;
    }
    return r;
  }();

  /// Los últimos [n] partidos de la liga (null = todos).
  List<PartidoJugado> ultimos(int? n) => n == null || n >= partidos.length ? partidos : partidos.sublist(0, n);

  /// Mis filas en esos partidos (del más reciente al más antiguo).
  List<FilaPartido> filasDe(String miembroId, List<PartidoJugado> en) {
    final mias = _porMiembro[miembroId] ?? const {};
    return [for (final p in en) if (mias[p.id] != null) mias[p.id]!];
  }

  /// Quién ha jugado alguna vez (o tiene historial importado).
  Set<String> get jugadores => {..._porMiembro.keys, ...importado.keys};

  Resumen resumen(String miembroId, int? n) {
    final en = ultimos(n);
    return Resumen(filasDe(miembroId, en), en.length, duracion, n == null ? importado[miembroId] : null);
  }
}

/// Los números de un jugador en un periodo. Sin puestos ni comparaciones: solo lo suyo.
class Resumen {
  Resumen(this.filas, this.partidosLiga, this.duracion, this.importado);
  final List<FilaPartido> filas;
  final int partidosLiga, duracion;
  final Importado? importado;

  int get _ip => importado?.partidos ?? 0;
  int get jugados => filas.length + _ip;
  int get goles => filas.fold(0, (s, f) => s + f.goles) + (importado?.goles ?? 0);
  int get asistencias => filas.fold(0, (s, f) => s + f.asistencias) + (importado?.asistencias ?? 0);
  int get mvps => filas.where((f) => f.mvp).length + (importado?.mvps ?? 0);
  int get ganados => filas.where((f) => f.resultado == 'G').length + (importado?.victorias ?? 0);
  int get empatados => filas.where((f) => f.resultado == 'E').length + (importado?.empates ?? 0);
  int get perdidos => filas.where((f) => f.resultado == 'P').length + (importado?.derrotas ?? 0);
  int get golesFavor => filas.fold(0, (s, f) => s + f.golesFavor);
  int get golesContra => filas.fold(0, (s, f) => s + f.golesContra);
  int get minutos => jugados * duracion;

  double? get golesPorPartido => jugados == 0 ? null : goles / jugados;
  double? get asistPorPartido => jugados == 0 ? null : asistencias / jugados;
  /// «1 gol cada X minutos»
  int? get minutosPorGol => goles == 0 ? null : (minutos / goles).round();
  int? get minutosPorAsistencia => asistencias == 0 ? null : (minutos / asistencias).round();
  int? get pctGanados {
    final t = ganados + empatados + perdidos;
    return t == 0 ? null : (100 * ganados / t).round();
  }

  /// Asistencia: de los partidos de la liga en el periodo, en cuántos jugó (sin contar el importado).
  int? get pctAsistencia => partidosLiga == 0 ? null : (100 * filas.length / partidosLiga).round();
  /// 0101: total de cada jugada en el periodo.
  Map<String, int> get jugadas {
    final r = <String, int>{};
    for (final f in filas) {
      for (final e in f.jugadas.entries) {
        r[e.key] = (r[e.key] ?? 0) + e.value;
      }
    }
    return r;
  }

  double? get mediaFantasy => filas.isEmpty ? null : filas.fold(0.0, (s, f) => s + f.puntos) / filas.length;
}

final estadisticasProvider = FutureProvider.autoDispose.family<DatosEstadisticas, String>((ref, ligaId) async {
  final r = await sb.rpc('estadisticas_partidos', params: {'p_liga': ligaId});
  return DatosEstadisticas(Map<String, dynamic>.from(r as Map));
});

/// Periodo elegido (se comparte entre «Yo», la tabla y las fichas): 5, 10, 15, 25 o null = todo.
final periodoProvider = StateProvider<int?>((ref) => 10);
const periodos = <int?>[5, 10, 15, 25, null];
