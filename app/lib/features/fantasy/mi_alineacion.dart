import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/avatar.dart';
import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/info.dart';
import '../../core/theme.dart';
import '../../core/ui.dart' hide mostrarAyuda;
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/providers.dart';
import 'acciones_ficha.dart';
import 'alineacion_logica.dart';
import 'fantasy_providers.dart';
import 'tarjetas_jugador.dart';
import 'widgets_fantasy.dart';

/// 0131: el equipo en una sola vista. Arriba, el campo solo con los alineados (y los huecos); debajo, todos mis
/// jugadores con «Alineado», «Suplente» o «No alineado». Al tocar a uno se abre su hoja con todo lo que puedes hacer.
/// La alineación se guarda en cada cambio y se mantiene para los partidos siguientes.
class MiAlineacionVista extends ConsumerStatefulWidget {
  const MiAlineacionVista({super.key, required this.mi, required this.partido, required this.plantilla});
  final MiLiga mi;
  final Partido? partido;
  final List<JugadorPlantilla> plantilla;

  @override
  ConsumerState<MiAlineacionVista> createState() => _MiAlineacionVistaState();
}

class _MiAlineacionVistaState extends ConsumerState<MiAlineacionVista> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final mi = widget.mi, partido = widget.partido;
    final ligaId = mi.liga.id;
    final p = mi.liga.fantasy;
    final miembros = ref.watch(miembrosPorIdProvider(ligaId));
    final resumen = ref.watch(resumenFantasyProvider(ligaId)).valueOrNull ?? const <String, ResumenFantasy>{};
    final abierto = ref.watch(mercadoAbiertoProvider(ligaId)).valueOrNull ?? false;
    final reglas = ref.watch(reglasLigaProvider((deporte: mi.liga.deporte, cambios: mi.liga.reglasDeporte)));
    final conv = partido == null ? const <Inscripcion>[] : ref.watch(convocatoriaProvider(partido.id)).valueOrNull ?? const <Inscripcion>[];
    final estado = {for (final i in conv) i.miembroId: i.estado};
    final carga = partido == null ? null : ref.watch(miAlineacionProvider(partido.id));
    final a = carga?.valueOrNull ?? const MiAlineacion();
    final porId = {for (final j in widget.plantilla) j.jugadorId: j};
    final tam = partido == null ? 0 : partido.plazas ~/ partido.numEquipos;
    final bloqueada = partido != null && !DateTime.now().isBefore(p.cierre(partido.fechaHora));
    final propias = widget.plantilla.where((j) => j.propia).length;
    final titulares = [for (final id in a.titulares.keys) if (porId.containsKey(id)) id];
    final bonus = p.bonusRoles && p.tactica ? ref.watch(reglasRolProvider(ligaId)).valueOrNull ?? const <String, double>{} : const <String, double>{};

    // Primero los alineados, luego los suplentes y después el resto, de más a menos puntos
    double puntos(String id) => resumen[id]?.total ?? -1;
    int grupo(String id) => a.esTitular(id) ? 0 : (a.esSuplente(id) ? 1 : 2);
    final lista = [...widget.plantilla]..sort((x, y) {
        final g = grupo(x.jugadorId).compareTo(grupo(y.jugadorId));
        return g != 0 ? g : puntos(y.jugadorId).compareTo(puntos(x.jugadorId));
      });

    void abrir(String id) => mostrarHojaJugador(context, mi: mi, partido: partido, jugadorId: id);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (partido == null)
        const Card(child: ListTile(leading: Icon(Icons.event_busy), title: Tx('No hay ningún partido convocado para alinear.')))
      else ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trf('Alineación {a}/{b}', {'a': titulares.length, 'b': tam}), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                Text(
                  bloqueada
                      ? trf('Cerrada desde {f}', {'f': fechaHora(p.cierre(partido.fechaHora))})
                      : trf('Próximo partido: {f} · cambios hasta {h}', {
                          'f': fechaHora(partido.fechaHora),
                          'h': DateUtils.isSameDay(p.cierre(partido.fechaHora).toLocal(), partido.fechaHora.toLocal())
                              ? horaCorta(p.cierre(partido.fechaHora))
                              : fechaHora(p.cierre(partido.fechaHora)),
                        }),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ]),
            ),
            if (bloqueada) Icon(Icons.lock, size: 20, color: cs.onSurfaceVariant),
            const InfoBoton(Ayuda.alineacion),
          ]),
        ),
        if (carga!.hasError && !carga.hasValue)
          ErrorVista(carga.error!, onRetry: () => ref.invalidate(miAlineacionProvider(partido.id)))
        else if (!carga.hasValue)
          const SizedBox(height: 180, child: Cargando())
        else
          _Campo(
            deporte: mi.liga.deporte,
            reglas: reglas,
            huecos: (tam - titulares.length).clamp(0, 15),
            tactica: p.tactica,
            onHueco: bloqueada ? null : () => _elegirParaHueco(partido, lista, a, tam),
            jugadores: [
              for (final id in titulares)
                (
                  miembro: miembros[id],
                  id: id,
                  precio: porId[id]!.precio,
                  ultimos: resumen[id]?.ultimos.firstOrNull?.total,
                  rol: a.titulares[id]!,
                  capitan: p.capitanActivo && a.capitan == id,
                  ariete: p.arieteActivo && a.ariete == id,
                  aviso: _avisoConvocatoria(estado[id], conv.isNotEmpty),
                ),
            ],
            onJugador: abrir,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
          child: Text(
              titulares.length < tam
                  ? tr('Los huecos los llenan tus suplentes y, después, tus mejores jugadores.')
                  : tr('Se mantiene para los próximos partidos hasta que la cambies.'),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
        if (bonus.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: LeyendaBonusRoles(bonus: bonus)),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(trf('Mis jugadores {a}/{b}', {'a': propias, 'b': p.maxPlantilla}),
                  style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              if (!abierto)
                Row(children: [
                  Icon(Icons.lock_clock, size: 16, color: cs.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Flexible(child: Tx('Mercado cerrado hasta que se calculen los puntos', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant))),
                ]),
            ]),
          ),
          PopupMenuButton<(String, String)>(
            tooltip: tr('Ayuda del Fantasy'),
            icon: const Icon(Icons.help_outline),
            onSelected: (a) => mostrarAyuda(context, a),
            itemBuilder: (_) => [
              PopupMenuItem(value: Ayuda.clausula, child: const Tx('Cláusula')),
              if (p.cesionesActivas) PopupMenuItem(value: Ayuda.cesion, child: const Tx('Cesión')),
              PopupMenuItem(value: Ayuda.valorMercado, child: const Tx('Valor de mercado')),
              PopupMenuItem(value: Ayuda.fichas, child: const Tx('Copias de cada jugador')),
              PopupMenuItem(value: Ayuda.rolesBonus, child: const Tx('Bonus por rol')),
              PopupMenuItem(value: Ayuda.multiplicadorInvitado, child: const Tx('Invitados')),
            ],
          ),
        ]),
      ),
      if (widget.plantilla.isEmpty)
        const Padding(padding: EdgeInsets.all(16), child: Tx('Aún no tienes jugadores. Ficha en la pestaña Mercado.'))
      else
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (i, j) in lista.indexed) ...[
              if (i > 0) const Divider(height: 1, indent: 68),
              _Fila(
                miembro: miembros[j.jugadorId],
                jugador: j,
                puntos: resumen[j.jugadorId]?.total,
                aviso: partido == null ? null : _avisoConvocatoria(estado[j.jugadorId], conv.isNotEmpty),
                va: estado[j.jugadorId] == EstadoInscripcion.confirmado,
                situacion: partido == null || carga?.hasValue != true ? null : grupo(j.jugadorId),
                onTap: () => abrir(j.jugadorId),
              ),
            ],
          ]),
        ),
    ]);
  }

  /// Hueco libre: se elige a quién alinear entre los que no están.
  Future<void> _elegirParaHueco(Partido partido, List<JugadorPlantilla> lista, MiAlineacion a, int tam) async {
    final miembros = ref.read(miembrosPorIdProvider(widget.mi.liga.id));
    final libres = [for (final j in lista) if (!a.esTitular(j.jugadorId) && j.alineable) j.jugadorId];
    final id = await _elegirJugador(context, titulo: tr('¿A quién alineas?'), ids: libres, miembros: miembros,
        vacio: tr('No te quedan jugadores sin alinear. Ficha en la pestaña Mercado.'));
    if (id == null || !mounted) return;
    await guardarAlineacion(context, ref, widget.mi, partido, a.alinear(id));
  }
}

