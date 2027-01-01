import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';
import 'palabras_torneo.dart';

Map<String, dynamic> _m(Object? x) => Map<String, dynamic>.from(x as Map);
List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x as List? ?? const [])) _m(e)];

/// 0111: Fantasy del torneo. Cinco jugadores de todo el torneo con 40 M y un capitán que puntúa doble.
/// Clasificación de todo el torneo y mini-liga con los de tu equipo.
class TorneoFantasyTab extends ConsumerStatefulWidget {
  const TorneoFantasyTab({super.key, required this.torneoId, required this.organizo, required this.deporte});
  final String torneoId, deporte;
  final bool organizo;

  @override
  ConsumerState<TorneoFantasyTab> createState() => _TorneoFantasyTabState();
}

class _TorneoFantasyTabState extends ConsumerState<TorneoFantasyTab> {
  bool _soloMiGrupo = false;
  String _filtro = '';

  Future<void> _hacer(Future<void> Function() f) async {
    if (await ejecutar(context, f)) ref.invalidate(fantasyTorneoProvider(widget.torneoId));
  }

  @override
  Widget build(BuildContext context) {
    final datos = ref.watch(fantasyTorneoProvider(widget.torneoId));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return datos.when(
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(fantasyTorneoProvider(widget.torneoId))),
      data: (d) {
        final activo = d['activo'] == true;
        final mio = _l(d['mi_equipo']);
        final ranking = _l(d['ranking']);
        final mercado = _l(d['mercado']);
        final grupo = d['grupo'] as String? ?? '';
        final presupuesto = (d['presupuesto'] as num?)?.toInt() ?? 40;
        final max = (d['max'] as num?)?.toInt() ?? 5;
        final gastado = mio.fold<int>(0, (a, j) => a + ((j['precio'] as num?)?.toInt() ?? 0));
        final yo = ranking.indexWhere((r) => r['yo'] == true);
        final misPuntos = yo < 0 ? 0 : (ranking[yo]['puntos'] as num).toInt();
        final enGrupo = [for (final r in ranking) if (r['grupo'] == grupo) r];
        final puestoGrupo = enGrupo.indexWhere((r) => r['yo'] == true);
        final lista = _soloMiGrupo ? enGrupo : ranking;
        final tengo = {for (final j in mio) '${j['equipo_id']}|${j['clave']}'};
        final filtrados = [
          for (final j in mercado)
            if (_filtro.isEmpty ||
                (j['nombre'] as String).toLowerCase().contains(_filtro) ||
                (j['equipo'] as String).toLowerCase().contains(_filtro))
              j,
        ];

        if (!activo) {
          return ListView(children: [
            Padding(
              padding: const EdgeInsets.all(32),
              child: Column(children: [
                Icon(Icons.shield_outlined, size: 48, color: cs.onSurfaceVariant),
                const SizedBox(height: 12),
                Text(tr('El Fantasy de este torneo está apagado.'), textAlign: TextAlign.center, style: t.titleMedium),
                if (widget.organizo) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: () => _hacer(() => TorneosRepo.activarFantasy(widget.torneoId, true)),
                      child: const Tx('Encender el Fantasy')),
                ],
              ]),
            ),
          ]);
        }

