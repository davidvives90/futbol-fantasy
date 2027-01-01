import '../features/liga/reglas_liga_screen.dart';
import '../features/onboarding/bienvenida_jugador_screen.dart';
import '../features/buscar/buscador_screen.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/tienda/tienda_screen.dart';
import 'ventajas.dart';

import '../features/auth/login_screen.dart';
import '../features/auth/perfil_form_screen.dart';
import '../features/caja/caja_screen.dart';
import '../features/fantasy/ajustes_fantasy_screen.dart';
import '../features/fantasy/asistente_fantasy_screen.dart';
import '../features/fantasy/encuesta_screen.dart';
import '../features/fantasy/fantasy_screen.dart';
import '../features/fantasy/jugador_mercado_screen.dart';
import '../features/liga/convocatoria_cobro_screen.dart';
import '../features/liga/ajustes_liga_screen.dart';
import 'errores.dart';
import '../features/liga/equipaciones_screen.dart';
import '../features/liga/guia_screen.dart';
import '../features/master/master_screen.dart';
import '../features/perfil/reportar.dart';
import '../features/shell/notificaciones_screen.dart';
import '../features/liga/liga_screen.dart';
import '../features/liga/reglas_screen.dart';
import '../features/onboarding/crear_liga_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/onboarding/entrar_enlace.dart';
import '../features/onboarding/unirse_screen.dart';
import '../features/publica/enlace_publico_screen.dart';
import '../features/publica/liga_publica_screen.dart';
import '../features/partidos/crear_partido_screen.dart';
import '../features/partidos/partido_detalle_screen.dart';
import '../features/partidos/partidos_screen.dart';
import '../features/partidos/temporada_screen.dart';
import '../features/perfil/perfil_screen.dart';
import '../features/shell/home_shell.dart';
import '../features/stats/logros_screen.dart';
import '../features/perfil/ayuda_screen.dart';
import '../features/auth/contrasena_screen.dart';
import '../features/stats/estadisticas_screen.dart';
import '../features/stats/ficha_screen.dart';
import '../features/liga/espectadores_screen.dart';
import '../features/liga/votaciones_screen.dart';
import '../features/liga/asistencia_screen.dart';
import '../features/stats/palmares_screen.dart';
import '../features/stats/gala_screen.dart';
import '../features/onboarding/asistente_liga_screen.dart';
import 'liga_activa.dart';
import 'supabase.dart';
import '../features/privacidad/consentimiento.dart';
import '../features/liga/importar_historial_screen.dart';
import '../features/liga/marca_liga_screen.dart';
import '../features/torneos/torneo_publico_screen.dart';
import '../features/torneos/torneos_screen.dart';
import '../features/buscar/buscar_screen.dart';
import '../features/buscar/disponible_screen.dart';
import '../features/buscar/liga_abierta_screen.dart';
import '../features/torneos/crear_torneo_screen.dart';
import '../features/torneos/torneo_screen.dart';

