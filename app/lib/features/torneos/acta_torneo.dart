import 'package:arbitro_core/arbitro_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';
import 'palabras_torneo.dart';

/// 0114: antes de cada partido de torneo, quien arbitra u organiza revisa quién juega. Salen marcados los que han dicho
/// que van; los sancionados no se pueden marcar. En el acta solo salen los de esta lista. Devuelve true al confirmar.
class QuienJuegaScreen extends ConsumerStatefulWidget {
  const QuienJuegaScreen({super.key, required this.partidoId});
  final String partidoId;

  @override
  ConsumerState<QuienJuegaScreen> createState() => _QuienJuegaScreenState();
}

class _QuienJuegaScreenState extends ConsumerState<QuienJuegaScreen> {
  List<Map<String, dynamic>>? _equipos;
  final Set<(int, String)> _van = {};
  final _nuevo = {1: TextEditingController(), 2: TextEditingController()};

  @override
  void dispose() {
    for (final c in _nuevo.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x as List? ?? const [])) Map<String, dynamic>.from(e as Map)];

  void _iniciar(Map<String, dynamic> d) {
    _equipos = [
      for (final e in _l(d['equipos'])) {...e, 'jugadores': _l(e['jugadores'])},
    ];
    for (final e in _equipos!) {
      for (final j in e['jugadores'] as List<Map<String, dynamic>>) {
        if (j['juega'] == true) _van.add(((e['n'] as num).toInt(), j['id'] as String));
      }
    }
  }

  void _anadir(Map<String, dynamic> e) {
    final n = (e['n'] as num).toInt();
    final nombre = _nuevo[n]!.text.trim();
    if (nombre.isEmpty) return;
    final baja = nombre.toLowerCase();
    if ((e['sancionados'] as List? ?? const []).any((s) => '$s'.toLowerCase() == baja)) {
      mostrarError(context, trf('{n} está sancionado y no puede jugar', {'n': nombre}));
      return;
    }
    final lista = e['jugadores'] as List<Map<String, dynamic>>;
    final ya = lista.where((j) => (j['nombre'] as String).toLowerCase() == baja).firstOrNull;
    setState(() {
      if (ya == null) lista.add({'id': 'n:$nombre', 'nombre': nombre});
      _van.add((n, (ya?['id'] as String?) ?? 'n:$nombre'));
      _nuevo[n]!.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final datos = ref.watch(convocadosTorneoProvider(widget.partidoId));
    if (_equipos == null && datos.hasValue) _iniciar(datos.value!);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);

    Widget equipo(Map<String, dynamic> e) {
      final n = (e['n'] as num).toInt();
      final jugadores = e['jugadores'] as List<Map<String, dynamic>>;
      final sancionados = [for (final s in (e['sancionados'] as List? ?? const [])) '$s'];
      return Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                Expanded(child: Text(e['nombre'] as String, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
                const SizedBox(width: 8),
                Text(trf('Juegan {n}', {'n': _van.where((x) => x.$1 == n).length}),
                    style: t.labelLarge?.copyWith(color: cs.primary, fontWeight: FontWeight.w800)),
              ]),
            ),
            if (jugadores.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text(tr('Escribe los nombres de los que juegan. La próxima vez ya saldrán.'),
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ),
            for (final j in jugadores)
              CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                visualDensity: VisualDensity.compact,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                value: _van.contains((n, j['id'])),
                onChanged: (v) => setState(() => v == true ? _van.add((n, j['id'] as String)) : _van.remove((n, j['id'] as String))),
                title: Text(j['nombre'] as String, style: t.bodyLarge),
                subtitle: e['de_liga'] != true || '${j['id']}'.startsWith('n:')
                    ? null
                    : Text(tr(j['va'] == true ? 'Ha dicho que va' : (j['va'] == false ? 'Ha dicho que no va' : 'Sin contestar')),
                        style: t.bodySmall?.copyWith(color: j['va'] == true ? colores.exito : cs.onSurfaceVariant)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _nuevo[n],
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(hintText: tr('Otro jugador (nombre)'), isDense: true),
                    onSubmitted: (_) => _anadir(e),
                  ),
                ),
                IconButton(tooltip: tr('Añadir'), icon: const Icon(Icons.person_add_alt), onPressed: () => _anadir(e)),
              ]),
            ),
            if (sancionados.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text(trf('Sancionados, no salen en el acta: {n}', {'n': sancionados.join(', ')}),
                    style: t.bodySmall?.copyWith(color: colores.aviso)),
              ),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Tx('Quién juega')),
      bottomNavigationBar: _equipos == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: BotonPrincipal(
                  texto: 'Confirmar quién juega',
                  onPressed: () async {
                    final lista = [
                      for (final (n, id) in _van) {'equipo': n, 'id': id},
                    ];
                    if (await ejecutar(context, () => TorneosRepo.guardarConvocados(widget.partidoId, lista)) && context.mounted) {
                      ref.invalidate(convocadosTorneoProvider(widget.partidoId));
                      Navigator.pop(context, true);
                    }
                  },
                ),
              ),
            ),
      body: _equipos == null
          ? datos.hasError
              ? ErrorVista(datos.error!, onRetry: () => ref.invalidate(convocadosTorneoProvider(widget.partidoId)))
              : const Cargando()
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              Text(tr('Están marcados los que han dicho que van. En el acta solo saldrán los de esta lista.'),
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              for (final e in _equipos!) equipo(e),
            ]),
    );
  }
}

