import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/supabase.dart';

Map<String, dynamic> _m(Object? x) => Map<String, dynamic>.from(x as Map);
List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x as List? ?? const [])) _m(e)];

/// 0106: jugar sin liga. Buscar partidos que necesitan gente y ligas abiertas, la disponibilidad
/// de cada uno y, para el admin, publicar plazas y responder a quien las pide.
class BuscarRepo {
  static Future<Map<String, dynamic>> miDisponibilidad() async => _m(await sb.rpc('mi_disponibilidad') ?? {});

  static Future<void> guardarDisponibilidad(Map<String, dynamic> datos) =>
      sb.rpc('guardar_disponibilidad', params: {'p': datos});

  static Future<({List<Map<String, dynamic>> partidos, List<Map<String, dynamic>> ligas})> buscar(String ciudad,
      {String? deporte}) async {
    final r = _m(await sb.rpc('buscar_juego', params: {'p_ciudad': ciudad, 'p_deporte': deporte}));
    return (partidos: _l(r['partidos']), ligas: _l(r['ligas']));
  }

  /// Ligas abiertas por nombre o ciudad (0119).
  static Future<List<Map<String, dynamic>>> ligas(String texto, {String? deporte}) async =>
      _l(await sb.rpc('buscar_ligas_abiertas', params: {'p_texto': texto, 'p_deporte': deporte}));

  /// 'pendiente' o 'aceptada'
  static Future<String> pedirPlaza(String partidoId) async =>
      await sb.rpc('pedir_plaza', params: {'p_partido': partidoId}) as String;

  static Future<void> publicarPlazas(String partidoId,
          {required int plazas, DateTime? hasta, String? nivel, double? precio, bool aprobar = true}) =>
      sb.rpc('publicar_plazas', params: {
        'p_partido': partidoId,
        'p_plazas': plazas,
        'p_hasta': hasta?.toUtc().toIso8601String(),
        'p_nivel': nivel,
        'p_precio': precio,
        'p_aprobar': aprobar,
      });

  static Future<List<Map<String, dynamic>>> solicitudes(String partidoId) async =>
      _l(await sb.rpc('solicitudes_plaza_partido', params: {'p_partido': partidoId}));

  static Future<void> responder(String solicitudId, bool aceptar) =>
      sb.rpc('responder_plaza', params: {'p_solicitud': solicitudId, 'p_aceptar': aceptar});

  static Future<Map<String, dynamic>> fiabilidadSolicitudes(String ligaId) async =>
      _m(await sb.rpc('fiabilidad_solicitudes', params: {'p_liga': ligaId}) ?? {});

  static Future<void> bloquear(String ligaId, String perfilId) =>
      sb.rpc('bloquear_en_liga', params: {'p_liga': ligaId, 'p_perfil': perfilId});

  static Future<void> reportar(String perfilId, String ligaId, String motivo) =>
      sb.rpc('reportar_jugador', params: {'p_perfil': perfilId, 'p_liga': ligaId, 'p_motivo': motivo});

  static Future<List<Map<String, dynamic>>> misSolicitudes() async => _l(await sb.rpc('mis_solicitudes_plaza'));
}

final miDisponibilidadProvider = FutureProvider.autoDispose((ref) => BuscarRepo.miDisponibilidad());
final solicitudesPlazaProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, p) => BuscarRepo.solicitudes(p));
final fiabilidadSolicitudesProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, l) => BuscarRepo.fiabilidadSolicitudes(l));
final misSolicitudesPlazaProvider = FutureProvider.autoDispose((ref) => BuscarRepo.misSolicitudes());

const nivelesJuego = {'tranquilo': 'Tranquilo', 'medio': 'Medio', 'alto': 'Alto'};

/// «Vino 9 de 10» / «Nuevo en la app»
String textoFiabilidad(Map<String, dynamic>? f) {
  if (f == null) return '';
  final dijo = (f['dijo'] as num?)?.toInt() ?? 0;
  final vino = (f['vino'] as num?)?.toInt() ?? 0;
  if (dijo == 0) return tr(f['nuevo'] == true ? 'Nuevo en la app' : 'Aún sin partidos');
  return trf('Vino {v} de {d}', {'v': vino, 'd': dijo});
}
