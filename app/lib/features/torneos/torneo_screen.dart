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
        final t = _m(d['torneo']);
        final organizo = t['organizo'] == true;
        final divisiones = _l(d['divisiones']);
        final equipos = _l(d['equipos']);
        final partidos = _l(d['partidos']);
        return DefaultTabController(
          length: 3,
          initialIndex: partidos.isEmpty ? 2 : 0,
          child: Scaffold(
            appBar: AppBar(
              title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t['nombre'] as String),
                Text(
                  '${tr(estadoTorneo(t['estado'] as String?))} · ${trf('{n} equipos', {'n': equipos.where((e) => e['estado'] == 'inscrito').length})}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ]),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(iconoDeporte(t['deporte'] as String? ?? 'futbol')),
                ),
                if (organizo)
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'terminar' || v == 'reabrir') {
                        await ejecutar(context, () => TorneosRepo.editar(id, {'estado': v == 'terminar' ? 'terminado' : 'en_curso'}));
                        ref.invalidate(torneoProvider(id));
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
                      if (t['estado'] == 'en_curso') PopupMenuItem(value: 'terminar', child: Text(tr('Dar por terminado'))),
                      if (t['estado'] == 'terminado') PopupMenuItem(value: 'reabrir', child: Text(tr('Reabrir'))),
                      PopupMenuItem(value: 'borrar', child: Text(tr('Borrar el torneo'))),
                    ],
                  ),
              ],
              bottom: TabBar(tabs: [Tab(text: tr('Clasificación')), Tab(text: tr('Calendario')), Tab(text: tr('Equipos'))]),
            ),
            body: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(torneoProvider(id));
                for (final dv in divisiones) {
                  ref.invalidate(clasificacionTorneoProvider(dv['id'] as String));
                }
              },
              child: TabBarView(children: [
                _Clasificacion(torneo: t, divisiones: divisiones, equipos: equipos),
                _Calendario(torneoId: id, torneo: t, divisiones: divisiones, equipos: equipos, partidos: partidos),
                _Equipos(torneoId: id, torneo: t, divisiones: divisiones, equipos: equipos),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Chips para elegir división (si hay más de una).
class _SelectorDivision extends StatelessWidget {
  const _SelectorDivision({required this.divisiones, required this.elegida, required this.onElegir});
  final List<Map<String, dynamic>> divisiones;
  final String? elegida;
  final ValueChanged<String> onElegir;

  @override
  Widget build(BuildContext context) {
    if (divisiones.length < 2) return const SizedBox(height: 8);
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
      ]),
    );
  }
}

// ─────────────────────────── Clasificación ───────────────────────────

class _Clasificacion extends ConsumerStatefulWidget {
  const _Clasificacion({required this.torneo, required this.divisiones, required this.equipos});
  final Map<String, dynamic> torneo;
  final List<Map<String, dynamic>> divisiones, equipos;

  @override
  ConsumerState<_Clasificacion> createState() => _ClasificacionState();
}

class _ClasificacionState extends ConsumerState<_Clasificacion> {
  String? _div;

  @override
  Widget build(BuildContext context) {
    final divs = widget.divisiones;
    if (divs.isEmpty) return const SizedBox();
    final div = divs.firstWhere((d) => d['id'] == _div, orElse: () => divs.first);
    final i = divs.indexOf(div);
    final suben = (div['suben'] as num?)?.toInt() ?? 0; // suben a la de arriba
    final bajan = (div['bajan'] as num?)?.toInt() ?? 0;
    final filas = ref.watch(clasificacionTorneoProvider(div['id'] as String));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);
    return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
      _SelectorDivision(divisiones: divs, elegida: div['id'] as String, onElegir: (v) => setState(() => _div = v)),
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
                          celda(tr('GF:GC'), w: 60),
                          celda(tr('Dif')),
                          celda(tr('Tarj.'), w: 44),
                          SizedBox(width: 120, child: Text('  ${tr('Últimos 5')}', style: t.labelMedium)),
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
                            SizedBox(width: 120, child: Padding(padding: const EdgeInsets.only(left: 8), child: forma(f['ultimos'] as String? ?? ''))),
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
                      _Destacado(Icons.sports_soccer, tr('Mejor ataque'), ataque['nombre'] as String,
                          trf('{n} a favor', {'n': ataque['gf']})),
                    if (defensa != null)
                      _Destacado(Icons.shield_outlined, tr('Mejor defensa'), defensa['nombre'] as String,
                          trf('{n} en contra', {'n': defensa['gc']})),
                    if (enRacha != null && racha(enRacha['ultimos'] as String? ?? '') > 0)
                      _Destacado(Icons.local_fire_department_outlined, tr('Racha'), enRacha['nombre'] as String,
                          trf('{n} victorias seguidas', {'n': racha(enRacha['ultimos'] as String)})),
                    if (limpio != null)
                      _Destacado(Icons.style_outlined, tr('Juego limpio'), limpio['nombre'] as String,
                          trf('{n} tarjetas', {'n': limpio['tarjetas']})),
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
        Text(texto, style: Theme.of(context).textTheme.bodySmall),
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
            Expanded(child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium)),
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
  const _Calendario({required this.torneoId, required this.torneo, required this.divisiones, required this.equipos, required this.partidos});
  final String torneoId;
  final Map<String, dynamic> torneo;
  final List<Map<String, dynamic>> divisiones, equipos, partidos;

  @override
  ConsumerState<_Calendario> createState() => _CalendarioState();
}

