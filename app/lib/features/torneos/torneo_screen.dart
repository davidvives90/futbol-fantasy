import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';
import '../arbitro/arbitro_screen.dart';
import 'acta_torneo.dart';
import 'cuentas_torneo.dart';
import 'palabras_torneo.dart';
import 'torneo_fantasy.dart';
import 'torneo_en_liga.dart' show AvisoSancionado, BotonesVoyTorneo;
import 'torneo_personas.dart';
import 'torneos_screen.dart' show estadoTorneo;

Map<String, dynamic> _m(Object? x) => Map<String, dynamic>.from(x as Map);
List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x as List? ?? const [])) _m(e)];

/// 0103: un torneo. Clasificación (por división), calendario con resultados y equipos inscritos.
class TorneoScreen extends ConsumerWidget {
  const TorneoScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(torneoProvider(id));
    return datos.when(
      loading: () => const Scaffold(body: Cargando()),
      error: (e, _) => Scaffold(appBar: AppBar(), body: ErrorVista(e, onRetry: () => ref.invalidate(torneoProvider(id)))),
      data: (d) {
        final t = _m(d['torneo'])
          ..['_personas'] = d['personas']
          ..['_exentos'] = d['exentos'];
        final organizo = t['organizo'] == true;
        final rol = t['rol'] as String?;
        final divisiones = _l(d['divisiones']);
        final equipos = _l(d['equipos']);
        final partidos = _l(d['partidos']);
        final asistencia = _l(d['asistencia']);
        final conFantasy = t['fantasy'] != false || organizo;
        return DefaultTabController(
          length: conFantasy ? 5 : 4,
          initialIndex: partidos.isEmpty ? 3 : 0,
          child: Scaffold(
            appBar: AppBar(
              title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t['nombre'] as String),
                Text(
                  [
                    tr(estadoTorneo(t['estado'] as String?)),
                    plural(equipos.where((e) => e['estado'] == 'inscrito').length, '{n} equipo', '{n} equipos'),
                    if (rol != null && rol != 'jugador' && rol != 'delegado') tr(nombreRolTorneo(rol)),
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ]),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(iconoDeporte(t['deporte'] as String? ?? 'futbol')),
                ),
                PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'reglas') {
                        await ajustesCompeticionTorneo(context, ref, id, t, divisiones);
                      } else if (v == 'personas') {
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => TorneoPersonasScreen(torneoId: id)));
                      } else if (v == 'enlace') {
                        await compartirEnlaceTorneo(context, ref, id, t);
                      } else if (v == 'salir') {
                        if (!await confirmar(context, 'Salir del torneo', 'Dejarás de verlo y de recibir sus avisos.', accion: 'Salir')) return;
                        if (!context.mounted) return;
                        if (await ejecutar(context, () => TorneosRepo.dejar(id))) {
                          ref.invalidate(misTorneosProvider);
                          if (context.mounted) context.pop();
                        }
                      } else if (v == 'terminar' || v == 'reabrir') {
                        await ejecutar(context, () => TorneosRepo.editar(id, {'estado': v == 'terminar' ? 'terminado' : 'en_curso'}));
                        ref.invalidate(torneoProvider(id));
                      } else if (v == 'temporada') {
                        final ctrl = TextEditingController(text: t['nombre'] as String);
                        final nombre = await showDialog<String>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: const Tx('Nueva temporada'),
                            content: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(tr('Se crea un torneo igual con los mismos equipos. Suben y bajan según la clasificación, y este se da por terminado.')),
                              const SizedBox(height: 12),
                              TextField(controller: ctrl, maxLength: 60, decoration: InputDecoration(labelText: tr('Nombre'))),
                            ]),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
                              FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Tx('Crear')),
                            ],
                          ),
                        );
                        if (nombre == null || !context.mounted) return;
                        String? nuevo;
                        if (await ejecutar(context, () async => nuevo = await TorneosRepo.nuevaTemporada(id, nombre))) {
                          ref.invalidate(misTorneosProvider);
                          ref.invalidate(torneoProvider(id));
                          if (context.mounted && nuevo != null) context.pushReplacement('/torneos/$nuevo');
                        }
                      } else if (v == 'borrar') {
                        if (!await confirmar(context, 'Borrar el torneo', 'Se borran sus equipos, partidos y resultados. No se puede deshacer.',
                            accion: 'Borrar', tipo: TipoConfirmacion.peligro)) {
                          return;
                        }
                        if (!context.mounted) return;
                        if (await ejecutar(context, () => TorneosRepo.borrar(id))) {
                          ref.invalidate(misTorneosProvider);
                          if (context.mounted) context.pop();
                        }
                      }
                    },
                    itemBuilder: (_) => [
                      if (organizo) PopupMenuItem(value: 'personas', child: Text(tr('Personas del torneo'))),
                      if (organizo) PopupMenuItem(value: 'reglas', child: Text(tr('Reglas de competición'))),
                      if (organizo || t['publico'] == true) PopupMenuItem(value: 'enlace', child: Text(tr('Enlace público'))),
                      if (organizo && t['estado'] == 'en_curso') PopupMenuItem(value: 'terminar', child: Text(tr('Dar por terminado'))),
                      if (organizo && t['estado'] == 'terminado') PopupMenuItem(value: 'reabrir', child: Text(tr('Reabrir'))),
                      if (organizo && t['formato'] != 'eliminatoria' && partidos.any((p) => p['fase'] == 'liga'))
                        PopupMenuItem(
                            value: 'temporada',
                            child: Text(tr(t['formato'] == 'liga' ? 'Nueva temporada (ascensos y descensos)' : 'Nueva edición'))),
                      if (t['principal'] == true) PopupMenuItem(value: 'borrar', child: Text(tr('Borrar el torneo'))),
                      if (rol == 'espectador' || rol == 'arbitro' || rol == 'juez' || rol == 'coorganizador')
                        PopupMenuItem(value: 'salir', child: Text(tr('Salir del torneo'))),
                    ],
                  ),
              ],
              bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
                Tab(text: tr(t['formato'] == 'eliminatoria' ? 'Cuadro' : 'Clasificación')),
                Tab(text: tr('Calendario')),
                Tab(text: tr('Jugadores')),
                Tab(text: tr('Equipos')),
                if (conFantasy) Tab(text: tr('Fantasy')),
              ]),
            ),
            body: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(torneoProvider(id));
                ref.invalidate(jugadoresTorneoProvider(id));
                ref.invalidate(fantasyTorneoProvider(id));
                for (final dv in divisiones) {
                  ref.invalidate(clasificacionTorneoProvider(dv['id'] as String));
                }
              },
              child: TabBarView(children: [
                _Clasificacion(torneo: t, divisiones: divisiones, equipos: equipos, partidos: partidos),
                _Calendario(
                    torneoId: id, torneo: t, divisiones: divisiones, equipos: equipos, partidos: partidos, asistencia: asistencia),
                _Jugadores(torneoId: id, deporte: t['deporte'] as String? ?? 'futbol'),
                _Equipos(torneoId: id, torneo: t, divisiones: divisiones, equipos: equipos),
                if (conFantasy) TorneoFantasyTab(torneoId: id, organizo: organizo, deporte: t['deporte'] as String? ?? 'futbol'),
              ]),
            ),
          ),
        );
      },
    );
  }
}

const cuadro = '__cuadro';


/// Chips para elegir división (si hay más de una) y el cuadro de playoffs.
class _SelectorDivision extends StatelessWidget {
  const _SelectorDivision({required this.divisiones, required this.elegida, required this.onElegir, this.conCuadro = false});
  final List<Map<String, dynamic>> divisiones;
  final bool conCuadro;
  final String? elegida;
  final ValueChanged<String> onElegir;

  @override
  Widget build(BuildContext context) {
    if (divisiones.length < 2 && !conCuadro) return const SizedBox(height: 8);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(children: [
        for (final d in divisiones)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(d['nombre'] as String),
              selected: elegida == d['id'],
              onSelected: (_) => onElegir(d['id'] as String),
            ),
          ),
        if (conCuadro)
          ChoiceChip(
            avatar: const Icon(Icons.account_tree_outlined, size: 18),
            label: Text(tr('Playoffs')),
            selected: elegida == cuadro,
            onSelected: (_) => onElegir(cuadro),
          ),
      ]),
    );
  }
}

