import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/avatar.dart';
import '../../core/graficas.dart';
import '../../data/models_fantasy.dart';
import '../fantasy/fantasy_providers.dart';
import '../fantasy/widgets_fantasy.dart' show GraficoPrecios;
import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../shell/home_shell.dart';
import '../shell/selector_liga.dart';
import '../../core/liga_activa.dart';
import '../../core/supabase.dart';
import 'datos_estadisticas.dart';
import 'tabla_liga_puestos.dart';
import '../../core/deportes.dart';

/// 0099: Estadísticas. «Yo»: mis números de los últimos 5/10/15/25 partidos o de siempre,
/// con gráficas. «Toda la liga»: la clasificación y los números de todos. Tocar a alguien abre su ficha.
class EstadisticasScreen extends ConsumerStatefulWidget {
  const EstadisticasScreen({super.key});

  @override
  ConsumerState<EstadisticasScreen> createState() => _EstadisticasScreenState();
}

class _EstadisticasScreenState extends ConsumerState<EstadisticasScreen> {
  bool _liga = false;

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final datos = ref.watch(estadisticasProvider(mi.liga.id));
    // 0107: la primera tarjeta de arriba es «Todas tus ligas»
    if (ref.watch(estadisticasTodasProvider)) {
      return const Scaffold(appBar: LigaAppBar(conTodas: true), body: _TodasMisLigas());
    }
    return Scaffold(
      appBar: const LigaAppBar(conTodas: true),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(estadisticasProvider(mi.liga.id).future),
        child: datos.when(
          loading: () => ListView(children: const [Cargando(filas: 5)]),
          error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(estadisticasProvider(mi.liga.id))),
          data: (d) => ListView(padding: const EdgeInsets.only(bottom: 120), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: false, label: Text(tr('Yo'))),
                  ButtonSegment(value: true, label: Text(tr('Toda la liga'))),
                ],
                selected: {_liga},
                onSelectionChanged: (s) => setState(() => _liga = s.first),
              ),
            ),
            const SelectorPeriodo(),
            if (d.partidos.isEmpty && d.importado.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Vacio('Cuando se cierre el primer partido, aquí verás goles, asistencias y mucho más.',
                    titulo: 'Aún no hay partidos', icono: Icons.insights_outlined),
              )
            else if (_liga)
              TablaLiga(datos: d, mi: mi)
            else
              PanelJugador(datos: d, miembroId: mi.yo.id, fantasy: mi.liga.fantasyActivo, esYo: true, ligaId: mi.liga.id),
          ]),
        ),
      ),
    );
  }
}

/// Chips 5 · 10 · 15 · 25 · Todo
class SelectorPeriodo extends ConsumerWidget {
  const SelectorPeriodo({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(periodoProvider);
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (final p in periodos)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                label: Text(p == null ? tr('Todo') : trf('Últimos {n}', {'n': p})),
                selected: n == p,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  ref.read(periodoProvider.notifier).state = p;
                },
              ),
            ),
        ],
      ),
    );
  }
}

String _num(double? v, {int dec = 1}) => v == null ? '–' : v.toStringAsFixed(dec).replaceAll('.', ',');

/// Los números de un jugador: 4 grandes, el detalle, gráficas y todos sus partidos.
class PanelJugador extends ConsumerWidget {
  const PanelJugador(
      {super.key, required this.datos, required this.miembroId, required this.fantasy, this.esYo = false, this.compacto = false, this.masNumeros, this.ligaId});
  final DatosEstadisticas datos;
  final String miembroId;
  final bool fantasy, esYo;
  /// Dentro de otra ficha (Fantasy): sin la lista de todos los partidos.
  final bool compacto;

  /// En la ficha: solo los números principales; el resto (y estos) se abren con «Ver todos sus números».
  final List<(IconData, String, String)>? masNumeros;