class _CalendarioState extends ConsumerState<_Calendario> {
  String? _div;

  void _refrescar() {
    ref.invalidate(torneoProvider(widget.torneoId));
    for (final d in widget.divisiones) {
      ref.invalidate(clasificacionTorneoProvider(d['id'] as String));
    }
  }

  @override
  Widget build(BuildContext context) {
    final organizo = widget.torneo['organizo'] == true;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final nombre = {for (final e in widget.equipos) e['id']: e['nombre'] as String};
    final mios = {for (final e in widget.equipos) if (e['mio'] == true) e['id']};
    final hayResultados = widget.partidos.any((p) => p['goles_local'] != null);
    final divs = widget.divisiones;
    final div = divs.isEmpty ? null : divs.firstWhere((d) => d['id'] == _div, orElse: () => divs.first);
    final ps = widget.partidos.where((p) => div == null || divs.length < 2 || p['division_id'] == div['id']).toList();
    final jornadas = <int, List<Map<String, dynamic>>>{};
    for (final p in ps) {
      jornadas.putIfAbsent((p['jornada'] as num).toInt(), () => []).add(p);
    }

    return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
      if (organizo && !hayResultados)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: Tx(widget.partidos.isEmpty ? 'Crear el calendario' : 'Rehacer el calendario'),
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
      if (div != null) _SelectorDivision(divisiones: divs, elegida: div['id'] as String, onElegir: (v) => setState(() => _div = v)),
      if (ps.isEmpty)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(tr(organizo ? 'Acepta los equipos y crea el calendario.' : 'El organizador aún no ha creado el calendario.'),
              textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ),
      for (final j in jornadas.keys.toList()..sort()) ...[
        Seccion(trf('Jornada {n}', {'n': j})),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (k, p) in jornadas[j]!.indexed) ...[
              if (k > 0) const Divider(height: 1),
              InkWell(
                onTap: organizo ? () => _editar(p, nombre) : null,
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
                        width: 64,
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: p['goles_local'] == null ? cs.surfaceContainerHighest : cs.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          p['goles_local'] == null ? tr('vs') : '${p['goles_local']} · ${p['goles_visitante']}',
                          textAlign: TextAlign.center,
                          style: t.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800, color: p['goles_local'] == null ? cs.onSurfaceVariant : cs.onPrimary),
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
                        if (p['fecha_hora'] != null) fechaHora(DateTime.parse(p['fecha_hora'] as String)) else tr('Sin fecha'),
                        if (p['campo'] != null) p['campo'] as String,
                      ].join(' · '),
                      style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ]),
                ),
              ),
            ],
          ]),
        ),
      ],
    ]);
  }

  Future<void> _editar(Map<String, dynamic> p, Map<Object?, String> nombre) async {
    final cambio = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditarPartido(partido: p, local: nombre[p['local']] ?? '—', visitante: nombre[p['visitante']] ?? '—'),
    );
    if (cambio == true) _refrescar();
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
    return Padding(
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
  const _EditarPartido({required this.partido, required this.local, required this.visitante});
  final Map<String, dynamic> partido;
  final String local, visitante;

  @override
  State<_EditarPartido> createState() => _EditarPartidoState();
}

class _EditarPartidoState extends State<_EditarPartido> {
  late int _gl = (widget.partido['goles_local'] as num?)?.toInt() ?? 0;
  late int _gv = (widget.partido['goles_visitante'] as num?)?.toInt() ?? 0;
  late int _tl = (widget.partido['tarjetas_local'] as num?)?.toInt() ?? 0;
  late int _tv = (widget.partido['tarjetas_visitante'] as num?)?.toInt() ?? 0;
  late DateTime? _fecha = widget.partido['fecha_hora'] == null ? null : DateTime.parse(widget.partido['fecha_hora'] as String).toLocal();
  late final _campo = TextEditingController(text: widget.partido['campo'] as String? ?? '');

