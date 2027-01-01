import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/deportes.dart';
import '../../core/equipaciones.dart';
import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/supabase.dart';
import '../../core/tabla_clasificacion.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/repos/ligas_repo.dart';
import '../stats/datos_estadisticas.dart';
import '../stats/tabla_liga_puestos.dart';
import '../torneos/palabras_torneo.dart';

String enlacePublicoLiga(String token) => 'https://www.pachangafantasy.com/l/$token';

Map<String, dynamic> _m(Object? x) => Map<String, dynamic>.from(x as Map);
List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x as List? ?? const [])) _m(e)];

final ligaPublicaProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, t) async => _m(await sb.rpc('liga_publica', params: {'p_token': t})));

/// 0130: la liga vista con su enlace público (pachangafantasy.com/l/<nombre>), sin cuenta: clasificación,
/// estadísticas y calendario. Nunca teléfonos, pagos, notas ni quién va.
class LigaPublicaScreen extends ConsumerWidget {
  const LigaPublicaScreen({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(ligaPublicaProvider(token)).when(
          loading: () => const Scaffold(body: Cargando()),
          error: (e, _) => Scaffold(appBar: AppBar(), body: ErrorVista(e, onRetry: () => ref.invalidate(ligaPublicaProvider(token)))),
          data: (d) => _Vista(d: d, token: token),
        );
  }
}

class _Vista extends ConsumerWidget {
  const _Vista({required this.d, required this.token});
  final Map<String, dynamic> d;
  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = _m(d['liga']);
    final datos = DatosEstadisticas(d);
    final nombres = {for (final e in _m(d['jugadores']).entries) e.key: e.value as String};
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final deporte = l['deporte'] as String? ?? 'futbol';
    final n = toInt(l['jugadores_por_equipo'], 5);
    final formato = deporte != 'futbol' ? '$n × $n' : (l['modalidad'] == 'sala' ? '${tr('Fútbol sala')} $n × $n' : '${tr('Fútbol')} $n');
    final eqs = [for (final e in _l(l['equipaciones'])) Equipacion.fromMap(e)];
    final logueado = sb.auth.currentSession != null;
    final pedir = l['solicitudes'] == true && l['dentro'] != true;

    Future<void> entrar() async {
      if (!logueado) {
        // Al terminar de entrar se vuelve aquí (lo recoge HomeShell)
        ref.read(invitacionPendienteProvider.notifier).state = 'l:$token';
        context.go('/login');
        return;
      }
      if (await ejecutar(context, () => LigasRepo.solicitarPublica(token),
          ok: 'Solicitud enviada: el administrador tiene que aceptarte')) {
        ref.invalidate(ligaPublicaProvider(token));
      }
    }

    return EquipacionesScope(
      equipaciones: eqs.isEmpty ? Equipacion.porDefecto : eqs,
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: context.canPop(),
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l['nombre'] as String, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text([formato, if ((l['ciudad'] as String? ?? '').isNotEmpty) l['ciudad'] as String, plural(datos.partidos.length, '{n} partido jugado', '{n} partidos jugados')].join(' · '),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
            actions: [Padding(padding: const EdgeInsets.only(right: 14), child: Icon(iconoDeporte(deporte)))],
            bottom: TabBar(tabs: [
              for (final x in ['Clasificación', 'Estadísticas', 'Calendario'])
                Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(x), maxLines: 1)))
            ]),
          ),
          bottomNavigationBar: BarraInferior(children: [
            Expanded(
              child: pedir
                  ? FilledButton(onPressed: entrar, child: const Tx('Pedir entrar en la liga'))
                  : FilledButton(
                      onPressed: () => context.go(logueado ? '/partidos' : '/login'),
                      child: Tx(logueado ? 'Ir a la app' : 'Entrar en Pachanga Fantasy')),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
                onPressed: () => Share.share('${l['nombre']}\n${enlacePublicoLiga(token)}'), child: const Tx('Compartir')),
          ]),
          body: TabBarView(children: [
            ListView(padding: const EdgeInsets.only(top: 12, bottom: 24), children: [
              if (datos.filas.isEmpty && datos.importado.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: Vacio('La tabla sale cuando se cierre el primer partido.', titulo: 'Aún no hay partidos', icono: Icons.leaderboard_outlined))
              else
                TablaLigaPuestos(
                    datos: datos, periodo: null, nombre: (id) => nombres[id], escudo: (id) => EscudoIniciales(nombres[id] ?? '')),
            ]),
            _Estadisticas(datos: datos, nombres: nombres, resultados: _l(d['resultados'])),
            _Calendario(proximos: _l(d['proximos']), resultados: _l(d['resultados'])),
          ]),
        ),
      ),
    );
  }
}