// ─────────────────────────── Clasificación ───────────────────────────

class _Clasificacion extends ConsumerStatefulWidget {
  const _Clasificacion({required this.torneo, required this.divisiones, required this.equipos, required this.partidos});
  final Map<String, dynamic> torneo;
  final List<Map<String, dynamic>> divisiones, equipos, partidos;

  @override
  ConsumerState<_Clasificacion> createState() => _ClasificacionState();
}

class _ClasificacionState extends ConsumerState<_Clasificacion> {
  String? _div;

  @override
  Widget build(BuildContext context) {
    final divs = widget.divisiones;
    if (divs.isEmpty) return const SizedBox();
    final playoffs = widget.partidos.where((p) => p['fase'] == 'playoff').toList();
    final eliminatoria = widget.torneo['formato'] == 'eliminatoria';
    if (eliminatoria || (_div == cuadro && playoffs.isNotEmpty)) {
      return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
        if (!eliminatoria)
          _SelectorDivision(divisiones: divs, elegida: cuadro, conCuadro: true, onElegir: (v) => setState(() => _div = v)),
        _Cuadro(torneo: widget.torneo, equipos: widget.equipos, partidos: playoffs),
      ]);
    }
    final div = divs.firstWhere((d) => d['id'] == _div, orElse: () => divs.first);
    final i = divs.indexOf(div);
    final suben = (div['suben'] as num?)?.toInt() ?? 0; // suben a la de arriba
    final bajan = (div['bajan'] as num?)?.toInt() ?? 0;
    final filas = ref.watch(clasificacionTorneoProvider(div['id'] as String));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);
    return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
      _SelectorDivision(
          divisiones: divs, elegida: div['id'] as String, conCuadro: playoffs.isNotEmpty, onElegir: (v) => setState(() => _div = v)),
      filas.when(
        loading: () => const Padding(padding: EdgeInsets.all(32), child: Cargando()),
        error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(clasificacionTorneoProvider(div['id'] as String))),
        data: (fs) {
          if (fs.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(32),
              child: Text(tr('Aún no hay equipos en esta división'), textAlign: TextAlign.center),
            );
          }
          Color? zona(int pos) {
            if (i > 0 && pos < suben) return colores.exito;
            if (i < divs.length - 1 && pos >= fs.length - bajan) return colores.aviso;
            return null;
          }

          const ancho = 38.0;
          Widget celda(String s, {bool negrita = false, double w = ancho, Color? color}) => SizedBox(
                width: w,
                child: Text(s,
                    textAlign: TextAlign.center,
                    style: (negrita ? t.titleSmall?.copyWith(fontWeight: FontWeight.w800) : t.bodyMedium)?.copyWith(color: color)),
              );
          Widget forma(String u) => Row(mainAxisSize: MainAxisSize.min, children: [
                for (final c in u.split(''))
                  Container(
                    width: 20,
                    height: 20,
                    margin: const EdgeInsets.only(right: 3),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: switch (c) { 'G' => colores.exito, 'E' => cs.outline, _ => colores.aviso },
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(tr(c), style: t.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  ),
              ]);

          final jugados = fs.where((f) => (f['pj'] as num) > 0).toList();
          Map<String, dynamic>? mejor(num Function(Map<String, dynamic>) v, {bool menor = false}) {
            if (jugados.isEmpty) return null;
            final o = [...jugados]..sort((a, b) => menor ? v(a).compareTo(v(b)) : v(b).compareTo(v(a)));
            return o.first;
          }

          int racha(String u) {
            var n = 0;
            for (final c in u.split('')) {
              if (c != 'G') break;
              n++;
            }
            return n;
          }

          final ataque = mejor((f) => f['gf'] as num);
          final defensa = mejor((f) => (f['gc'] as num) / (f['pj'] as num), menor: true);
          final enRacha = mejor((f) => racha(f['ultimos'] as String? ?? ''));
          final limpio = mejor((f) => (f['tarjetas'] as num) / (f['pj'] as num), menor: true);

          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Card(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              clipBehavior: Clip.antiAlias,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Columna fija: puesto y equipo (con sitio para nombres largos)
                Column(children: [
                  Container(
                    height: 40,
                    width: 170,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 12),
                    color: cs.surfaceContainerHighest,
                    child: Text(tr('Equipo'), style: t.labelMedium),
                  ),
                  for (final (pos, f) in fs.indexed)
                    Container(
                      height: 52,
                      width: 170,
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: zona(pos) ?? Colors.transparent, width: 4),
                          top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
                        ),
                      ),
                      padding: const EdgeInsets.only(left: 8, right: 6),
                      child: Row(children: [
                        SizedBox(width: 22, child: Text('${pos + 1}', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
                        Expanded(
                          child: Text(f['nombre'] as String,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodyMedium?.copyWith(
                                  fontWeight: widget.equipos.any((e) => e['id'] == f['equipo'] && e['mio'] == true)
                                      ? FontWeight.w800
                                      : FontWeight.w600)),
                        ),
                      ]),
                    ),
                ]),
                // Resto, deslizable
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(
                        height: 40,
                        color: cs.surfaceContainerHighest,
                        child: Row(children: [
                          celda(tr('Pts'), negrita: true),
                          celda(tr('PJ')),
                          celda(tr('G')),
                          celda(tr('E')),
                          celda(tr('P')),
                          celda(tr('GF:GC'), w: 72),
                          celda(tr('Dif')),
                          celda(tr('Tarj.'), w: 44),
                          SizedBox(width: 132, child: Text('  ${tr('Últimos 5')}', style: t.labelMedium)),
                        ]),
                      ),
                      for (final f in fs)
                        Container(
                          height: 52,
                          decoration: BoxDecoration(border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)))),
                          child: Row(children: [
                            celda('${f['pts']}', negrita: true),
                            celda('${f['pj']}'),
                            celda('${f['g']}'),
                            celda('${f['e']}'),
                            celda('${f['p']}'),
                            celda('${f['gf']}:${f['gc']}', w: 60),
                            celda(((f['dif'] as num) > 0 ? '+' : '') + '${f['dif']}'),
                            celda('${f['tarjetas']}', w: 44),
                            SizedBox(width: 132, child: Padding(padding: const EdgeInsets.only(left: 8), child: forma(f['ultimos'] as String? ?? ''))),
                          ]),
                        ),
                    ]),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Wrap(spacing: 14, runSpacing: 4, children: [
                if (i > 0 && suben > 0) _Leyenda(colores.exito, trf('Suben a {d}', {'d': divs[i - 1]['nombre']})),
                if (i < divs.length - 1 && bajan > 0) _Leyenda(colores.aviso, trf('Bajan a {d}', {'d': divs[i + 1]['nombre']})),
                Text(tr('Desliza la tabla → para ver más columnas'), style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
            if (jugados.isNotEmpty) ...[
              const Seccion('Destacados'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: 1.45,
                  children: [
                    if (ataque != null)
                      _Destacado(PalabrasTorneo(widget.torneo['deporte'] as String? ?? 'futbol').icono, tr('Mejor ataque'), ataque['nombre'] as String,
                          trf('{n} a favor', {'n': ataque['gf']})),
                    if (defensa != null)
                      _Destacado(Icons.shield_outlined, tr('Mejor defensa'), defensa['nombre'] as String,
                          trf('{n} en contra', {'n': defensa['gc']})),
                    if (enRacha != null && racha(enRacha['ultimos'] as String? ?? '') > 0)
                      _Destacado(Icons.local_fire_department_outlined, tr('Racha'), enRacha['nombre'] as String,
                          plural(racha(enRacha['ultimos'] as String), '{n} victoria seguida', '{n} victorias seguidas')),
                    if (limpio != null)
                      _Destacado(Icons.style_outlined, tr('Juego limpio'), limpio['nombre'] as String,
                          plural(limpio['tarjetas'] as num? ?? 0, '{n} tarjeta', '{n} tarjetas')),
                  ],
                ),
              ),
            ],
          ]);
        },
      ),
    ]);
  }
}

