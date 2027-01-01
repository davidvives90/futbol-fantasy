import '../../core/cache.dart';
import '../../core/analitica.dart';
import '../../core/supabase.dart';
import '../../core/tiempo_real.dart';
import '../../core/utils.dart';
import '../models.dart';

/// Partidos, convocatorias, equipos y operaciones del admin sobre el partido.
class PartidosRepo {
  static Future<List<Partido>> partidos(String ligaId) async {
    // Los partidos cancelados (p. ej. de una temporada cancelada) no se muestran en ninguna lista.
    final rows = await CacheLocal.filas('partidos_$ligaId', () async => List<Map<String, dynamic>>.from(await sb
        .from('partidos')
        .select()
        .eq('liga_id', ligaId)
        .neq('estado', 'cancelado')
        .order('fecha_hora', ascending: false)
        .limit(100)));
    return [for (final r in rows) Partido.fromMap(r)];
  }

  /// El partido en tiempo real (cambios de estado, hora confirmada...).
  static Stream<Partido?> partidoStream(String partidoId) => datoVivo(
        cargar: () => partido(partidoId),
        tabla: 'partidos',
        columna: 'id',
        valor: partidoId,
      );

  static Future<Partido?> partido(String partidoId) async {
    final r = await sb.from('partidos').select().eq('id', partidoId).maybeSingle();
    return r == null ? null : Partido.fromMap(r);
  }

  /// Devuelve el id del partido creado. Plazas y nº de equipos nulos = los de la liga.
  static Future<String> crear(
    String ligaId, {
    required DateTime fechaHora,
    double coste = 0,
    int? plazas,
    int? numEquipos,
    String? campoMapsUrl,
    bool horaConfirmada = false,
  }) async =>
      (await sb.rpc('crear_partido', params: {
        'p_liga': ligaId,
        'p_fecha_hora': fechaHora.toUtc().toIso8601String(),
        'p_coste': coste,
        'p_plazas': plazas,
        'p_num_equipos': numEquipos,
        'p_campo_maps_url': campoMapsUrl,
        'p_hora_confirmada': horaConfirmada,
      })) as String;

  // ---- Temporada (v0.3) ------------------------------------------------------

  /// Crea los partidos recurrentes entre [desde] y [hasta]. Devuelve el nº de partidos creados.
  /// [hora] en hora local de España ('HH:MM'); el backend la interpreta en Europe/Madrid.
  static Future<int> programarTemporada(
    String ligaId, {
    required DateTime desde,
    required DateTime hasta,
    required List<int> diasSemana,
    required String hora,
    required bool horaFija,
    double coste = 0,
    List<DateTime> excluir = const [],
    String? nombre,
  }) async {
    final r = await sb.rpc('programar_temporada', params: {
      'p_liga': ligaId,
      'p_desde': fechaSql(desde),
      'p_hasta': fechaSql(hasta),
      'p_dias_semana': diasSemana,
      'p_hora': hora,
      'p_hora_fija': horaFija,
      'p_coste': coste,
      'p_excluir': excluir.isEmpty ? null : [for (final d in excluir) fechaSql(d)],
      'p_nombre': nombre,
    });
    return (r as num?)?.toInt() ?? 0;
  }

  static Future<List<Temporada>> temporadas(String ligaId) async {
    final rows = await sb.from('temporadas').select().eq('liga_id', ligaId).order('desde', ascending: false);
    return [for (final r in rows) Temporada.fromMap(r)];
  }

  /// Cancela los partidos aún no jugados de la temporada a partir de [desde] (hoy por defecto).
  static Future<void> cancelarTemporada(String temporadaId, {DateTime? desde}) async {
    await sb.rpc('cancelar_temporada', params: {
      'p_temporada': temporadaId,
      if (desde != null) 'p_desde': fechaSql(desde),
    });
  }

  static Future<void> cambiarHora(String partidoId, DateTime fechaHora, {bool confirmada = true}) async {
    await sb.rpc('cambiar_hora_partido', params: {
      'p_partido': partidoId,
      'p_fecha_hora': fechaHora.toUtc().toIso8601String(),
      'p_confirmada': confirmada,
    });
  }

  static Future<void> actualizar(String partidoId, Map<String, dynamic> datos) async {
    await sb.from('partidos').update(datos).eq('id', partidoId);
  }

  /// 0129: tamaño de un solo partido, antes de hacer los equipos.
  static Future<void> cambiarFormato(String partidoId, int jugadores, int equipos) async {
    await sb.rpc('cambiar_formato_partido', params: {'p_partido': partidoId, 'p_jugadores': jugadores, 'p_equipos': equipos});
  }

  // ---- Convocatoria --------------------------------------------------------

  /// Convocatoria en vivo (ver [datoVivo]: carga normal + aviso de cambios en tiempo real, con reintentos).
  static Stream<List<Inscripcion>> convocatoriaStream(String partidoId) => datoVivo(
        cargar: () => convocatoria(partidoId),
        tabla: 'convocatorias',
        columna: 'partido_id',
        valor: partidoId,
      );

