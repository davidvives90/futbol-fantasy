import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';
import 'palabras_torneo.dart';
import 'torneo_screen.dart' show marcador;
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
        final equipos = {for (final e in _l(d['equipos'])) e['id']: e['nombre'] as String};
        final partidos = _l(d['partidos']);
        final pal = PalabrasTorneo(t['deporte'] as String? ?? 'futbol');
        final jugadores = [for (final j in _l(d['jugadores'])) if (((j['goles'] as num?) ?? 0) > 0) j];
        final exentos = _l(d['exentos']);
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
              bottom: TabBar(tabs: [Tab(text: tr('Clasificación')), Tab(text: tr('Partidos')), Tab(text: tr(pal.ranking))]),
            ),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  onPressed: () => context.go(logueado ? '/torneos' : '/login'),
                  child: Tx(t['codigo'] != null
                      ? (logueado ? 'Seguir el torneo en la app' : 'Entra para seguir el torneo')
                      : (logueado ? 'Ir a la app' : 'Entrar en Pachanga Fantasy')),
                ),
              ),
            ),
            body: TabBarView(children: [
              ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                for (final dv in divisiones) ...[
                  if (divisiones.length > 1) Seccion(dv['nombre'] as String),
                  Card(
                    margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: Column(children: [
                      _filaTabla(context, '#', tr('Equipo'), 'PJ', 'DG', 'Pts', cabecera: true),
                      for (final (i, c) in _l(dv['clasificacion']).indexed)
                        _filaTabla(context, '${i + 1}', c['nombre'] as String, '${c['pj']}', '${c['dif']}', '${c['pts']}'),
                    ]),
                  ),
                ],
                if (t['codigo'] != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Text(trf('Código para seguirlo en la app: {c}', {'c': t['codigo']}),
                        style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ),
              ]),
              ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                if (partidos.isEmpty)
                  Padding(padding: const EdgeInsets.all(32), child: Text(tr('Aún no hay calendario'), textAlign: TextAlign.center)),
                for (final x in exentos)
                  ListTile(
                    leading: const Icon(Icons.fast_forward_outlined),
                    title: Text(equipos[x['equipo']] ?? ''),
                    subtitle: Text('${tr(_ronda((x['ronda'] as num).toInt()))} · ${tr('Pasa directo (exento)')}'),
                  ),
                for (final p in partidos)
                  ListTile(
                    title: Row(children: [
                      Expanded(child: Text(equipos[p['local']] ?? '', textAlign: TextAlign.right, maxLines: 2)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(marcador(p), textAlign: TextAlign.center, style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      Expanded(child: Text(equipos[p['visitante']] ?? '', maxLines: 2)),
                    ]),
                    subtitle: Text(
                      [
                        if (p['fase'] == 'playoff') tr(_ronda((p['ronda'] as num?)?.toInt() ?? 0)) else if (p['fase'] == 'promocion') tr('Promoción') else trf('Jornada {n}', {'n': p['jornada']}),
                        if (p['fecha_hora'] != null) fechaHora(DateTime.parse(p['fecha_hora'] as String)),
                        if (p['campo'] != null) p['campo'] as String,
                      ].join(' · '),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ]),
              ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                if (jugadores.isEmpty)
                  Padding(padding: const EdgeInsets.all(32), child: Text(tr('Aún no hay nada apuntado'), textAlign: TextAlign.center)),
                for (final (i, j) in jugadores.indexed)
                  ListTile(
                    leading: CircleAvatar(child: Text('${i + 1}')),
                    title: Text(j['nombre'] as String? ?? ''),
                    subtitle: Text(j['equipo'] as String? ?? ''),
                    trailing: Text('${j['goles']}', style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ),
              ]),
            ]),
          ),
        );
      },
    );
  }

  static String _ronda(int r) => switch (r) {
        2 => 'Final',
        0 => '3.er puesto',
        4 => 'Semifinales',
        8 => 'Cuartos',
        16 => 'Octavos',
        _ => 'Dieciseisavos',
      };

  Widget _filaTabla(BuildContext context, String pos, String nombre, String pj, String dg, String pts, {bool cabecera = false}) {
    final st = cabecera
        ? Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)
        : Theme.of(context).textTheme.bodyLarge;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        SizedBox(width: 26, child: Text(pos, style: st)),
        Expanded(child: Text(nombre, style: st?.copyWith(fontWeight: cabecera ? null : FontWeight.w600), maxLines: 2)),
        SizedBox(width: 36, child: Text(pj, textAlign: TextAlign.center, style: st)),
        SizedBox(width: 40, child: Text(dg, textAlign: TextAlign.center, style: st)),
        SizedBox(width: 40, child: Text(pts, textAlign: TextAlign.center, style: st?.copyWith(fontWeight: FontWeight.w800))),
      ]),
    );
  }
}
