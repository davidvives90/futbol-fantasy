import 'package:flutter/foundation.dart';

import 'cache.dart';
import 'supabase.dart';

/// 0124: personas que he bloqueado (ids de perfil). Lo mira [AvatarMiembro] para no enseñar su foto en ninguna
/// pantalla; los avisos y las ofertas los corta la base de datos.
class Bloqueos {
  static final ids = ValueNotifier<Set<String>>(const {});
  static const _clave = 'cache_bloqueados'; // CacheLocal.borrar() la quita al cerrar sesión

  static Future<List<Map<String, dynamic>>> lista() async => [
        for (final x in (await sb.rpc('mis_bloqueados') as List? ?? const [])) Map<String, dynamic>.from(x as Map),
      ];

  /// Al abrir la app: primero la copia del móvil (para que la foto no aparezca un instante) y luego lo del servidor.
  static Future<void> cargar() async {
    ids.value = {...?CacheLocal.prefs?.getStringList(_clave)};
    try {
      _poner({for (final x in await lista()) x['id'] as String});
    } catch (_) {
      // Sin conexión: vale la copia
    }
  }

  static Future<void> bloquear(String perfilId, String ligaId) async {
    await sb.rpc('bloquear_persona', params: {'p_perfil': perfilId, 'p_liga': ligaId});
    _poner({...ids.value, perfilId});
  }

  static Future<void> desbloquear(String perfilId) async {
    await sb.rpc('desbloquear_persona', params: {'p_perfil': perfilId});
    _poner({...ids.value}..remove(perfilId));
  }

  static void _poner(Set<String> s) {
    ids.value = s;
    CacheLocal.prefs?.setStringList(_clave, s.toList());
  }
}
