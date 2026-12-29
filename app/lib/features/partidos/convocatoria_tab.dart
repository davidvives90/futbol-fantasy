import 'package:flutter/material.dart';
import '../buscar/plazas_admin.dart';
import '../../core/apertura.dart';
import '../../core/idioma.dart';
import '../liga/asistencia_screen.dart';
import '../../data/repos/reglamento_repo.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/partidos_repo.dart';
import '../liga/chip_rango.dart';
import '../../core/avatar.dart';
import 'selector_asistencia.dart';
import 'corregir_jugadores_screen.dart';
import 'agenda.dart' show TiempoPartido;
import '../../core/compartir.dart';
import '../../core/info.dart';
import '../../core/guias.dart';

/// Lista de inscritos en tiempo real + botones Voy / Duda / No voy.
class ConvocatoriaTab extends ConsumerWidget {
  const ConvocatoriaTab({super.key, required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conv = ref.watch(convocatoriaProvider(partido.id));
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));

    return conv.when(
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(convocatoriaProvider(partido.id))),
      data: (lista) {
        List<Inscripcion> de(EstadoInscripcion e) => lista.where((i) => i.estado == e).toList();
        final conf = de(EstadoInscripcion.confirmado);
        final pend = de(EstadoInscripcion.pendiente);
        final duda = de(EstadoInscripcion.duda);
        // Suplentes en su orden real de entrada (como `rellenar_plazas` en el servidor)
        final espera = ordenarEspera(de(EstadoInscripcion.espera), miembros, porPrioridad: mi.liga.fijosPrimero);
        // Los lesionados / de baja larga salen aparte, no en «No van»
        final idsDeBaja = {
          for (final a in ref.watch(bajasLigaProvider(mi.liga.id)).valueOrNull ?? const <Ausencia>[])
            if (a.cubre(partido.fechaHora.toLocal())) a.miembroId
        };
        final baja = de(EstadoInscripcion.baja).where((i) => !idsDeBaja.contains(i.miembroId)).toList();
        final ocupadas = conf.length + pend.length + duda.length;
        final mia = lista.where((i) => i.miembroId == mi.yo.id).firstOrNull;
        final importe = conf.isEmpty ? partido.costeTotal : partido.costeTotal / conf.length;
        final todos = ref.watch(partidosProvider(mi.liga.id)).valueOrNull ?? const <Partido>[];
        // 0050: cada uno puede contestar cuando le toca (en «turnos», fijos → reservas → invitados)
        final abreEn = aperturaEfectiva(ref, partido.id, mi.liga.abreConvocatoriaPara(partido, todos, mi.yo.rango), mi.liga.aperturaAleatoria);
        final soyFijo = mi.yo.rango == RangoMiembro.fijo;
        final puedoContestar = partido.estado.antesDeJugar && (abreEn == null || mia != null);
        // Modo «mínimo»: hora a la que se decide si hay partido
        final minimo = mi.liga.modoConvocatoria == 'minimo' ? (mi.liga.minimoJugadores ?? partido.plazas) : null;
        final decide = partido.fechaHora.subtract(Duration(hours: mi.liga.horasDecision));
        String nombre(String id) => miembros[id]?.nombre ?? '…';
        RangoMiembro rangoDeIns(Inscripcion i) => i.rango ?? miembros[i.miembroId]?.rango ?? RangoMiembro.reserva;
        final liga = mi.liga;
        final precioNoFijo = liga.precioInvitado;
        final todosContestaron = pend.isEmpty && duda.isEmpty;
        final puesto = mia?.estado == EstadoInscripcion.espera
            ? espera.indexWhere((i) => i.miembroId == mi.yo.id) + 1
            : null;
        String texto() => textoConvocatoria(liga: liga, partido: partido, lista: lista, suplentes: espera, nombre: nombre);

        return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          const AvisoGuia('partido'),
          // Rediseño: arriba, tu respuesta («Vas · Cambiar») y tres números: apuntados, libres y precio
          if (mi.yo.espectador)
            Card(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Tx('Eres espectador'),
                subtitle: const Tx('Ves la convocatoria, pero no juegas: tú juegas al Fantasy.'),
              ),
            )
          else if (puedoContestar && (abreEn == null || mia != null))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: _MiRespuesta(partido: partido, mi: mi, actual: mia?.estado, puesto: puesto),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            // Los tres, igual de altos
            child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Numero(trf('{n}/{p}', {'n': conf.length, 'p': partido.plazas}), tr('apuntados')),
              _Numero('${(partido.plazas - ocupadas).clamp(0, 999)}', tr('libres'),
                  sub: pend.isNotEmpty || duda.isNotEmpty
                      ? [
                          if (pend.isNotEmpty) trf('{n} sin confirmar', {'n': pend.length}),
                          if (duda.isNotEmpty) trf('{n} en duda', {'n': duda.length}),
                        ].join(' · ')
                      : null),
              if (liga.facturaMensual)
                _Numero(precioNoFijo == null ? tr('Cuota') : euros(precioNoFijo),
                    tr(precioNoFijo == null ? 'reservas: variable' : 'reservas e invitados'))
              else
                _Numero(euros(importe), tr('por jugador'),
                    sub: partido.costeTotal > 0
                        ? [
                            trf('{e} el partido', {'e': euros(partido.costeTotal)}),
                            if (partido.conLuz) tr('con luz'),
                            if ((partido.costeNota ?? '').isNotEmpty) partido.costeNota!,
                          ].join(' · ')
                        : null),
            ])),
          ),
          if (mi.soyAdmin && partido.estado.sePuedeCorregir)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const Tx('Corregir quién jugó'),
                onPressed: () => abrirCorregirJugadores(context, partido, mi),
              ),
            ),
          // El tiempo va arriba, junto a la hora; aquí solo «¿Se juega?» si puede llover
          if (partido.estado.antesDeJugar)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: TiempoPartido(ligaId: mi.liga.id, partidoId: partido.id, fecha: partido.fechaHora.toLocal(), soloVoto: true),
            ),
          if (!partido.horaConfirmada)
            ListTile(
              leading: Icon(Icons.schedule, color: AppColores.of(context).aviso),
              title: const Tx('Hora pendiente de confirmar'),
            ),
          if (abreEn != null && mia == null)
            Card(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: ListTile(
                leading: const Icon(Icons.lock_clock),
                title: Text(textoApertura(abreEn, liga.aperturaAleatoria)),
                subtitle: liga.modoConvocatoria == 'turnos'
                    ? const Tx('Por turnos: primero los fijos, luego las reservas y al final los invitados.')
                    : null,
              ),
            ),
          if (minimo != null && partido.estado.antesDeJugar)
            Card(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              color: ocupadas >= minimo ? null : Theme.of(context).colorScheme.tertiaryContainer,
              child: ListTile(
                leading: Icon(ocupadas >= minimo ? Icons.check_circle_outline : Icons.groups_outlined),
                title: Text(ocupadas >= minimo
                    ? trf('Hay mínimo: {n} de {m}', {'n': ocupadas, 'm': minimo})
                    : trf('Faltan {n} para llegar al mínimo ({m})', {'n': minimo - ocupadas, 'm': minimo})),
                subtitle: decide.isAfter(DateTime.now())
                    ? Text(trf('Si el {f} no se llega, el partido se cancela solo.', {'f': fechaHora(decide)}))
                    : null,
              ),
            ),
          // Pasar la convocatoria al grupo de WhatsApp (con negritas)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Card(
              color: todosContestaron ? Theme.of(context).colorScheme.primaryContainer : null,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    tr(todosContestaron
                        ? 'Todos los fijos han contestado: pasa la convocatoria al grupo'
                        : (mi.soyAdmin ? 'Recuerda a los que faltan' : 'Pasa la convocatoria al grupo de WhatsApp')),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (!todosContestaron && mi.soyAdmin) ...[
                    const SizedBox(height: 2),
                    Text(
                      [for (final i in [...pend, ...duda]) nombre(i.miembroId)].join(', '),
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  // 5: el admin avisa por notificación (botones Voy / No voy) a los que no han contestado
                  if (mi.soyAdmin && !todosContestaron && partido.estado.antesDeJugar &&
                      partido.fechaHora.isAfter(DateTime.now())) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.notifications_active_outlined),
                        label: Text(trf('Enviar aviso a {n}', {'n': pend.length + duda.length})),
                        onPressed: () => ejecutar(context, () async {
                          final n = await PartidosRepo.insistirConvocatoria(partido.id);
                          if (context.mounted) {
                            mostrarOk(context,
                                n == 1 ? tr('Aviso enviado a 1 jugador') : trf('Avisos enviados a {n} jugadores', {'n': n}));
                          }
                        }),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.copy),
                        label: const Tx('Copiar'),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: texto()));
                          if (context.mounted) mostrarOk(context, 'Copiada: pégala en el grupo');
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.share),
                        label: const FittedBox(fit: BoxFit.scaleDown, child: Tx('WhatsApp', maxLines: 1)),
                        onPressed: () => compartirTexto(context, texto()),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
          _Seccion('Van', conf, nombre, rangoDeIns, numerar: true, mi: mi, partido: partido, miembros: miembros),
          _Seccion('Sin confirmar', pend, nombre, rangoDeIns, mi: mi, partido: partido, miembros: miembros),
          _Seccion('En duda', duda, nombre, rangoDeIns, mi: mi, partido: partido, miembros: miembros),
          _Seccion('Suplentes · por orden', espera, nombre, rangoDeIns,
              numerar: true, mi: mi, partido: partido, miembros: miembros),
          _Seccion('No van', baja, nombre, rangoDeIns, mi: mi, partido: partido, miembros: miembros),
          // Lesionados y ausentes en la fecha del partido (no reciben avisos ni ocupan plaza de fijo)
          ...() {
            final enLista = {for (final i in lista) if (i.estado != EstadoInscripcion.baja) i.miembroId};
            final deBaja = (ref.watch(bajasLigaProvider(mi.liga.id)).valueOrNull ?? const <Ausencia>[])
                .where((a) => a.cubre(partido.fechaHora.toLocal()) && !enLista.contains(a.miembroId))
                .toList();
            if (deBaja.isEmpty) return const <Widget>[];
            return <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(trf('De baja ({n})', {'n': deBaja.length}), style: Theme.of(context).textTheme.titleSmall),
              ),
              for (final a in deBaja)
                ListTile(
                  dense: true,
                  leading: AvatarMiembro(miembros[a.miembroId], radio: 14),
                  title: Text(nombre(a.miembroId)),
                  subtitle: Text(textoBaja(a)),
                  trailing: Icon(Icons.healing, color: Colors.amber.shade700, size: 20),
                ),
            ];
          }(),
          if (mi.soyAdmin && partido.estado.antesDeJugar)
            _AnadirJugador(
              partido: partido,
              mi: mi,
              yaInscritos: lista.where((i) => i.estado != EstadoInscripcion.baja).map((i) => i.miembroId).toSet(),
            ),
          // Abajo del todo, lo que se usa de vez en cuando: buscar gente de fuera (admin) y avisar de una baja larga
          PlazasPublicasAdmin(partido: partido, mi: mi),
          if (puedoContestar && soyFijo && !mi.yo.espectador)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Center(child: TextButton.icon(
                icon: const Icon(Icons.healing, size: 18),
                label: const Tx('¿Lesión o ausencia larga? Avisar de baja'),
                onPressed: () => registrarBaja(context, ref, mi),
              )),
            ),
        ]);
      },
    );
  }
}

