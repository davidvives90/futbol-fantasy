import 'dart:math';

import 'package:flutter/material.dart';
import '../../core/avatar.dart';
import 'package:flutter/services.dart';
import '../../core/compartir.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/partidos_repo.dart';
import '../fantasy/fantasy_providers.dart';
import 'balanceo.dart';
import 'revelar_equipos.dart';
import '../../core/equipaciones.dart';
import 'prediccion_card.dart';

/// Generador de equipos nivelados (admin) y vista de equipos (todos).
class EquiposTab extends ConsumerStatefulWidget {
  const EquiposTab({super.key, required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  @override
  ConsumerState<EquiposTab> createState() => _EquiposTabState();
}

class _EquiposTabState extends ConsumerState<EquiposTab> {
  final _rng = Random();
  List<Reparto> _opciones = [];
  int _opcion = 0;

  /// Equipos en edición (copia mutable del reparto elegido).
  List<List<JugadorBalanceo>>? _equipos;
  bool _guardando = false;
  bool _propuestaAuto = false;

  /// Capitanes fijos en su equipo: miembroId → índice de equipo (0-based). Se actualiza en cada build.
  Map<String, int> _fijos = const {};

  /// Elección por turnos (capitanes): jugadores que quedan por elegir. null = no se está eligiendo.
  List<JugadorBalanceo>? _pool;

  int get _k => widget.partido.numEquipos;

  /// Construye los jugadores del algoritmo a partir de confirmados + rendimiento.
  /// [mercado]: rating R (0–100) del mercado Fantasy (encuesta + rendimiento). Si existe para un jugador
  /// tiene prioridad; si no, se usa la fórmula de rendimiento de `calcularRatings`.
  /// [porteria]: habilidad bajo palos 0–100 de la encuesta (vacío si no hay encuesta).
  List<JugadorBalanceo> _jugadores(List<Inscripcion> conf, Map<String, Miembro> miembros, List<Rendimiento> rend,
      Map<String, double> mercado, Map<String, double> porteria) {
    final porId = {for (final r in rend) r.miembroId: r};
    // Con encuesta cerrada, v_rating_balanceo da un rating 0–100 para todos: se usa para todos los
    // convocados (50 si faltara alguno) y no se mezcla con la fórmula normalizada de rendimiento.
    final ratings = mercado.isNotEmpty
        ? {for (final i in conf) i.miembroId: mercado[i.miembroId] ?? 50.0}
        : _ratingsRendimiento(conf, porId);
    return [
      for (final i in conf)
        JugadorBalanceo(
          id: i.miembroId,
          nombre: miembros[i.miembroId]?.nombre ?? '…',
          rating: ratings[i.miembroId] ?? 50,
          habilidadPortero: porteria[i.miembroId],
          posicion: widget.mi.liga.esFutbol ? null : miembros[i.miembroId]?.posiciones.firstOrNull,
        ),
    ];
  }

  /// Sin mercado: fórmula de rendimiento normalizada a 0–100 entre los convocados.
  Map<String, double> _ratingsRendimiento(List<Inscripcion> conf, Map<String, Rendimiento> porId) {
    return calcularRatings({
      for (final i in conf)
        i.miembroId: () {
          final r = porId[i.miembroId];
          return MetricasJugador(
            partidos: r?.partidos ?? 0,
            puntosMedia: r?.puntosMedia,
            notaMedia: r?.notaMedia,
            golesPartido: r?.golesPartido,
          );
        }(),
    });
  }

  /// 0062: true si este admin está cambiando los equipos a propósito (no es solo la propuesta automática).
  bool _manual = false;

  void _generar(List<JugadorBalanceo> js, {bool manual = false}) {
    _manual = manual;
    final opciones = balancear(js, _k, rng: _rng, fijos: _fijos);
    final elegido = elegirConVariedad(opciones, rng: _rng);
    setState(() {
      _opciones = opciones;
      _opcion = opciones.indexOf(elegido);
      _equipos = [for (final e in elegido.equipos) [...e]];
      _pool = null;
    });
  }

  /// Empieza la elección por turnos: cada capitán en su equipo y el resto por elegir.
  void _empezarTurnos(List<JugadorBalanceo> js) {
    setState(() {
      _opciones = [];
      _equipos = List.generate(_k, (e) => [for (final j in js) if (_fijos[j.id] == e) j]);
      _pool = [for (final j in js) if (!_fijos.containsKey(j.id)) j]..sort((a, b) => compararNombres(a.nombre, b.nombre));
    });
  }

  /// Equipo al que le toca elegir: el que tiene menos jugadores (a igualdad, el de número más bajo).
  int get _turno {
    final eq = _equipos!;
    var t = 0;
    for (var e = 1; e < eq.length; e++) {
      if (eq[e].length < eq[t].length) t = e;
    }
    return t;
  }

  void _elegir(JugadorBalanceo j) {
    _manual = true;
    setState(() {
      _equipos![_turno].add(j);
      _pool!.remove(j);
      if (_pool!.isEmpty) _pool = null;
    });
  }

  void _otraOpcion() {
    if (_opciones.length < 2) return;
    _manual = true;
    setState(() {
      _opcion = (_opcion + 1) % _opciones.length;
      _equipos = [for (final e in _opciones[_opcion].equipos) [...e]];
    });
  }

  void _mover(JugadorBalanceo j, int destino) {
    _manual = true;
    setState(() {
      for (final e in _equipos!) {
        e.removeWhere((x) => x.id == j.id);
      }
      _equipos![destino].add(j);
    });
  }

  Future<void> _confirmar() async {
    final equipos = _equipos;
    if (equipos == null) return;
    setState(() => _guardando = true);
    final ok = await ejecutar(
      context,
      () => PartidosRepo.guardarEquipos(widget.partido.id, Reparto(equipos, 0).asignacion,
          numEquipos: widget.partido.numEquipos),
      ok: 'Equipos confirmados',
    );
    if (!mounted) return;
    setState(() {
      _guardando = false;
      if (ok) {
        _equipos = null; // se muestran los guardados y el resultado esperado
        _pool = null;
        _manual = false;
      }
    });
    if (ok) ref.invalidate(prediccionProvider(widget.partido.id));
  }

  @override
  Widget build(BuildContext context) {
    final conv = ref.watch(convocatoriaProvider(widget.partido.id)).valueOrNull;
    final miembros = ref.watch(miembrosPorIdProvider(widget.mi.liga.id));
    final rend = ref.watch(rendimientoProvider(widget.mi.liga.id));
    final mercado = ref.watch(ratingsMercadoProvider(widget.mi.liga.id));
    if (conv == null || (rend.isLoading && !rend.hasValue) || (mercado.isLoading && !mercado.hasValue)) return const Cargando();

    // 0042: juegan los que ocupan plaza (confirmados, fijos sin confirmar y en duda)
    final conf = conv.where((i) => i.estado.ocupaPlaza).toList();
    final liga = widget.mi.liga;
    final capitanes = conf.where((i) => i.capitan).toList();
    final soyCapitan = capitanes.any((i) => i.miembroId == widget.mi.yo.id);
    final porteria = ref.watch(habilidadPorteriaProvider(widget.mi.liga.id)).valueOrNull ?? const <String, double>{};
    final js = _jugadores(conf, miembros, rend.valueOrNull ?? const [], mercado.valueOrNull ?? const {}, porteria);
    // Hace los equipos el admin o, en ligas con capitanes, los capitanes del partido
    final editable = widget.partido.estado.antesDeJugar && (widget.mi.soyAdmin || (liga.conCapitanes && soyCapitan));

    // Capitanes fijos en su equipo (al nombrarlos ya se les asigna uno)
    _fijos = {
      for (final i in capitanes)
        if (i.equipo != null && i.equipo! >= 1 && i.equipo! <= _k) i.miembroId: i.equipo! - 1,
    };

    // Equipos ya guardados en la base de datos. Solo cuentan como hechos si el partido tiene los equipos
    // hechos o todos tienen equipo: con capitanes recién nombrados solo ellos tienen equipo.
    final guardados = <List<JugadorBalanceo>>[
      for (var e = 1; e <= _k; e++) [for (final j in js) if (conf.firstWhere((i) => i.miembroId == j.id).equipo == e) j],
    ];
    final sinEquipo = [for (final j in js) if (!guardados.any((e) => e.contains(j))) j];
    final hayGuardados = guardados.any((e) => e.isNotEmpty) &&
        (widget.partido.estado == EstadoPartido.equipos_hechos || sinEquipo.isEmpty);
    // 0062: si otro admin ya los confirmó, la propuesta automática de este móvil se descarta: no hace falta confirmar dos veces
    if (hayGuardados && _equipos != null && !_manual && _pool == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_manual) setState(() => _equipos = null);
      });
    }
    final mostrar = (hayGuardados && !_manual && _pool == null) ? guardados : (_equipos ?? (hayGuardados ? guardados : null));
    // 0071: equipos recién confirmados → se revelan con suspense (una vez por partido; no a quien los confirmó)
    if (hayGuardados &&
        liga.revelarEquipos &&
        widget.partido.estado == EstadoPartido.equipos_hechos &&
        widget.partido.equiposPor != widget.mi.yo.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          revelarEquiposUnaVez(context, widget.partido.id, [for (final e in guardados) [for (final j in e) j.nombre]]);
        }
      });
    }

    if (conf.length < _k * 2) {
      return Vacio(trf('Hacen falta al menos {a} confirmados para hacer equipos (hay {b}).', {'a': _k * 2, 'b': conf.length}),
          icono: Icons.group_off);
    }

    // Lista completa y sin equipos: la app propone unos equilibrados sola; el admin solo confirma
    if (editable && widget.mi.soyAdmin && liga.modoEquipos == 'admin' && mostrar == null && !_propuestaAuto &&
        conf.length >= widget.partido.plazas) {
      _propuestaAuto = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _equipos == null) _generar(js);
      });
    }

    String nombre(String id) => miembros[id]?.nombre ?? '…';
    final cs = Theme.of(context).colorScheme;
    final conTarjetas = liga.tarjetasActivas && !widget.partido.estado.antesDeJugar;
    return ListView(padding: const EdgeInsets.all(16), children: [
      // Capitanes (ligas con capitanes): quiénes son y, para el admin, sortearlos o elegirlos
      if (liga.conCapitanes)
        Card(
          color: soyCapitan ? cs.primaryContainer : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.military_tech_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    capitanes.isEmpty
                        ? tr('Aún no hay capitanes')
                        : trf('Capitanes: {c}', {
                            'c': capitanes.map((i) => '${nombre(i.miembroId)} (${nombreEquipo(context, i.equipo ?? 1)})').join(', ')
                          }),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ]),
              if (soyCapitan && widget.partido.estado.antesDeJugar)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Tx('Eres capitán: haz los equipos, confírmalos y pásalos al grupo.', style: Theme.of(context).textTheme.bodySmall),
                ),
              if (widget.mi.soyAdmin && widget.partido.estado.antesDeJugar)
                Wrap(spacing: 8, children: [
                  TextButton.icon(
                    icon: const Icon(Icons.casino_outlined),
                    label: Tx(capitanes.isEmpty ? 'Sortear capitanes' : 'Volver a sortear'),
                    onPressed: () => ejecutar(context, () => PartidosRepo.sortearCapitanes(widget.partido.id),
                        ok: 'Capitanes avisados'),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.how_to_reg_outlined),
                    label: const Tx('Elegir capitanes'),
                    onPressed: () => _elegirCapitanes(context, conf, nombre),
                  ),
                ]),
            ]),
          ),
        ),
      if (editable && _equipos != null && _pool == null && _opciones.isNotEmpty && !hayGuardados)
        Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Row(children: [
              Icon(Icons.auto_awesome),
              SizedBox(width: 10),
              Expanded(child: Tx('Propuesta de equipos equilibrados. Si te parecen bien, pulsa «Confirmar equipos».')),
            ]),
          ),
        ),
      // 0091: acciones arriba, ordenadas y del mismo tamaño: la principal a lo ancho y las demás debajo, a partes iguales
      // Con los equipos ya confirmados, lo principal es compartirlos; rehacerlos va al final
      if (editable && !(hayGuardados && _equipos == null)) ...[
        SizedBox(
          height: 48,
          child: FilledButton.icon(
            onPressed: () => _generar(js, manual: true),
            icon: const Icon(Icons.auto_awesome),
            label: Tx(mostrar == null ? 'Generar equipos' : 'Volver a generar'),
          ),
        ),
        if ((liga.conCapitanes && _fijos.length >= _k) || _opciones.length > 1) ...[
          const SizedBox(height: 8),
          Row(children: [
            if (liga.conCapitanes && _fijos.length >= _k)
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: () => _empezarTurnos(js),
                    icon: const Icon(Icons.front_hand_outlined, size: 18),
                    label: const Tx('Elegir por turnos'),
                  ),
                ),
              ),
            if (liga.conCapitanes && _fijos.length >= _k && _opciones.length > 1) const SizedBox(width: 8),
            if (_opciones.length > 1)
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: _otraOpcion,
                    icon: const Icon(Icons.shuffle, size: 18),
                    label: const Tx('Otra opción'),
                  ),
                ),
              ),
          ]),
        ],
        const SizedBox(height: 12),
      ],
      if (editable && _pool != null && _equipos != null) ...[
        const SizedBox(height: 12),
        Card(
          color: cs.primaryContainer,
          child: ListTile(
            leading: const Icon(Icons.front_hand_outlined),
            title: Text(trf('Elige {e}', {'e': nombreEquipo(context, _turno + 1)})),
            subtitle: Text([
              for (final i in capitanes)
                if (_fijos[i.miembroId] == _turno) nombre(i.miembroId),
            ].join(', ')),
          ),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final j in _pool!)
            ActionChip(
              avatar: const Icon(Icons.person_add_alt_1, size: 18),
              label: Text('${j.nombre} · ${j.rating.round()}'),
              onPressed: () => _elegir(j),
            ),
        ]),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() {
            _pool = null;
            _equipos = null;
          }),
          child: const Tx('Cancelar'),
        ),
      ],
      if (mostrar == null)
        Padding(
          padding: const EdgeInsets.only(top: 32),
          child: Vacio(
            switch (liga.modoEquipos) {
              'capitanes' => 'Los capitanes harán los equipos cuando la lista esté cerrada.',
              'automatico' => 'Se harán solos, equilibrados, cuando la lista esté cerrada.',
              _ => 'El administrador los hará equilibrados con las estadísticas de cada uno.',
            },
            titulo: 'Equipos por hacer',
            icono: Icons.groups_2_outlined,
          ),
        )
      else ...[
        // 0062: quién los confirmó (cualquier admin puede hacerlo solo; vale el primero)
        if (hayGuardados && _equipos == null && widget.partido.equiposEn != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Icon(Icons.verified_outlined, size: 18, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  trf('Equipos confirmados por {n} · {h}', {
                    'n': widget.partido.equiposPor == null ? tr('la app') : nombre(widget.partido.equiposPor!),
                    'h': fechaCorta(widget.partido.equiposEn!.toLocal()),
                  }),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ]),
          ),
        if (hayGuardados && _equipos == null) ...[
          BotonPrincipal(
            texto: 'Compartir los equipos',
            icono: Icons.share,
            onPressed: () =>
                compartirTexto(context, textoEquipos(liga: liga, partido: widget.partido, lista: conv, nombre: nombre)),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 18),
            label: const Tx('Copiar'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(
                  text: textoEquipos(liga: liga, partido: widget.partido, lista: conv, nombre: nombre)));
              if (context.mounted) mostrarOk(context, 'Copiados: pégalos en el grupo');
            },
          ),
        ],
        const SizedBox(height: 8),
        if (hayGuardados && _equipos == null) PrediccionCard(partido: widget.partido, mi: widget.mi),
        _BarraEquilibrio(equipos: mostrar),
        const SizedBox(height: 12),
        for (var e = 0; e < mostrar.length; e++)
          _TarjetaEquipo(
            numero: e + 1,
            jugadores: mostrar[e],
            numEquipos: mostrar.length,
            onMover: editable && _equipos != null ? _mover : null,
            miembros: miembros,
            // 0092: tarjetas del partido (cuando ya se ha jugado y la liga las usa)
            tarjetas: conTarjetas ? (ref.watch(tarjetasPartidoProvider(widget.partido.id)).valueOrNull ?? const {}) : null,
            onTarjetas: conTarjetas && widget.mi.soyAdmin ? (j) => _ponerTarjetas(j) : null,
          ),
        if (editable && _equipos != null && _pool == null) ...[
          const SizedBox(height: 8),
          const Tx('Toca un jugador para moverlo a otro equipo.'),
          const SizedBox(height: 12),
          FilledButton(onPressed: _guardando ? null : _confirmar, child: const Tx('Confirmar equipos')),
        ],
        if (editable && _equipos == null && hayGuardados) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => setState(() {
                  _manual = true;
                  _equipos = [for (final e in guardados) [...e]];
                  // Los que se apuntaron después de hacer los equipos van al equipo con menos gente
                  for (final j in sinEquipo) {
                    var t = 0;
                    for (var e = 1; e < _equipos!.length; e++) {
                      if (_equipos![e].length < _equipos![t].length) t = e;
                    }
                    _equipos![t].add(j);
                  }
                }),
                child: const Tx('Ajustar a mano', textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _generar(js, manual: true),
                child: const Tx('Volver a generar', textAlign: TextAlign.center),
              ),
            ),
          ]),
        ],
      ],
    ]);
  }
}