class _Leyenda extends StatelessWidget {
  const _Leyenda(this.color, this.texto);
  final Color color;
  final String texto;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(tr(texto), style: Theme.of(context).textTheme.bodySmall),
      ]);
}

class _Destacado extends StatelessWidget {
  const _Destacado(this.icono, this.titulo, this.equipo, this.dato);
  final IconData icono;
  final String titulo, equipo, dato;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.all(4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icono, size: 18, color: cs.primary),
            const SizedBox(width: 6),
            Expanded(child: Text(tr(titulo), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium)),
          ]),
          const Spacer(),
          Text(equipo, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          Text(dato, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

// ─────────────────────────── Calendario ───────────────────────────

class _Calendario extends ConsumerStatefulWidget {
  const _Calendario(
      {required this.torneoId,
      required this.torneo,
      required this.divisiones,
      required this.equipos,
      required this.partidos,
      required this.asistencia});
  final String torneoId;
  final Map<String, dynamic> torneo;
  final List<Map<String, dynamic>> divisiones, equipos, partidos, asistencia;

  @override
  ConsumerState<_Calendario> createState() => _CalendarioState();
}

String nombreRonda(int r) => switch (r) {
      0 => 'Partido por el 3.er puesto',
      2 => 'Final',
      4 => 'Semifinales',
      8 => 'Cuartos de final',
      16 => 'Octavos de final',
      _ => 'Dieciseisavos de final',
    };

/// «2 · 1», con los penaltis si los hubo.
String marcador(Map<String, dynamic> p) {
  if (p['goles_local'] == null) return tr('vs');
  final base = '${p['goles_local']} · ${p['goles_visitante']}';
  return p['penaltis_local'] == null ? base : '$base\n(${p['penaltis_local']}-${p['penaltis_visitante']} ${tr('pen.')})';
}

class _CalendarioState extends ConsumerState<_Calendario> {
  String? _div;

  void _refrescar() {
    ref.invalidate(torneoProvider(widget.torneoId));
    ref.invalidate(jugadoresTorneoProvider(widget.torneoId));
    for (final d in widget.divisiones) {
      ref.invalidate(clasificacionTorneoProvider(d['id'] as String));
    }
  }

  Widget _fila(Map<String, dynamic> p, Map<Object?, String> nombre, Set<Object?> mios) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => _abrir(p, nombre),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: Text(nombre[p['local']] ?? '—',
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  style: t.bodyMedium?.copyWith(fontWeight: mios.contains(p['local']) ? FontWeight.w800 : FontWeight.w600)),
            ),
            Container(
              width: 72,
              margin: const EdgeInsets.symmetric(horizontal: 10),
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: p['goles_local'] == null ? cs.surfaceContainerHighest : cs.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                marcador(p),
                textAlign: TextAlign.center,
                style: t.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w800, color: p['goles_local'] == null ? cs.onSurfaceVariant : cs.onPrimary),
              ),
            ),
            Expanded(
              child: Text(nombre[p['visitante']] ?? '—',
                  maxLines: 2,
                  style: t.bodyMedium?.copyWith(fontWeight: mios.contains(p['visitante']) ? FontWeight.w800 : FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(
            [
              if (p['vuelta'] == true) tr('Vuelta') else if (p['fase'] == 'playoff' && widget.torneo['playoff_ida_vuelta'] == true && (p['ronda'] as num) > 2) tr('Ida'),
              if (p['fecha_hora'] != null) fechaHora(DateTime.parse(p['fecha_hora'] as String)) else tr('Sin fecha'),
              if (p['campo'] != null) p['campo'] as String,
            ].join(' · '),
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final organizo = widget.torneo['organizo'] == true;
    final eliminatoria = widget.torneo['formato'] == 'eliminatoria';
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);
    final nombre = {for (final e in widget.equipos) e['id']: e['nombre'] as String};
    final mios = {for (final e in widget.equipos) if (e['mio'] == true) e['id']};
    final juego = {for (final e in widget.equipos) if (e['juego'] == true) e['id']};
    final liga = widget.partidos.where((p) => p['fase'] == 'liga').toList();
    final playoffs = widget.partidos.where((p) => p['fase'] == 'playoff').toList();
    final promo = widget.partidos.where((p) => p['fase'] == 'promocion').toList()
      ..sort((a, b) => ((a['ronda'] as num) * 100 + (a['llave'] as num) * 2 + (a['vuelta'] == true ? 1 : 0))
          .compareTo((b['ronda'] as num) * 100 + (b['llave'] as num) * 2 + (b['vuelta'] == true ? 1 : 0)));
    final conPromocion = widget.torneo['formato'] == 'liga' && widget.divisiones.any((d) => ((d['promocion'] as num?) ?? 0) > 0);
    final hayResultadosLiga = liga.any((p) => p['goles_local'] != null);
    final ligaAcabada = liga.isNotEmpty && liga.every((p) => p['goles_local'] != null);
    final playoffEmpezado = playoffs.any((p) => p['goles_local'] != null);
    final divs = widget.divisiones;
    final div = divs.isEmpty ? null : divs.firstWhere((d) => d['id'] == _div, orElse: () => divs.first);
    final ps = liga.where((p) => div == null || divs.length < 2 || p['division_id'] == div['id']).toList();
    final jornadas = <int, List<Map<String, dynamic>>>{};
    for (final p in ps) {
      jornadas.putIfAbsent((p['jornada'] as num).toInt(), () => []).add(p);
    }
    final rondas = <int, List<Map<String, dynamic>>>{};
    for (final p in playoffs) {
      rondas.putIfAbsent((p['ronda'] as num).toInt(), () => []).add(p);
    }
    final ordenRondas = rondas.keys.toList()..sort((a, b) => (b == 0 ? 3 : b).compareTo(a == 0 ? 3 : a));

    // Mi próximo partido (si juego en una liga inscrita): Voy / No voy
    final ahora = DateTime.now();
    final proximo = widget.partidos
        .where((p) =>
            p['goles_local'] == null &&
            (juego.contains(p['local']) || juego.contains(p['visitante'])) &&
            (p['fecha_hora'] == null || DateTime.parse(p['fecha_hora'] as String).isAfter(ahora.subtract(const Duration(hours: 3)))))
        .toList()
      ..sort((a, b) => (a['fecha_hora'] as String? ?? '9').compareTo(b['fecha_hora'] as String? ?? '9'));

    return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
      if (proximo.isNotEmpty) _MiPartido(
        partido: proximo.first,
        nombre: nombre,
        juego: juego,
        equipos: widget.equipos,
        asistencia: widget.asistencia,
        onCambio: _refrescar,
      ),
      if (organizo && !eliminatoria && !hayResultadosLiga && !playoffEmpezado)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: Tx(liga.isEmpty ? 'Crear el calendario' : 'Rehacer el calendario'),
            subtitle: const Tx('Todos contra todos, con días, horas y campos. Luego puedes mover cualquier partido.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final n = await showModalBottomSheet<int>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _GenerarCalendario(torneoId: widget.torneoId),
              );
              if (n != null) _refrescar();
            },
          ),
        ),
      if (organizo && !playoffEmpezado && (eliminatoria || ligaAcabada))
        Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          color: playoffs.isEmpty ? cs.primaryContainer : null,
          child: ListTile(
            leading: const Icon(Icons.account_tree_outlined),
            title: Tx(eliminatoria
                ? (playoffs.isEmpty ? 'Crear el cuadro' : 'Rehacer el cuadro')
                : (playoffs.isEmpty ? 'Crear los playoffs' : 'Rehacer los playoffs')),
            subtitle: Tx(eliminatoria
                ? 'Sorteo de cruces, ida y vuelta y 3.er puesto'
                : 'Pasan los mejores de cada división o grupo: 1.º contra último y cruzados entre grupos'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final n = await showModalBottomSheet<int>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _GenerarPlayoffs(
                    torneoId: widget.torneoId, eliminatoria: eliminatoria, divisiones: divs.length, torneo: widget.torneo),
              );
              if (n != null) _refrescar();
            },
          ),
        ),
      if (organizo && conPromocion && ligaAcabada && !promo.any((p) => p['goles_local'] != null))
        Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          color: promo.isEmpty ? cs.primaryContainer : null,
          child: ListTile(
            leading: const Icon(Icons.swap_vert),
            title: Tx(promo.isEmpty ? 'Crear la promoción' : 'Rehacer la promoción'),
            subtitle: const Tx('Los que se salvan por poco arriba contra los que casi suben abajo'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final ida = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Tx('Promoción'),
                  content: const Tx('¿A partido único o a ida y vuelta? Se juega una semana después del último partido; luego puedes moverlo.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Partido único')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Ida y vuelta')),
                  ],
                ),
              );
              if (ida == null || !context.mounted) return;
              final ult = liga
                  .map((p) => p['fecha_hora'] == null ? null : DateTime.parse(p['fecha_hora'] as String))
                  .whereType<DateTime>()
                  .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
              if (await ejecutar(context,
                  () => TorneosRepo.promocion(widget.torneoId, idaVuelta: ida, fecha: (ult ?? DateTime.now()).add(const Duration(days: 7))))) {
                _refrescar();
              }
            },
          ),
        ),
      if (promo.isNotEmpty) ...[
        Seccion(tr('Promoción')),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (k, p) in promo.indexed) ...[
              if (k > 0) const Divider(height: 1),
              _fila(p, nombre, mios),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Text(tr('Quien gana juega en la división de arriba la temporada que viene.'),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
      ],
      if (playoffs.isNotEmpty) ...[
        for (final r in ordenRondas) ...[
          Seccion(nombreRonda(r)),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            clipBehavior: Clip.antiAlias,
            color: r == 2 ? colores.exitoClaro : null,
            child: Column(children: [
              for (final (k, p) in (rondas[r]!..sort((a, b) => ((a['llave'] as num) * 2 + (a['vuelta'] == true ? 1 : 0))
                      .compareTo((b['llave'] as num) * 2 + (b['vuelta'] == true ? 1 : 0))))
                  .indexed) ...[
                if (k > 0) const Divider(height: 1),
                _fila(p, nombre, mios),
              ],
            ]),
          ),
        ],
        if (!eliminatoria && liga.isNotEmpty) Seccion(tr('Liga')),
      ],
      if (div != null && liga.isNotEmpty)
        _SelectorDivision(divisiones: divs, elegida: div['id'] as String, onElegir: (v) => setState(() => _div = v)),
      if (widget.partidos.isEmpty)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
              tr(organizo
                  ? (eliminatoria ? 'Acepta los equipos y crea el cuadro.' : 'Acepta los equipos y crea el calendario.')
                  : 'El organizador aún no ha creado el calendario.'),
              textAlign: TextAlign.center,
              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ),
      for (final j in jornadas.keys.toList()..sort()) ...[
        Seccion(trf('Jornada {n}', {'n': j})),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (k, p) in jornadas[j]!.indexed) ...[
              if (k > 0) const Divider(height: 1),
              _fila(p, nombre, mios),
            ],
          ]),
        ),
      ],
    ]);
  }

  Future<void> _abrir(Map<String, dynamic> p, Map<Object?, String> nombre) async {
    final cambio = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PartidoSheet(
        partido: p,
        torneo: widget.torneo,
        local: nombre[p['local']] ?? '—',
        visitante: nombre[p['visitante']] ?? '—',
      ),
    );
    if (cambio == true) _refrescar();
  }
}