/// 0114: el acta del partido, una sola con los dos equipos. Se elige arriba qué ha pasado y se toca al jugador; el marcador
/// se suma solo. Son los mismos apuntes que el modo árbitro ([sesion], si se viene de ahí). Devuelve true al guardar.
class ActaTorneoScreen extends ConsumerStatefulWidget {
  const ActaTorneoScreen({super.key, required this.partidoId, this.sesion, this.jugado = false});
  final String partidoId;
  final SesionArbitro? sesion;

  /// Ya tiene resultado: se puede quitar entero.
  final bool jugado;

  @override
  ConsumerState<ActaTorneoScreen> createState() => _ActaTorneoScreenState();
}

/// Un botón de arriba. [id]: 'gol', 'set' o el id de una jugada de la ficha.
typedef _Cosa = ({String id, String nombre, IconData icono, Color? color, int valor});

class _ActaTorneoScreenState extends ConsumerState<ActaTorneoScreen> {
  late final SesionArbitro s = widget.sesion ?? SesionArbitro(sb, ref.read(prefsProvider), widget.partidoId);
  _Cosa? _q;
  String? _aviso;

  static const _amarilla = Color(0xFFF0B429), _roja = Color(0xFFD32F2F);

  @override
  void initState() {
    super.initState();
    s.addListener(_cambio);
    if (widget.sesion == null) s.cargar();
  }

