import 'package:flutter/material.dart';
import '../arbitro/arbitro_screen.dart';
import '../../core/theme.dart';
import '../../core/analitica.dart';
import 'package:flutter/services.dart';
import '../../core/liga_activa.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/calendario.dart';
import '../../core/compartir.dart';
import '../../core/utils.dart';
import '../../core/ui.dart';
import '../../core/formato_equipos.dart';
import '../../core/avatar.dart';
import '../../data/models.dart';
import '../../data/repos/fantasy_repo.dart';
import '../../data/providers.dart';
import 'agenda.dart' show TiempoCorto;
import '../../data/repos/partidos_repo.dart';
import '../equipos/equipos_tab.dart';
import '../post_partido/post_partido_tab.dart';
import '../post_partido/resultado_tab.dart';
import '../post_partido/revision_tab.dart';
import '../post_partido/votacion_admin.dart';
import 'convocatoria_tab.dart';
import 'corregir_jugadores_screen.dart';
import 'coste_partido.dart';
import '../liga/aviso_admin.dart';
import '../porra/porra_tab.dart';
import '../../core/guias.dart';
import '../shell/sincronizacion.dart';
import '../post_partido/parte_widgets.dart';

/// Detalle de un partido. Las pestañas visibles dependen del estado y del rol.
class PartidoDetalleScreen extends ConsumerWidget {
  const PartidoDetalleScreen({super.key, required this.partidoId});
  final String partidoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaDePartidoProvider(partidoId));
    final partido = ref.watch(partidoProvider(partidoId));

    // 0062: todo lo del partido se actualiza solo en todos los móviles
    return SincronizacionPartido(partidoId: partidoId, child: partido.when(
      loading: () => Scaffold(appBar: AppBar(), body: const Cargando()),
      error: (e, _) => Scaffold(appBar: AppBar(), body: ErrorVista(e)),
      data: (p) {
        if (p == null) {
          return Scaffold(appBar: AppBar(), body: const Vacio('Partido no encontrado'));
        }
        // Al arrancar la app desde un aviso, las ligas pueden no haber cargado aún
        if (mi == null) {
          final ligas = ref.watch(misLigasProvider);
          if (ligas.isLoading && !ligas.hasValue) {
            return Scaffold(appBar: AppBar(), body: const Cargando());
          }
          return Scaffold(appBar: AppBar(), body: const Vacio('Partido no encontrado'));
        }
        final admin = mi.soyAdmin;
        final e = p.estado;
        final porra = mi.liga.porraActiva && !ref.watch(soloLoMioProvider(mi.liga.id)) &&
            const [EstadoPartido.equipos_hechos, EstadoPartido.jugado, EstadoPartido.post_partido,
                    EstadoPartido.en_revision, EstadoPartido.cerrado].contains(e);

        return _ElegirLigaAlAbrir(ligaId: p.ligaId, child: Scaffold(
          appBar: AppBar(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(fechaCorta(p.fechaHora), maxLines: 1)),
              // La hora aquí y la fecha arriba: juntas se cortaban. El estado ya se ve en las fases.
              Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Text(
                  [
                    fechaHora(p.fechaHora).split(' · ').last,
                    if (e == EstadoPartido.cancelado) p.estado.etiqueta,
                    if (p.eventoEspecial == 'doble_puntos') tr('⚡ Doble puntuación'),
                    if (p.eventoEspecial == 'goles_dobles') tr('⚽ Goles dobles'),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall),
                ),
                // El tiempo, resumido, junto a la hora
                if (e.antesDeJugar || e == EstadoPartido.equipos_hechos)
                  TiempoCorto(ligaId: p.ligaId, fecha: p.fechaHora.toLocal()),
              ]),
            ]),
            actions: [
              // 3: la gestión del partido, en un único botón solo para el admin
              if (admin) BotonGestionar(onPressed: () => mostrarGestionPartido(context, p)),
              // Lo secundario, en un único menú (calendario, Maps, guía)
              _MasAcciones(partido: p, mi: mi),
            ],
          ),
          body: FasesPartido(
            key: ValueKey('${p.id}-${e.name}'),
            partido: p,
            mi: mi,
            porra: porra,
            siguientePaso: admin ? (irA) => _SiguientePaso(partido: p, irA: irA) : null,
          ),
        ));
      },
    ));
  }
}