  /// Con ella sale la gráfica del valor Fantasy (la ficha del mercado ya tiene la suya).
  final String? ligaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(periodoProvider);
    final r = datos.resumen(miembroId, n);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (r.jugados == 0) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Vacio(esYo ? 'No has jugado ningún partido en este periodo.' : 'No ha jugado ningún partido en este periodo.',
              icono: Icons.event_busy_outlined),
        ),
        if (fantasy && ligaId != null) _ValorFantasy(ligaId: ligaId!, miembroId: miembroId),
      ]);
    }
    // 0101: palabras y jugadas de su deporte («Puntos» en vez de «Goles»)
    final futbol = datos.deporte == 'futbol';
    final uni = tituloUnidad(datos.unidad);
    final mi = ref.watch(ligaActualProvider);
    final reglas = mi == null ? null : ref.watch(reglasLigaProvider((deporte: mi.liga.deporte, cambios: mi.liga.reglasDeporte)));
    final nombreJugada = {for (final j in reglas?.jugadas ?? const <Jugada>[]) j.id: j.nombre};
    final jugadas = r.jugadas.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    Widget grande(String valor, String etiqueta) => Expanded(
          child: Column(children: [
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(valor, style: t.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800))),
            const SizedBox(height: 2),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(tr(etiqueta), style: t.labelMedium?.copyWith(color: Colors.white.withValues(alpha: 0.75)))),
          ]),
        );

    Widget dato(IconData icono, String titulo, String valor, {String? sub}) => ListTile(
          leading: Icon(icono, color: cs.onSurfaceVariant),
          title: Text(tr(titulo)),
          subtitle: sub == null ? null : Text(sub),
          trailing: Text(valor, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        );

    final asist = [
      dato(Icons.assistant_outlined, 'Asistencias por partido', _num(r.asistPorPartido, dec: 2)),
      dato(Icons.timer_outlined, 'Una asistencia cada', r.minutosPorAsistencia == null ? '–' : '${r.minutosPorAsistencia} min'),
    ];
    final balance =
        dato(Icons.balance, 'Ganados · empatados · perdidos', '${r.ganados} · ${r.empatados} · ${r.perdidos}');

    // Para las gráficas, del más antiguo al más reciente (solo partidos de la app)
    final cronologico = r.filas.reversed.toList();
    final fechas = {for (final p in datos.partidos) p.id: p.fecha};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 4 números grandes
      Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
        decoration: BoxDecoration(color: fondoDestacado(cs), borderRadius: BorderRadius.circular(24)),
        child: Row(children: [
          grande('${r.goles}', uni),
          grande('${r.asistencias}', tr('Asistencias')),
          grande('${r.jugados}', tr('Partidos')),
          grande(r.pctGanados == null ? '–' : '${r.pctGanados} %', tr('Ganados')),
        ]),
      ),
      // Racha de resultados (G/E/P), sin rojo: ganado verde, empate gris, perdido contorno
      if (r.filas.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final f in r.filas.take(25)) _Resultado(f.resultado),
          ]),
        ),
      Card(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          dato(Icons.sports_score, futbol ? 'Goles por partido' : trf('{u} por partido', {'u': uni}), _num(r.golesPorPartido, dec: 2)),
          if (futbol)
            dato(Icons.timer_outlined, 'Un gol cada', r.minutosPorGol == null ? '–' : '${r.minutosPorGol} min',
                sub: masNumeros != null ? null : trf('{m} min jugados', {'m': r.minutos})),
          if (masNumeros == null) ...asist,
          dato(Icons.event_available_outlined, 'Partidos a los que va', r.pctAsistencia == null ? '–' : '${r.pctAsistencia} %',
              sub: trf('{j} de {n} partidos', {'j': r.filas.length, 'n': r.partidosLiga})),
          dato(Icons.star_outline, 'MVP', '${r.mvps}'),
          if (masNumeros == null) balance,
          if (fantasy) dato(Icons.shield_outlined, 'Media Fantasy', _num(r.mediaFantasy)),
          if (masNumeros != null)
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                title: Text(tr('Ver todos sus números'),
                    style: t.titleSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w700)),
                children: [...asist, balance, for (final (icono, titulo, valor) in masNumeros!) dato(icono, titulo, valor)],
              ),
            ),
        ]),
      ),
      // 0101: cada jugada de su deporte (canastas, rebotes, aces…), en total y por partido
      if (!futbol && jugadas.isNotEmpty) ...[
        _Titulo(tr('Jugadas')),
        Card(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(children: [
            for (final e in jugadas)
              dato(Icons.circle_outlined, tr(nombreJugada[e.key] ?? e.key), '${e.value}',
                  sub: trf('{n} por partido', {'n': _num(e.value / (r.filas.isEmpty ? 1 : r.filas.length))})),
          ]),
        ),
      ],
      if (r.importado != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(trf('Incluye {n} partidos de antes de usar la app.', {'n': r.importado!.partidos}),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
      if (cronologico.isNotEmpty) ...[
        _Titulo(futbol ? tr('Goles y asistencias por partido') : trf('{u} y asistencias por partido', {'u': uni})),
        Card(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(children: [
              Grafica.barras(
                [
                  for (final f in cronologico)
                    DatoGrafica(f.goles.toDouble(),
                        segundo: f.asistencias.toDouble(), texto: '${f.goles}', texto2: '${f.asistencias}', pie: _diaMes(fechas[f.partidoId])),
                ],
                eje: (v) => '${v.round()}',
                descripcion: '$uni, ${tr('Asistencias')}',
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _Leyenda(cs.primary, uni),
                const SizedBox(width: 16),
                _Leyenda(cs.primary.withValues(alpha: 0.35), tr('Asistencias')),
              ]),
            ]),
          ),
        ),
        if (fantasy) ...[
          _Titulo(tr('Puntos Fantasy por partido')),
          Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(trf('media {n}', {'n': _num(r.mediaFantasy)}), style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                Grafica.barras(
                  [for (final f in cronologico) DatoGrafica(f.puntos, texto: _puntos(f.puntos), pie: _diaMes(fechas[f.partidoId]))],
                  media: r.mediaFantasy,
                  eje: (v) => '${v.round()}',
                  descripcion: tr('Puntos Fantasy por partido'),
                ),
              ]),
            ),
          ),
        ],
      ],
      if (fantasy && ligaId != null) _ValorFantasy(ligaId: ligaId!, miembroId: miembroId),
      if (!compacto) PartidosJugador(datos: datos, miembroId: miembroId, fantasy: fantasy, esYo: esYo),
    ]);
  }
}

