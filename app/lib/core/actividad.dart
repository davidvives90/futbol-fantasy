import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'supabase.dart';

/// 0073: apunta que el usuario ha usado la app (al abrirla y al volver a ella), para que el «último acceso»
/// sea real y se puedan contar los usuarios activos. Como mucho, una llamada cada 5 minutos.
/// 0093: también desde dónde (app o web) y en qué dispositivo. Cada cuenta puede estar abierta como mucho en
/// un móvil y un navegador: si se abre en otro, este cierra sesión y lo avisa en la pantalla de entrada.
class Actividad with WidgetsBindingObserver {
  Actividad._();
  static final instancia = Actividad._();
  DateTime? _ultima;
  String? _dispositivo;

  /// La sesión se cerró porque la cuenta se abrió en otro dispositivo (lo enseña la pantalla de entrada).
  static bool cerradaEnOtroSitio = false;

  static String get _plataforma => kIsWeb
      ? 'web'
      : defaultTargetPlatform == TargetPlatform.iOS
          ? 'ios'
          : 'android';

  static String get _nombre {
    final so = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iPhone',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.linux => 'Linux',
      _ => '',
    };
    return kIsWeb ? 'Navegador $so'.trim() : 'App $so'.trim();
  }

  Future<String> _id() async {
    if (_dispositivo != null) return _dispositivo!;
    final p = await SharedPreferences.getInstance();
    var id = p.getString('dispositivo_id');
    if (id == null) {
      id = const Uuid().v4();
      await p.setString('dispositivo_id', id);
    }
    return _dispositivo = id;
  }

  void iniciar() {
    WidgetsBinding.instance.addObserver(this);
    marcar();
    // Al iniciar sesión (primera vez o tras cerrar sesión) este dispositivo pasa a ser el activo
    sb.auth.onAuthStateChange.listen((e) {
      if (e.event == AuthChangeEvent.signedIn) {
        cerradaEnOtroSitio = false;
        marcar(entrar: true);
      } else if (e.session != null) {
        marcar();
      }
    }, onError: (_) {});
  }

  Future<void> marcar({bool entrar = false}) async {
    if (sb.auth.currentUser == null) return;
    final ahora = DateTime.now();
    if (!entrar && _ultima != null && ahora.difference(_ultima!) < const Duration(minutes: 5)) return;
    _ultima = ahora;
    try {
      final r = await sb.rpc(entrar ? 'dispositivo_entrar' : 'registrar_actividad',
          params: {'p_dispositivo': await _id(), 'p_plataforma': _plataforma, 'p_nombre': _nombre});
      if (r == 'cerrada') {
        cerradaEnOtroSitio = true;
        await sb.auth.signOut();
      }
    } catch (_) {
      _ultima = null; // sin red (o servidor sin actualizar): se reintenta la próxima vez
      try {
        await sb.rpc('marcar_actividad');
      } catch (_) {}
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) marcar();
  }
}