/// Al abrir un partido (p. ej. desde un aviso), su liga pasa a ser la elegida en la app. Solo una vez: antes se
/// repetía siempre y, con un partido abierto por detrás, deshacía cada cambio de liga en las demás pestañas.
class _ElegirLigaAlAbrir extends ConsumerStatefulWidget {
  const _ElegirLigaAlAbrir({required this.ligaId, required this.child});
  final String ligaId;
  final Widget child;

  @override
  ConsumerState<_ElegirLigaAlAbrir> createState() => _ElegirLigaAlAbrirState();
}

class _ElegirLigaAlAbrirState extends ConsumerState<_ElegirLigaAlAbrir> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(ligaActivaIdProvider) != widget.ligaId) {
        ref.read(ligaActivaIdProvider.notifier).elegir(widget.ligaId);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 1: el partido como una línea de tiempo: Convocatoria → Equipos → Partido → Resultado.
/// La fase actual se abre sola; las pasadas se marcan hechas (se pueden consultar) y las futuras salen en gris.
enum FasePartido { convocatoria, equipos, partido, resultado }

FasePartido faseActual(EstadoPartido e) => switch (e) {
      EstadoPartido.abierto || EstadoPartido.completo || EstadoPartido.cancelado => FasePartido.convocatoria,
      EstadoPartido.equipos_hechos => FasePartido.equipos,
      EstadoPartido.jugado || EstadoPartido.post_partido || EstadoPartido.en_revision => FasePartido.partido,
      EstadoPartido.cerrado => FasePartido.resultado,
    };

class FasesPartido extends StatefulWidget {
  const FasesPartido({super.key, required this.partido, required this.mi, required this.porra, this.siguientePaso});
  final Partido partido;
  final MiLiga mi;
  final bool porra;
  final Widget Function(void Function(FasePartido) irA)? siguientePaso;

  @override
  State<FasesPartido> createState() => _FasesPartidoState();
}

class _FasesPartidoState extends State<FasesPartido> {
  late FasePartido _ver = faseActual(widget.partido.estado);
  bool _verPorra = false;

  Partido get p => widget.partido;

  bool _disponible(FasePartido f) {
    final e = p.estado;
    if (e == EstadoPartido.cancelado) return f == FasePartido.convocatoria;
    return switch (f) {
      FasePartido.convocatoria => true,
      // El admin hace los equipos antes de que «toque»; el resto los ve cuando existen
      FasePartido.equipos => widget.mi.soyAdmin || faseActual(e).index >= FasePartido.equipos.index,
      FasePartido.partido => e == EstadoPartido.jugado || e == EstadoPartido.post_partido || e == EstadoPartido.en_revision,
      FasePartido.resultado => e == EstadoPartido.cerrado,
    };
  }

  void _ir(FasePartido f) async {
    if (!_disponible(f)) return;
    // 0091: no se pasa a hacer equipos con la lista sin cerrar salvo que el admin lo confirme expresamente
    if (f == FasePartido.equipos &&
        widget.mi.soyAdmin &&
        (p.estado == EstadoPartido.abierto || p.estado == EstadoPartido.completo) &&
        !await confirmarListaIncompleta(context, p)) {
      return;
    }
    if (!mounted) return;
    HapticFeedback.selectionClick();
    if (f != faseActual(p.estado)) Analitica.evento('fase_pasada');
    setState(() {
      _ver = f;
      _verPorra = false;
    });
  }

  static const _nombres = {
    FasePartido.convocatoria: 'Convocatoria',
    FasePartido.equipos: 'Equipos',
    FasePartido.partido: 'Votación',
    FasePartido.resultado: 'Resultado',
  };
  static const _iconos = {
    FasePartido.convocatoria: Icons.how_to_reg_outlined,
    FasePartido.equipos: Icons.groups_2_outlined,
    FasePartido.partido: Icons.how_to_vote_outlined,
    FasePartido.resultado: Icons.emoji_events_outlined,
  };