/// Todos sus partidos del periodo. Con [resumen], los 5 últimos y «Ver todos».
class PartidosJugador extends ConsumerStatefulWidget {
  const PartidosJugador(
      {super.key, required this.datos, required this.miembroId, required this.fantasy, this.esYo = false, this.resumen = false});
  final DatosEstadisticas datos;
  final String miembroId;
  final bool fantasy, esYo, resumen;

  @override
  ConsumerState<PartidosJugador> createState() => _PartidosJugadorState();
}

class _PartidosJugadorState extends ConsumerState<PartidosJugador> {
  late bool _todos = !widget.resumen;

  @override
  Widget build(BuildContext context) {
    final n = ref.watch(periodoProvider);
    final filas = widget.datos.resumen(widget.miembroId, n).filas;
    if (filas.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final futbol = widget.datos.deporte == 'futbol';
    final uni = tituloUnidad(widget.datos.unidad);
    final fechas = {for (final p in widget.datos.ultimos(n)) p.id: p.fecha};
    final visibles = _todos ? filas : filas.take(5).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Titulo(widget.esYo ? tr('Todos mis partidos') : tr('Todos sus partidos')),
      Card(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final f in visibles)
            ListTile(
              dense: true,
              leading: _Resultado(f.resultado),
              title: Text(fechas[f.partidoId] == null ? '' : fechaCorta(fechas[f.partidoId]!)),
              subtitle: Text([
                if (f.goles > 0) futbol ? plural(f.goles, '{n} gol', '{n} goles') : '${f.goles} ${uni.toLowerCase()}',
                if (f.asistencias > 0) trf('{n} asist.', {'n': f.asistencias}),
                if (f.mvp) 'MVP',
              ].join(' · ')),
              trailing: widget.fantasy ? Text('${_num(f.puntos)} pts', style: t.labelLarge) : null,
              onTap: () => context.push('/partidos/${f.partidoId}'),
            ),
          if (filas.length > visibles.length)
            TextButton(onPressed: () => setState(() => _todos = true), child: const Tx('Ver todos')),
        ]),
      ),
    ]);
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Text(tr(texto), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      );
}