/// Tu próximo partido del torneo: Voy / No voy y cuántos van de tu equipo.
class _MiPartido extends ConsumerWidget {
  const _MiPartido(
      {required this.partido,
      required this.nombre,
      required this.juego,
      required this.equipos,
      required this.asistencia,
      required this.onCambio});
  final Map<String, dynamic> partido;
  final Map<Object?, String> nombre;
  final Set<Object?> juego;
  final List<Map<String, dynamic>> equipos, asistencia;
  final VoidCallback onCambio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sancion = _l(ref.watch(golesPartidoTorneoProvider(partido['id'] as String)).valueOrNull?['sancionados'])
        .where((x) => x['yo'] == true)
        .firstOrNull;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final miEq = juego.contains(partido['local']) ? partido['local'] : partido['visitante'];
    final rival = miEq == partido['local'] ? partido['visitante'] : partido['local'];
    final a = asistencia.where((x) => x['partido'] == partido['id'] && x['equipo'] == miEq).firstOrNull;
    final mi = a?['mi'] as bool?;
    final van = (a?['van'] as num?)?.toInt() ?? 0;
    final plantilla = (equipos.where((e) => e['id'] == miEq).firstOrNull?['jugadores'] as num?)?.toInt() ?? 0;
    Future<void> responder(bool va) async {
      if (await ejecutar(context, () => TorneosRepo.responder(partido['id'] as String, va))) onCambio();
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: cs.primary,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            [
              partido['fase'] == 'playoff'
                  ? tr(nombreRonda((partido['ronda'] as num).toInt())).toUpperCase()
                  : partido['fase'] == 'promocion'
                      ? tr('Promoción').toUpperCase()
                      : trf('Jornada {n}', {'n': partido['jornada']}).toUpperCase(),
              if (partido['fecha_hora'] != null) fechaHora(DateTime.parse(partido['fecha_hora'] as String)).toUpperCase(),
              if (partido['campo'] != null) (partido['campo'] as String).toUpperCase(),
            ].join(' · '),
            style: t.labelSmall?.copyWith(color: cs.onPrimary.withValues(alpha: 0.8), letterSpacing: 0.6),
          ),
          const SizedBox(height: 6),
          Text(trf('{a} contra {b}', {'a': nombre[miEq] ?? '', 'b': nombre[rival] ?? ''}),
              style: t.titleLarge?.copyWith(color: cs.onPrimary, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          if (sancion != null)
            AvisoSancionado(motivo: sancion['motivo'] as String?, pendientes: sancion['pendientes'])
          else
            BotonesVoyTorneo(mi: mi, onResponder: responder, sobreOscuro: true),
          const SizedBox(height: 8),
          Text(
            plantilla > 0 ? trf('{n} de {p} de la plantilla confirmados', {'n': van, 'p': plantilla}) : trf('{n} confirmados', {'n': van}),
            style: t.bodySmall?.copyWith(color: cs.onPrimary.withValues(alpha: 0.85)),
          ),
        ]),
      ),
    );
  }
}

/// Un partido: goleadores, y (organizador) resultado y fecha; (delegado) los goles de su equipo.
class _PartidoSheet extends ConsumerWidget {
  const _PartidoSheet({required this.partido, required this.torneo, required this.local, required this.visitante});
  final Map<String, dynamic> partido, torneo;
  final String local, visitante;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final id = partido['id'] as String;
    final organizo = torneo['organizo'] == true;
    final goles = ref.watch(golesPartidoTorneoProvider(id));
    final pal = PalabrasTorneo(torneo['deporte'] as String? ?? 'futbol');
    final g = goles.valueOrNull;
    final juez = g?['juez'] == true;
    final revisado = g?['revisado'] == true;
    final juegan = [for (final n in (g?['juegan'] as List? ?? const [0, 0])) (n as num).toInt()];