  Widget _marcador(String nombre, int v, ValueChanged<int> on) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: Column(children: [
        Text(nombre, maxLines: 2, textAlign: TextAlign.center, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton.filledTonal(icon: const Icon(Icons.remove), onPressed: v > 0 ? () => on(v - 1) : null),
          SizedBox(width: 44, child: Text('$v', textAlign: TextAlign.center, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800))),
          IconButton.filledTonal(icon: const Icon(Icons.add), onPressed: () => on(v + 1)),
        ]),
      ]),
    );
  }

  Widget _tarjetas(int v, ValueChanged<int> on) => Expanded(
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.style_outlined, size: 18),
          IconButton(icon: const Icon(Icons.remove, size: 18), onPressed: v > 0 ? () => on(v - 1) : null),
          Text('$v'),
          IconButton(icon: const Icon(Icons.add, size: 18), onPressed: () => on(v + 1)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final id = widget.partido['id'] as String;
    final jugado = widget.partido['goles_local'] != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Resultado'), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _marcador(widget.local, _gl, (v) => setState(() => _gl = v)),
          _marcador(widget.visitante, _gv, (v) => setState(() => _gv = v)),
        ]),
        const SizedBox(height: 6),
        Text(tr('Tarjetas (cuentan para el juego limpio)'), textAlign: TextAlign.center, style: t.bodySmall),
        Row(children: [_tarjetas(_tl, (v) => setState(() => _tl = v)), _tarjetas(_tv, (v) => setState(() => _tv = v))]),
        const SizedBox(height: 8),
        BotonPrincipal(
          texto: 'Guardar resultado',
          onPressed: () async {
            if (await ejecutar(context, () => TorneosRepo.resultado(id, _gl, _gv, tarjetasLocal: _tl, tarjetasVisitante: _tv)) &&
                context.mounted) {
              Navigator.pop(context, true);
            }
          },
        ),
        if (jugado)
          TextButton(
            onPressed: () async {
              if (await ejecutar(context, () => TorneosRepo.resultado(id, null, null)) && context.mounted) Navigator.pop(context, true);
            },
            child: const Tx('Quitar el resultado'),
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
    final cuota = (torneo['cuota_equipo'] as num?) ?? 0;
    final inscritos = equipos.where((e) => e['estado'] == 'inscrito').length;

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
          child: Text(texto, style: t.labelSmall?.copyWith(color: letra, fontWeight: FontWeight.w700)),
        );

    return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
      Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(trf('{n} equipos inscritos', {'n': inscritos}), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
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
              Text(tr('Una liga de la app puede inscribirse como equipo y se trae su plantilla.'),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              if (organizo) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Tx('Añadir un equipo yo mismo'),
                  onPressed: () async {
                    final ctrl = TextEditingController();
                    final n = await showDialog<String>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Tx('Nombre del equipo'),
                        content: TextField(controller: ctrl, autofocus: true, maxLength: 40, textCapitalization: TextCapitalization.words),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
                          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Tx('Añadir')),
                        ],
                      ),
                    );
                    if (n == null || n.length < 2 || !context.mounted) return;
                    if (await ejecutar(context, () => TorneosRepo.inscribir(codigo, nombre: n))) ref.invalidate(torneoProvider(torneoId));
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
                child: Icon(e['liga_id'] != null ? Icons.groups : Icons.shield_outlined, color: cs.onPrimaryContainer),
              ),
              title: Text(e['nombre'] as String, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (e['estado'] == 'inscrito')
                    chip(tr('Inscrito'), colores.exitoClaro, colores.exito)
                  else
                    chip(tr('Pendiente'), colores.avisoClaro, textoNoVoy),
                  if (cuota > 0)
                    e['pagado'] == true
                        ? chip(tr('Pagado'), colores.exitoClaro, colores.exito)
                        : chip(tr('Pago pendiente'), colores.avisoClaro, textoNoVoy),
                  if ((e['jugadores'] as num? ?? 0) > 0) Text(trf('{n} jugadores', {'n': e['jugadores']}), style: t.bodySmall),
                  if (e['delegado'] != null) Text(trf('delegado: {n}', {'n': e['delegado']}), style: t.bodySmall),
                ]),
              ),
              trailing: !organizo
                  ? null
                  : PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v.startsWith('div:')) {
                          await accion(e['id'] as String, 'division', division: v.substring(4));
                        } else if (v == 'quitar') {
                          if (await confirmar(context, 'Quitar ${e['nombre']}', 'Sale del torneo.', accion: 'Quitar', tipo: TipoConfirmacion.peligro)) {
                            await accion(e['id'] as String, 'quitar');
                          }
                        } else {
                          await accion(e['id'] as String, v);
                        }
                      },
                      itemBuilder: (_) => [
                        if (e['estado'] != 'inscrito') PopupMenuItem(value: 'aceptar', child: Text(tr('Aceptar'))),
                        if (cuota > 0)
                          e['pagado'] == true
                              ? PopupMenuItem(value: 'no_pagado', child: Text(tr('Marcar como no pagado')))
                              : PopupMenuItem(value: 'pagado', child: Text(tr('Marcar como pagado'))),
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