class _Leyenda extends StatelessWidget {
  const _Leyenda(this.color, this.texto);
  final Color color;
  final String texto;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(tr(texto), style: Theme.of(context).textTheme.labelMedium),
      ]);
}

/// G / E / P en un círculo. Sin rojo (reservado para errores).
class _Resultado extends StatelessWidget {
  const _Resultado(this.r);
  final String r;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (fondo, texto, borde) = switch (r) {
      'G' => (AppColores.of(context).exito, textoSobre(AppColores.of(context).exito), null),
      'E' => (cs.surfaceContainerHighest, cs.onSurfaceVariant, null),
      _ => (Colors.transparent, cs.onSurfaceVariant, cs.outline),
    };
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: fondo, shape: BoxShape.circle, border: borde == null ? null : Border.all(color: borde, width: 1.5)),
      child: Text(tr(r), style: TextStyle(color: texto, fontWeight: FontWeight.w800, fontSize: 12)),
    );
  }
}

String _diaMes(DateTime? d) => d == null ? '' : '${d.day}/${d.month}';

/// 17 · 8,5 (sin «,0»).
String _puntos(double v) => v == v.roundToDouble() ? '${v.round()}' : _num(v);

/// Lo que ha valido en el Fantasy desde el inicio de la liga. Siempre entera: no depende del periodo elegido.
class _ValorFantasy extends ConsumerWidget {
  const _ValorFantasy({required this.ligaId, required this.miembroId});
  final String ligaId, miembroId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(historialPreciosProvider((ligaId: ligaId, miembroId: miembroId))).valueOrNull ?? const <PuntoPrecio>[];
    if (h.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Titulo(tr('Valor Fantasy')),
      Card(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(millones(h.last.precio), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: cs.primary)),
                if (h.length > 1)
                  Text(trf('{v} desde el inicio de la liga', {'v': variacionM(h.last.precio - h.first.precio)}),
                      style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
            GraficoPrecios(puntos: h, alto: 130),
          ]),
        ),
      ),
    ]);
  }
}

/// Toda la liga: la clasificación (0130) y la tabla de goles y asistencias, que se ordena tocando una columna.
class TablaLiga extends ConsumerStatefulWidget {
  const TablaLiga({super.key, required this.datos, required this.mi});
  final DatosEstadisticas datos;
  final MiLiga mi;

  @override
  ConsumerState<TablaLiga> createState() => _TablaLigaState();
}

class _TablaLigaState extends ConsumerState<TablaLiga> {
  bool _porPartido = false, _numeros = false;
  int _col = 0; // 0 = nombre (A–Z)
  bool _desc = true;