        Widget fila(Map<String, dynamic> r, int i) => ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 15,
                backgroundColor: i == 0 ? AppTheme.oro : cs.surfaceContainerHighest,
                child: Text('${i + 1}',
                    style: t.labelLarge?.copyWith(fontWeight: FontWeight.w800, color: i == 0 ? AppTheme.sobreOro : null)),
              ),
              title: Text(r['nombre'] as String? ?? '',
                  style: t.bodyLarge?.copyWith(fontWeight: r['yo'] == true ? FontWeight.w800 : FontWeight.w600)),
              subtitle: _soloMiGrupo ? null : Text(tr(r['grupo'] as String? ?? '')),
              trailing: Text('${r['puntos']}', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            );

        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(fantasyTorneoProvider(widget.torneoId)),
          child: ListView(padding: const EdgeInsets.only(bottom: 48), children: [
            Card(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  _Dato(valor: '$misPuntos', texto: tr('Puntos')),
                  _Dato(valor: puestoGrupo < 0 ? '–' : ordinal(puestoGrupo + 1), texto: tr('En tu equipo')),
                  _Dato(valor: yo < 0 ? '–' : ordinal(yo + 1), texto: trf('De {n} en total', {'n': ranking.length})),
                ]),
              ),
            ),
            Seccion(trf('Mi equipo · {n} de {m}', {'n': mio.length, 'm': max})),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text(trf('Te quedan {n} M de {p} M. El capitán puntúa doble.', {'n': presupuesto - gastado, 'p': presupuesto}),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
            if (mio.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(tr('Ficha a 5 jugadores de cualquier equipo del torneo. Solo puntúan los partidos que empiezan mientras son tuyos.'),
                    style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              ),
            for (final j in mio)
              Card(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: j['capitan'] == true ? AppTheme.oro : cs.primaryContainer,
                    child: Text(j['capitan'] == true ? 'C' : (j['nombre'] as String).characters.first.toUpperCase(),
                        style: TextStyle(fontWeight: FontWeight.w800, color: j['capitan'] == true ? AppTheme.sobreOro : null)),
                  ),
                  title: Text(j['nombre'] as String, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                  subtitle: Text('${j['equipo'] ?? ''} · ${j['precio'] ?? '–'} M · ${trf('{n} pts contigo', {'n': j['mis_puntos'] ?? 0})}'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) => _hacer(() => v == 'capitan'
                        ? TorneosRepo.capitan(widget.torneoId, j['equipo_id'] as String, j['clave'] as String)
                        : TorneosRepo.vender(widget.torneoId, j['equipo_id'] as String, j['clave'] as String)),
                    itemBuilder: (_) => [
                      if (j['capitan'] != true) PopupMenuItem(value: 'capitan', child: Text(tr('Hacer capitán'))),
                      PopupMenuItem(value: 'vender', child: Text(tr('Vender'))),
                    ],
                  ),
                ),
              ),
            Seccion(tr('Clasificación')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(tr('Todo el torneo'))),
                  ButtonSegment(value: true, label: Text(tr(grupo), maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
                selected: {_soloMiGrupo},
                onSelectionChanged: (v) => setState(() => _soloMiGrupo = v.first),
              ),
            ),
            if (lista.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(tr('Aún no ha fichado nadie'), textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              )
            else
              Card(
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(children: [for (final (i, r) in lista.take(30).indexed) fila(r, i)]),
              ),
            Seccion(tr('Mercado')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('Buscar jugador o equipo')),
                onChanged: (v) => setState(() => _filtro = v.trim().toLowerCase()),
              ),
            ),
            const SizedBox(height: 8),
            for (final j in filtrados.take(60))
              ListTile(
                title: Text(j['nombre'] as String, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                subtitle: Text('${j['equipo']} · ${trf('{n} pts en {p} partidos', {'n': j['puntos'], 'p': j['partidos']})}'),
                trailing: tengo.contains('${j['equipo_id']}|${j['clave']}')
                    ? const Icon(Icons.check_circle)
                    : FilledButton.tonal(
                        onPressed: mio.length >= max
                            ? null
                            : () => _hacer(() => TorneosRepo.fichar(widget.torneoId, j['equipo_id'] as String, j['clave'] as String)),
                        child: Text('${j['precio']} M'),
                      ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                  trf('Puntos: {r}. El precio sube con lo que puntúa cada uno. Un fichaje cuenta para los partidos que empiecen después de hacerlo.',
                      {'r': PalabrasTorneo(widget.deporte).reglasFantasy}),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
            if (widget.organizo)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: TextButton(
                    onPressed: () => _hacer(() => TorneosRepo.activarFantasy(widget.torneoId, false)),
                    child: const Tx('Apagar el Fantasy del torneo')),
              ),
          ]),
        );
      },
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.valor, required this.texto});
  final String valor, texto;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: Column(children: [
        Text(valor, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        Text(tr(texto), textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ]),
    );
  }
}

