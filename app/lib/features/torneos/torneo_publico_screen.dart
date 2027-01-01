import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/tabla_clasificacion.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';
import 'calendario_torneo.dart';
import 'ranking_torneo.dart';
import 'torneos_screen.dart' show estadoTorneo;

Map<String, dynamic> _m(Object? x) => Map<String, dynamic>.from(x as Map);
List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x as List? ?? const [])) _m(e)];

/// 0108: el torneo visto desde el enlace público (pachangafantasy.com/t/<token>), sin cuenta.
class TorneoPublicoScreen extends ConsumerWidget {
  const TorneoPublicoScreen({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(torneoPublicoProvider(token));
    return datos.when(
      loading: () => const Scaffold(body: Cargando()),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorVista(e, onRetry: () => ref.invalidate(torneoPublicoProvider(token))),
      ),
      data: (d) {
        final t = _m(d['torneo']);
        final divisiones = _l(d['divisiones']);
        final Map<Object?, String> nombres = {for (final e in _l(d['equipos'])) e['id']: e['nombre'] as String};
        final partidos = _l(d['partidos']);
        final deporte = t['deporte'] as String? ?? 'futbol';
        final tt = Theme.of(context).textTheme;
        final cs = Theme.of(context).colorScheme;
        final logueado = sb.auth.currentSession != null;
        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t['nombre'] as String),
                Text(tr(estadoTorneo(t['estado'] as String?)), style: tt.bodySmall),
              ]),
              actions: [Padding(padding: const EdgeInsets.only(right: 12), child: Icon(iconoDeporte(t['deporte'] as String? ?? 'futbol')))],
              bottom: TabBar(tabs: [Tab(text: tr('Clasificación')), Tab(text: tr('Calendario')), Tab(text: tr('Jugadores'))]),
            ),
            bottomNavigationBar: BarraInferior(children: [
              Expanded(
                child: FilledButton(
                  onPressed: () => context.go(logueado ? '/torneos' : '/login'),
                  child: Tx(t['codigo'] != null
                      ? (logueado ? 'Seguir el torneo en la app' : 'Entra para seguir el torneo')
                      : (logueado ? 'Ir a la app' : 'Entrar en Pachanga Fantasy')),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                  onPressed: () => Share.share('${t['nombre']}\n${enlacePublicoTorneo(token)}'), child: const Tx('Compartir')),
            ]),
            body: TabBarView(children: [
              ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                for (final dv in divisiones)
                  if (_l(dv['clasificacion']).isNotEmpty) ...[
                    if (divisiones.length > 1) Seccion(dv['nombre'] as String) else const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: TablaClasificacion(
                        deporte: deporte,
                        filas: [for (final c in _l(dv['clasificacion'])) filaDeTorneo(c, deporte: deporte)],
                        onTap: (f) => abrirPartidosDeEquipo(context,
                            torneo: t['nombre'] as String, equipo: f.id, partidos: partidos, nombres: nombres),
                      ),
                    ),
                  ],
                PieTabla(antes: tr('Toca un equipo para ver sus partidos.')),
                if (t['codigo'] != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: Text(trf('Código para seguirlo en la app: {c}', {'c': t['codigo']}),
                        style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ),
              ]),
              ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                if (partidos.isEmpty)
                  Padding(padding: const EdgeInsets.all(32), child: Text(tr('Aún no hay calendario'), textAlign: TextAlign.center)),
                CalendarioTorneo(
                  torneo: t['nombre'] as String,
                  partidos: partidos,
                  equipos: _l(d['equipos']),
                  divisiones: t['formato'] == 'eliminatoria' ? const [] : divisiones,
                  exentos: _l(d['exentos']),
                ),
              ]),
              RankingTorneo(jugadores: _l(d['jugadores']), deporte: deporte, publico: true),
            ]),
          ),
        );
      },
    );
  }
}