/// 0092: el admin apunta las tarjetas de un jugador en este partido.
extension _Tarjetas on _EquiposTabState {
  Future<void> _ponerTarjetas(JugadorBalanceo j) async {
    final actual = ref.read(tarjetasPartidoProvider(widget.partido.id)).valueOrNull?[j.id];
    var am = actual?.amarillas ?? 0;
    var roja = actual?.roja ?? false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(trf('Tarjetas de {n}', {'n': j.nombre})),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Icon(Icons.crop_portrait, color: Color(0xFFF9C80E)),
              const SizedBox(width: 8),
              Expanded(child: Tx('Amarillas')),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('0')),
                  ButtonSegment(value: 1, label: Text('1')),
                  ButtonSegment(value: 2, label: Text('2')),
                ],
                selected: {am},
                onSelectionChanged: (v) => set(() {
                  am = v.first;
                  if (am == 2) roja = true;
                }),
              ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.crop_portrait, color: Color(0xFFD32F2F)),
              title: const Tx('Roja'),
              subtitle: am == 2 ? const Tx('Dos amarillas son roja') : null,
              value: roja,
              onChanged: am == 2 ? null : (v) => set(() => roja = v),
            ),
            if (roja && widget.mi.liga.sancionRoja > 0)
              Text(trf(widget.mi.liga.sancionRoja == 1 ? 'Sancionado {n} partido' : 'Sancionado {n} partidos',
                  {'n': widget.mi.liga.sancionRoja})),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Guardar')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    if (await ejecutar(context, () => PartidosRepo.ponerTarjetas(widget.partido.id, j.id, am, roja), ok: 'Guardado')) {
      ref.invalidate(tarjetasPartidoProvider(widget.partido.id));
      ref.invalidate(sancionesProvider(widget.mi.liga.id));
    }
  }
}