/// null si va (o aún no se sabe nada de la convocatoria).
String? _avisoConvocatoria(EstadoInscripcion? e, bool hayLista) => switch (e) {
      EstadoInscripcion.confirmado || EstadoInscripcion.pendiente => null,
      EstadoInscripcion.duda => tr('en duda'),
      EstadoInscripcion.baja => tr('no va'),
      EstadoInscripcion.espera => tr('en lista de espera'),
      null => hayLista ? tr('no apuntado') : null,
    };

/// Ordena la alineación (roles, suplentes) y la guarda. Devuelve true si ha ido bien.
/// [evitar]: el que se acaba de quitar no vuelve como suplente si hay otro.
Future<bool> guardarAlineacion(BuildContext context, WidgetRef ref, MiLiga mi, Partido partido, MiAlineacion nueva, {String? evitar}) async {
  final k = (ligaId: mi.liga.id, miembroId: mi.yo.id);
  final plantilla = ref.read(miPlantillaProvider(k)).valueOrNull ?? const <JugadorPlantilla>[];
  final resumen = ref.read(resumenFantasyProvider(mi.liga.id)).valueOrNull ?? const <String, ResumenFantasy>{};
  final ids = [for (final j in plantilla) if (j.alineable) j.jugadorId]
    ..sort((a, b) => a == evitar ? 1 : (b == evitar ? -1 : (resumen[b]?.total ?? -1).compareTo(resumen[a]?.total ?? -1)));
  final lista = nueva.ordenada(
      alineables: ids.toSet(), porPuntos: ids, numSuplentes: mi.liga.fantasy.suplentes, tactica: mi.liga.fantasy.tactica);
  HapticFeedback.selectionClick();
  return ejecutar(context, () => ref.read(miAlineacionProvider(partido.id).notifier).guardar(lista));
}