  Widget _contenido() {
    final mi = widget.mi;
    if (_verPorra) return PorraTab(partido: p, mi: mi);
    final e = p.estado;
    switch (_ver) {
      case FasePartido.convocatoria:
        return ConvocatoriaTab(partido: p, mi: mi);
      case FasePartido.equipos:
        return EquiposTab(partido: p, mi: mi);
      case FasePartido.partido:
        if (mi.soyAdmin && e == EstadoPartido.post_partido) return VotacionAdmin(partido: p, mi: mi);
        // 0131: sin acta, lo que toca es ponerla (no resolver dudas)
        if (mi.soyAdmin && e == EstadoPartido.en_revision && !p.faltaActa) return RevisionTab(partido: p, mi: mi);
        return PostPartidoTab(partido: p, mi: mi);
      case FasePartido.resultado:
        return ResultadoTab(partido: p, mi: mi);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final actual = faseActual(p.estado);
    final cancelado = p.estado == EstadoPartido.cancelado;
    final fases = cancelado ? const [FasePartido.convocatoria] : FasePartido.values;

    Widget paso(FasePartido f) {
      final hecho = !cancelado && f.index < actual.index;
      final ahora = f == actual && !cancelado;
      final viendo = f == _ver && !_verPorra;
      final ok = _disponible(f);
      final color = viendo ? cs.primary : (ok ? cs.onSurface : cs.outline);
      return Expanded(
        child: Semantics(
          button: true,
          selected: viendo,
          label: '${tr(_nombres[f]!)}${hecho ? ', ${tr('hecho')}' : ahora ? ', ${tr('ahora')}' : ''}',
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: ok ? () => _ir(f) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: viendo ? cs.primary : (hecho ? cs.primaryContainer : Colors.transparent),
                    border: Border.all(color: viendo || hecho ? cs.primary : cs.outlineVariant, width: 2),
                  ),
                  child: Icon(hecho && !viendo ? Icons.check : _iconos[f],
                      size: 18, color: viendo ? cs.onPrimary : (hecho ? cs.onPrimaryContainer : color)),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(tr(_nombres[f]!),
                    maxLines: 1,
                    style: t.labelMedium?.copyWith(color: color, fontWeight: viendo || ahora ? FontWeight.w800 : FontWeight.w500)),
                ),
                Text(ahora ? tr('Ahora') : (hecho ? tr('Hecho') : (ok ? '' : tr('Pronto'))),
                    style: t.labelSmall?.copyWith(color: ahora ? cs.primary : cs.outline)),
              ]),
            ),
          ),
        ),
      );
    }

    return Column(children: [
      Material(
        color: cs.surface,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
          child: Row(children: [
            for (final (i, f) in fases.indexed) ...[
              if (i > 0)
                Expanded(
                  flex: 0,
                  child: Container(
                    width: widget.porra ? 4 : 14,
                    height: 2,
                    margin: const EdgeInsets.only(bottom: 30),
                    color: f.index <= actual.index && !cancelado ? cs.primary : cs.outlineVariant,
                  ),
                ),
              paso(f),
            ],
            // La porra, como un paso más: el botón de antes dejaba los nombres de las fases sin sitio
            if (widget.porra)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: _verPorra,
                  label: tr('Porra'),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _verPorra = !_verPorra),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _verPorra ? cs.primary : cs.surfaceContainer,
                            border: Border.all(color: _verPorra ? cs.primary : cs.outlineVariant, width: 2),
                          ),
                          child: Icon(Icons.casino_outlined, size: 18, color: _verPorra ? cs.onPrimary : cs.onSurface),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(tr('Porra'),
                              maxLines: 1,
                              style: t.labelMedium?.copyWith(
                                  color: _verPorra ? cs.primary : cs.onSurface, fontWeight: _verPorra ? FontWeight.w800 : FontWeight.w500)),
                        ),
                        Text('', style: t.labelSmall),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
      const Divider(height: 1),
      if (widget.siguientePaso != null) widget.siguientePaso!(_ir),
      // 0095: modo árbitro el día del partido (y después, para pasar a limpio lo apuntado). En su sitio, no flotando:
      // tapaba «Enviar» y «Cerrar partido».
      if (!_verPorra &&
          ((p.estado == EstadoPartido.equipos_hechos && p.fechaHora.difference(DateTime.now()).inHours < 12) ||
              (p.estado == EstadoPartido.post_partido && !(widget.mi.soyAdmin && _ver == FasePartido.partido))))
        BotonArbitro(partidoId: p.id),
      Expanded(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(
            key: ValueKey('${_ver.name}-$_verPorra'),
            child: RefrescarPartido(partidoId: p.id, child: _contenido()),
          ),
        ),
      ),
    ]);
  }
}

