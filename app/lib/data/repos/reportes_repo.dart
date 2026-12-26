import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase.dart';

/// 0124: reportar a un jugador o una liga y, para el administrador, revisar los reportes de la suya.
class ReportesRepo {
  static Future<void> enviar({required String ligaId, String? perfilId, required String motivo, String? texto}) =>
      sb.rpc('enviar_reporte', params: {
        'p_tipo': perfilId == null ? 'liga' : 'jugador',
        'p_liga': ligaId,
        'p_perfil': perfilId,
        'p_motivo': motivo,
        'p_texto': texto,
      });

  static Future<List<Map<String, dynamic>>> deLiga(String ligaId) async => [
        for (final x in (await sb.rpc('reportes_liga', params: {'p_liga': ligaId}) as List? ?? const []))
          Map<String, dynamic>.from(x as Map),
      ];

  /// [accion]: 'foto', 'expulsado' o 'nada'
  static Future<void> resolver(String ligaId, String perfilId, String accion) =>
      sb.rpc('resolver_reportes', params: {'p_liga': ligaId, 'p_perfil': perfilId, 'p_accion': accion});
}

/// Solo para administradores (el servidor lo comprueba).
final reportesLigaProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, ligaId) => ReportesRepo.deLiga(ligaId));

const motivosReporte = {
  'foto': 'Foto ofensiva',
  'texto': 'Nombre o texto ofensivo',
  'acoso': 'Insultos o acoso',
  'suplantacion': 'Se hace pasar por otra persona',
  'engano': 'Engaño o estafa',
  'otra': 'Otra cosa',
};