Future<String?> _elegirJugador(BuildContext context,
        {required String titulo, required List<String> ids, required Map<String, Miembro> miembros, required String vacio}) =>
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.75),
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(titulo, style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            ),
            if (ids.isEmpty) Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), child: Text(vacio)),
            for (final id in ids)
              ListTile(
                leading: AvatarMiembro(miembros[id]),
                title: Text(miembros[id]?.nombre ?? '…'),
                onTap: () => Navigator.pop(c, id),
              ),
          ]),
        ),
      ),
    );

/// Un jugador de la plantilla: valor, puntos, si viene y su etiqueta.
class _Fila extends StatelessWidget {
  const _Fila({required this.miembro, required this.jugador, required this.puntos, required this.aviso, required this.va, required this.situacion, required this.onTap});
  final Miembro? miembro;
  final JugadorPlantilla jugador;
  final double? puntos;
  final String? aviso;
  final bool va;

  /// 0 alineado · 1 suplente · 2 no alineado · null sin partido
  final int? situacion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final j = jugador;
    final ambar = AppColores.of(context).aviso;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(children: [
          AvatarMiembro(miembro, radio: 22, dorsal: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(miembro?.nombre ?? '…', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: [
                    millones(j.precio),
                    if (puntos != null) trf('{x} pts', {'x': puntos!.round()}),
                    if (va) tr('va'),
                  ].join(' · ')),
                  if (aviso != null) TextSpan(text: ' · $aviso', style: TextStyle(color: ambar, fontWeight: FontWeight.w700)),
                  if (j.cedidaAMi) TextSpan(text: ' · ${tr('cedido a ti')}'),
                  if (j.cedidaAOtro) TextSpan(text: ' · ${tr('cedida')}'),
                  if (j.noHabitual) TextSpan(text: ' · ${tr('invitado')}'),
                ]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ]),
          ),
          if (situacion != null) ...[const SizedBox(width: 8), EtiquetaAlineacion(situacion!)],
        ]),
      ),
    );
  }
}