/// Lo que no es de cada día, en un solo menú: calendario, Maps, guía y (admin) la gestión del partido.
class _MasAcciones extends StatelessWidget {
  const _MasAcciones({required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  @override
  Widget build(BuildContext context) {
    final e = partido.estado;
    return PopupMenuButton<String>(
      tooltip: tr('Más'),
      onSelected: (a) {
        switch (a) {
          case 'compartir':
            compartirPartido(context, partido, mi.liga);
          case 'calendario':
            anadirAlCalendario(context, partido, mi.liga);
          case 'maps':
            abrirUrl(context, partido.campoMapsUrl ?? mi.liga.campoMapsUrl);
          case 'guia':
            final g = guias['partido'];
            if (g != null) abrirGuia(context, g);
        }
      },
      itemBuilder: (_) => [
        if (e != EstadoPartido.cancelado)
          PopupMenuItem(
              value: 'compartir', child: ListTile(leading: const Icon(Icons.share_outlined), title: Tx('Compartir por WhatsApp'))),
        if (e.antesDeJugar)
          PopupMenuItem(value: 'calendario', child: ListTile(leading: const Icon(Icons.event_available_outlined), title: Tx('Añadir al calendario'))),
        PopupMenuItem(value: 'maps', child: ListTile(leading: const Icon(Icons.map_outlined), title: Tx('Abrir en Maps'))),
        PopupMenuItem(value: 'guia', child: ListTile(leading: const Icon(Icons.lightbulb_outline), title: Tx('Cómo funciona'))),
      ],
    );
  }
}

/// 3: la gestión del partido (solo admin), en una hoja con todas las acciones a la vista.
Future<void> mostrarGestionPartido(BuildContext context, Partido partido) async {
  final e = partido.estado;
  final opciones = <(String, IconData, String, bool)>[
    // 0075: mandar un aviso escrito por el admin (notificación o WhatsApp)
    if (e != EstadoPartido.cancelado) ('aviso', Icons.campaign_outlined, 'Enviar un aviso a los jugadores', false),
    if (!partido.horaConfirmada && e.antesDeJugar) ('hora', Icons.check_circle_outline, 'Confirmar hora', false),
    if (e.antesDeJugar) ('cambiar_hora', Icons.schedule, 'Cambiar fecha u hora', false),
    if (e == EstadoPartido.abierto || e == EstadoPartido.completo)
      ('formato', Icons.groups_outlined, 'Cambiar el formato (5 × 5, 6 × 6…)', false),
    if (e.antesDeJugar || e == EstadoPartido.equipos_hechos)
      ('coste', Icons.euro, partido.conLuz ? 'Coste del partido (con luz)' : 'Coste del partido (luz y extras)', false),
    if (e == EstadoPartido.equipos_hechos) ('jugado', Icons.sports_score, 'Partido jugado: cobrar y abrir la votación', false),
    if (e.sePuedeCorregir) ('corregir', Icons.edit_outlined, 'Corregir quién jugó', false),
    if (e == EstadoPartido.post_partido) ('cerrar', Icons.lock_outline, 'Cerrar partido (calcula todo)', false),
    // 0097: quién rellena el acta de ESTE partido (p. ej. quien lleve el reloj)
    if (e != EstadoPartido.cancelado && e != EstadoPartido.cerrado)
      ('acta', Icons.sports, 'Quién rellena el acta de este partido', false),
    if (e.antesDeJugar)
      ('evento', Icons.bolt_outlined, partido.eventoEspecial == null ? 'Jornada especial (doble puntuación…)' : 'Cambiar jornada especial', false),
    // 0131: pasada la hora, «No se jugó» (si ya se habían hecho los pagos, se deshacen)
    if (e != EstadoPartido.cerrado && e != EstadoPartido.cancelado && DateTime.now().isAfter(partido.fechaHora))
      ('no_jugado', Icons.event_busy_outlined, 'No se jugó', true)
    else if (e.antesDeJugar)
      ('cancelar', Icons.event_busy_outlined, 'Cancelar partido', true),
  ];
  final accion = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Tx('Gestionar partido', style: Theme.of(c).textTheme.titleLarge),
        ),
        if (opciones.isEmpty)
          const Padding(padding: EdgeInsets.all(20), child: Tx('No hay acciones pendientes en este partido.')),
        for (final (v, icono, texto, peligro) in opciones)
          ListTile(
            leading: Icon(icono, color: peligro ? AppColores.of(c).aviso : null),
            title: Text(tr(texto), style: peligro ? TextStyle(color: AppColores.of(c).aviso) : null),
            onTap: () => Navigator.pop(c, v),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (accion == null || !context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
        switch (accion) {
          case 'aviso':
            await enviarAvisoAdmin(context, ligaId: partido.ligaId, partidoId: partido.id);
          case 'coste':
            final liga = container.read(misLigasProvider).valueOrNull?.where((l) => l.liga.id == partido.ligaId).firstOrNull?.liga;
            if (liga != null) await editarCostePartido(context, partido, liga);
          case 'hora':
            await ejecutar(context, () => PartidosRepo.cambiarHora(partido.id, partido.fechaHora),
                ok: 'Hora confirmada');
          case 'cambiar_hora':
            final local = partido.fechaHora.toLocal();
            final dia = await showDatePicker(
              context: context,
              initialDate: local,
              firstDate: DateTime(local.year - 1),
              lastDate: DateTime(local.year + 2),
            );
            if (dia == null || !context.mounted) return;
            final hora = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(local));
            if (hora == null || !context.mounted) return;
            final nueva = DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute);
            await ejecutar(context, () => PartidosRepo.cambiarHora(partido.id, nueva),
                ok: 'Hora cambiada y confirmada');
          case 'jugado':
            // marcar_jugado: genera los cargos (facturas del partido o coste total) y abre la
            // votación (ligas.minutos_votacion, 1 h por defecto). 0131: normalmente lo hace sola la app al acabar.
            if (await confirmar(context, 'Partido jugado',
                'Se cargará a cada confirmado su parte del coste y se abrirá la votación.')) {
              if (context.mounted) {
                await ejecutar(context, () => PartidosRepo.marcarJugado(partido.id),
                    ok: 'Votación abierta: ya pueden votar');
              }
            }
          case 'formato':
            final f = await elegirFormato(context,
                jugadores: partido.plazas ~/ partido.numEquipos,
                equipos: partido.numEquipos,
                nota: 'Solo cambia este partido. Si hay gente esperando y ahora cabe, entra sola.');
            if (f != null && context.mounted) {
              await ejecutar(context, () => PartidosRepo.cambiarFormato(partido.id, f.jugadores, f.equipos),
                  ok: 'Formato cambiado');
              container.invalidate(partidoProvider(partido.id));
              container.invalidate(partidosProvider(partido.ligaId));
              container.invalidate(convocatoriaProvider(partido.id));
            }
          case 'corregir':
            final mi = container.read(misLigasProvider).valueOrNull?.where((l) => l.liga.id == partido.ligaId).firstOrNull;
            if (mi != null) await abrirCorregirJugadores(context, partido, mi);
          case 'cerrar':
            // 0063: un solo toque: cierra, calcula todo y enseña el resumen de la jornada
            if (context.mounted) {
              await cerrarPartidoConResumen(context, partido.id, () => PartidosRepo.cerrarPostPartido(partido.id));
            }
          case 'evento':
            final evento = await showDialog<String>(
              context: context,
              builder: (c) => SimpleDialog(
                title: const Tx('Jornada especial'),
                children: [
                  for (final (v, t, d) in const [
                    ('ninguno', 'Normal', 'Sin multiplicadores'),
                    ('doble_puntos', '⚡ Doble puntuación', 'Los puntos de los mánagers valen el doble'),
                    ('goles_dobles', '⚽ Goles dobles', 'Cada gol vale el doble en los puntos del jugador'),
                  ])
                    ListTile(
                      leading: Icon((partido.eventoEspecial ?? 'ninguno') == v ? Icons.radio_button_checked : Icons.radio_button_off),
                      title: Tx(t),
                      subtitle: Tx(d),
                      onTap: () => Navigator.pop(c, v),
                    ),
                ],
              ),
            );
            if (evento == null || !context.mounted) return;
            await ejecutar(context,
                () => FantasyRepo.fijarEventoEspecial(partido.id, evento == 'ninguno' ? null : evento),
                ok: evento == 'ninguno' ? tr('Jornada normal') : tr('Jornada especial activada: se ha avisado a la liga'));
          case 'acta':
            final miembros = container.read(miembrosPorIdProvider(partido.ligaId)).values
                .where((m) => m.estado == EstadoMiembro.activo)
                .toList()
              ..sort((a, b) => compararNombres(a.nombre, b.nombre));
            const liga = '__liga__';
            final r = await showModalBottomSheet<String>(
              context: context,
              showDragHandle: true,
              isScrollControlled: true,
              builder: (c) => SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
                  child: ListView(shrinkWrap: true, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                      child: Tx('¿Quién rellena el acta?', style: Theme.of(c).textTheme.titleLarge),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: Tx('Pone el resultado, los goles y las asistencias (también desde el reloj). El resto solo vota.',
                          style: Theme.of(c).textTheme.bodySmall),
                    ),
                    ListTile(
                      leading: const Icon(Icons.groups_outlined),
                      title: const Tx('Lo de siempre en la liga'),
                      selected: partido.arbitroId == null,
                      onTap: () => Navigator.pop(c, liga),
                    ),
                    for (final m in miembros)
                      ListTile(
                        leading: AvatarMiembro(m, radio: 16),
                        title: Text(m.nombre),
                        selected: partido.arbitroId == m.id,
                        onTap: () => Navigator.pop(c, m.id),
                      ),
                  ]),
                ),
              ),
            );
            if (r == null || !context.mounted) return;
            await ejecutar(context, () => PartidosRepo.actualizar(partido.id, {'arbitro_id': r == liga ? null : r}),
                ok: 'Guardado');
          case 'no_jugado':
            if (await confirmar(context, '¿No se jugó?',
                'El partido se cancela. Si ya se habían apuntado los pagos o los votos, se deshacen. Se avisa a los inscritos.',
                accion: 'No se jugó', tipo: TipoConfirmacion.peligro)) {
              if (context.mounted) await ejecutar(context, () => PartidosRepo.noSeJugo(partido.id), ok: 'Partido anulado: no se cobra');
            }
          case 'cancelar':
            if (await confirmar(context, 'Cancelar partido', '¿Seguro? Se avisará a los inscritos.', accion: 'Cancelar partido', tipo: TipoConfirmacion.peligro)) {
              if (context.mounted) {
                await ejecutar(context, () => PartidosRepo.actualizar(partido.id, {'estado': EstadoPartido.cancelado.name}));
              }
            }
        }
        final ligaId = partido.ligaId;
        container.invalidate(partidosProvider(ligaId));
}