    /// 0114: antes del acta o del modo árbitro, revisar quién juega (solo la primera vez).
    Future<bool> revisar({bool siempre = false}) async {
      if (revisado && !siempre) return true;
      final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => QuienJuegaScreen(partidoId: id)));
      ref.invalidate(golesPartidoTorneoProvider(id));
      return ok == true;
    }

    Future<void> abrir(Widget pantalla) async {
      if (!await revisar() || !context.mounted) return;
      final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => pantalla));
      ref.invalidate(golesPartidoTorneoProvider(id));
      ref.invalidate(jugadoresTorneoProvider(torneo['id'] as String));
      if (ok == true && context.mounted) Navigator.pop(context, true);
    }

    final empezable = partido['fecha_hora'] == null ||
        DateTime.parse(partido['fecha_hora'] as String).isBefore(DateTime.now().add(const Duration(hours: 12)));
    final jugado = partido['goles_local'] != null;
    // El acta se guarda desde 15 minutos antes de la hora (lo comprueba el servidor)
    final yaEmpieza = partido['fecha_hora'] == null ||
        DateTime.parse(partido['fecha_hora'] as String).isBefore(DateTime.now().add(const Duration(minutes: 15)));

    Widget lista(String equipo) {
      final filas = [for (final f in _l(goles.valueOrNull?['filas'])) if (f['equipo_id'] == equipo) f];
      if (filas.isEmpty) return Text('—', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final f in filas)
          Text(
            [
              if (f['mvp'] == true) '⭐',
              f['nombre'] as String,
              if ((f['goles'] as num) > 0)
                pal.deporte == 'futbol' && (f['goles'] as num) <= 5 ? '⚽' * (f['goles'] as num).toInt() : '(${f['goles']})',
              if ((f['asistencias'] as num) > 0) trf('{n} asist.', {'n': f['asistencias']}),
              if (((f['amarillas'] as num?) ?? 0) > 0) '🟨' * ((f['amarillas'] as num?) ?? 0).toInt(),
              if (f['roja'] == true) '🟥',
              if (f['portero'] == true) '🧤',
            ].join(' '),
            style: t.bodySmall,
          ),
      ]);
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(local, textAlign: TextAlign.right, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(marcador(partido), textAlign: TextAlign.center, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          ),
          Expanded(child: Text(visitante, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Align(alignment: Alignment.topRight, child: lista(partido['local'] as String))),
          const SizedBox(width: 24),
          Expanded(child: lista(partido['visitante'] as String)),
        ]),
        const SizedBox(height: 12),
        if (partido['goles_local'] == null) for (final s in _l(goles.valueOrNull?['sancionados']))
          Card(
            color: AppColores.of(context).avisoClaro,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              dense: true,
              leading: Icon(Icons.block, color: AppColores.of(context).aviso),
              title: Text(trf('{n} no puede jugar', {'n': s['nombre']})),
              subtitle: Text([
                s['equipo_id'] == partido['local'] ? local : visitante,
                tr(motivoSancion(s['motivo'] as String?)),
                trf('sanción: {n}', {'n': nPartidos(s['pendientes'])}),
              ].join(' · ')),
            ),
          ),
        if (partido['arbitro_nombre'] != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.sports, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(trf('Árbitro: {n}', {'n': partido['arbitro_nombre']}), style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ),
        // 0114: una sola acta, y solo para quien arbitra u organiza. Antes, revisar quién juega.
        if (juez) ...[
          OutlinedButton.icon(
            icon: Icon(revisado ? Icons.how_to_reg : Icons.how_to_reg_outlined),
            label: Text(revisado ? trf('Quién juega: {a} y {b}', {'a': juegan[0], 'b': juegan[1]}) : tr('Revisar quién juega')),
            onPressed: () => revisar(siempre: true),
          ),
          if (yaEmpieza || jugado) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.assignment_outlined),
              label: Tx(jugado ? 'Corregir el acta' : 'Rellenar el acta'),
              onPressed: () => abrir(ActaTorneoScreen(partidoId: id, jugado: jugado)),
            ),
          ],
          if (empezable && !jugado) ...[
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.sports),
              label: const Tx('Modo árbitro en directo'),
              onPressed: () => abrir(ArbitroScreen(partidoId: id)),
            ),
          ],
        ],
        if (organizo) ...[
          const SizedBox(height: 4),
          TextButton.icon(
            icon: const Icon(Icons.edit_calendar_outlined),
            label: const Tx('Cambiar fecha, campo o árbitro'),
            onPressed: () async {
              final ok = await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _EditarPartido(
                  partido: partido,
                  personas: [
                    for (final x in _l(torneo['_personas']))
                      if (x['rol'] != 'espectador') x,
                  ],
                ),
              );
              if (ok == true && context.mounted) Navigator.pop(context, true);
            },
          ),
        ],
      ]),
    );
  }
}

class _GenerarPlayoffs extends StatefulWidget {
  const _GenerarPlayoffs({required this.torneoId, required this.eliminatoria, required this.divisiones, required this.torneo});
  final String torneoId;
  final bool eliminatoria;
  final int divisiones;
  final Map<String, dynamic> torneo;

  @override
  State<_GenerarPlayoffs> createState() => _GenerarPlayoffsState();
}

class _GenerarPlayoffsState extends State<_GenerarPlayoffs> {
  late int _por = widget.divisiones > 1 ? 2 : 4;
  int _mejores = 0;
  late bool _idaVuelta = widget.torneo['playoff_ida_vuelta'] == true;
  late bool _tercer = widget.torneo['playoff_tercer'] == true;
  DateTime _fecha = DateTime.now().add(const Duration(days: 7));
  TimeOfDay _hora = const TimeOfDay(hour: 10, minute: 0);
  final _campo = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final total = _por * widget.divisiones + _mejores;
    final valido = widget.eliminatoria || (total >= 2 && total <= 64);
    var hueco = 2;
    while (hueco < total) {
      hueco *= 2;
    }
    final exentos = hueco - total;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr(widget.eliminatoria ? 'Cuadro' : 'Playoffs'), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (!widget.eliminatoria) ...[
          Row(children: [
            Expanded(child: Text(tr(widget.divisiones > 1 ? 'Pasan de cada grupo o división' : 'Entran'))),
            IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: _por > 1 ? () => setState(() => _por--) : null),
            Text('$_por', style: t.titleMedium),
            IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: _por < 16 ? () => setState(() => _por++) : null),
          ]),
          if (widget.divisiones > 1)
            Row(children: [
              Expanded(child: Text(trf('Y los mejores {p}.º de todos los grupos', {'p': _por + 1}))),
              IconButton(
                  icon: const Icon(Icons.remove_circle_outline), onPressed: _mejores > 0 ? () => setState(() => _mejores--) : null),
              Text('$_mejores', style: t.titleMedium),
              IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: _mejores < widget.divisiones - 1 ? () => setState(() => _mejores++) : null),
            ]),
          Text(
            valido
                ? [
                    trf('{n} equipos en el cuadro', {'n': total}),
                    if (exentos > 0) trf('los {n} mejores pasan directos la primera ronda', {'n': exentos}),
                  ].join(' · ')
                : trf('Salen {n}: tienen que ser entre 2 y 64', {'n': total}),
            style: t.bodySmall?.copyWith(color: valido ? null : AppColores.of(context).aviso),
          ),
        ] else
          Text(tr('Se sortean los cruces entre los equipos aceptados. Si no son 4, 8, 16… algunos pasan directos la primera ronda.'),
              style: t.bodySmall),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Tx('Ida y vuelta'),
          subtitle: const Tx('La final siempre es a partido único'),
          value: _idaVuelta,
          onChanged: (v) => setState(() => _idaVuelta = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Tx('Partido por el 3.er puesto'),
          value: _tercer,
          onChanged: (v) => setState(() => _tercer = v),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: const Tx('Primera ronda'),
          subtitle: Text('${fechaCorta(_fecha)} · ${_hora.format(context)}'),
          onTap: () async {
            final hoy = DateTime.now();
            final d = await showDatePicker(context: context, firstDate: hoy, lastDate: hoy.add(const Duration(days: 365)), initialDate: _fecha);
            if (d == null || !context.mounted) return;
            final h = await showTimePicker(context: context, initialTime: _hora);
            setState(() {
              _fecha = d;
              if (h != null) _hora = h;
            });
          },
        ),
        TextField(controller: _campo, decoration: InputDecoration(labelText: tr('Campo'))),
        const SizedBox(height: 6),
        Text(tr('Cada ronda se crea sola cuando acaba la anterior, una semana después. Puedes mover cualquier partido.'),
            style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 16),
        BotonPrincipal(
          texto: widget.eliminatoria ? 'Crear el cuadro' : 'Crear los playoffs',
          onPressed: !valido
              ? null
              : () async {
                  int n = 0;
                  final f = DateTime(_fecha.year, _fecha.month, _fecha.day, _hora.hour, _hora.minute);
                  final ok = await ejecutar(context, () async {
                    n = await TorneosRepo.playoffs(widget.torneoId,
                        porDivision: _por,
                        idaVuelta: _idaVuelta,
                        tercer: _tercer,
                        fecha: f,
                        mejores: _mejores,
                        campo: _campo.text.trim().isEmpty ? null : _campo.text.trim());
                  });
                  if (ok && context.mounted) {
                    mostrarOk(context, trf('{n} equipos en el cuadro', {'n': n}));
                    Navigator.pop(context, n);
                  }
                },
        ),
      ]),
    );
  }
}

