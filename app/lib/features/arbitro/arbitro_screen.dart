import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:arbitro_core/arbitro_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/torneos_repo.dart';
import '../torneos/palabras_torneo.dart' show pedirNumero;

/// 0095: ¿puedo arbitrar este partido? (admin, árbitro designado o quien rellena el acta)
final arbitroPuedoProvider = FutureProvider.autoDispose.family<bool, String>(
    (ref, id) async => (await sb.rpc('arbitro_puedo', params: {'p_partido': id})) == true);

/// Botón «Modo árbitro» del partido, el día del partido.
class BotonArbitro extends ConsumerWidget {
  const BotonArbitro({super.key, required this.partidoId});
  final String partidoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(arbitroPuedoProvider(partidoId)).valueOrNull != true) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.tonalIcon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ArbitroScreen(partidoId: partidoId))),
          icon: const Icon(Icons.sports),
          label: Text(tr('Modo árbitro')),
        ),
      ),
    );
  }
}

/// Apuntar goles y asistencias durante el partido; al acabar, se envía el acta.
class ArbitroScreen extends ConsumerStatefulWidget {
  const ArbitroScreen({super.key, required this.partidoId});
  final String partidoId;

  @override
  ConsumerState<ArbitroScreen> createState() => _ArbitroScreenState();
}