class _Seccion extends ConsumerWidget {
  const _Seccion(this.titulo, this.lista, this.nombre, this.rango,
      {this.numerar = false, required this.mi, required this.partido, required this.miembros});
  final Map<String, Miembro> miembros;
  final String titulo;
  final List<Inscripcion> lista;
  final String Function(String) nombre;
  final RangoMiembro Function(Inscripcion) rango;
  final bool numerar;
  final MiLiga mi;
  final Partido partido;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (lista.isEmpty) return const SizedBox.shrink();
    final deBaja = {
      for (final a in ref.watch(bajasLigaProvider(mi.liga.id)).valueOrNull ?? const <Ausencia>[])
        if (a.cubre(partido.fechaHora)) a.miembroId
    };
    final sanciones =
        mi.liga.tarjetasActivas ? (ref.watch(sancionesProvider(mi.liga.id)).valueOrNull ?? const <String, int>{}) : const <String, int>{};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Row(children: [
          Flexible(child: Text('${tr(titulo)} (${lista.length})', style: Theme.of(context).textTheme.titleSmall)),
          if (titulo.startsWith('Suplentes')) const InfoBoton(Ayuda.listaEspera),
        ]),
      ),
      for (final (i, ins) in lista.indexed)
        ListTile(
          dense: true,
          leading: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 22,
              child: numerar
                  ? Text('${i + 1}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurfaceVariant))
                  : null,
            ),
            const SizedBox(width: 6),
            // 0092: dorsal arriba a la derecha, si va / duda / no va / lesionado abajo a la derecha y la sanción abajo a la izquierda
            AvatarMiembro(
              miembros[ins.miembroId],
              radio: 18,
              dorsal: true,
              estado: deBaja.contains(ins.miembroId)
                  ? EstadoAvatar.lesionado
                  : switch (ins.estado) {
                      EstadoInscripcion.confirmado => EstadoAvatar.va,
                      EstadoInscripcion.duda => EstadoAvatar.duda,
                      EstadoInscripcion.baja => EstadoAvatar.noVa,
                      _ => null,
                    },
              sancion: mi.liga.tarjetasActivas ? (sanciones[ins.miembroId] ?? 0) : 0,
            ),
          ]),
          selected: ins.miembroId == mi.yo.id,
          title: Row(children: [
            Flexible(
              child: Text(nombre(ins.miembroId) + (ins.miembroId == mi.yo.id ? tr(' (tú)') : '') + (ins.capitan ? ' (C)' : ''),
                  overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 6),
            ChipRango(rango(ins), corto: true),
          ]),
          // El admin puede dar de baja a otro (p. ej. avisó por WhatsApp).
          // El admin puede dar de baja a otro (p. ej. avisó por WhatsApp) y volver a apuntarlo.
          // El admin cambia a otro (avisó por WhatsApp) o le pone una baja larga (lesión…)
          trailing: !(mi.soyAdmin && partido.estado.antesDeJugar)
              ? null
              : PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  onSelected: (op) async {
                    final antes = ins.estado;
                    if (op == 'lesion') {
                      await registrarBaja(context, ref, mi, miembroId: ins.miembroId);
                      return;
                    }
                    final nuevo = switch (op) {
                      'va' => EstadoInscripcion.confirmado,
                      'duda' => EstadoInscripcion.duda,
                      _ => EstadoInscripcion.baja,
                    };
                    final ok = await ejecutar(context, () => PartidosRepo.cambiarEstado(partido.id, ins.miembroId, nuevo));
                    if (ok && context.mounted) {
                      avisoDeshacer(context, tr('Cambiado'),
                          () => PartidosRepo.cambiarEstado(partido.id, ins.miembroId, antes));
                    }
                  },
                  itemBuilder: (_) => [
                    if (ins.estado != EstadoInscripcion.confirmado) PopupMenuItem(value: 'va', child: Text(tr('Va'))),
                    if (ins.estado != EstadoInscripcion.duda && ins.estado.ocupaPlaza)
                      PopupMenuItem(value: 'duda', child: Text(tr('Duda'))),
                    if (ins.estado != EstadoInscripcion.baja) PopupMenuItem(value: 'no', child: Text(tr('No va'))),
                    if (rango(ins) == RangoMiembro.fijo)
                      PopupMenuItem(value: 'lesion', child: Text(tr('Baja larga (lesión…)'))),
                  ],
                ),
        ),
    ]);
  }
}