class _Estadisticas extends StatelessWidget {
  const _Estadisticas({required this.datos, required this.nombres, required this.resultados});
  final DatosEstadisticas datos;
  final Map<String, String> nombres;
  final List<Map<String, dynamic>> resultados;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final pal = PalabrasTorneo(datos.deporte);
    final gente = [for (final id in datos.jugadores) if (nombres[id] != null) (nombres[id]!, datos.resumen(id, null))];
    List<(String, int)> mejores(int Function(Resumen) v) => [for (final (n, r) in gente) if (v(r) > 0) (n, v(r))]
      ..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : compararNombres(a.$1, b.$1));
    var tantos = 0;
    for (final r in resultados) {
      for (final e in _l(r['encuentros'])) {
        tantos += toInt(e['ga']) + toInt(e['gb']);
      }
    }
    final n = datos.partidos.length;
    Widget dato(String v, String e) => Expanded(
          child: Card(
            margin: const EdgeInsets.all(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(children: [
                FittedBox(child: Text(v, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
                Text(tr(e), textAlign: TextAlign.center, style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
          ),
        );
    final unidad = pal.tantos.toLowerCase();
    final listas = [
      (pal.ranking, mejores((r) => r.goles)),
      ('Asistencias', mejores((r) => r.asistencias)),
      for (final e in pal.jugadasRanking.entries) (e.value, mejores((r) => r.jugadas[e.key] ?? 0)),
      ('Mejor del partido', mejores((r) => r.mvps)),
    ].where((x) => x.$2.isNotEmpty).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 24), children: [
      if (n > 0)
        Row(children: [
          dato('$n', 'partidos'),
          dato('$tantos', datos.deporte == 'voleibol' ? 'sets' : unidad),
          dato((tantos / n).toStringAsFixed(1).replaceAll('.', ','), 'por partido'),
        ]),
      if (listas.isEmpty)
        const Padding(padding: EdgeInsets.all(24), child: Vacio('Saldrán con los primeros partidos.', titulo: 'Aún no hay estadísticas', icono: Icons.insights_outlined)),
      for (final (titulo, l) in listas) _Lista(titulo: titulo, filas: l),
    ]);
  }
}

/// Los tres primeros y, si hay más, «Ver todo».
class _Lista extends StatefulWidget {
  const _Lista({required this.titulo, required this.filas});
  final String titulo;
  final List<(String, int)> filas;

  @override
  State<_Lista> createState() => _ListaState();
}

class _ListaState extends State<_Lista> {
  bool _todo = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.all(4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tx(widget.titulo, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          for (final (i, (n, v)) in (_todo ? widget.filas : widget.filas.take(3)).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                SizedBox(width: 30, child: Text('${i + 1}', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w800))),
                Expanded(child: Text(n, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                Text('$v', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              ]),
            ),
          if (widget.filas.length > 3) ...[
            const Divider(height: 8),
            TextButton(onPressed: () => setState(() => _todo = !_todo), child: Tx(_todo ? 'Ver menos' : 'Ver todo')),
          ] else
            const SizedBox(height: 8),
        ]),
      ),
    );
  }
}

class _Calendario extends StatefulWidget {
  const _Calendario({required this.proximos, required this.resultados});
  final List<Map<String, dynamic>> proximos, resultados;

  @override
  State<_Calendario> createState() => _CalendarioState();
}

class _CalendarioState extends State<_Calendario> {
  bool _prox = false, _res = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final prox = _prox ? widget.proximos : widget.proximos.take(3).toList();
    final res = _res ? widget.resultados : widget.resultados.take(6).toList();
    Widget titulo(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8), child: Tx(s, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)));
    Widget mas(bool abierto, VoidCallback f) => Column(children: [
          const Divider(height: 1),
          SizedBox(width: double.infinity, child: TextButton(onPressed: f, child: Tx(abierto ? 'Ver menos' : 'Ver todo'))),
        ]);
    return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
      titulo('Próximos'),
      Card(
        margin: EdgeInsets.zero,
        child: Column(children: [
          if (prox.isEmpty) ListTile(title: Tx('No hay partidos programados')),
          for (final (i, p) in prox.indexed) ...[
            if (i > 0) const Divider(height: 1),
            ListTile(
              title: Text(fechaCorta(DateTime.parse(p['fecha'] as String)), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text([horaCorta(DateTime.parse(p['fecha'] as String)), if (p['campo'] != null) p['campo'] as String].join(' · ')),
            ),
          ],
          if (widget.proximos.length > 3) mas(_prox, () => setState(() => _prox = !_prox)),
        ]),
      ),
      if (res.isNotEmpty) ...[
        titulo('Resultados'),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (i, r) in res.indexed) ...[
              if (i > 0) const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                child: Column(children: [
                  for (final e in _l(r['encuentros']))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(children: [
                        Expanded(
                            child: Text(nombreEquipo(context, toInt(e['a'])),
                                textAlign: TextAlign.right, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                        Container(
                          width: 76,
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(10)),
                          child: Text('${e['ga']} · ${e['gb']}',
                              textAlign: TextAlign.center, style: t.titleSmall?.copyWith(color: cs.onPrimary, fontWeight: FontWeight.w800)),
                        ),
                        Expanded(
                            child: Text(nombreEquipo(context, toInt(e['b'])), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                      ]),
                    ),
                  Text([fechaCorta(DateTime.parse(r['fecha'] as String)), if (r['mvp'] != null) 'MVP ${r['mvp']}'].join(' · '),
                      textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ]),
              ),
            ],
            if (widget.resultados.length > 6) mas(_res, () => setState(() => _res = !_res)),
          ]),
        ),
      ],
    ]);
  }
}