  @override
  Widget build(BuildContext context) {
    final n = ref.watch(periodoProvider);
    final miembros = ref.watch(miembrosPorIdProvider(widget.mi.liga.id));
    final fantasy = widget.mi.liga.fantasyActivo;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final filas = [
      for (final id in widget.datos.jugadores)
        if (miembros[id] != null) (m: miembros[id]!, r: widget.datos.resumen(id, n)),
    ].where((x) => x.r.jugados > 0).toList();

    double? valor(Resumen r, int c) => switch (c) {
          1 => r.jugados.toDouble(),
          2 => _porPartido ? r.golesPorPartido : r.goles.toDouble(),
          3 => _porPartido ? r.asistPorPartido : r.asistencias.toDouble(),
          4 => r.pctGanados?.toDouble(),
          5 => r.mediaFantasy,
          _ => null,
        };
    String texto(Resumen r, int c) {
      final v = valor(r, c);
      if (v == null) return '–';
      if (c == 4) return '${v.round()}%';
      if (c == 5 || (_porPartido && (c == 2 || c == 3))) return _num(v);
      return '${v.round()}';
    }

    filas.sort((a, b) {
      if (_col == 0) return compararNombres(a.m.nombre, b.m.nombre);
      final va = valor(a.r, _col) ?? -1, vb = valor(b.r, _col) ?? -1;
      final c = _desc ? vb.compareTo(va) : va.compareTo(vb);
      return c != 0 ? c : compararNombres(a.m.nombre, b.m.nombre);
    });

    final columnas = [
      (1, 'PJ'),
      (2, switch (widget.datos.unidad) { 'puntos' => 'Pts', 'carreras' => 'C', _ => 'G' }),
      (3, 'A'),
      (4, 'Gan.'),
      if (fantasy) (5, 'Fant.'),
    ];
    Widget cabecera(int c, String txt) => Expanded(
          child: InkWell(
            onTap: () => setState(() {
              if (_col == c) {
                _desc = !_desc;
              } else {
                _col = c;
                _desc = true;
              }
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '${tr(txt)}${_col == c ? (_desc ? ' ↓' : ' ↑') : ''}',
                textAlign: TextAlign.center,
                style: t.labelMedium?.copyWith(
                    color: _col == c ? cs.primary : cs.onSurfaceVariant, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        );

    final selector = Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: false, label: Text(tr('Clasificación'))),
          ButtonSegment(value: true, label: Text(tituloUnidad(widget.datos.unidad))),
        ],
        selected: {_numeros},
        onSelectionChanged: (s) => setState(() => _numeros = s.first),
      ),
    );
    if (!_numeros) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        selector,
        TablaLigaPuestos(
          datos: widget.datos,
          periodo: n,
          nombre: (id) => miembros[id]?.nombre,
          escudo: (id) => AvatarMiembro(miembros[id], radio: 15),
          yo: widget.mi.yo.id,
          onTap: (id) => context.push('/clasificacion/jugador/$id'),
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      selector,
      SwitchListTile(
        dense: true,
        value: _porPartido,
        onChanged: (v) => setState(() => _porPartido = v),
        title: Text(tr('Goles y asistencias por partido')),
      ),
      Card(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Column(children: [
          Row(children: [
            SizedBox(
              width: 150,
              child: InkWell(
                onTap: () => setState(() => _col = 0),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 0, 10),
                  child: Text(tr('Jugador') + (_col == 0 ? ' A–Z' : ''),
                      style: t.labelMedium?.copyWith(
                          color: _col == 0 ? cs.primary : cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
            for (final (c, txt) in columnas) cabecera(c, txt),
          ]),
          const Divider(height: 1),
          for (final x in filas)
            InkWell(
              onTap: () => context.push('/clasificacion/jugador/${x.m.id}'),
              child: Container(
                color: x.m.id == widget.mi.yo.id ? cs.primary.withValues(alpha: 0.06) : null,
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  SizedBox(
                    width: 150,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Row(children: [
                        AvatarMiembro(x.m, radio: 14),
                        const SizedBox(width: 8),
                        Expanded(child: Text(x.m.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium)),
                      ]),
                    ),
                  ),
                  for (final (c, _) in columnas)
                    Expanded(
                      child: Text(texto(x.r, c),
                          textAlign: TextAlign.center,
                          style: t.bodyMedium?.copyWith(fontWeight: _col == c ? FontWeight.w800 : null)),
                    ),
                ]),
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
        child: Text(tr('Toca una columna para ordenar y a un jugador para ver su ficha.'),
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ),
    ]);
  }
}

/// «Goles» · «Puntos» · «Carreras»
String tituloUnidad(String u) => switch (u) {
      'puntos' => tr('Puntos'),
      'carreras' => tr('Carreras'),
      _ => tr('Goles'),
    };


final _todasMisLigasProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
    (ref) async => Map<String, dynamic>.from(await sb.rpc('mis_estadisticas_todas') as Map));

/// 0107: mis números sumados de todas mis ligas y una fila por liga (tocarla lleva a esa liga).
class _TodasMisLigas extends ConsumerWidget {
  const _TodasMisLigas();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(_todasMisLigasProvider);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(_todasMisLigasProvider.future),
      child: datos.when(
        loading: () => ListView(children: const [Cargando(filas: 4)]),
        error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(_todasMisLigasProvider)),
        data: (d) {
          final tot = Map<String, dynamic>.from(d['totales'] as Map);
          final f = Map<String, dynamic>.from((d['fiabilidad'] as Map?) ?? const {});
          final ligas = [for (final x in (d['ligas'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
          int n(Object? v) => (v as num?)?.toInt() ?? 0;
          String pct(Map<String, dynamic> x) {
            final j = n(x['v']) + n(x['e']) + n(x['d']);
            return j == 0 ? '—' : '${(100 * n(x['v']) / j).round()} %';
          }

          Widget dato(String v, String e) => Expanded(
                child: Card(
                  margin: const EdgeInsets.all(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                    child: Column(children: [
                      FittedBox(child: Text(v, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
                      Text(tr(e), textAlign: TextAlign.center, style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                    ]),
                  ),
                ),
              );
          final deportes = ref.watch(deportesProvider).valueOrNull ?? const <Deporte>[];
          return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 48), children: [
            Row(children: [dato('${n(tot['pj'])}', 'partidos'), dato('${n(tot['g'])}', 'goles'), dato(pct(tot), 'victorias')]),
            Row(children: [
              dato('${n(tot['a'])}', 'asistencias'),
              dato('${n(tot['mvp'])}', 'MVP'),
              dato(n(f['dijo']) == 0 ? '—' : '${n(f['vino'])}/${n(f['dijo'])}', 'viniste cuando dijiste «Voy»'),
            ]),
            const SizedBox(height: 8),
            Card(
              margin: const EdgeInsets.all(4),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Row(children: [
                    Expanded(child: Text(tr('Liga'), style: t.labelMedium)),
                    SizedBox(width: 40, child: Text(tr('PJ'), textAlign: TextAlign.center, style: t.labelMedium)),
                    SizedBox(width: 40, child: Text(tr('Goles'), textAlign: TextAlign.center, style: t.labelMedium)),
                    SizedBox(width: 48, child: Text(tr('% V'), textAlign: TextAlign.center, style: t.labelMedium)),
                  ]),
                ),
                for (final x in ligas) ...[
                  const Divider(height: 1),
                  InkWell(
                    onTap: () {
                      ref.read(estadisticasTodasProvider.notifier).state = false;
                      ref.read(ligaActivaIdProvider.notifier).elegir(x['liga_id'] as String);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(children: [
                        Icon(iconoDeporte(x['deporte'] as String? ?? 'futbol'), size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(x['nombre'] as String,
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                        ),
                        SizedBox(width: 40, child: Text('${n(x['pj'])}', textAlign: TextAlign.center)),
                        SizedBox(
                            width: 40,
                            child: Text(
                                deportes.where((dd) => dd.id == x['deporte']).isNotEmpty && x['deporte'] != 'futbol' && n(x['g']) == 0
                                    ? '—'
                                    : '${n(x['g'])}',
                                textAlign: TextAlign.center)),
                        SizedBox(
                            width: 48,
                            child: Text(pct(x), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))),
                      ]),
                    ),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 8),
            Text(tr('Toca una liga para ver sus estadísticas, o desliza la tarjeta de arriba.'),
                textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ]);
        },
      ),
    );
  }
}