/// El admin apunta a un miembro que no usa la app (o un pre-creado).
class _AnadirJugador extends ConsumerWidget {
  const _AnadirJugador({required this.partido, required this.mi, required this.yaInscritos});
  final Partido partido;
  final MiLiga mi;
  final Set<String> yaInscritos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final miembros = ref.watch(miembrosProvider(mi.liga.id)).valueOrNull ?? const <Miembro>[];
    final disponibles = miembros
        .where((m) =>
            !yaInscritos.contains(m.id) &&
            (m.estado == EstadoMiembro.activo || m.estado == EstadoMiembro.pendiente_registro))
        .toList()
      ..sort((a, b) => compararNombres(a.nombre, b.nombre));
    if (disponibles.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: OutlinedButton.icon(
        icon: const Icon(Icons.person_add_alt),
        label: const Tx('Apuntar a otro jugador'),
        onPressed: () async {
          final elegido = await showModalBottomSheet<Miembro>(
            context: context,
            builder: (c) => ListView(children: [
              for (final m in disponibles)
                ListTile(
                  title: Text(m.nombre),
                  subtitle: m.registrado ? null : const Tx('Sin registrar'),
                  onTap: () => Navigator.pop(c, m),
                ),
            ]),
          );
          if (elegido != null && context.mounted) {
            await ejecutar(context, () => PartidosRepo.cambiarEstado(partido.id, elegido.id, EstadoInscripcion.confirmado));
          }
        },
      ),
    );
  }
}