  /// Convocatoria sin tiempo real (para las tarjetas de las listas: un canal por tarjeta saturaba la conexión).
  static Future<List<Inscripcion>> convocatoria(String partidoId) async {
    final rows = await sb.from('convocatorias').select().eq('partido_id', partidoId).order('inscrito_en', ascending: true);
    return [for (final r in rows) Inscripcion.fromMap(r)];
  }

  /// El trigger de la base de datos pasa a 'espera' si no queda sitio.
  static Future<void> cambiarEstado(String partidoId, String miembroId, EstadoInscripcion estado) async {
    Analitica.evento('apuntarse_${estado.name}');
    await sb.from('convocatorias').upsert({
      'partido_id': partidoId,
      'miembro_id': miembroId,
      'estado': estado.name,
    });
  }

  /// 0128: quién jugó de verdad y en qué equipo, entre que se marca como jugado y se cierra (solo administradores).
  static Future<void> corregirConvocatoria(String partidoId, Map<String, int> equipoPorMiembro) async {
    await sb.rpc('corregir_convocatoria', params: {'p_partido': partidoId, 'p_asignacion': equipoPorMiembro});
  }

  /// Guarda el equipo (1..4) de cada confirmado y pasa el partido a `equipos_hechos`.
  /// Con 2 equipos el backend crea el único encuentro; con 3-4 se crean aquí todos contra todos
  /// (el admin puede rehacerlos con [definirEncuentros]).
  static Future<void> guardarEquipos(String partidoId, Map<String, int> equipoPorMiembro, {int numEquipos = 2}) async {
    await sb.rpc('guardar_equipos', params: {'p_partido': partidoId, 'p_asignacion': equipoPorMiembro});
    if (numEquipos > 2) {
      await definirEncuentros(partidoId, [
        for (var a = 1; a <= numEquipos; a++)
          for (var b = a + 1; b <= numEquipos; b++) [a, b],
      ]);
    }
  }

  // ---- Capitanes y equipos automáticos (0042) -------------------------------

  /// {miembro: equipo} de los capitanes elegidos por el admin (les llega un aviso).
  static Future<void> asignarCapitanes(String partidoId, Map<String, int> capitanes) async {
    await sb.rpc('asignar_capitanes', params: {'p_partido': partidoId, 'p_capitanes': capitanes});
  }

  static Future<void> sortearCapitanes(String partidoId) async {
    await sb.rpc('sortear_capitanes', params: {'p_partido': partidoId});
  }

  /// Equipos equilibrados hechos por el servidor (reparto en serpiente por nivel).
  static Future<void> equiposAutomaticos(String partidoId) async {
    await sb.rpc('equipos_automaticos', params: {'p_partido': partidoId});
  }

  /// Enfrentamientos para 3-4 equipos: [[1, 2], [3, 1], ...].
  static Future<void> definirEncuentros(String partidoId, List<List<int>> lista) async {
    await sb.rpc('definir_encuentros', params: {'p_partido': partidoId, 'p_lista': lista});
  }

  static Future<List<Encuentro>> encuentros(String partidoId) async {
    final rows = await sb.from('encuentros').select().eq('partido_id', partidoId).order('n', ascending: true);
    return [for (final r in rows) Encuentro.fromMap(r)];
  }

  // ---- Acciones del admin --------------------------------------------------

  /// El partido se ha jugado: genera los cargos y abre la ventana de partes y valoraciones
  /// (duración: `ligas.minutos_votacion`; 0131: se abre sola al acabar). Requiere `equipos_hechos`.
  static Future<void> marcarJugado(String partidoId) async {
    await sb.rpc('marcar_jugado', params: {'p_partido': partidoId});
  }

  /// 0131: no se jugó: se cancela y se deshacen los pagos, los votos y el acta.
  static Future<void> noSeJugo(String partidoId) => sb.rpc('no_se_jugo', params: {'p_partido': partidoId});

  /// Cierra la ventana post-partido y cruza los partes. Devuelve el nuevo estado:
  /// `en_revision` si quedan disputas o `cerrado` si ya se han calculado los puntos.
  static Future<EstadoPartido> cerrarPostPartido(String partidoId) async {
    final r = await sb.rpc('cerrar_post_partido', params: {'p_partido': partidoId});
    return EstadoPartido.values.firstWhere((e) => e.name == r, orElse: () => EstadoPartido.en_revision);
  }

  /// Solo como respaldo: normalmente los puntos se calculan solos al cerrar o al resolver la última disputa.
  static Future<void> calcularPuntos(String partidoId) async {
    await sb.rpc('calcular_puntos', params: {'p_partido': partidoId});
  }

  /// 0069: el admin insiste a los que no han respondido (aviso con botones «Voy / No voy»). Devuelve a cuántos.
  static Future<int> insistirConvocatoria(String partidoId) async =>
      ((await sb.rpc('insistir_convocatoria', params: {'p_partido': partidoId})) as num?)?.toInt() ?? 0;

  /// 0092: tarjetas de un jugador en un partido (dos amarillas = roja).
  static Future<void> ponerTarjetas(String partidoId, String miembroId, int amarillas, bool roja) =>
      sb.rpc('poner_tarjetas', params: {'p_partido': partidoId, 'p_miembro': miembroId, 'p_amarillas': amarillas, 'p_roja': roja});
}