/// 0109 / 0110: sanciones y ascensos / descensos / promoción.
Future<void> ajustesCompeticionTorneo(BuildContext context, WidgetRef ref, String torneoId, Map<String, dynamic> torneo,
    List<Map<String, dynamic>> divisiones) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AjustesCompeticion(torneoId: torneoId, torneo: torneo, divisiones: divisiones),
  );
  ref.invalidate(torneoProvider(torneoId));
  ref.invalidate(jugadoresTorneoProvider(torneoId));
}

class _AjustesCompeticion extends StatefulWidget {
  const _AjustesCompeticion({required this.torneoId, required this.torneo, required this.divisiones});
  final String torneoId;
  final Map<String, dynamic> torneo;
  final List<Map<String, dynamic>> divisiones;

  @override
  State<_AjustesCompeticion> createState() => _AjustesCompeticionState();
}

class _AjustesCompeticionState extends State<_AjustesCompeticion> {
  late int _roja = (widget.torneo['sancion_roja'] as num?)?.toInt() ?? 1;
  late int _ciclo = (widget.torneo['amarillas_ciclo'] as num?)?.toInt() ?? 3;
  late final _divs = [
    for (final d in widget.divisiones)
      {
        'id': d['id'],
        'nombre': d['nombre'],
        'suben': (d['suben'] as num?)?.toInt() ?? 0,
        'bajan': (d['bajan'] as num?)?.toInt() ?? 0,
        'promocion': (d['promocion'] as num?)?.toInt() ?? 0,
      },
  ];

  Widget _contador(String texto, int v, int max, ValueChanged<int> on, {String? sub}) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(tr(texto)),
        subtitle: sub == null ? null : Text(sub),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: v > 0 ? () => setState(() => on(v - 1)) : null),
          SizedBox(width: 24, child: Text('$v', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
          IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: v < max ? () => setState(() => on(v + 1)) : null),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final liga = widget.torneo['formato'] == 'liga' && _divs.length > 1;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Reglas de competición'), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(tr('Sanciones'), style: t.titleMedium),
          _contador(tr('Partidos por roja o doble amarilla'), _roja, 10, (v) => _roja = v),
          _contador(tr('Amarillas acumuladas para 1 partido'), _ciclo, 10, (v) => _ciclo = v,
              sub: _ciclo == 0 ? tr('Sin sanción por acumulación') : null),
          if (liga) ...[
            const Divider(height: 24),
            Text(tr('Ascensos, descensos y promoción'), style: t.titleMedium),
            for (final (i, d) in _divs.indexed) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(d['nombre'] as String, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              ),
              if (i > 0) _contador(tr('Suben directos'), d['suben'] as int, 10, (v) => d['suben'] = v),
              if (i < _divs.length - 1) ...[
                _contador(tr('Bajan directos'), d['bajan'] as int, 10, (v) => d['bajan'] = v),
                _contador(tr('Cruces de promoción con la de abajo'), d['promocion'] as int, 5, (v) => d['promocion'] = v),
              ],
            ],
          ],
          const SizedBox(height: 16),
          BotonPrincipal(
            texto: 'Guardar',
            onPressed: () async {
              final ok = await ejecutar(context, () async {
                await TorneosRepo.editar(widget.torneoId, {'sancion_roja': _roja, 'amarillas_ciclo': _ciclo});
                if (liga) {
                  for (final d in _divs) {
                    await TorneosRepo.editarDivision(d['id'] as String,
                        suben: d['suben'] as int, bajan: d['bajan'] as int, promocion: d['promocion'] as int);
                  }
                }
              });
              if (ok && context.mounted) Navigator.pop(context);
            },
          ),
        ]),
      ),
    );
  }
}