/// El admin elige a los capitanes: se reparten por equipos en el orden en que se marcan.
extension _Capitanes on _EquiposTabState {
  Future<void> _elegirCapitanes(BuildContext context, List<Inscripcion> conf, String Function(String) nombre) async {
    final n = widget.partido.numEquipos * widget.mi.liga.capitanesPorEquipo;
    final elegidos = <String>[for (final i in conf) if (i.capitan) i.miembroId];
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(trf('Marca {n} capitanes', {'n': n}), style: Theme.of(c).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final i in conf)
                  CheckboxListTile(
                    value: elegidos.contains(i.miembroId),
                    title: Text(nombre(i.miembroId)),
                    subtitle: elegidos.contains(i.miembroId)
                        ? Text(nombreEquipo(context, elegidos.indexOf(i.miembroId) % widget.partido.numEquipos + 1))
                        : null,
                    onChanged: (v) => set(() {
                      if (v == true && elegidos.length < n) {
                        elegidos.add(i.miembroId);
                      } else {
                        elegidos.remove(i.miembroId);
                      }
                    }),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: elegidos.isEmpty ? null : () => Navigator.pop(c, true),
                  child: const Tx('Guardar capitanes'),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await ejecutar(
      context,
      () => PartidosRepo.asignarCapitanes(widget.partido.id, {
        for (var k = 0; k < elegidos.length; k++) elegidos[k]: k % widget.partido.numEquipos + 1,
      }),
      ok: 'Capitanes avisados',
    );
  }
}

class _BarraEquilibrio extends StatelessWidget {
  const _BarraEquilibrio({required this.equipos});
  final List<List<JugadorBalanceo>> equipos;