/// El cuadro: cada ronda con sus llaves (ida, vuelta, global y quién pasa).
class _Cuadro extends StatelessWidget {
  const _Cuadro({required this.torneo, required this.equipos, required this.partidos});
  final Map<String, dynamic> torneo;
  final List<Map<String, dynamic>> equipos, partidos;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);
    final nombre = {for (final e in equipos) e['id']: e['nombre'] as String};
    final mios = {for (final e in equipos) if (e['mio'] == true) e['id']};
    if (partidos.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Text(tr('El cuadro se crea cuando acaba la liga (o, en una eliminatoria, cuando están los equipos).'),
            textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
      );
    }
    final rondas = <int, Map<int, List<Map<String, dynamic>>>>{};
    for (final p in partidos) {
      rondas.putIfAbsent((p['ronda'] as num).toInt(), () => {}).putIfAbsent((p['llave'] as num).toInt(), () => []).add(p);
    }
    // 0110: los que pasan directos una ronda
    final exentos = <int, Map<int, Object?>>{};
    for (final x in _l(torneo['_exentos'])) {
      exentos.putIfAbsent((x['ronda'] as num).toInt(), () => {})[(x['llave'] as num).toInt()] = x['equipo'];
      rondas.putIfAbsent((x['ronda'] as num).toInt(), () => {});
    }
    final orden = rondas.keys.toList()..sort((a, b) => (b == 0 ? 3 : b).compareTo(a == 0 ? 3 : a));

    // Campeón: ganador de la final
    String? campeon;
    final fin = rondas[2]?[1];
    if (fin != null) {
      final g = _ganador(fin);
      if (g != null) campeon = nombre[g];
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (campeon != null)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          color: colores.exitoClaro,
          child: ListTile(
            leading: Icon(Icons.emoji_events, color: AppTheme.oro, size: 36),
            title: Text(campeon, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            subtitle: const Tx('Campeón'),
          ),
        ),
      for (final r in orden) ...[
        Seccion(nombreRonda(r)),
        for (final k in {...rondas[r]!.keys, ...?exentos[r]?.keys}.toList()..sort())
          if (!rondas[r]!.containsKey(k))
            Card(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ListTile(
                leading: Icon(Icons.fast_forward_outlined, color: colores.exito),
                title: Text(nombre[exentos[r]![k]] ?? '—',
                    style: t.bodyLarge?.copyWith(fontWeight: mios.contains(exentos[r]![k]) ? FontWeight.w800 : FontWeight.w600)),
                subtitle: const Tx('Pasa directo (exento)'),
              ),
            )
          else
          Builder(builder: (context) {
            final ps = rondas[r]![k]!..sort((a, b) => (a['vuelta'] == true ? 1 : 0).compareTo(b['vuelta'] == true ? 1 : 0));
            final ida = ps.first;
            final a = ida['local'], b = ida['visitante'];
            final g = _ganador(ps);
            int? global(Object? eq) {
              if (ps.any((p) => p['goles_local'] == null)) return null;
              var n = 0;
              for (final p in ps) {
                n += ((p['local'] == eq ? p['goles_local'] : p['goles_visitante']) as num).toInt();
              }
              return n;
            }

            Widget equipo(Object? eq) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    if (g == eq) Icon(Icons.check_circle, size: 18, color: colores.exito) else const SizedBox(width: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(nombre[eq] ?? '—',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyLarge?.copyWith(
                              fontWeight: g == eq || mios.contains(eq) ? FontWeight.w800 : FontWeight.w500,
                              color: g != null && g != eq ? cs.onSurfaceVariant : null)),
                    ),
                    for (final p in ps)
                      SizedBox(
                        width: 34,
                        child: Text(
                          p['goles_local'] == null ? '–' : '${p['local'] == eq ? p['goles_local'] : p['goles_visitante']}',
                          textAlign: TextAlign.center,
                          style: t.bodyMedium,
                        ),
                      ),
                    if (ps.length > 1)
                      SizedBox(
                        width: 34,
                        child: Text(global(eq)?.toString() ?? '',
                            textAlign: TextAlign.center, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                  ]),
                );
            final pen = ps.lastWhere((p) => true);
            return Card(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                child: Column(children: [
                  equipo(a),
                  const Divider(height: 1),
                  equipo(b),
                  if (pen['penaltis_local'] != null && g != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                          trf('Pasa {e} en los penaltis ({a}-{b})',
                              {'e': nombre[g] ?? '', 'a': pen['penaltis_local'], 'b': pen['penaltis_visitante']}),
                          style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    ),
                ]),
              ),
            );
          }),
      ],
    ]);
  }

  /// Quién gana una llave (null si falta algo).
  static Object? _ganador(List<Map<String, dynamic>> ps) {
    if (ps.isEmpty || ps.any((p) => p['goles_local'] == null)) return null;
    final ida = ps.firstWhere((p) => p['vuelta'] != true, orElse: () => ps.first);
    final a = ida['local'], b = ida['visitante'];
    var ga = 0, gb = 0;
    for (final p in ps) {
      final gl = (p['goles_local'] as num).toInt(), gv = (p['goles_visitante'] as num).toInt();
      if (p['local'] == a) {
        ga += gl;
        gb += gv;
      } else {
        ga += gv;
        gb += gl;
      }
    }
    if (ga != gb) return ga > gb ? a : b;
    final ult = ps.firstWhere((p) => p['vuelta'] == true, orElse: () => ida);
    final pl = (ult['penaltis_local'] as num?)?.toInt(), pv = (ult['penaltis_visitante'] as num?)?.toInt();
    if (pl == null || pv == null || pl == pv) return null;
    return pl > pv ? ult['local'] : ult['visitante'];
  }
}

/// Goleadores y asistentes del torneo.
class _Jugadores extends ConsumerStatefulWidget {
  const _Jugadores({required this.torneoId, required this.deporte});
  final String torneoId, deporte;

  @override
  ConsumerState<_Jugadores> createState() => _JugadoresState();
}

class _JugadoresState extends ConsumerState<_Jugadores> {
  String _vista = 'goles';
  bool _todos = false;

