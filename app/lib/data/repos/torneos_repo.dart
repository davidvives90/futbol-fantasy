import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase.dart';

Map<String, dynamic> _m(Object? x) => Map<String, dynamic>.from(x as Map);
List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x as List? ?? const [])) _m(e)];

/// 0103: torneos. Todo va por funciones del servidor.
class TorneosRepo {
  static Future<List<Map<String, dynamic>>> mios() async => _l(await sb.rpc('mis_torneos'));

  static Future<String> crear(Map<String, dynamic> datos) async =>
      await sb.rpc('crear_torneo', params: {'p': datos}) as String;

  static Future<Map<String, dynamic>> info(String codigo) async =>
      _m(await sb.rpc('torneo_info', params: {'p_codigo': codigo}));

  static Future<String> inscribir(String codigo, {required String ligaId}) async =>
      await sb.rpc('inscribir_equipo', params: {'p_codigo': codigo, 'p_nombre': '', 'p_liga': ligaId}) as String;

  static Future<Map<String, dynamic>> detalle(String id) async {
    final d = _m(await sb.rpc('torneo_detalle', params: {'p_torneo': id}));
    // 0110: los que pasan directos una ronda del cuadro
    d['exentos'] = await sb.rpc('torneo_exentos_de', params: {'p_torneo': id});
    return d;
  }

  static Future<List<Map<String, dynamic>>> clasificacion(String divisionId) async =>
      _l(await sb.rpc('torneo_clasificacion', params: {'p_division': divisionId}));

  static Future<void> accionEquipo(String equipoId, String accion, {String? divisionId}) =>
      sb.rpc('torneo_equipo_accion', params: {'p_equipo': equipoId, 'p_accion': accion, 'p_division': divisionId});

  static Future<int> generarCalendario(String torneoId,
          {required DateTime inicio, required List<String> campos, required List<String> horas, int dias = 7}) async =>
      (await sb.rpc('torneo_generar_calendario', params: {
        'p_torneo': torneoId,
        'p_inicio': inicio.toIso8601String().substring(0, 10),
        'p_campos': campos,
        'p_horas': horas,
        'p_dias': dias,
      }) as num)
          .toInt();

  static Future<void> resultado(String partidoId, int? local, int? visitante,
          {int tarjetasLocal = 0, int tarjetasVisitante = 0, int? penaltisLocal, int? penaltisVisitante}) =>
      sb.rpc('torneo_resultado', params: {
        'p_partido': partidoId,
        'p_local': local,
        'p_visitante': visitante,
        'p_tarjetas_local': tarjetasLocal,
        'p_tarjetas_visitante': tarjetasVisitante,
        'p_penaltis_local': penaltisLocal,
        'p_penaltis_visitante': penaltisVisitante,
      });

  /// Playoffs o cuadro de eliminatoria. Devuelve cuántos equipos entran.
  static Future<int> playoffs(String torneoId,
          {required int porDivision,
          required bool idaVuelta,
          required bool tercer,
          DateTime? fecha,
          String? campo,
          int mejores = 0}) async =>
      (await sb.rpc('torneo_generar_playoffs', params: {
        'p_torneo': torneoId,
        'p_por_division': porDivision,
        'p_ida_vuelta': idaVuelta,
        'p_tercer': tercer,
        'p_fecha': fecha?.toUtc().toIso8601String(),
        'p_campo': campo,
        'p_mejores': mejores,
      }) as num)
          .toInt();

  // 0110: promoción entre divisiones
  static Future<int> promocion(String torneoId, {required bool idaVuelta, DateTime? fecha, String? campo}) async =>
      (await sb.rpc('torneo_generar_promocion', params: {
        'p_torneo': torneoId,
        'p_ida_vuelta': idaVuelta,
        'p_fecha': fecha?.toUtc().toIso8601String(),
        'p_campo': campo,
      }) as num)
          .toInt();

  static Future<void> editarDivision(String divisionId, {int? suben, int? bajan, int? promocion}) => sb.rpc('torneo_editar_division',
      params: {'p_division': divisionId, 'p_suben': suben, 'p_bajan': bajan, 'p_promocion': promocion});

  // 0111: la liga y el Fantasy del torneo
  static Future<List<Map<String, dynamic>>> partidosDeLiga(String ligaId) async =>
      _l(await sb.rpc('partidos_torneo_liga', params: {'p_liga': ligaId}));

  // 0116: la organización lleva lo que ha pagado cada equipo; cada equipo, su reparto
  static Future<void> pagoEquipo(String equipoId, double importe) =>
      sb.rpc('torneo_equipo_pago', params: {'p_equipo': equipoId, 'p_importe': importe});
  static Future<Map<String, dynamic>> cuentasEquipo(String equipoId, {String? metodo, List<String>? miembros}) async =>
      _m(await sb.rpc('torneo_cuentas_equipo', params: {'p_equipo': equipoId, 'p_metodo': metodo, 'p_miembros': miembros}));
  static Future<void> repartoAplicar(String equipoId, String metodo, {List<String>? miembros, Map<String, double>? manual, bool permitirNegativo = false}) =>
      sb.rpc('torneo_reparto_aplicar', params: {
        'p_equipo': equipoId,
        'p_metodo': metodo,
        'p_miembros': miembros,
        'p_manual': manual,
        if (permitirNegativo) 'p_permitir_negativo': true,
      });
  static Future<void> repartoQuitar(String equipoId) => sb.rpc('torneo_reparto_quitar', params: {'p_equipo': equipoId});