/// Rediseño: tu respuesta en una línea («Vas · Cambiar»). Sin responder, los botones Voy / No voy.
class _MiRespuesta extends StatefulWidget {
  const _MiRespuesta({required this.partido, required this.mi, required this.actual, this.puesto});
  final Partido partido;
  final MiLiga mi;
  final EstadoInscripcion? actual;
  final int? puesto;

  @override
  State<_MiRespuesta> createState() => _MiRespuestaState();
}

class _MiRespuestaState extends State<_MiRespuesta> {
  bool _cambiando = false;

  @override
  void didUpdateWidget(covariant _MiRespuesta old) {
    super.didUpdateWidget(old);
    if (old.actual != widget.actual) _cambiando = false;
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.actual;
    final respondido = a == EstadoInscripcion.confirmado || a == EstadoInscripcion.baja || a == EstadoInscripcion.espera;
    if (!respondido || _cambiando) {
      return SelectorAsistencia(partido: widget.partido, mi: widget.mi, actual: a, puesto: widget.puesto);
    }
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final (color, sobre, icono, titulo, sub) = switch (a) {
      EstadoInscripcion.confirmado =>
        (AppColores.of(context).exito, textoSobre(AppColores.of(context).exito), Icons.check, tr('Vas'), tr('Te avisamos si cambia algo')),
      EstadoInscripcion.espera => (
          cs.primary,
          cs.onPrimary,
          Icons.hourglass_top,
          widget.puesto == null ? tr('Suplente') : trf('Suplente nº {n}', {'n': widget.puesto!}),
          tr('Entras si queda sitio: te avisamos')
        ),
      _ => (colorNoVoy, textoNoVoy, Icons.close, tr('No vas'), tr('Si cambias de idea, aún puedes apuntarte')),
    };
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Row(children: [
          CircleAvatar(radius: 22, backgroundColor: color, child: Icon(icono, color: sobre)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(titulo), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text(sub, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ),
          TextButton(onPressed: () => setState(() => _cambiando = true), child: Text(tr('Cambiar'))),
        ]),
      ),
    );
  }
}

/// Un número grande con su etiqueta (apuntados · libres · por jugador).
class _Numero extends StatelessWidget {
  const _Numero(this.valor, this.etiqueta, {this.sub});
  final String valor, etiqueta;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            FittedBox(child: Text(valor, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
            Text(tr(etiqueta), textAlign: TextAlign.center, style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
            if (sub != null)
              Text(sub!, textAlign: TextAlign.center, maxLines: 2, style: t.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }
}