  @override
  Widget build(BuildContext context) {
    final datos = ref.watch(jugadoresTorneoProvider(widget.torneoId));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return datos.when(
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(jugadoresTorneoProvider(widget.torneoId))),
      data: (js) {
        if (js.isEmpty) {
          return ListView(children: [
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                  tr('Aún no hay actas. Las apuntan el árbitro, la organización o el delegado de cada equipo desde cada partido del calendario.'),
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ),
          ]);
        }
        final pal = PalabrasTorneo(widget.deporte);
        num n(Map<String, dynamic> j, String k) => (j[k] as num?) ?? 0;
        double media(Map<String, dynamic> j) => n(j, 'porteria_gc') / n(j, 'porteria_pj');
        final vistas = <String, (String, List<Map<String, dynamic>>, String Function(Map<String, dynamic>))>{
          'goles': (pal.tantos, [...js.where((j) => n(j, 'goles') > 0)], (j) => '${j['goles']}'),
          'asistencias': (
            'Asist.',
            [...js.where((j) => n(j, 'asistencias') > 0)]..sort((a, b) => n(b, 'asistencias').compareTo(n(a, 'asistencias'))),
            (j) => '${j['asistencias']}'
          ),
          'mvp': ('MVP', [...js.where((j) => n(j, 'mvp') > 0)]..sort((a, b) => n(b, 'mvp').compareTo(n(a, 'mvp'))), (j) => '${j['mvp']}'),
          if (pal.portero) 'porteria': (
            'Portería',
            [...js.where((j) => n(j, 'porteria_pj') > 0)]
              ..sort((a, b) {
                final c = media(a).compareTo(media(b));
                return c != 0 ? c : n(b, 'porteria_pj').compareTo(n(a, 'porteria_pj'));
              }),
            (j) => trf('{n} / partido', {'n': media(j).toStringAsFixed(1).replaceAll('.', ',')})
          ),
          'tarjetas': (
            pal.tarjetas ? 'Tarjetas' : 'Expulsiones',
            [...js.where((j) => n(j, 'amarillas') + n(j, 'rojas') > 0)]
              ..sort((a, b) => (n(b, 'rojas') * 3 + n(b, 'amarillas')).compareTo(n(a, 'rojas') * 3 + n(a, 'amarillas'))),
            (j) => pal.tarjetas ? '🟨 ${j['amarillas']}${n(j, 'rojas') > 0 ? '  🟥 ${j['rojas']}' : ''}' : '${j['rojas']}'
          ),
          'sancion': (
            'Sancionados',
            [...js.where((j) => n(j, 'sancion') > 0)],
            (j) => nPartidos(j['sancion'])
          ),
        };
        final (_, lista, valor) = vistas[_vista]!;
        return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(children: [
              for (final e in vistas.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(tr(e.value.$1)),
                    selected: _vista == e.key,
                    onSelected: (_) => setState(() {
                      _vista = e.key;
                      _todos = false;
                    }),
                  ),
                ),
            ]),
          ),
          if (_vista == 'porteria')
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(tr('Goles en contra por partido de quien estuvo de portero en el acta.'),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          if (_vista == 'sancion')
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(tr('Partidos que les quedan por cumplir. Se cuentan solos con las tarjetas de las actas.'),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          if (lista.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(tr(_vista == 'sancion' ? 'Nadie tiene sanciones pendientes' : 'Aún no hay datos'),
                  textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            )
          else
            Card(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(children: [
                for (final (i, j) in lista.take(_todos ? lista.length : 10).indexed)
                  ListTile(
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: i == 0 && _vista != 'sancion' && _vista != 'tarjetas' ? AppTheme.oro : cs.surfaceContainerHighest,
                      child: Text('${i + 1}',
                          style: t.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: i == 0 && _vista != 'sancion' && _vista != 'tarjetas' ? AppTheme.sobreOro : null)),
                    ),
                    title: Text(j['nombre'] as String, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                    subtitle: Text([
                      j['equipo'] as String,
                      if (_vista == 'sancion') tr(motivoSancion(j['sancion_motivo'] as String?))
                      else if (_vista == 'porteria') nPartidos(j['porteria_pj'])
                      else nPartidos(j['partidos']),
                    ].join(' · ')),
                    trailing: Text(valor(j), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                if (lista.length > 10) TextButton(onPressed: () => setState(() => _todos = !_todos), child: Tx(_todos ? 'Ver menos' : 'Ver todos')),
              ]),
            ),
        ]);
      },
    );
  }
}

class _GenerarCalendario extends StatefulWidget {
  const _GenerarCalendario({required this.torneoId});
  final String torneoId;

  @override
  State<_GenerarCalendario> createState() => _GenerarCalendarioState();
}

class _GenerarCalendarioState extends State<_GenerarCalendario> {
  DateTime _inicio = DateTime.now().add(const Duration(days: 7));
  final _campos = TextEditingController(text: 'Campo 1');
  final _horas = TextEditingController(text: '10:00, 11:00, 12:00');
  int _dias = 7;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Calendario automático'), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: const Tx('Primera jornada'),
          subtitle: Text(fechaCorta(_inicio)),
          onTap: () async {
            final hoy = DateTime.now();
            final d = await showDatePicker(context: context, firstDate: hoy, lastDate: hoy.add(const Duration(days: 365)), initialDate: _inicio);
            if (d != null) setState(() => _inicio = d);
          },
        ),
        Row(children: [
          Expanded(child: Text(tr('Días entre jornadas'))),
          IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: _dias > 1 ? () => setState(() => _dias--) : null),
          Text('$_dias', style: t.titleMedium),
          IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: _dias < 30 ? () => setState(() => _dias++) : null),
        ]),
        TextField(controller: _campos, decoration: InputDecoration(labelText: tr('Campos (separados por comas)'))),
        const SizedBox(height: 8),
        TextField(controller: _horas, decoration: InputDecoration(labelText: tr('Horas (separadas por comas)'))),
        const SizedBox(height: 6),
        Text(tr('Los partidos que no quepan en esas horas quedan sin fecha para que los coloques tú.'),
            style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 16),
        BotonPrincipal(
          texto: 'Crear calendario',
          onPressed: () async {
            List<String> lista(String s) => [for (final x in s.split(',')) if (x.trim().isNotEmpty) x.trim()];
            final horas = lista(_horas.text).where((h) => RegExp(r'^\d{1,2}:\d{2}$').hasMatch(h)).toList();
            int n = 0;
            final ok = await ejecutar(context, () async {
              n = await TorneosRepo.generarCalendario(widget.torneoId,
                  inicio: _inicio, campos: lista(_campos.text), horas: horas, dias: _dias);
            });
            if (!context.mounted || !ok) return;
            if (n == 0) {
              mostrarError(context, tr('Hacen falta al menos 2 equipos aceptados en una división'));
              return;
            }
            mostrarOk(context, trf('{n} partidos creados', {'n': n}));
            Navigator.pop(context, n);
          },
        ),
      ]),
    );
  }
}

class _EditarPartido extends StatefulWidget {
  const _EditarPartido({required this.partido, this.personas = const []});
  final Map<String, dynamic> partido;
  final List<Map<String, dynamic>> personas;

  @override
  State<_EditarPartido> createState() => _EditarPartidoState();
}

class _EditarPartidoState extends State<_EditarPartido> {
  late DateTime? _fecha = widget.partido['fecha_hora'] == null ? null : DateTime.parse(widget.partido['fecha_hora'] as String).toLocal();
  late final _campo = TextEditingController(text: widget.partido['campo'] as String? ?? '');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final id = widget.partido['id'] as String;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Árbitro'), style: t.titleMedium),
        const SizedBox(height: 6),
        DropdownButtonFormField<String?>(
          initialValue: widget.partido['arbitro'] as String?,
          isExpanded: true,
          decoration: InputDecoration(
              helperText: tr(widget.personas.isEmpty
                  ? 'Pasa el código de árbitros desde «Personas del torneo»'
                  : 'Si hay árbitro, solo él y la organización apuntan el resultado')),
          items: [
            DropdownMenuItem(value: null, child: Text(tr('Sin árbitro asignado'))),
            for (final x in widget.personas)
              DropdownMenuItem(
                  value: x['perfil'] as String, child: Text('${x['nombre']} · ${tr(nombreRolTorneo(x['rol'] as String?))}')),
          ],
          onChanged: (v) async {
            if (await ejecutar(context, () => TorneosRepo.asignarArbitro(id, v)) && context.mounted) Navigator.pop(context, true);
          },
        ),
        const Divider(height: 28),
        Text(tr('Fecha y campo'), style: t.titleMedium),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.schedule),
          title: Text(_fecha == null ? tr('Sin fecha') : fechaHora(_fecha!)),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final base = _fecha ?? DateTime.now();
            final d = await showDatePicker(
                context: context,
                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
                initialDate: base);
            if (d == null || !context.mounted) return;
            final h = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
            if (h == null) return;
            setState(() => _fecha = DateTime(d.year, d.month, d.day, h.hour, h.minute));
          },
        ),
        TextField(controller: _campo, decoration: InputDecoration(labelText: tr('Campo'))),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () async {
            if (await ejecutar(context, () => TorneosRepo.mover(id, _fecha, _campo.text)) && context.mounted) {
              Navigator.pop(context, true);
            }
          },
          child: const Tx('Guardar fecha y campo'),
        ),
      ]),
    );
  }
}