class EtiquetaAlineacion extends StatelessWidget {
  const EtiquetaAlineacion(this.situacion, {super.key});
  final int situacion;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (texto, fondo, color, borde) = switch (situacion) {
      0 => ('Alineado', cs.primary, cs.onPrimary, cs.primary),
      1 => ('Suplente', cs.secondaryContainer, cs.onSecondaryContainer, cs.secondaryContainer),
      _ => ('No alineado', Colors.transparent, cs.onSurfaceVariant, cs.outline),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: fondo, border: Border.all(color: borde), borderRadius: BorderRadius.circular(999)),
      child: Text(tr(texto), style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w800)),
    );
  }
}

/// Todo sobre un jugador tuyo y lo que puedes hacer con él, sin salir del equipo.
Future<void> mostrarHojaJugador(BuildContext context, {required MiLiga mi, required Partido? partido, required String jugadorId}) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _HojaJugador(mi: mi, partido: partido, jugadorId: jugadorId),
    );

class _HojaJugador extends ConsumerWidget {
  const _HojaJugador({required this.mi, required this.partido, required this.jugadorId});
  final MiLiga mi;
  final Partido? partido;
  final String jugadorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final ligaId = mi.liga.id;
    final k = (ligaId: ligaId, miembroId: mi.yo.id);
    final p = mi.liga.fantasy;
    // Vendido: la hoja se cierra sola
    ref.listen(miPlantillaProvider(k), (_, ahora) {
      if (!ahora.isLoading && ahora.hasValue && !ahora.value!.any((j) => j.jugadorId == jugadorId)) Navigator.of(context).maybePop();
    });
    final j = (ref.watch(miPlantillaProvider(k)).valueOrNull ?? const <JugadorPlantilla>[]).where((x) => x.jugadorId == jugadorId).firstOrNull;
    final miembros = ref.watch(miembrosPorIdProvider(ligaId));
    final miembro = miembros[jugadorId];
    if (j == null) return const SizedBox(height: 200, child: Cargando());
    final resumen = (ref.watch(resumenFantasyProvider(ligaId)).valueOrNull ?? const <String, ResumenFantasy>{})[jugadorId];
    final saldo = ref.watch(miManagerProvider(k)).valueOrNull?.saldo;
    final abierto = ref.watch(mercadoAbiertoProvider(ligaId)).valueOrNull ?? false;
    final reglas = ref.watch(reglasLigaProvider((deporte: mi.liga.deporte, cambios: mi.liga.reglasDeporte)));
    final conv = partido == null ? const <Inscripcion>[] : ref.watch(convocatoriaProvider(partido!.id)).valueOrNull ?? const <Inscripcion>[];
    final estado = conv.where((i) => i.miembroId == jugadorId).firstOrNull?.estado;
    final aviso = partido == null ? null : _avisoConvocatoria(estado, conv.isNotEmpty);
    final a = partido == null ? null : ref.watch(miAlineacionProvider(partido!.id)).valueOrNull;
    final tam = partido == null ? 0 : partido!.plazas ~/ partido!.numEquipos;
    final bloqueada = partido != null && !DateTime.now().isBefore(p.cierre(partido!.fechaHora));
    final titular = a?.esTitular(jugadorId) ?? false, suplente = a?.esSuplente(jugadorId) ?? false;
    final posicion = mi.liga.deporte == 'futbol'
        ? etiquetaPosicion(miembro?.posicion)
        : (reglas != null && (miembro?.posiciones.isNotEmpty ?? false) ? tr(reglas.nombrePosicion(miembro!.posiciones.first)) : '');