  static Future<Map<String, dynamic>> fantasy(String torneoId) async => _m(await sb.rpc('torneo_fantasy', params: {'p_torneo': torneoId}));

  static Future<void> fichar(String torneoId, String equipoId, String clave) =>
      sb.rpc('torneo_fantasy_fichar', params: {'p_torneo': torneoId, 'p_equipo': equipoId, 'p_clave': clave});

  static Future<void> vender(String torneoId, String equipoId, String clave) =>
      sb.rpc('torneo_fantasy_vender', params: {'p_torneo': torneoId, 'p_equipo': equipoId, 'p_clave': clave});

  static Future<void> capitan(String torneoId, String equipoId, String clave) =>
      sb.rpc('torneo_fantasy_capitan', params: {'p_torneo': torneoId, 'p_equipo': equipoId, 'p_clave': clave});

  static Future<void> activarFantasy(String torneoId, bool activo) =>
      sb.rpc('torneo_fantasy_activar', params: {'p_torneo': torneoId, 'p_activo': activo});

  static Future<String> nuevaTemporada(String torneoId, String nombre) async =>
      await sb.rpc('torneo_nueva_temporada', params: {'p_torneo': torneoId, 'p_nombre': nombre}) as String;

  static Future<void> responder(String partidoId, bool va) =>
      sb.rpc('torneo_responder', params: {'p_partido': partidoId, 'p_va': va});

  /// Se puede sustituir en las pruebas de pantalla.
  static Future<List<Map<String, dynamic>>> Function(String equipoId) plantilla = _plantilla;
  static Future<List<Map<String, dynamic>>> _plantilla(String equipoId) async =>
      _l(await sb.rpc('torneo_plantilla', params: {'p_equipo': equipoId}));

  // 0114: quién juega (se revisa antes de cada partido) — solo árbitro, juez u organización
  static Future<Map<String, dynamic>> convocados(String partidoId) async =>
      _m(await sb.rpc('torneo_convocados_ver', params: {'p_partido': partidoId}));
  static Future<void> guardarConvocados(String partidoId, List<Map<String, dynamic>> lista) =>
      sb.rpc('torneo_convocados_guardar', params: {'p_partido': partidoId, 'p_lista': lista});

  static Future<List<Map<String, dynamic>>> jugadores(String torneoId) async =>
      _l(await sb.rpc('torneo_jugadores', params: {'p_torneo': torneoId}));

  static Future<Map<String, dynamic>> golesPartido(String partidoId) async =>
      _m(await sb.rpc('torneo_goles_partido', params: {'p_partido': partidoId}));

  static Future<void> mover(String partidoId, DateTime? fecha, String? campo) => sb.rpc('torneo_mover_partido',
      params: {'p_partido': partidoId, 'p_fecha': fecha?.toUtc().toIso8601String(), 'p_campo': campo});

  static Future<void> editar(String torneoId, Map<String, dynamic> cambios) =>
      sb.rpc('torneo_editar', params: {'p_torneo': torneoId, 'p': cambios});

  static Future<void> borrar(String torneoId) => sb.rpc('torneo_borrar', params: {'p_torneo': torneoId});

  // 0108: personas, árbitros, espectadores y enlace público
  static Future<String> unirse(String codigo) async => await sb.rpc('unirse_torneo', params: {'p_codigo': codigo}) as String;

  static Future<void> accionPersona(String torneoId, String perfilId, String accion) => sb.rpc('torneo_persona_accion',
      params: {'p_torneo': torneoId, 'p_perfil': perfilId, 'p_accion': accion});

  static Future<void> dejar(String torneoId) => sb.rpc('dejar_torneo', params: {'p_torneo': torneoId});

  static Future<void> asignarArbitro(String partidoId, String? perfilId) =>
      sb.rpc('torneo_asignar_arbitro', params: {'p_partido': partidoId, 'p_perfil': perfilId});

  static Future<Map<String, dynamic>> compartir(String torneoId, {bool? publico, bool? espectadores, bool nuevoCodigo = false}) async =>
      _m(await sb.rpc('torneo_compartir', params: {
        'p_torneo': torneoId,
        'p_publico': publico,
        'p_espectadores': espectadores,
        'p_nuevo_codigo': nuevoCodigo,
      }));

  /// Sin sesión: lo que enseña el enlace público.
  static Future<Map<String, dynamic>> publico(String token) async =>
      _m(await sb.rpc('torneo_publico', params: {'p_token': token}));
}

String enlacePublicoTorneo(String token) => 'https://www.pachangafantasy.com/t/$token';

String nombreRolTorneo(String? r) => switch (r) {
      'organizador' => 'Organizador',
      'coorganizador' => 'Co-organizador',
      'arbitro' => 'Árbitro',
      'juez' => 'Juez',
      'delegado' => 'Delegado',
      'jugador' => 'Jugador',
      'espectador' => 'Espectador',
      _ => '',
    };

final misTorneosProvider = FutureProvider.autoDispose((ref) => TorneosRepo.mios());
final torneoProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) => TorneosRepo.detalle(id));
final clasificacionTorneoProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, d) => TorneosRepo.clasificacion(d));
final jugadoresTorneoProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, id) => TorneosRepo.jugadores(id));
final fantasyTorneoProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) => TorneosRepo.fantasy(id));
final partidosTorneoLigaProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, liga) => TorneosRepo.partidosDeLiga(liga));
final torneoPublicoProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, t) => TorneosRepo.publico(t));
final convocadosTorneoProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) => TorneosRepo.convocados(id));
final golesPartidoTorneoProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) => TorneosRepo.golesPartido(id));
