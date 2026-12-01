import 'package:flutter/widgets.dart';

import 'supabase.dart';

/// 0073: apunta que el usuario ha usado la app (al abrirla y al volver a ella), para que el «último acceso»
/// sea real y se puedan contar los usuarios activos. Como mucho, una llamada cada 5 minutos.
class Actividad with WidgetsBindingObserver {
  Actividad._();
  static final instancia = Actividad._();
  DateTime? _ultima;

  void iniciar() {
    WidgetsBinding.instance.addObserver(this);
    marcar();
    // Al iniciar sesión (primera vez o tras cerrar sesión) también cuenta
    sb.auth.onAuthStateChange.listen((e) {
      if (e.session != null) marcar();
    });
  }

  Future<void> marcar() async {
    if (sb.auth.currentUser == null) return;
    final ahora = DateTime.now();
    if (_ultima != null && ahora.difference(_ultima!) < const Duration(minutes: 5)) return;
    _ultima = ahora;
    try {
      await sb.rpc('marcar_actividad');
    } catch (_) {
      _ultima = null; // sin red: se reintenta la próxima vez
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) marcar();
  }
}
