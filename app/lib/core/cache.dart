import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 0070: lo último que se vio de las listas principales (mis ligas, partidos, miembros), para que la app
/// abra al instante y funcione sin cobertura (en el vestuario). Si la consulta falla por red, se usa la copia.
class CacheLocal {
  static SharedPreferences? prefs;

  /// true cuando lo que se muestra viene de la copia (sin conexión).
  static final sinConexion = ValueNotifier<bool>(false);

  static Future<List<Map<String, dynamic>>> filas(String clave, Future<List<Map<String, dynamic>>> Function() consulta) async {
    final k = 'cache_$clave';
    try {
      final rows = await consulta();
      sinConexion.value = false;
      // Copia en segundo plano (sin esperar)
      prefs?.setString(k, jsonEncode(rows));
      return rows;
    } catch (e) {
      if (!_esDeRed(e)) rethrow;
      final guardado = prefs?.getString(k);
      if (guardado == null) rethrow;
      sinConexion.value = true;
      return [for (final r in jsonDecode(guardado) as List) Map<String, dynamic>.from(r as Map)];
    }
  }

  static bool _esDeRed(Object e) {
    final s = e.toString().toLowerCase();
    return s.contains('socket') ||
        s.contains('failed host lookup') ||
        s.contains('connection') ||
        s.contains('network') ||
        s.contains('timed out') ||
        s.contains('clientexception') ||
        s.contains('xmlhttprequest');
  }

  /// Al cerrar sesión: fuera las copias.
  static Future<void> borrar() async {
    final p = prefs;
    if (p == null) return;
    for (final k in p.getKeys().where((k) => k.startsWith('cache_')).toList()) {
      await p.remove(k);
    }
  }
}