  @override
  Widget build(BuildContext context) {
    final r = Reparto(equipos, costeReparto(equipos));
    final sumas = r.sumas;
    final total = sumas.fold<double>(0, (a, b) => a + b);
    final dif = r.diferenciaPct;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        clipBehavior: Clip.antiAlias,
        // Con borde: un equipo blanco no se veía sobre el fondo claro
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(6)),
        child: Row(children: [
          for (var i = 0; i < sumas.length; i++)
            Expanded(
              flex: max(1, (1000 * (total == 0 ? 1 : sumas[i] / total)).round()),
              child: Container(height: 12, color: colorEquipo(context, i + 1)),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      Text(
        '${[for (var i = 0; i < sumas.length; i++) '${nombreEquipo(context, i + 1)} ${sumas[i].toStringAsFixed(0)}'].join(' · ')}'
        '  —  ${trf('diferencia {n} %', {'n': decimal(dif, 1)})}',
        style: AppTheme.tabular(Theme.of(context).textTheme.bodyMedium)?.copyWith(
          fontWeight: FontWeight.w600,
          color: dif < 5
              ? AppColores.of(context).exito
              : AppColores.of(context).aviso,
        ),
      ),
    ]);
  }
}

class _TarjetaEquipo extends StatelessWidget {
  const _TarjetaEquipo({
    required this.numero,
    required this.jugadores,
    required this.numEquipos,
    this.onMover,
    this.miembros = const {},
    this.tarjetas,
    this.onTarjetas,
  });
  final int numero, numEquipos;
  final List<JugadorBalanceo> jugadores;
  final void Function(JugadorBalanceo, int destino)? onMover;
  final Map<String, Miembro> miembros;
  final Map<String, ({int amarillas, bool roja})>? tarjetas;
  final void Function(JugadorBalanceo)? onTarjetas;