/// Barra «siguiente paso» para el admin: la acción que toca ahora, a un toque (antes estaba escondida en ⋮).
class _SiguientePaso extends ConsumerWidget {
  const _SiguientePaso({required this.partido, required this.irA});
  final Partido partido;
  final void Function(FasePartido) irA;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = partido.estado;
    final yaEmpezo = DateTime.now().isAfter(partido.fechaHora);
    final liga = ref.watch(misLigasProvider).valueOrNull?.where((l) => l.liga.id == partido.ligaId).firstOrNull?.liga;
    final fin = partido.fechaHora.add(Duration(minutes: liga?.duracionPartidoMin ?? 60));
    // 0131: la app la abre al acabar (hora + duración); pasada media hora, mejor que el admin pueda hacerlo a mano
    final abrirSolo = (liga?.abrirSolo ?? true) && DateTime.now().isBefore(fin.add(const Duration(minutes: 30)));

    final (IconData icono, String texto, String boton, Future<void> Function() accion)? paso = switch (e) {
      EstadoPartido.abierto || EstadoPartido.completo => (
          Icons.groups_2_outlined,
          yaEmpezo ? 'Haz los equipos para abrir la votación. Si no se jugó, márcalo en ⋮' : 'Haz los equipos',
          e == EstadoPartido.completo ? 'Ver propuesta' : 'Empezar',
          () async => irA(FasePartido.equipos),
        ),
      EstadoPartido.equipos_hechos when yaEmpezo => (
          Icons.sports_score,
          abrirSolo ? trf('La votación se abre sola a las {h}', {'h': horaCorta(fin)}) : tr('¿Ya se ha jugado? Ábrelo para que voten'),
          abrirSolo ? 'Ya ha acabado' : 'Partido jugado',
          () async {
            if (await confirmar(context, 'Partido jugado',
                'Se cargará a cada confirmado su parte del coste y se abrirá la votación.')) {
              if (context.mounted) {
                await ejecutar(context, () => PartidosRepo.marcarJugado(partido.id), ok: 'Votación abierta');
              }
            }
          },
        ),
      EstadoPartido.en_revision when partido.faltaActa => (
          Icons.assignment_late_outlined,
          'Falta el acta: pon el resultado y se darán los puntos',
          'Rellenar',
          () async => irA(FasePartido.partido),
        ),
      EstadoPartido.en_revision => (
          Icons.report_outlined,
          'Hay datos que no cuadran: resuélvelos para dar los puntos',
          'Revisar',
          () async => irA(FasePartido.partido),
        ),
      _ => null,
    };
    if (paso == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(children: [
          Icon(paso.$1, color: cs.onPrimaryContainer),
          const SizedBox(width: 12),
          Expanded(child: Text(tr(paso.$2), style: TextStyle(color: cs.onPrimaryContainer, fontWeight: FontWeight.w600))),
          const SizedBox(width: 8),
          FilledButton.tonal(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40), backgroundColor: cs.surface),
            onPressed: () async {
              await paso.$4();
              ref.invalidate(partidosProvider(partido.ligaId));
            },
            child: Text(tr(paso.$3)),
          ),
        ]),
      ),
    );
  }
}