/// Notifica a go_router cada vez que cambia la sesión.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh() {
    _sub = sb.auth.onAuthStateChange.listen((_) => notifyListeners());
  }
  late final StreamSubscription _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRefresh();
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/partidos',
    // Direcciones que no son pantallas de la app. Sobre todo, la vuelta de un enlace de correo (confirmar cuenta,
    // cambiar contraseña) que ya se usó o caducó: Supabase vuelve con «#error=access_denied&error_code=otp_expired…»
    // y, como la web usa lo que va tras «#» para elegir pantalla, salía «Page Not Found». Ahora va al login con un aviso.
    onException: (context, state, router) {
      final texto = Uri.decodeFull(state.uri.toString()).replaceFirst(RegExp(r'^[/#]+'), '');
      Map<String, String> params = const {};
      try {
        params = Uri.splitQueryString(texto.contains('?') ? texto.substring(texto.indexOf('?') + 1) : texto);
      } catch (_) {}
      if (params.containsKey('error') || params.containsKey('error_code')) {
        final codigo = params['error_code'] ?? params['error'] ?? '';
        final caducado = codigo.contains('expired') || codigo == 'access_denied';
        router.go('/login?enlace=${caducado ? 'caducado' : 'error'}');
        return;
      }
      // Vuelta correcta de un enlace (la sesión la recoge Supabase) o cualquier dirección desconocida: al inicio
      router.go('/partidos');
    },
    refreshListenable: refresh,
    redirect: (context, state) {
      Errores.pantalla = state.matchedLocation; // para saber dónde ocurre cada error
      final logueado = sb.auth.currentSession != null;
      final enLogin = state.matchedLocation == '/login';
      // 0062: un enlace de invitación sin sesión: se guarda el código y se usa al terminar de entrar
      final codigo = state.uri.queryParameters['codigo'];
      if (!logueado && state.matchedLocation == '/unirse' && codigo != null && codigo.isNotEmpty) {
        ref.read(invitacionPendienteProvider.notifier).state = codigo;
      }
      // 0084: entrar o votar con un enlace no necesita sesión
      if (state.matchedLocation == '/entrar' || state.matchedLocation == '/votar' || state.matchedLocation == '/ver-torneo' || state.matchedLocation == '/ver-liga') return null;
      if (!logueado) return enLogin ? null : '/login';
      if (enLogin) return '/partidos';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, s) => SinPublicidad(child: LoginScreen(enlace: s.uri.queryParameters['enlace']))),
      GoRoute(path: '/entrar', builder: (_, s) => EntrarEnlaceScreen(codigo: s.uri.queryParameters['c'] ?? '')),
      GoRoute(path: '/votar', builder: (_, s) => VotarEnlaceScreen(codigo: s.uri.queryParameters['c'] ?? '')),
      GoRoute(path: '/perfil/editar', builder: (_, __) => const PerfilFormScreen()),
      GoRoute(path: '/onboarding', builder: (_, __) => const OnboardingScreen()),
      GoRoute(path: '/crear-liga', builder: (_, __) => const SinPublicidad(child: CrearLigaScreen())),
      GoRoute(path: '/liga/editar', builder: (_, __) => const CrearLigaScreen(editar: true)),
      GoRoute(path: '/liga/ajustes', builder: (_, __) => const AjustesLigaScreen()),
      GoRoute(path: '/liga/espectadores', builder: (_, __) => const EspectadoresScreen()),
      GoRoute(path: '/liga/jugadores', builder: (_, __) => const JugadoresLigaScreen()),
      GoRoute(path: '/liga/normas', builder: (_, __) => const ReglasLigaScreen()),
      GoRoute(path: '/liga/reportes', builder: (_, __) => const ReportesLigaScreen()),
      GoRoute(path: '/bloqueados', builder: (_, __) => const BloqueadosScreen()),
      GoRoute(path: '/ver-torneo', builder: (_, s) => TorneoPublicoScreen(token: s.uri.queryParameters['c'] ?? '')),
      GoRoute(path: '/ver-liga', builder: (_, s) => LigaPublicaScreen(token: s.uri.queryParameters['c'] ?? '')),
      GoRoute(path: '/liga/publica', builder: (_, __) => const EnlacePublicoScreen()),
      GoRoute(path: '/torneos', builder: (_, __) => const TorneosScreen()),
      GoRoute(path: '/buscar-juego', builder: (_, __) => const BuscarScreen()),
      GoRoute(path: '/disponible', builder: (_, __) => const DisponibleScreen()),
      GoRoute(path: '/liga/abierta', builder: (_, __) => const LigaAbiertaScreen()),
      GoRoute(path: '/torneos/nuevo', builder: (_, __) => const CrearTorneoScreen()),
      GoRoute(path: '/torneos/:id', builder: (_, s) => TorneoScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/liga/equipaciones', builder: (_, __) => const EquipacionesScreen()),
      GoRoute(path: '/liga/marca', builder: (_, __) => const MarcaLigaScreen()),
      GoRoute(path: '/guia', builder: (_, __) => const GuiaScreen()),
      GoRoute(path: '/privacidad', builder: (_, __) => const PrivacidadScreen(onEliminarCuenta: eliminarCuenta)),
      GoRoute(path: '/liga/historial', builder: (_, __) => const ImportarHistorialScreen()),
      GoRoute(path: '/liga/asistente', builder: (_, __) => const AsistenteLigaScreen()),
      GoRoute(path: '/palmares', builder: (_, __) => const PalmaresScreen()),
      GoRoute(path: '/gala', builder: (_, s) => GalaScreen(temporadaId: s.uri.queryParameters['t'])),
      GoRoute(path: '/reglamento', redirect: (_, __) => '/liga/normas'),
      GoRoute(path: '/reglas-deporte', redirect: (_, __) => '/liga/normas'),
      GoRoute(path: '/votaciones', builder: (_, __) => const VotacionesScreen()),
      GoRoute(path: '/asistencia', builder: (_, __) => const AsistenciaScreen()),
      GoRoute(path: '/liga/reglas', builder: (_, __) => const ReglasScreen()),
      GoRoute(path: '/liga/convocatoria', builder: (_, __) => const ConvocatoriaCobroScreen()),
      GoRoute(path: '/liga/pagos', builder: (_, __) => const ConvocatoriaCobroScreen(seccion: 'pagos')),
      GoRoute(path: '/temporada', builder: (_, __) => const TemporadaScreen()),
      GoRoute(
        path: '/unirse',
        builder: (_, state) => UnirseScreen(codigoInicial: state.uri.queryParameters['codigo']),
      ),
      GoRoute(path: '/buscar', builder: (_, __) => const BuscadorScreen()),
      GoRoute(path: '/bienvenida', builder: (_, __) => const BienvenidaJugadorScreen()),
      GoRoute(path: '/buscar-ligas', builder: (_, __) => const BuscarScreen(ligas: true)),
      // Perfil sale de la barra inferior (se abre desde el avatar de la barra superior).
      GoRoute(path: '/perfil', builder: (_, __) => const PerfilScreen()),
      GoRoute(path: '/liga/fantasy', builder: (_, __) => const AjustesFantasyScreen()),
      GoRoute(path: '/liga/fantasy/asistente', builder: (_, __) => const AsistenteFantasyScreen()),
      GoRoute(path: '/master', builder: (_, __) => const MasterScreen()),
      GoRoute(path: '/avisos', builder: (_, __) => const NotificacionesScreen()),
      GoRoute(path: '/tienda', builder: (_, __) => const TiendaScreen()),
      // Ficha fuera de las pestañas: se abre desde pantallas que están encima (Perfil, avisos…)
      GoRoute(path: '/ficha/:miembroId', builder: (_, state) => FichaScreen(
              miembroId: state.pathParameters['miembroId']!, todas: state.uri.queryParameters['todas'] == '1')),
      GoRoute(
          path: '/logros/:miembroId',
          builder: (_, state) => LogrosScreen(
              miembroId: state.pathParameters['miembroId']!, todas: state.uri.queryParameters['todas'] == '1')),
      GoRoute(path: '/ayuda', builder: (_, __) => const AyudaScreen()),
      GoRoute(
          path: '/contrasena',
          builder: (_, state) => ContrasenaScreen(recuperar: state.uri.queryParameters['recuperar'] == '1')),
      GoRoute(
        path: '/master/liga/:ligaId',
        builder: (_, state) => MasterLigaScreen(
          ligaId: state.pathParameters['ligaId']!,
          nombre: state.uri.queryParameters['nombre'] ?? 'Liga',
        ),
      ),
      GoRoute(
        path: '/fantasy/jugador/:miembroId',
        builder: (_, state) => JugadorMercadoScreen(miembroId: state.pathParameters['miembroId']!),
      ),
      GoRoute(
        path: '/fantasy/encuesta/:id',
        builder: (_, state) => EncuestaScreen(encuestaId: state.pathParameters['id']!),
      ),
      StatefulShellRoute(
        builder: (context, state, shell) => HomeShell(shell: shell),
        // Como indexedStack, pero las pestañas que no se ven no reciben el foco: en la web, al volver a la ventana,
        // Flutter buscaba el foco en pantallas sin dibujar y fallaba («RenderBox was not laid out»).
        navigatorContainerBuilder: (context, shell, children) => _Pestanas(indice: shell.currentIndex, children: children),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/partidos',
              builder: (_, __) => const PartidosScreen(),
              routes: [
                GoRoute(path: 'nuevo', builder: (_, __) => const CrearPartidoScreen()),
                GoRoute(
                  path: ':id',
                  builder: (_, state) => PartidoDetalleScreen(partidoId: state.pathParameters['id']!),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/fantasy', builder: (_, __) => const FantasyScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/clasificacion',
              // 0099: Estadísticas (sin clasificación). La ficha del jugador es una sola (FichaScreen).
              builder: (_, __) => const EstadisticasScreen(),
              routes: [
                GoRoute(
                  path: 'jugador/:miembroId',
                  builder: (_, state) => FichaScreen(miembroId: state.pathParameters['miembroId']!),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/caja', builder: (_, __) => const CajaScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/liga', builder: (_, s) => LigaScreen(pestana: s.uri.queryParameters['tab'])),
          ]),
        ],
      ),
    ],
  );
});


class _Pestanas extends StatelessWidget {
  const _Pestanas({required this.indice, required this.children});
  final int indice;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => IndexedStack(
        index: indice,
        children: [
          for (final (i, c) in children.indexed)
            Offstage(
              offstage: i != indice,
              child: TickerMode(enabled: i == indice, child: ExcludeFocus(excluding: i != indice, child: c)),
            ),
        ],
      );
}