  void _cambio() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    s.removeListener(_cambio);
    if (widget.sesion == null) s.dispose();
    super.dispose();
  }

  List<_Cosa> _cosas(DatosArbitro d) {
    final pal = PalabrasTorneo(d.deporte);
    return [
      if (d.porSets) (id: 'set', nombre: 'Set', icono: Icons.flag_outlined, color: null, valor: 0),
      if (d.puntuan.isEmpty) (id: 'gol', nombre: 'Gol', icono: pal.icono, color: null, valor: 1),
      for (final j in d.puntuan) (id: j.id, nombre: j.nombre, icono: pal.icono, color: null, valor: j.valor),
      // Fuera del castellano, «Asistencia» ya se usa para quién viene: aquí es el pase de gol
      (id: 'asistencia', nombre: idiomaActual == 'es' ? 'Asistencia' : 'Asist.', icono: Icons.assistant_direction_outlined, color: null, valor: 0),
      for (final j in d.jugadas)
        if (j.id == '_amarilla')
          (id: j.id, nombre: j.nombre, icono: Icons.square_rounded, color: _amarilla, valor: 0)
        else if (j.id == '_roja')
          (id: j.id, nombre: j.nombre, icono: Icons.square_rounded, color: _roja, valor: 0)
        else if (j.id == '_portero')
          (id: j.id, nombre: j.nombre, icono: Icons.sports_handball, color: null, valor: 0),
      (id: '_mvp', nombre: 'MVP', icono: Icons.star, color: null, valor: 0),
    ];
  }

  Iterable<EventoArbitro> get _vivos => s.eventos.where((e) => !e.borrado);
  int _tantos(String? id, int equipo) => _vivos
      .where((e) => e.equipo == equipo && e.autorId == id && e.tipo != 'set' && e.tipo != 'autogol')
      .fold(0, (a, e) => a + e.valor);
  int _asist(String id) => _vivos.where((e) => e.asistenteId == id || (e.autorId == id && e.jugada == 'asistencia')).length;
  int _de(String id, String jugada) => _vivos.where((e) => e.autorId == id && e.jugada == jugada).length;

  void _decir(String x) => setState(() => _aviso = x);

  void _toca(String? id, int equipo) {
    final q = _q, d = s.datos!;
    if (q == null) return;
    HapticFeedback.selectionClick();
    final nombre = id == null ? tr('No sé quién') : (d.jugador(id)?.nombre ?? '');
    final cosa = tr(q.nombre);
    switch (q.id) {
      case 'set':
        s.ganarSet(equipo);
        return _decir(trf('Set para {e}', {'e': d.equipo(equipo).nombre}));
      case 'gol':
        s.anotar(equipo: equipo, autorId: id);
      case '_mvp':
        // Uno por partido; tocar al mismo lo quita
        if (s.mvp?.autorId == id) {
          s.borrar(s.mvp!);
          return _decir(trf('Quitado: {x}', {'x': '$cosa · $nombre'}));
        }
        s.elegirMvp(equipo, id!);
      case '_portero' || '_roja':
        final ya = _vivos.where((e) => e.autorId == id && e.jugada == q.id).firstOrNull;
        if (ya != null) {
          s.borrar(ya);
          return _decir(trf('Quitado: {x}', {'x': '$cosa · $nombre'}));
        }
        s.anotarJugada(equipo: equipo, jugada: q.id, autorId: id);
      case '_amarilla':
        if (_de(id!, '_amarilla') >= 2) return _decir(trf('{n} ya tiene dos amarillas', {'n': nombre}));
        s.anotarJugada(equipo: equipo, jugada: q.id, autorId: id);
      case 'asistencia':
        // En fútbol, balonmano… cada asistencia es de un gol
        if (PalabrasTorneo(d.deporte).portero) {
          final asist = _vivos.where((e) => e.equipo == equipo && (e.asistenteId != null || e.jugada == 'asistencia')).length;
          if (asist >= s.goles(equipo)) return _decir(tr('Apunta antes el gol: no puede haber más asistencias que goles'));
        }
        s.anotarJugada(equipo: equipo, jugada: q.id, autorId: id);
      default:
        s.anotarJugada(equipo: equipo, jugada: q.id, autorId: id);
    }
    _decir('$cosa · $nombre');
  }

  Future<void> _quitarDe(JugadorArbitro j) async {
    if (!_vivos.any((e) => e.autorId == j.id || e.asistenteId == j.id)) return;
    if (await confirmar(context, j.nombre, tr('¿Quitar todo lo que tiene apuntado en este partido?'), accion: tr('Quitar'))) s.quitarDe(j.id);
  }

  Future<void> _guardar() async {
    final d = s.datos!, a = s.actual!;
    (int, int)? penaltis;
    if (s.hayQueDesempatar) {
      final l = await pedirNumero(context, trf('Desempate: {e}', {'e': d.equipo(a.local).nombre}), 0, max: 50);
      if (l == null || !mounted) return;
      final v = await pedirNumero(context, trf('Desempate: {e}', {'e': d.equipo(a.visitante).nombre}), 0, max: 50);
      if (v == null || !mounted) return;
      if (l == v) return mostrarError(context, tr('El desempate no puede acabar igualado'));
      penaltis = (l, v);
    }
    try {
      await s.enviar(penaltis: penaltis);
      if (!mounted) return;
      ref.invalidate(golesPartidoTorneoProvider(widget.partidoId));
      mostrarOk(context, tr('Acta guardada'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) mostrarError(context, SesionArbitro.mensaje(e));
    }
  }

  Future<void> _quienJuega() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => QuienJuegaScreen(partidoId: widget.partidoId)));
    if (ok == true && mounted) await s.cargar();
  }

  Future<void> _quitarResultado() async {
    if (!await confirmar(context, tr('Quitar el resultado'), tr('Se borra el acta entera y el partido vuelve a estar por jugar.'),
        accion: tr('Quitar'))) {
      return;
    }
    if (!mounted) return;
    if (await ejecutar(context, () => TorneosRepo.resultado(widget.partidoId, null, null)) && mounted) {
      ref.invalidate(golesPartidoTorneoProvider(widget.partidoId));
      Navigator.of(context).pop(true);
    }
  }

  // ───────── Pantalla ─────────

  Widget _marcador(DatosArbitro d, EncuentroArbitro a) {
    final t = Theme.of(context).textTheme;
    Widget lado(int e) => Expanded(
          child: Column(children: [
            Text(d.equipo(e).nombre,
                maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: t.titleSmall?.copyWith(height: 1.15)),
            Text('${s.goles(e)}', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, height: 1.15)),
          ]),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      lado(a.local),
      Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('–', style: t.headlineSmall)),
      lado(a.visitante),
    ]);
  }

  Widget _botones(List<_Cosa> cosas) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, c) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final x in cosas)
          Builder(builder: (context) {
            final sel = _q?.id == x.id;
            final sobre = sel ? textoSobre(fondoDestacado(cs)) : cs.onSurface;
            return SizedBox(
              width: (c.maxWidth - 12.5) / 3,
              height: 44,
              child: Semantics(
                button: true,
                selected: sel,
                child: Material(
                  color: sel ? fondoDestacado(cs) : cs.surfaceContainerLowest,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12), side: BorderSide(color: sel ? fondoDestacado(cs) : cs.outlineVariant)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() {
                      _q = sel ? null : x;
                      _aviso = null;
                    }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(children: [
                          Icon(x.icono, size: 18, color: x.color ?? sobre),
                          const SizedBox(width: 6),
                          Text(x.valor > 1 ? '${tr(x.nombre)} +${x.valor}' : tr(x.nombre),
                              style: t.labelLarge?.copyWith(color: sobre, fontWeight: sel ? FontWeight.w800 : FontWeight.w600)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
      ]),
    );
  }

  /// Un jugador (o «No sé quién», con [j] null). Apagado mientras no se elija nada arriba.
  Widget _fila(DatosArbitro d, int equipo, JugadorArbitro? j) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final q = _q;
    final puntua = q != null && (q.id == 'gol' || q.valor > 0);
    final activo = q != null && q.id != 'set' && (j != null || puntua);
    final id = j?.id;
    final tantos = _tantos(id, equipo);
    final asist = id == null ? 0 : _asist(id);
    final pal = PalabrasTorneo(d.deporte);
    final marcas = <Widget>[
      if (tantos > 0) ...[
        Icon(pal.icono, size: 15),
        if (tantos > 1 || !d.esFutbol) Text('$tantos', style: t.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
      ],
      if (asist > 0) ...[
        const Icon(Icons.assistant_direction_outlined, size: 15),
        if (asist > 1) Text('$asist', style: t.labelLarge),
      ],
      if (id != null) ...[
        for (var i = 0; i < _de(id, '_amarilla'); i++) const Icon(Icons.square_rounded, size: 13, color: _amarilla),
        if (_de(id, '_roja') > 0) const Icon(Icons.square_rounded, size: 13, color: _roja),
        if (_de(id, '_portero') > 0) const Icon(Icons.sports_handball, size: 15),
        if (_de(id, '_mvp') > 0) const Icon(Icons.star, size: 16, color: AppTheme.oro),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: activo ? cs.surfaceContainerLowest : cs.surfaceContainerHighest.withValues(alpha: 0.6),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: activo ? cs.primary.withValues(alpha: 0.5) : Colors.transparent)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: activo ? () => _toca(id, equipo) : null,
          onLongPress: j == null ? null : () => _quitarDe(j),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(j?.nombre ?? tr('No sé quién'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyMedium?.copyWith(
                        height: 1.15,
                        fontWeight: j == null ? FontWeight.w400 : FontWeight.w600,
                        color: activo ? cs.onSurface : cs.onSurface.withValues(alpha: 0.55))),
                if (marcas.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Wrap(spacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: marcas),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _columna(DatosArbitro d, int equipo) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_q?.id == 'set')
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: FilledButton(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                onPressed: () => _toca(null, equipo),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Set ganado'))),
              ),
            ),
          // Por orden alfabético, como en «Quién juega»
          for (final j in d.de(equipo).toList()..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()))) _fila(d, equipo, j),
          _fila(d, equipo, null),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final d = s.datos, a = s.actual;
    return Scaffold(
      appBar: AppBar(title: const Tx('Acta del partido'), actions: [
        IconButton(tooltip: tr('Deshacer'), icon: const Icon(Icons.undo), onPressed: s.ultimo == null ? null : () {
          final u = s.ultimo!;
          s.borrar(u);
          _decir(trf('Quitado: {x}', {'x': s.describir(u)}));
        }),
        PopupMenuButton<String>(
          tooltip: tr('Más'),
          onSelected: (v) => v == 'quien' ? _quienJuega() : _quitarResultado(),
          itemBuilder: (_) => [
            PopupMenuItem(value: 'quien', child: Text(tr('Cambiar quién juega'))),
            if (widget.jugado) PopupMenuItem(value: 'quitar', child: Text(tr('Quitar el resultado'))),
          ],
        ),
      ]),
      body: d == null || a == null
          ? (s.cargando ? const Cargando() : ErrorVista(s.error ?? tr('No se ha podido cargar el partido'), onRetry: s.cargar))
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(children: [
                  _marcador(d, a),
                  const SizedBox(height: 8),
                  _botones(_cosas(d)),
                  const SizedBox(height: 8),
                  // Qué toca hacer, o lo último apuntado
                  Semantics(
                    liveRegion: true,
                    child: Text(
                        _aviso ??
                            (_q == null
                                ? tr('Elige qué ha pasado')
                                : trf(_q!.id == 'set' ? '{q}: toca el equipo' : '{q}: toca al jugador', {'q': tr(_q!.nombre)})),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: t.titleSmall?.copyWith(color: _q == null ? cs.onSurfaceVariant : cs.primary)),
                  ),
                ]),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Column(children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _columna(d, a.local),
                      const SizedBox(width: 8),
                      _columna(d, a.visitante),
                    ]),
                    const SizedBox(height: 4),
                    Text(tr('Mantén pulsado a un jugador para quitarle todo.'),
                        textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                ),
              ),
            ]),
      bottomNavigationBar: d == null || a == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: s.enviando ? null : _guardar,
                  child: s.enviando
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(tr('Guardar el acta')),
                ),
              ),
            ),
    );
  }
}