    Future<void> guardar(MiAlineacion nueva, {String? evitar}) => guardarAlineacion(context, ref, mi, partido!, nueva, evitar: evitar);

    Future<void> alinear() async {
      if (a!.titulares.length < tam) return guardar(a.alinear(jugadorId));
      final fuera = await _elegirJugador(context,
          titulo: trf('Ya tienes {n} alineados. ¿Quién sale?', {'n': tam}), ids: a.titulares.keys.toList(), miembros: miembros, vacio: '');
      if (fuera != null && context.mounted) await guardar(a.alinear(jugadorId, porQuien: fuera));
    }

    Widget cifra(String valor, String etiqueta) => Expanded(
          child: Column(children: [
            Text(valor, textAlign: TextAlign.center, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            Text(tr(etiqueta), textAlign: TextAlign.center, style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
          ]),
        );

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Row(children: [
          AvatarMiembro(miembro, radio: 32, dorsal: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(miembro?.nombre ?? '…', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: posicion),
                  if (aviso != null)
                    TextSpan(
                        text: '${posicion.isEmpty ? '' : ' · '}$aviso',
                        style: TextStyle(color: AppColores.of(context).aviso, fontWeight: FontWeight.w700))
                  else if (estado == EstadoInscripcion.confirmado)
                    TextSpan(text: '${posicion.isEmpty ? '' : ' · '}${tr('va al próximo partido')}'),
                  if (j.protegida) TextSpan(text: ' · ${tr('protegida')}'),
                ]),
                style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ]),
          ),
          if (a != null) EtiquetaAlineacion(titular ? 0 : (suplente ? 1 : 2)),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Row(children: [
              cifra(millones(j.precio), 'Valor'),
              cifra(resumen == null || resumen.partidos == 0 ? '–' : decimal(resumen.media), 'pts/partido'),
              cifra(resumen == null || resumen.partidos == 0 ? '–' : '${resumen.total.round()}', 'Puntos'),
            ]),
            if (resumen != null && resumen.partidos > 0) ...[
              const SizedBox(height: 10),
              Row(children: [
                cifra('${resumen.partidos}', 'Partidos'),
                cifra('${resumen.goles}', 'Goles'),
                cifra('${resumen.asistencias}', 'Asist.'),
                cifra('${resumen.mvps}', 'MVP'),
              ]),
            ],
          ]),
        ),
        if (a != null) ...[
          const SizedBox(height: 14),
          if (bloqueada)
            Text(trf('La alineación se cerró {f}. Podrás cambiarla para el siguiente partido.', {'f': fechaHora(p.cierre(partido!.fechaHora))}),
                style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
          else if (!j.alineable)
            Text(tr('Está cedido a otro mánager esta jornada: no puedes alinearlo.'), style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
          else ...[
            BotonAncho(
              child: titular
                  ? OutlinedButton.icon(
                      onPressed: () => guardar(a.quitar(jugadorId), evitar: jugadorId),
                      icon: const Icon(Icons.person_remove_outlined),
                      label: const Tx('Quitar de la alineación'))
                  : FilledButton.icon(onPressed: alinear, icon: const Icon(Icons.person_add_alt), label: const Tx('Alinear')),
            ),
            if (titular && p.tactica) ...[
              const SizedBox(height: 10),
              SegmentedButton<RolAlineacion>(
                showSelectedIcon: false,
                segments: [for (final r in RolAlineacion.values) ButtonSegment(value: r, label: Text(tr(r.etiqueta), maxLines: 1, overflow: TextOverflow.ellipsis))],
                selected: {a.titulares[jugadorId]!},
                onSelectionChanged: (s) => guardar(a.conRol(jugadorId, s.first)),
              ),
            ],
            if (titular && p.capitanActivo)
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: const Tx('Capitán (puntos ×2)'),
                value: a.capitan == jugadorId,
                onChanged: (v) => guardar(a.conCapitan(v ? jugadorId : null)),
              ),
            if (titular && p.arieteActivo)
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: const Tx('Ariete (+3 si marca)'),
                value: a.ariete == jugadorId,
                onChanged: (v) => guardar(a.conAriete(v ? jugadorId : null)),
              ),
            if (!titular && !suplente && p.suplentes > 0) ...[
              const SizedBox(height: 8),
              BotonSecundario(texto: 'Poner de suplente', onPressed: () => guardar(a.deSuplente(jugadorId))),
            ],
          ],
        ],
        const SizedBox(height: 16),
        if (j.propia)
          AccionesMiJugador(mi: mi, jugador: j, nombre: miembro?.nombre ?? tr('jugador'), saldo: saldo, abierto: abierto)
        else
          Text(tr('Solo para alinearlo en el próximo partido; luego vuelve a su dueño.'), style: t.bodyMedium),
        const SizedBox(height: 12),
        BotonSecundario(
          texto: 'Ver la ficha completa',
          onPressed: () {
            final router = GoRouter.of(context);
            Navigator.of(context).pop();
            router.push('/fantasy/jugador/$jugadorId');
          },
        ),
      ]),
    );
  }
}