class _ArbitroScreenState extends ConsumerState<ArbitroScreen> {
  late final SesionArbitro s = SesionArbitro(sb, ref.read(prefsProvider), widget.partidoId);
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    s.addListener(_cambio);
    s.cargar();
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (s.finDeParte()) _avisoFinDeParte();
      if (s.enMarcha) setState(() {});
    });
  }

  void _cambio() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _reloj?.cancel();
    s.removeListener(_cambio);
    s.dispose();
    super.dispose();
  }

  Future<void> _avisoFinDeParte() async {
    for (var i = 0; i < 3; i++) {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
      await Future.delayed(const Duration(milliseconds: 400));
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(trf('Fin de la {p}ª parte ({m} min)', {'p': s.parte, 'm': s.minutosParte})),
      duration: const Duration(seconds: 6),
    ));
  }

  static String _mmss(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  /// Lista de jugadores para elegir. Devuelve el id, o una de las claves especiales ('_nose', '_autogol', '_sin').
  Future<String?> _elegir(String titulo, List<(String, String, IconData?)> opciones) => showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(titulo, style: Theme.of(c).textTheme.titleLarge),
              ),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final o in opciones)
                    ListTile(
                      leading: Icon(o.$3 ?? Icons.person_outline),
                      title: Text(o.$2, style: const TextStyle(fontSize: 18)),
                      onTap: () => Navigator.pop(c, o.$1),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      );

  /// 0113: jugadores de [equipo] para elegir. En torneo, sin los ya expulsados y con «Otro jugador» para escribir su nombre.
  List<(String, String, IconData?)> _opciones(int equipo, IconData icono, {String? menos}) => [
        for (final j in s.datos!.de(equipo))
          if (j.id != menos && !(s.datos!.torneo && s.expulsados.contains(j.id))) (j.id, j.etiqueta, icono),
        if (s.datos!.torneo) ('_otro', tr('Otro jugador (nombre)'), Icons.person_add_alt),
      ];

  /// Si se eligió «Otro jugador», pide el nombre y devuelve su id («n:Nombre»). Null si se cancela.
  Future<String?> _resolver(String id, int equipo) async {
    if (id != '_otro') return id;
    final c = TextEditingController();
    final n = await showDialog<String>(
      context: context,
      builder: (x) => AlertDialog(
        title: const Tx('Otro jugador (nombre)'),
        content: TextField(
            controller: c,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            onSubmitted: (v) => Navigator.pop(x, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x), child: const Tx('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(x, c.text), child: const Tx('Aceptar')),
        ],
      ),
    );
    if (n == null || n.trim().isEmpty) return null;
    final nombre = n.trim(), d = s.datos!;
    final sancionado = d.sancionados.any((x) => x.$2 == equipo && x.$1.toLowerCase() == nombre.toLowerCase());
    if (sancionado) {
      if (mounted) mostrarError(context, trf('{n} está sancionado y no puede jugar', {'n': nombre}));
      return null;
    }
    final ya = d.de(equipo).where((j) => j.nombre.toLowerCase() == nombre.toLowerCase()).firstOrNull;
    if (ya != null) return ya.id;
    d.jugadores.add(JugadorArbitro('n:$nombre', nombre, null, equipo));
    return 'n:$nombre';
  }

  Future<void> _gol(int equipo) async {
    final d = s.datos!;
    final e = s.actual!;
    final rival = e.local == equipo ? e.visitante : e.local;
    final nombre = d.equipo(equipo).nombre;
    final r = await _elegir(trf('Gol de {e}: ¿quién marcó?', {'e': nombre}), [
      ..._opciones(equipo, Icons.sports_soccer),
      ('_nose', tr('No sé quién'), Icons.help_outline),
      ('_autogol', tr('Autogol de un rival'), Icons.swap_horiz),
    ]);
    if (r == null || !mounted) return;
    var tipo = 'gol';
    String? autor;
    if (r == '_autogol') {
      final a = await _elegir(tr('Autogol: ¿de quién?'), [
        ..._opciones(rival, Icons.person_outline),
        ('_nose', tr('No sé quién'), Icons.help_outline),
      ]);
      if (a == null) return;
      tipo = 'autogol';
      autor = a == '_nose' ? null : await _resolver(a, rival);
    } else {
      autor = r == '_nose' ? null : await _resolver(r, equipo);
    }
    String? asis;
    if (tipo == 'gol' && mounted) {
      final a = await _elegir(tr('¿Quién dio la asistencia?'), [
        ('_sin', tr('Sin asistencia'), Icons.block),
        ..._opciones(equipo, Icons.assistant_direction_outlined, menos: autor),
      ]);
      asis = (a == null || a == '_sin') ? null : await _resolver(a, equipo);
      if (asis == autor) asis = null;
    }
    final ev = s.anotar(equipo: equipo, tipo: tipo, autorId: autor, asistenteId: asis);
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(s.describir(ev)),
      action: SnackBarAction(label: tr('Deshacer'), onPressed: () => s.borrar(ev)),
    ));
  }

  // ---------- 0101: otros deportes ----------

  void _avisar(EventoArbitro ev) {
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(s.describir(ev)),
      action: SnackBarAction(label: tr('Deshacer'), onPressed: () => s.borrar(ev)),
    ));
  }

  /// Una jugada que suma (canasta, triple, touchdown…) para [equipo]: ¿de quién? y, si hay, ¿asistencia?
  Future<void> _jugada(int equipo, JugadaArbitro? j) async {
    final d = s.datos!;
    final titulo = j == null ? trf('Punto para {e}', {'e': d.equipo(equipo).nombre}) : trf('{j}: ¿de quién?', {'j': tr(j.nombre)});
    final r = await _elegir(titulo, [
      ..._opciones(equipo, Icons.person_outline),
      ('_nose', tr('No sé quién'), Icons.help_outline),
    ]);
    if (r == null || !mounted) return;
    final autor = r == '_nose' ? null : await _resolver(r, equipo);
    if (!mounted) return;
    String? asis;
    final hayAsist = d.jugadas.any((x) => x.id == 'asistencia') || d.esFutbol;
    if (hayAsist && (j?.valor ?? 1) > 0 && !d.porSets) {
      final a = await _elegir(tr('¿Quién dio la asistencia?'), [
        ('_sin', tr('Sin asistencia'), Icons.block),
        ..._opciones(equipo, Icons.assistant_direction_outlined, menos: autor),
      ]);
      asis = (a == null || a == '_sin') ? null : await _resolver(a, equipo);
      if (asis == autor) asis = null;
    }
    final ev = s.anotarJugada(equipo: equipo, jugada: j?.id, autorId: autor, asistenteId: asis);
    _avisar(ev);
    await _comprobarSet();
  }

  /// Deportes por sets: un toque en el equipo = punto; luego, cómo fue (opcional).
  Future<void> _punto(int equipo) async {
    final d = s.datos!;
    final r = await _elegir(trf('Punto para {e}: ¿cómo fue?', {'e': d.equipo(equipo).nombre}), [
      for (final x in d.puntuan) (x.id, tr(x.nombre), Icons.sports_volleyball),
      ('_punto', tr('Punto (sin más)'), Icons.add),
    ]);
    if (r == null || !mounted) return;
    if (r == '_punto') {
      _avisar(s.anotarJugada(equipo: equipo));
      await _comprobarSet();
      return;
    }
    await _jugada(equipo, d.jugada(r));
  }

  Future<void> _comprobarSet() async {
    final g = s.ganadorSet();
    if (g == null || !mounted) return;
    final d = s.datos!;
    final a = s.actual!;
    if (await confirmar(context, trf('Set para {e}', {'e': d.equipo(g).nombre}),
        '${s.puntosSet(a.local)} – ${s.puntosSet(a.visitante)}', accion: tr('Cerrar set'))) {
      s.ganarSet(g);
      HapticFeedback.heavyImpact();
    }
  }

  /// Jugada que no suma (rebote, falta, parada…): ¿quién? (de cualquiera de los dos equipos)
  Future<void> _otra(JugadaArbitro j) async {
    final d = s.datos!;
    final a = s.actual!;
    if (d.torneo) {
      final r = await _deCualquiera(trf('{j}: ¿de quién?', {'j': tr(j.nombre)}));
      if (r == null) return;
      final (id, equipo) = r;
      _avisar(s.anotarJugada(equipo: equipo, jugada: j.id, autorId: id));
      if (s.expulsados.contains(id) && j.id == '_amarilla' && mounted) {
        mostrarOk(context, trf('Segunda amarilla: {n}, expulsado', {'n': d.jugador(id)?.nombre ?? ''}));
      }
      return;
    }
    final r = await _elegir(trf('{j}: ¿de quién?', {'j': tr(j.nombre)}), [
      for (final eq in [a.local, a.visitante])
        for (final x in d.de(eq)) (x.id, '${x.etiqueta} · ${d.equipo(eq).nombre}', Icons.person_outline),
    ]);
    if (r == null) return;
    final jug = d.jugador(r)!;
    _avisar(s.anotarJugada(equipo: jug.equipo, jugada: j.id, autorId: jug.id));
  }

  /// Los jugadores de los dos equipos («equipo|id»), y al final «Otro jugador» de cada uno.
  List<(String, String, IconData?)> _deLosDos(IconData icono) {
    final d = s.datos!, a = s.actual!;
    final l = [
      for (final eq in [a.local, a.visitante])
        for (final x in _opciones(eq, icono)) ('$eq|${x.$1}', '${x.$2} · ${d.equipo(eq).nombre}', x.$3),
    ];
    return [...l.where((x) => !x.$1.endsWith('|_otro')), ...l.where((x) => x.$1.endsWith('|_otro'))];
  }

  /// Un jugador de cualquiera de los dos equipos: (id, equipo).
  Future<(String, int)?> _deCualquiera(String titulo) async {
    final r = await _elegir(titulo, _deLosDos(Icons.person_outline));
    if (r == null || !mounted) return null;
    final eq = int.parse(r.substring(0, r.indexOf('|')));
    final id = await _resolver(r.substring(r.indexOf('|') + 1), eq);
    return id == null ? null : (id, eq);
  }

  Widget _marcadorDeporte(DatosArbitro d, EncuentroArbitro e) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (d.porSets) {
      final sets = s.setsJugados();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(trf('Sets {l} – {v}', {'l': s.goles(e.local), 'v': s.goles(e.visitante)}),
              style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(spacing: 6, children: [
              for (final x in sets) Chip(label: Text('${x.$1}–${x.$2}'), visualDensity: VisualDensity.compact),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 190,
          child: Row(children: [
            Expanded(child: _Panel(equipo: d.equipo(e.local), goles: s.puntosSet(e.local), onTap: () => _punto(e.local))),
            const SizedBox(width: 10),
            Expanded(child: _Panel(equipo: d.equipo(e.visitante), goles: s.puntosSet(e.visitante), onTap: () => _punto(e.visitante))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(tr('Toca un equipo para apuntar un punto'),
              textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
      ]);
    }
    Widget columna(int eq) {
      final equipo = d.equipo(eq);
      final fondo = Color(equipo.color);
      final claro = fondo.computeLuminance() > 0.5;
      return Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
                color: fondo, borderRadius: BorderRadius.circular(20), border: claro ? Border.all(color: cs.outlineVariant) : null),
            child: Column(children: [
              // Dos líneas para todos: así los dos marcadores quedan a la misma altura
              SizedBox(
                height: 42,
                child: Center(
                  child: Text(equipo.nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: t.titleSmall?.copyWith(color: claro ? Colors.black87 : Colors.white, height: 1.2)),
                ),
              ),
              Text('${s.goles(eq)}',
                  style: t.displayMedium?.copyWith(fontWeight: FontWeight.w800, color: claro ? Colors.black87 : Colors.white)),
            ]),
          ),
          const SizedBox(height: 8),
          for (final j in d.puntuan)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FilledButton.tonal(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => _jugada(eq, j),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('+${j.valor}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  Text(tr(j.nombre), style: const TextStyle(fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
          if (d.puntuan.isEmpty)
            FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () => _jugada(eq, null),
              child: const Text('+1', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ),
        ]),
      );
    }

    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [columna(e.local), const SizedBox(width: 10), columna(e.visitante)]);
  }

  Future<void> _cambiarMinutos() async {
    final m = await _elegir(tr('Minutos por parte'), [
      for (final x in const [10, 15, 20, 25, 30, 35, 40, 45]) ('$x', '$x min', Icons.timer_outlined),
    ]);
    if (m != null) s.cambiarMinutosParte(int.parse(m));
  }

  Future<void> _enviar() async {
    final d = s.datos!;
    (int, int)? penaltis;
    if (d.torneo) {
      final a = s.actual!;
      // Eliminatoria empatada: quién gana el desempate
      if (s.hayQueDesempatar) {
        final l = await pedirNumero(context, trf('Desempate: {e}', {'e': d.equipo(a.local).nombre}), 0, max: 50);
        if (l == null || !mounted) return;
        final v = await pedirNumero(context, trf('Desempate: {e}', {'e': d.equipo(a.visitante).nombre}), 0, max: 50);
        if (v == null || !mounted) return;
        if (l == v) {
          mostrarError(context, tr('El desempate no puede acabar igualado'));
          return;
        }
        penaltis = (l, v);
      }
      if (s.mvp == null) {
        final r = await _elegir(tr('¿Quién ha sido el MVP?'), [
          ('_sin', tr('Sin MVP'), Icons.block),
          ..._deLosDos(Icons.star_outline),
        ]);
        if (r == null || !mounted) return;
        if (r != '_sin') {
          final eq = int.parse(r.substring(0, r.indexOf('|')));
          final id = await _resolver(r.substring(r.indexOf('|') + 1), eq);
          if (id == null || !mounted) return;
          s.elegirMvp(eq, id);
        }
      }
    }
    final resumen = [
      for (final e in d.encuentros.where((e) => s.seguidos.contains(e.n) || !s.variosEncuentros))
        '${d.equipo(e.local).nombre} ${s.goles(e.local, n: e.n)} – ${s.goles(e.visitante, n: e.n)} ${d.equipo(e.visitante).nombre}'
    ].join('\n');
    if (!await confirmar(
        context,
        tr('Terminar y enviar acta'),
        '$resumen${penaltis == null ? '' : ' (${penaltis.$1}-${penaltis.$2})'}\n\n${tr(d.torneo ? 'Se guardan el resultado y el acta de los dos equipos, y se avisa a los jugadores.' : d.oficial ? 'El resultado, los goles y las asistencias quedan fijados en el acta. Después, cada uno vota al mejor.' : 'Se envía como tu parte del acta. Después, cada uno vota al mejor.')}',
        accion: tr('Enviar'))) {
      return;
    }
    try {
      await s.enviar(penaltis: penaltis);
      if (d.torneo) {
        ref.invalidate(golesPartidoTorneoProvider(widget.partidoId));
      } else {
        ref.invalidate(partidoProvider(widget.partidoId));
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Acta enviada'))));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) mostrarError(context, SesionArbitro.mensaje(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final d = s.datos;
    final e = s.actual;
    Widget cuerpo;
    if (s.cargando) {
      cuerpo = const Cargando();
    } else if (d == null) {
      cuerpo = ErrorVista(s.error ?? tr('No se ha podido cargar el partido'), onRetry: s.cargar);
    } else if (e == null) {
      cuerpo = Vacio(tr('Faltan los encuentros: haz los equipos antes de arbitrar.'));
    } else {
      final ultimo = s.ultimo;
      cuerpo = ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        if (s.variosEncuentros)
          Wrap(spacing: 8, children: [
            for (final x in d.encuentros)
              ChoiceChip(
                label: Text('${x.n}. ${d.equipo(x.local).nombre} – ${d.equipo(x.visitante).nombre}'),
                selected: x.n == s.encuentro,
                onSelected: (_) => s.elegirEncuentro(x.n),
              ),
          ]),
        // Cronómetro
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(children: [
              Expanded(
                child: InkWell(
                  onTap: _cambiarMinutos,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_mmss(s.tiempo),
                        style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
                    Text(trf(d.esFutbol ? '{p}ª parte · {m} min' : 'Periodo {p} · {m} min', {'p': s.parte, 'm': s.minutosParte}),
                        style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                ),
              ),
              IconButton.filled(
                iconSize: 32,
                tooltip: tr(s.enMarcha ? 'Parar' : 'Empezar'),
                onPressed: s.arrancarOParar,
                icon: Icon(s.enMarcha ? Icons.pause : Icons.play_arrow),
              ),
              const SizedBox(width: 4),
              TextButton(onPressed: s.siguienteParte, child: Text(tr(d.esFutbol ? 'Siguiente parte' : 'Siguiente periodo'))),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        if (!d.esFutbol) _marcadorDeporte(d, e),
        // Marcador: un toque en un equipo = gol
        if (d.esFutbol) SizedBox(
          height: 190,
          child: Row(children: [
            Expanded(child: _Panel(equipo: d.equipo(e.local), goles: s.goles(e.local), onTap: () => _gol(e.local))),
            const SizedBox(width: 10),
            Expanded(child: _Panel(equipo: d.equipo(e.visitante), goles: s.goles(e.visitante), onTap: () => _gol(e.visitante))),
          ]),
        ),
        if (d.esFutbol) Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(tr('Toca un equipo para apuntar un gol'),
              textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
        if (!d.esFutbol || d.torneo) ...[
          if (d.otras.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final j in d.otras)
                  ActionChip(
                      avatar: switch (j.id) {
                        '_amarilla' => const Icon(Icons.square_rounded, size: 18, color: Color(0xFFF0B429)),
                        '_roja' => const Icon(Icons.square_rounded, size: 18, color: Color(0xFFD32F2F)),
                        '_portero' => const Icon(Icons.sports_handball, size: 18),
                        _ => const Icon(Icons.add, size: 18),
                      },
                      label: Text(tr(j.nombre)),
                      onPressed: () => _otra(j)),
              ]),
            ),
        ],
        if (d.sancionados.isNotEmpty)
          Card(
            color: AppColores.of(context).avisoClaro,
            child: ListTile(
              dense: true,
              leading: Icon(Icons.block, color: AppColores.of(context).aviso),
              title: Text(tr('Sancionados: no pueden jugar')),
              subtitle: Text([for (final x in d.sancionados) '${x.$1} (${d.equipo(x.$2).nombre})'].join(' · ')),
            ),
          ),
        if (ultimo != null)
          Card(
            color: cs.secondaryContainer,
            child: ListTile(
              leading: const Icon(Icons.history),
              title: Text(s.describir(ultimo)),
              subtitle: ultimo.minuto == null ? null : Text(trf('Minuto {m}', {'m': ultimo.minuto!})),
              trailing: TextButton.icon(onPressed: s.deshacer, icon: const Icon(Icons.undo), label: Text(tr('Deshacer'))),
            ),
          ),
        for (final x in s.delEncuentro.skip(1))
          ListTile(
            dense: true,
            leading: CircleAvatar(radius: 10, backgroundColor: Color(d.equipo(x.equipo).color)),
            title: Text(s.describir(x)),
            subtitle: x.minuto == null ? null : Text(trf('Minuto {m}', {'m': x.minuto!})),
            trailing: IconButton(
              tooltip: tr('Borrar'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirmar(context, tr('Borrar'), s.describir(x), accion: tr('Borrar'))) s.borrar(x);
              },
            ),
          ),
        if (s.pendientes > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Icon(Icons.cloud_off, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(trf('{n} sin subir: se guardan en el móvil y se suben al volver la cobertura.', {'n': s.pendientes}),
                    style: t.bodySmall),
              ),
            ]),
          ),
        if (!d.oficial)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
                tr('Lo que apuntes se envía como tu parte del acta. Si el admin te nombra árbitro, tu acta será la oficial.'),
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
      ]);
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('Modo árbitro')), actions: [
        // 0096: resumen con los goles y su minuto (también lo apuntado desde el reloj)
        if (d != null && e != null)
          IconButton(
            tooltip: tr('Compartir resumen'),
            icon: const Icon(Icons.share_outlined),
            onPressed: () => Share.share(s.resumen()),
          ),
      ]),
      body: cuerpo,
      bottomNavigationBar: d == null || e == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: s.enviando ? null : _enviar,
                  icon: s.enviando
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.flag_outlined),
                  label: Text(tr('Terminar y enviar acta')),
                ),
              ),
            ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.equipo, required this.goles, required this.onTap});
  final EquipoArbitro equipo;
  final int goles;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fondo = Color(equipo.color);
    final texto = fondo.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return Material(
      color: fondo,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(equipo.nombre,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: texto, fontSize: 18, fontWeight: FontWeight.w700, height: 1.15)),
          ),
          Text('$goles', style: TextStyle(color: texto, fontSize: 72, fontWeight: FontWeight.w900, height: 1.1)),
          Icon(Icons.add_circle_outline, color: texto.withValues(alpha: 0.7)),
        ]),
      ),
    );
  }
}

/// 0095: código de 8 cifras para entrar en el reloj con esta cuenta.
Future<void> vincularReloj(BuildContext context) async {
  String? codigo;
  Object? error;
  try {
    codigo = (await sb.rpc('reloj_codigo')) as String?;
  } catch (e) {
    error = e;
  }
  if (!context.mounted) return;
  if (codigo == null) {
    mostrarError(context, error ?? tr('No se ha podido crear el código'));
    return;
  }
  final t = Theme.of(context).textTheme;
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.watch_outlined),
      title: Text(tr('Vincular reloj')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Abre Pachanga Fantasy en el reloj y escribe este código:'), textAlign: TextAlign.center),
        const SizedBox(height: 16),
        SelectableText('${codigo!.substring(0, 4)} ${codigo.substring(4)}',
            style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 4)),
        const SizedBox(height: 12),
        Text(tr('Caduca en 10 minutos y solo sirve una vez.'), style: t.bodySmall, textAlign: TextAlign.center),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Hecho')))],
    ),
  );
}
