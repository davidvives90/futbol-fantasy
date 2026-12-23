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

  static Future<String> inscribir(String codigo, {String? nombre, String? ligaId}) async =>
      await sb.rpc('inscribir_equipo', params: {'p_codigo': codigo, 'p_nombre': nombre ?? '', 'p_liga': ligaId}) as String;

  static Future<Map<String, dynamic>> detalle(String id) async => _m(await sb.rpc('torneo_detalle', params: {'p_torneo': id}));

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

  static Future<void> resultado(String partidoId, int? local, int? visitante, {int tarjetasLocal = 0, int tarjetasVisitante = 0}) =>
      sb.rpc('torneo_resultado', params: {
        'p_partido': partidoId,
        'p_local': local,
        'p_visitante': visitante,
        'p_tarjetas_local': tarjetasLocal,
        'p_tarjetas_visitante': tarjetasVisitante,
      });

  static Future<void> mover(String partidoId, DateTime? fecha, String? campo) => sb.rpc('torneo_mover_partido',
      params: {'p_partido': partidoId, 'p_fecha': fecha?.toUtc().toIso8601String(), 'p_campo': campo});

  static Future<void> editar(String torneoId, Map<String, dynamic> cambios) =>
      sb.rpc('torneo_editar', params: {'p_torneo': torneoId, 'p': cambios});

  static Future<void> borrar(String torneoId) => sb.rpc('torneo_borrar', params: {'p_torneo': torneoId});
}

final misTorneosProvider = FutureProvider.autoDispose((ref) => TorneosRepo.mios());
final torneoProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) => TorneosRepo.detalle(id));
final clasificacionTorneoProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, d) => TorneosRepo.clasificacion(d));