typedef _JugadorCampo = ({
  Miembro? miembro,
  String id,
  double precio,
  double? ultimos,
  RolAlineacion rol,
  bool capitan,
  bool ariete,
  String? aviso,
});

/// El campo con los alineados, en filas de 3. El número dorado son sus puntos del último partido.
class _Campo extends StatelessWidget {
  const _Campo({
    required this.jugadores,
    required this.huecos,
    required this.onJugador,
    required this.onHueco,
    this.deporte = 'futbol',
    this.reglas,
    this.tactica = false,
  });
  final List<_JugadorCampo> jugadores;
  final int huecos;
  final ValueChanged<String> onJugador;
  final VoidCallback? onHueco;

  /// 0105: cada deporte con su superficie (césped, parqué, pista, piscina) y, fuera del fútbol,
  /// la posición del jugador bajo su nombre.
  final String deporte;
  final ReglasDeporte? reglas;
  final bool tactica;

  Color get _fondo => switch (deporte) {
        'baloncesto' => const Color(0xFF8A5A2B),
        'voleibol' || 'balonmano' => const Color(0xFF2C5A8C),
        'waterpolo' => const Color(0xFF1B6C94),
        'hockey' => const Color(0xFF2F4F6F),
        _ => const Color(0xFF1F5A3A),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final sub = t.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.9), fontWeight: FontWeight.w700);
    Widget letra(String l) => Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Text(l, style: const TextStyle(color: Color(0xFF17204D), fontSize: 13, fontWeight: FontWeight.w900)),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 12),
      decoration: BoxDecoration(color: _fondo, borderRadius: BorderRadius.circular(24)),
      child: CustomPaint(
        painter: _LineasCampo(deporte),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(alignment: WrapAlignment.center, runSpacing: 14, children: [
            for (final j in jugadores)
              SizedBox(
                width: 104,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onJugador(j.id),
                  child: Column(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: AvatarMiembro(j.miembro, radio: 30),
                      ),
                      if (j.ultimos != null)
                        Positioned(
                          right: -8,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: cs.tertiary, borderRadius: BorderRadius.circular(12)),
                            child: Text(j.ultimos!.toStringAsFixed(j.ultimos! % 1 == 0 ? 0 : 1),
                                style: t.labelMedium?.copyWith(color: cs.onTertiary, fontWeight: FontWeight.w800)),
                          ),
                        ),
                      if (j.capitan) Positioned(left: -6, bottom: -4, child: letra('C')),
                      if (j.ariete) Positioned(right: -6, bottom: -4, child: letra('A')),
                    ]),
                    const SizedBox(height: 6),
                    Text(j.miembro?.nombre.split(' ').first ?? '…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                    if (tactica)
                      Text(tr(j.rol.etiqueta), maxLines: 1, overflow: TextOverflow.ellipsis, style: sub)
                    else if (deporte != 'futbol' && reglas != null && (j.miembro?.posiciones.isNotEmpty ?? false))
                      Text(tr(reglas!.nombrePosicion(j.miembro!.posiciones.first)), maxLines: 1, overflow: TextOverflow.ellipsis, style: sub),
                    if (j.aviso != null)
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(8)),
                        child: Text(j.aviso!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.labelSmall?.copyWith(color: const Color(0xFF17204D), fontWeight: FontWeight.w800)),
                      )
                    else
                      Text(millones(j.precio), style: t.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
                  ]),
                ),
              ),
            for (var i = 0; i < huecos; i++)
              SizedBox(
                width: 104,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onHueco,
                  child: Column(children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.10),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1.5),
                      ),
                      child: Icon(onHueco == null ? Icons.lock_outline : Icons.add, color: Colors.white),
                    ),
                    const SizedBox(height: 6),
                    Text(tr('Hueco libre'), style: t.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _LineasCampo extends CustomPainter {
  _LineasCampo([this.deporte = 'futbol']);
  final String deporte;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final w = size.width, h = size.height;
    switch (deporte) {
      case 'baloncesto':
        // Media pista: zona, tiro libre y línea de triple
        final zona = Rect.fromLTWH(w * 0.34, 0, w * 0.32, h * 0.36);
        canvas.drawRect(zona, p);
        canvas.drawCircle(Offset(w / 2, h * 0.36), w * 0.1, p);
        canvas.drawArc(Rect.fromCenter(center: Offset(w / 2, 0), width: w * 0.86, height: h * 1.1), 0, 3.1416, false, p);
      case 'voleibol':
        // La red en medio y las líneas de 3 metros
        canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), p..strokeWidth = 3);
        p.strokeWidth = 1.5;
        canvas.drawLine(Offset(0, h * 0.33), Offset(w, h * 0.33), p);
        canvas.drawLine(Offset(0, h * 0.67), Offset(w, h * 0.67), p);
      case 'waterpolo':
        // Calles de la piscina
        for (var i = 1; i < 4; i++) {
          canvas.drawLine(Offset(0, h * i / 4), Offset(w, h * i / 4), p);
        }
      default:
        canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), p);
        canvas.drawCircle(Offset(w / 2, h / 2), size.shortestSide * 0.16, p);
    }
  }

  @override
  bool shouldRepaint(covariant _LineasCampo oldDelegate) => oldDelegate.deporte != deporte;
}

/// Leyenda de los bonus de rol (claves `rol_*` de reglas_puntuacion).
class LeyendaBonusRoles extends StatelessWidget {
  const LeyendaBonusRoles({super.key, required this.bonus});
  final Map<String, double> bonus;

  static const _textos = <String, String>{
    'rol_por_porteria_cero': 'POR · su equipo no encaja',
    'rol_por_menos_goleado': 'POR · su equipo es el menos goleado',
    'rol_por_encajados_3': 'POR · por cada 3 goles encajados',
    'rol_def_menos_goleado': 'DEF · su equipo es el menos goleado',
    'rol_med_asistencia': 'MED · por cada asistencia',
    'rol_del_gol': 'DEL · por cada gol',
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    String fmt(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(v % 1 == 0 ? 0 : 1).replaceAll('.', ',')}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Tx('Bonus por rol (solo para ti)', style: t.labelLarge),
        const SizedBox(height: 4),
        for (final e in _textos.entries)
          if (bonus[e.key] != null && bonus[e.key] != 0)
            Text('${tr(e.value)}: ${fmt(bonus[e.key]!)}', style: t.bodySmall),
      ]),
    );
  }
}