// ─────────────────────────── Equipos ───────────────────────────

class _Equipos extends ConsumerWidget {
  const _Equipos({required this.torneoId, required this.torneo, required this.divisiones, required this.equipos});
  final String torneoId;
  final Map<String, dynamic> torneo;
  final List<Map<String, dynamic>> divisiones, equipos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final organizo = torneo['organizo'] == true;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);
    final codigo = torneo['codigo'] as String? ?? '';
    final cuota = ((torneo['cuota_equipo'] as num?) ?? 0).toDouble();
    final inscritos = equipos.where((e) => e['estado'] == 'inscrito').length;
    final cobrado = equipos.where((e) => e['estado'] == 'inscrito').fold(0.0, (s, e) => s + ((e['pagado_importe'] as num?) ?? 0));

    Future<void> accion(String equipo, String a, {String? division}) async {
      if (await ejecutar(context, () => TorneosRepo.accionEquipo(equipo, a, divisionId: division))) {
        ref.invalidate(torneoProvider(torneoId));
        for (final d in divisiones) {
          ref.invalidate(clasificacionTorneoProvider(d['id'] as String));
        }
      }
    }

    Widget chip(String texto, Color fondo, Color letra) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(10)),
          child: Text(tr(texto), style: t.labelSmall?.copyWith(color: letra, fontWeight: FontWeight.w700)),
        );

    return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
      Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(plural(inscritos, '{n} equipo inscrito', '{n} equipos inscritos'), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
              if (cuota > 0) Text(trf('{e} por equipo', {'e': euros(cuota)}), style: t.bodyMedium),
            ]),
            const SizedBox(height: 4),
            Text(
              [
                trf('de {a} a {b} jugadores', {'a': torneo['jugadores_min'], 'b': torneo['jugadores_max']}),
                if (torneo['inscripcion_hasta'] != null)
                  trf('inscripción hasta el {f}', {'f': fechaCorta(DateTime.parse(torneo['inscripcion_hasta'] as String))}),
                if (torneo['organizador_nombre'] != null) trf('organiza {n}', {'n': torneo['organizador_nombre']}),
              ].join(' · '),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (organizo && cuota > 0) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.savings_outlined),
                label: Text(trf('Cuentas: cobrado {a} de {b}', {'a': euros(cobrado), 'b': euros(cuota * inscritos)})),
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CuentasTorneoScreen(torneoId: torneoId))),
              ),
            ],
            if (torneo['estado'] == 'inscripcion') ...[
              const SizedBox(height: 12),
              Row(children: [
                Text(tr('Código'), style: t.bodyMedium),
                const SizedBox(width: 8),
                SelectableText(codigo, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 2)),
                const Spacer(),
                IconButton(
                  tooltip: tr('Copiar'),
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: codigo));
                    mostrarOk(context, tr('Código copiado'));
                  },
                ),
                IconButton(
                  tooltip: tr('Compartir'),
                  icon: const Icon(Icons.share_outlined),
                  onPressed: () => Share.share(trf(
                      'Inscribe tu equipo en «{t}» con Pachanga Fantasy: Liga › Torneos › Tengo un código › {c}',
                      {'t': torneo['nombre'], 'c': codigo})),
                ),
              ]),
              Text(tr('Cada equipo es una liga de la app, con su plantilla. La inscribe su administrador con el código.'),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              if (organizo) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Tx('Inscribir mi liga'),
                  onPressed: () async {
                    Map<String, dynamic>? info;
                    if (!await ejecutar(context, () async => info = await TorneosRepo.info(codigo)) || !context.mounted) return;
                    final ligas = [for (final l in (info?['mis_ligas'] as List? ?? const [])) Map<String, dynamic>.from(l as Map)];
                    if (ligas.isEmpty) {
                      mostrarError(context, tr('No administras ninguna liga de este deporte que falte por inscribir'));
                      return;
                    }
                    final id = await showDialog<String>(
                      context: context,
                      builder: (c) => SimpleDialog(title: const Tx('Inscribir mi liga'), children: [
                        for (final l in ligas)
                          SimpleDialogOption(
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                            onPressed: () => Navigator.pop(c, l['id'] as String),
                            child: Text(l['nombre'] as String, style: t.bodyLarge),
                          ),
                      ]),
                    );
                    if (id == null || !context.mounted) return;
                    if (await ejecutar(context, () => TorneosRepo.inscribir(codigo, ligaId: id))) ref.invalidate(torneoProvider(torneoId));
                  },
                ),
              ],
            ],
          ]),
        ),
      ),
      for (final d in divisiones) ...[
        if (divisiones.length > 1) Seccion(d['nombre'] as String) else const Seccion('Equipos'),
        for (final e in equipos.where((e) => e['division_id'] == d['id'] || (e['division_id'] == null && d == divisiones.first)))
          Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: cs.primaryContainer,
                child: Icon(Icons.groups, color: cs.onPrimaryContainer),
              ),
              title: Text(e['nombre'] as String, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (e['estado'] == 'inscrito')
                    chip(tr('Inscrito'), colores.exitoClaro, colores.exito)
                  else
                    chip(tr('Pendiente'), colores.avisoClaro, textoNoVoy),
                  // 0116: lo que ha pagado un equipo lo ven la organización y ese equipo
                  if (cuota > 0 && e['pagado'] != null) ChipPagoTorneo(equipo: e, cuota: cuota),
                  if ((e['jugadores'] as num? ?? 0) > 0) Text(plural(e['jugadores'] as num, '{n} jugador', '{n} jugadores'), style: t.bodySmall),
                  if (e['delegado'] != null) Text(trf('delegado: {n}', {'n': e['delegado']}), style: t.bodySmall),
                  if (cuota > 0 && e['liga_id'] != null && e['mio'] == true)
                    // Un botón y no un chip: si no cabe, el texto baja de línea en vez de cortarse
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), minimumSize: const Size(0, 40)),
                      child: Text(tr('Cuentas del equipo')),
                      onPressed: () =>
                          Navigator.of(context).push(MaterialPageRoute(builder: (_) => CuentasEquipoScreen(equipoId: e['id'] as String))),
                    ),
                ]),
              ),
              trailing: !organizo
                  ? null
                  : PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v.startsWith('div:')) {
                          await accion(e['id'] as String, 'division', division: v.substring(4));
                        } else if (v == 'pago') {
                          await apuntarPagoEquipo(context, ref, torneoId, e, cuota);
                        } else if (v == 'quitar') {
                          if (await confirmar(context, trf('Quitar {a}', {'a': e['nombre']}), 'Sale del torneo.', accion: 'Quitar', tipo: TipoConfirmacion.peligro)) {
                            await accion(e['id'] as String, 'quitar');
                          }
                        } else {
                          await accion(e['id'] as String, v);
                        }
                      },
                      itemBuilder: (_) => [
                        if (e['estado'] != 'inscrito') PopupMenuItem(value: 'aceptar', child: Text(tr('Aceptar'))),
                        if (cuota > 0) PopupMenuItem(value: 'pago', child: Text(tr('Apuntar pago'))),
                        for (final o in divisiones)
                          if (o['id'] != e['division_id'] && divisiones.length > 1)
                            PopupMenuItem(value: 'div:${o['id']}', child: Text(trf('Pasar a {d}', {'d': o['nombre']}))),
                        PopupMenuItem(value: 'quitar', child: Text(tr('Quitar del torneo'))),
                      ],
                    ),
            ),
          ),
      ],
      if (equipos.isEmpty)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(tr('Aún no se ha inscrito ningún equipo. Comparte el código.'),
              textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ),
    ]);
  }
}
