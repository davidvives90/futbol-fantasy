import 'supabase.dart';

/// 0070: medición ANÓNIMA de los pasos clave (unirse, apuntarse, votar, pagar) para saber dónde se atasca la gente.
/// No se guarda quién lo hace: solo el nombre del paso, el día y la plataforma.
class Analitica {
  static final _hechos = <String>{};

  /// [unaVez]: en esta sesión de la app, contar el paso solo la primera vez (p. ej. «abrir la pantalla de votar»).
  static void evento(String nombre, {bool unaVez = false, String clave = ''}) {
    if (unaVez && !_hechos.add('$nombre/$clave')) return;
    if (sb.auth.currentSession == null) return;
    // Sin esperar ni avisar de errores: medir nunca debe molestar al usuario
    sb.rpc('registrar_evento', params: {'p_evento': nombre}).catchError((_) => null);
  }
}