  @override
  Widget build(BuildContext context) {
    final color = colorEquipo(context, numero);
    final colorTexto = colorTextoEquipo(context, numero);
    final ordenados = [...jugadores]..sort((a, b) => b.rating.compareTo(a.rating));
    return Card(
      shape: RoundedRectangleBorder(side: BorderSide(color: colorTexto, width: 2), borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              EtiquetaEquipo(numero, estilo: Theme.of(context).textTheme.titleMedium),
              Text(trf('  ·  {a} jugadores', {'a': jugadores.length}), style: Theme.of(context).textTheme.bodyMedium),
            ]),
          ),
          for (final j in ordenados)
            ListTile(
              dense: true,
              leading: miembros[j.id] == null
                  ? Icon(Icons.person, color: colorTexto)
                  : AvatarMiembro(
                      miembros[j.id],
                      radio: 16,
                      dorsal: true,
                      amarillas: tarjetas?[j.id]?.amarillas ?? 0,
                      roja: tarjetas?[j.id]?.roja ?? false,
                    ),
              title: Text(j.nombre),
              trailing: onTarjetas == null
                  ? Text(j.rating.toStringAsFixed(0))
                  : IconButton(
                      tooltip: tr('Tarjetas'),
                      icon: const Icon(Icons.style_outlined),
                      onPressed: () => onTarjetas!(j),
                    ),
              onTap: onMover == null
                  ? null
                  : () async {
                      final destino = await showDialog<int>(
                        context: context,
                        builder: (c) => SimpleDialog(
                          title: Text(trf('Mover a {a}', {'a': j.nombre})),
                          children: [
                            for (var e = 0; e < numEquipos; e++)
                              if (e != numero - 1)
                                SimpleDialogOption(
                                  onPressed: () => Navigator.pop(c, e),
                                  child: EtiquetaEquipo(e + 1),
                                ),
                          ],
                        ),
                      );
                      if (destino != null) onMover!(j, destino);
                    },
            ),
        ]),
      ),
    );
  }
}