/// 0091: antes de hacer equipos, todos tienen que haber confirmado y la lista estar completa. Si no, el admin
/// tiene que confirmarlo expresamente («seréis 9 en lugar de 10»). Devuelve true si se puede seguir.
Future<bool> confirmarListaIncompleta(BuildContext context, Partido p) async {
  final conv = ProviderScope.containerOf(context, listen: false).read(convocatoriaProvider(p.id)).valueOrNull;
  if (conv == null) return true;
  final confirmados = conv.where((i) => i.estado == EstadoInscripcion.confirmado).length;
  final pendientes = conv.where((i) => i.estado == EstadoInscripcion.pendiente).length;
  final duda = conv.where((i) => i.estado == EstadoInscripcion.duda).length;
  if (confirmados >= p.plazas && pendientes == 0 && duda == 0) return true;
  final ocupan = conv.where((i) => i.estado.ocupaPlaza).length;
  final partes = [
    trf('{c} confirmados de {p} plazas', {'c': confirmados, 'p': p.plazas}),
    if (pendientes > 0) trf('{n} sin contestar', {'n': pendientes}),
    if (duda > 0) trf('{n} en duda', {'n': duda}),
  ];
  final r = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.warning_amber_rounded),
      title: const Tx('La lista no está cerrada'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(partes.join(' · ')),
        const SizedBox(height: 12),
        Text(
            ocupan < p.plazas
                ? trf('Si haces los equipos ahora, seréis {c} en lugar de {p}.', {'c': ocupan, 'p': p.plazas})
                : tr('Hay jugadores sin confirmar: si alguno al final no viene, habrá que rehacer los equipos.'),
            style: Theme.of(c).textTheme.titleSmall),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Esperar')),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(ocupan < p.plazas ? trf('Hacer equipos con {c}', {'c': ocupan}) : tr('Hacer equipos igualmente')),
        ),
      ],
    ),
  );
  return r == true;
}
