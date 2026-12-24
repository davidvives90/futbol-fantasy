import '../../core/calendario.dart';
import '../../core/liga_activa.dart';
import '../../core/widget_inicio.dart';
import '../../core/apertura.dart';
import '../liga/votaciones_screen.dart';
import '../liga/asistencia_screen.dart';
import '../../data/repos/reglamento_repo.dart';
import 'package:flutter/material.dart';
import '../shell/selector_liga.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/avatar.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/post_partido_repo.dart';
import '../shell/home_shell.dart';
import 'agenda.dart';
import '../torneos/torneo_en_liga.dart';
import 'primeros_pasos.dart';
import '../../core/guia_tactil.dart';
import '../onboarding/guias_tactiles.dart';
import 'selector_asistencia.dart';
import '../../core/guias.dart';
import '../liga/marca_liga_screen.dart';

/// Partidos en post-partido en los que jugué y aún no he enviado nada.
final _votacionesPendientesProvider =
    FutureProvider.autoDispose.family<List<Partido>, ({String ligaId, String yo})>((ref, k) async {
  final partidos = await ref.watch(partidosProvider(k.ligaId).future);
  final abiertos = partidos.where((p) => p.estado == EstadoPartido.post_partido).toList();
  if (abiertos.isEmpty) return const [];
  final jugados = await sb
      .from('convocatorias')
      .select('partido_id')
      .eq('miembro_id', k.yo)
      .eq('estado', 'confirmado')
      .not('equipo', 'is', null)
      .inFilter('partido_id', [for (final p in abiertos) p.id]);
  final ids = {for (final r in jugados as List) r['partido_id'] as String};
  final pendientes = <Partido>[];
  for (final p in abiertos.where((p) => ids.contains(p.id))) {
    final mio = await PostPartidoRepo.miPostPartido(p.id);
    final enviado = (mio['resultados'] as List? ?? const []).isNotEmpty || (mio['notas'] as List? ?? const []).isNotEmpty;
    if (!enviado) pendientes.add(p);
  }
  return pendientes;
});

/// Filtro de Inicio: null = todas mis ligas; si no, solo esa liga.
final inicioLigaProvider = StateProvider<String?>((ref) => null);

/// Inicio: el próximo partido (con «Voy» a un toque y quién va), lo que tengo pendiente y el calendario.
class PartidosScreen extends ConsumerStatefulWidget {
  const PartidosScreen({super.key});

  @override
  ConsumerState<PartidosScreen> createState() => _PartidosScreenState();
}

class _PartidosScreenState extends ConsumerState<PartidosScreen> {
  bool _verTodosAnteriores = false;

  String _saludo(MiLiga mi) {
    final h = DateTime.now().hour;
    final s = tr(h < 6 ? 'Buenas noches' : (h < 14 ? 'Buenos días' : (h < 21 ? 'Buenas tardes' : 'Buenas noches')));
    return '$s, ${mi.yo.nombre.split(' ').first}';
  }

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final partidos = ref.watch(partidosProvider(mi.liga.id));
    final t = Theme.of(context).textTheme;

    return DisparadorGuia(
      id: 'inicio',
      ancla: 'inicio.tarjeta',
      prefs: ref.read(prefsProvider),
      pasos: () => pasosInicio(context),
      child: Scaffold(
      // Inicio es de todas mis ligas: sin selector de liga arriba, solo el saludo
      appBar: LigaAppBar(titulo: _saludo(mi), actions: const [BotonGuia('inicio')]),
      floatingActionButton: mi.soyAdmin
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/partidos/nuevo'),
              isExtended: false, // solo «+»: así no tapa los botones de las tarjetas
              tooltip: tr('Nuevo partido'),
              icon: const Icon(Icons.add),
              label: const Tx('Nuevo partido'),
            )
          : null,
      // Abajo: buscar partido, crear liga, entrar con código… (las ligas se cambian con los chips de arriba)
      bottomNavigationBar: const BarraAccionesInicio(),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(saldosProvider(mi.liga.id));
          ref.invalidate(miembrosProvider(mi.liga.id));
          ref.invalidate(agendaProvider);
          await ref.refresh(partidosProvider(mi.liga.id).future);
        },
        child: partidos.when(
          loading: () => ListView(children: const [Cargando(filas: 5)]),
          error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(partidosProvider(mi.liga.id))),
          data: (lista) {
            final ahora = DateTime.now();
            final proximos = lista
                .where((p) => p.fechaHora.isAfter(ahora.subtract(const Duration(hours: 3))) && p.estado.antesDeJugar)
                .toList()
              ..sort((a, b) => a.fechaHora.compareTo(b.fechaHora));
            final anteriores = lista.where((p) => !proximos.contains(p)).toList()
              ..sort((a, b) => b.fechaHora.compareTo(a.fechaHora));
            final anterioresVisibles = _verTodosAnteriores ? anteriores : anteriores.take(1).toList();

            final ligas = ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[];
            // Con una sola liga no hay selector: siempre es esa liga
            final filtro = ligas.length > 1 ? ref.watch(inicioLigaProvider) : mi.liga.id;
            final unaLiga = filtro != null;
            // 0069: hueco abajo para que el botón «+» nunca tape el contador (10/10) de la última tarjeta
            return ListView(padding: EdgeInsets.only(bottom: 140 + MediaQuery.paddingOf(context).bottom), children: [
              if (ligas.length > 1) _SelectorLigaInicio(ligas: ligas, filtro: filtro),
              if (unaLiga) PrimerosPasos(mi: mi),
              // Lo urgente arriba; luego mis partidos (de todas mis ligas o de la elegida)
              _Pendientes(mi: mi, soloLiga: filtro),
              AgendaPersonal(ligaId: filtro),
              // 0111: el partido del torneo, con el mismo Voy / No voy
              PartidosTorneoInicio(ligas: filtro != null ? [filtro] : [for (final l in ligas) l.liga.id]),
              if (unaLiga && proximos.isEmpty && mi.soyAdmin)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Vacio(
                    mi.soyAdmin
                        ? 'Programa la temporada (p. ej. todos los lunes) o crea un partido suelto.'
                        : 'Cuando el administrador convoque, lo verás aquí.',
                    titulo: 'No hay partidos a la vista',
                    icono: Icons.sports_soccer,
                    accion: mi.soyAdmin ? 'Programar temporada' : null,
                    onAccion: mi.soyAdmin ? () => context.push('/temporada') : null,
                  ),
                ),
              if (unaLiga && anteriores.isNotEmpty) ...[
                _Cabecera(tr('Último partido')),
                for (final p in anterioresVisibles)
                  _FilaPartido(
                    p,
                    mi: mi,
                    porVotar: (ref.watch(_votacionesPendientesProvider((ligaId: mi.liga.id, yo: mi.yo.id))).valueOrNull ?? const [])
                        .any((x) => x.id == p.id),
                    resumen: ref.watch(_resumenCerradosProvider(
                            [for (final x in anterioresVisibles) if (x.estado == EstadoPartido.cerrado) x.id].join(',')))
                        .valueOrNull?[p.id],
                  ),
                if (anteriores.length > 1)
                  Center(
                    child: TextButton(
                      onPressed: () => setState(() => _verTodosAnteriores = !_verTodosAnteriores),
                      child: Text(_verTodosAnteriores ? 'Ver menos' : 'Ver todos (${anteriores.length})'),
                    ),
                  ),
              ],
              const SizedBox(height: 8),
              if (unaLiga) _SincronizarCalendario(liga: mi.liga, partidos: lista),
              if (unaLiga)
              Center(
                child: TextButton.icon(
                  onPressed: () => suscribirCalendario(context, mi.liga, lista),
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: Text(trf('Añadir los partidos de {l} a mi calendario', {'l': mi.liga.nombre})),
                ),
              ),
            ]);
          },
        ),
      ),
    ));
  }
}

class _Cabecera extends StatelessWidget {
  const _Cabecera(this.texto, {this.accion, this.onAccion});
  final String texto;
  final String? accion;
  final VoidCallback? onAccion;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 12, 4),
        child: Row(children: [
          Expanded(child: Text(tr(texto), style: Theme.of(context).textTheme.titleMedium)),
          if (accion != null) TextButton(onPressed: onAccion, child: Text(tr(accion!))),
        ]),
      );
}

class _ProximoPartido extends ConsumerWidget {
  const _ProximoPartido({required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conv = ref.watch(convocatoriaResumenProvider(partido.id)).valueOrNull ?? const [];
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    // 0042: van = confirmados + fijos sin confirmar + en duda (ocupan plaza)
    final confirmados = conv.where((i) => i.estado.ocupaPlaza).toList();
    final mia = conv.where((i) => i.miembroId == mi.yo.id).firstOrNull?.estado;
    final suplentes = ordenarEspera(conv.where((i) => i.estado == EstadoInscripcion.espera).toList(), miembros,
        porPrioridad: mi.liga.fijosPrimero);
    final puesto = mia == EstadoInscripcion.espera ? suplentes.indexWhere((i) => i.miembroId == mi.yo.id) + 1 : null;
    final importe = confirmados.isEmpty ? null : partido.costeTotal / confirmados.length;
    final faltan = partido.plazas - confirmados.length;
    final abreEn = aperturaEfectiva(ref, partido.id, mi.liga.abreConvocatoriaPara(
        partido, ref.watch(partidosProvider(mi.liga.id)).valueOrNull ?? const [], mi.yo.rango), mi.liga.aperturaAleatoria);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final dias = DateTime(partido.fechaHora.year, partido.fechaHora.month, partido.fechaHora.day)
        .difference(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day))
        .inDays;
    final cuando = switch (dias) { 0 => 'Hoy', 1 => 'Mañana', _ when dias < 7 => 'En $dias días', _ => 'Próximo partido' };
    // Widget del móvil: el mismo resumen que esta tarjeta
    WidgetInicio.actualizar(
      ref.read(prefsProvider),
      titulo: '${tr(cuando)} · ${fechaHora(partido.fechaHora)}',
      linea: '${confirmados.length}/${partido.plazas} · ${mi.liga.nombre}',
      estado: switch (mia) {
        EstadoInscripcion.confirmado => tr('Vas ✅'),
        EstadoInscripcion.pendiente => tr('Estás en la lista: confirma si vas'),
        EstadoInscripcion.duda => tr('Marcado como «Duda»'),
        EstadoInscripcion.espera => tr('Eres suplente: entras si queda sitio'),
        EstadoInscripcion.baja => tr('No vas'),
        _ => tr('¿Vas? Toca para responder'),
      },
    );

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/partidos/${partido.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(20)),
                child: Text(cuando.toUpperCase(),
                    style: t.labelSmall?.copyWith(color: cs.onPrimaryContainer, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
              ),
              const Spacer(),
              if (!partido.horaConfirmada)
                Row(children: [
                  Icon(Icons.schedule, size: 16, color: AppColores.of(context).aviso),
                  const SizedBox(width: 4),
                  Tx('Hora por confirmar', style: t.labelMedium?.copyWith(color: AppColores.of(context).aviso)),
                ]),
            ]),
            const SizedBox(height: 10),
            Text(fechaHora(partido.fechaHora), style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            InkWell(
              onTap: () => abrirUrl(context, partido.campoMapsUrl ?? mi.liga.campoMapsUrl),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(Icons.place_outlined, size: 18, color: cs.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(mi.liga.campoNombre ?? 'Ver campo en Maps',
                        style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant), overflow: TextOverflow.ellipsis),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              PilaAvatares([for (final i in confirmados) miembros[i.miembroId]]),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  faltan > 0 ? '${confirmados.length}/${partido.plazas} · faltan $faltan' : '¡Completo! ${confirmados.length}/${partido.plazas}',
                  style: t.titleMedium,
                ),
              ),
              if (importe != null)
                Text('${euros(importe)}/jug.', style: t.labelLarge)
              else if (mi.liga.precioEstimado != null)
                Text('~${euros(mi.liga.precioEstimado)}/jug.', style: t.labelLarge),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: partido.plazas == 0 ? 0 : (confirmados.length / partido.plazas).clamp(0.0, 1.0).toDouble(),
              ),
            ),
            const SizedBox(height: 14),
            if (abreEn != null && mia == null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Icon(Icons.lock_clock, color: cs.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(child: Text(textoApertura(abreEn, mi.liga.aperturaAleatoria), style: t.labelLarge)),
                ]),
              )
            else
              SizedBox(width: double.infinity, child: SelectorAsistencia(partido: partido, mi: mi, actual: mia, puesto: puesto)),
          ]),
        ),
      ),
    );
  }
}

/// Lo que tengo pendiente, solo si hay algo: votar, pagar, encuesta del Fantasy, solicitudes (admin).
/// Lo urgente de TODAS mis ligas (votar, pagar, votaciones, solicitudes, baja), por orden de urgencia.
/// Con varias ligas, cada tarea lleva su etiqueta de color; al tocarla se cambia a esa liga.
class _Pendientes extends ConsumerWidget {
  const _Pendientes({required this.mi, this.soloLiga});
  final MiLiga mi;
  /// Si no es null, solo lo pendiente de esa liga.
  final String? soloLiga;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todas = ref.watch(misLigasProvider).valueOrNull ?? [mi];
    final ligas = soloLiga == null ? todas : todas.where((l) => l.liga.id == soloLiga).toList();
    final varias = ligas.length > 1;
    final tareas = <_Tarea>[
      for (final l in ligas)
        ..._tareasDe(context, ref, l, etiqueta: varias ? l.liga.nombre : null, colorLiga: colorDeLiga(todas, l.liga.id)),
    ]..sort((a, b) => a.prioridad.compareTo(b.prioridad));
    // 0061: los pagos, en una sola línea discreta para todas las ligas: «Tienes pagos pendientes»
    final deudas = <(MiLiga, double)>[
      for (final l in ligas)
        if (((ref.watch(saldosProvider(l.liga.id)).valueOrNull ?? const [])
                    .where((s) => s.miembroId == l.yo.id)
                    .firstOrNull
                    ?.saldo ??
                0) <
            -0.005)
          (l, -(ref.watch(saldosProvider(l.liga.id)).valueOrNull!.firstWhere((s) => s.miembroId == l.yo.id).saldo)),
    ];
    if (tareas.isEmpty && deudas.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (tareas.isNotEmpty) _AccionPrincipal(tareas.first),
      if (tareas.length > 1) ...[
        const _Cabecera('También pendiente'),
        ...tareas.skip(1),
      ],
      if (deudas.isNotEmpty) _LineaPagos(deudas, soloLiga: soloLiga != null),
    ]);
  }

  List<_Tarea> _tareasDe(BuildContext context, WidgetRef ref, MiLiga mi, {String? etiqueta, required Color colorLiga}) {
    final votar = ref.watch(_votacionesPendientesProvider((ligaId: mi.liga.id, yo: mi.yo.id))).valueOrNull ?? const [];
    final solicitudes = mi.soyAdmin
        ? (ref.watch(miembrosProvider(mi.liga.id)).valueOrNull ?? const [])
            .where((m) => m.estado == EstadoMiembro.solicitud)
            .length
        : 0;
    final cs = Theme.of(context).colorScheme;
    final abiertas = (ref.watch(votacionesProvider(mi.liga.id)).valueOrNull ?? const <Votacion>[]).where((v) => v.abierta);
    final sinVotar = abiertas.where((v) {
      final r = ref.watch(resultadoVotacionProvider(v.id));
      return r.hasValue && !r.value!.heVotado;
    }).toList();
    final miBaja = (ref.watch(ausenciasMiembroProvider(mi.yo.id)).valueOrNull ?? const <Ausencia>[])
        .where((a) => a.actual)
        .firstOrNull;

    // Antes de ir, se cambia a la liga de la tarea
    VoidCallback ir(void Function() accion) => () async {
          if (ref.read(ligaActivaIdProvider) != mi.liga.id) {
            await ref.read(ligaActivaIdProvider.notifier).elegir(mi.liga.id);
          }
          if (context.mounted) accion();
        };
    _Tarea t({required int prioridad, required IconData icono, required Color color, required String titulo,
            required String subtitulo, required String boton, required VoidCallback onTap}) =>
        _Tarea(
          prioridad: prioridad,
          icono: icono,
          color: color,
          titulo: titulo,
          subtitulo: subtitulo,
          boton: boton,
          onTap: onTap,
          liga: etiqueta,
          colorLiga: colorLiga,
        );

    return [
      for (final p in votar)
        t(
          prioridad: 0,
          icono: Icons.how_to_vote_outlined,
          color: cs.primary,
          titulo: trf('Vota el partido del {f}', {'f': fechaHora(p.fechaHora)}),
          subtitulo: 'Resultado y notas · 1 minuto',
          boton: 'Votar',
          onTap: ir(() => context.push('/partidos/${p.id}')),
        ),
      for (final v in sinVotar)
        t(
          prioridad: 2,
          icono: Icons.ballot_outlined,
          color: cs.secondary,
          titulo: v.titulo,
          subtitulo: trf('Votación de la liga · cierra {f}', {'f': fechaHora(v.cierraEn)}),
          boton: 'Votar',
          onTap: ir(() => context.push('/votaciones')),
        ),
      if (solicitudes > 0)
        t(
          prioridad: 3,
          icono: Icons.person_add_alt_1_outlined,
          color: cs.tertiary,
          titulo: solicitudes == 1 ? tr('1 solicitud para unirse') : trf('{n} solicitudes para unirse', {'n': solicitudes}),
          subtitulo: 'Acéptalas o recházalas en Liga',
          boton: 'Revisar',
          onTap: ir(() => context.go('/liga')),
        ),
      if (miBaja != null)
        t(
          prioridad: 4,
          icono: Icons.healing,
          color: Colors.amber.shade700,
          titulo: 'Estás de baja',
          subtitulo: trf('{x} · Toca si ya has vuelto', {'x': textoBaja(miBaja)}),
          boton: 'He vuelto',
          onTap: () async {
            final ok = await ejecutar(context, () => ReglamentoRepo.terminarAusencia(miBaja.id), ok: '¡Bienvenido de vuelta!');
            if (ok) ref.invalidate(ausenciasMiembroProvider(mi.yo.id));
          },
        ),
    ];
  }
}

/// «Tienes pagos pendientes»: una sola línea, sin agobiar. Lleva a Pagos de la liga (si hay varias, pregunta cuál).
class _LineaPagos extends ConsumerWidget {
  const _LineaPagos(this.deudas, {this.soloLiga = false});
  final List<(MiLiga, double)> deudas;

  /// Con una liga elegida arriba: solo su saldo y con su nombre.
  final bool soloLiga;

  Future<void> _ir(BuildContext context, WidgetRef ref, MiLiga l) async {
    if (ref.read(ligaActivaIdProvider) != l.liga.id) await ref.read(ligaActivaIdProvider.notifier).elegir(l.liga.id);
    if (context.mounted) context.go('/caja');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final total = deudas.fold<double>(0, (a, d) => a + d.$2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            if (deudas.length == 1) return _ir(context, ref, deudas.first.$1);
            final l = await showModalBottomSheet<MiLiga>(
              context: context,
              builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final d in deudas)
                    ListTile(
                      leading: const Icon(Icons.account_balance_wallet_outlined),
                      title: Text(d.$1.liga.nombre),
                      trailing: Text(euros(d.$2)),
                      onTap: () => Navigator.pop(c, d.$1),
                    ),
                ]),
              ),
            );
            if (l != null && context.mounted) await _ir(context, ref, l);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Icon(Icons.account_balance_wallet_outlined, size: 20, color: AppColores.of(context).aviso),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    soloLiga && deudas.length == 1
                        ? trf('Pendiente en {l}', {'l': deudas.first.$1.liga.nombre})
                        : tr('Tienes pagos pendientes'),
                    style: Theme.of(context).textTheme.bodyLarge),
              ),
              Text(euros(total), style: Theme.of(context).textTheme.titleSmall?.copyWith(color: AppColores.of(context).aviso)),
              const Icon(Icons.chevron_right, size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Etiqueta de liga (color + nombre) para distinguir de qué grupo es cada cosa.
class _EtiquetaLiga extends StatelessWidget {
  const _EtiquetaLiga(this.nombre, this.color);
  final String nombre;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Flexible(
          child: Text(nombre.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w800, letterSpacing: 0.4)),
        ),
      ]);
}

/// La tarea más urgente, destacada arriba del todo con un botón grande.
class _AccionPrincipal extends StatelessWidget {
  const _AccionPrincipal(this.t);
  final _Tarea t;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      color: t.color.withValues(alpha: 0.10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: t.color.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (t.liga != null)
            Padding(padding: const EdgeInsets.only(bottom: 6), child: _EtiquetaLiga(t.liga!, t.colorLiga ?? t.color)),
          Row(children: [
            Icon(t.icono, color: t.color),
            const SizedBox(width: 10),
            Expanded(child: Text(tr(t.titulo), style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 4),
          Text(tr(t.subtitulo), style: tt.bodyMedium),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: t.color),
              onPressed: t.onTap,
              child: Text(tr(t.boton ?? 'Hacerlo ahora')),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Tarea extends StatelessWidget {
  const _Tarea({required this.icono, required this.color, required this.titulo, required this.subtitulo, this.onTap, this.boton,
      this.prioridad = 9, this.liga, this.colorLiga});
  final IconData icono;
  final int prioridad;

  /// Nombre y color de la liga (solo si tengo varias).
  final String? liga;
  final Color? colorLiga;
  final String? boton;
  final Color color;
  final String titulo, subtitulo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: ListTile(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: Icon(icono, color: color),
          ),
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (liga != null) _EtiquetaLiga(liga!, colorLiga ?? color),
            Text(tr(titulo)),
          ]),
          subtitle: Text(tr(subtitulo)),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
}

/// 0069: marcador final y MVP de los partidos cerrados (ids separados por comas).
final _resumenCerradosProvider =
    FutureProvider.autoDispose.family<Map<String, ({String marcador, String? mvp})>, String>((ref, ids) async {
  final lista = ids.split(',').where((x) => x.isNotEmpty).toList();
  if (lista.isEmpty) return const {};
  final enc = await sb
      .from('encuentros')
      .select('partido_id, n, goles_local, goles_visitante')
      .inFilter('partido_id', lista)
      .order('n');
  final mvps = await sb.from('puntos_fantasy').select('partido_id, miembro_id').inFilter('partido_id', lista).eq('es_mvp', true);
  final marcadores = <String, List<String>>{};
  for (final e in enc as List) {
    if (e['goles_local'] == null || e['goles_visitante'] == null) continue;
    (marcadores[e['partido_id'] as String] ??= []).add('${e['goles_local']} - ${e['goles_visitante']}');
  }
  final mvp = {for (final m in mvps as List) m['partido_id'] as String: m['miembro_id'] as String};
  return {
    for (final id in lista)
      if (marcadores[id] != null || mvp[id] != null) id: (marcador: (marcadores[id] ?? const []).join(' · '), mvp: mvp[id]),
  };
});

class _FilaPartido extends ConsumerWidget {
  const _FilaPartido(this.p, {required this.mi, this.porVotar = false, this.resumen});
  final Partido p;
  final MiLiga mi;

  /// Jugué y aún no he votado.
  final bool porVotar;

  /// Marcador y MVP (solo partidos cerrados).
  final ({String marcador, String? mvp})? resumen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final colores = AppColores.of(context);
    final (Color color, IconData icono) = switch (p.estado) {
      EstadoPartido.cerrado => (colores.exito, Icons.emoji_events_outlined),
      EstadoPartido.cancelado => (cs.outline, Icons.event_busy_outlined),
      EstadoPartido.post_partido || EstadoPartido.en_revision || EstadoPartido.jugado => (cs.primary, Icons.how_to_vote_outlined),
      _ => (cs.onSurfaceVariant, Icons.event_outlined),
    };
    final nombreMvp = resumen?.mvp == null ? null : ref.watch(miembrosPorIdProvider(mi.liga.id))[resumen!.mvp]?.nombre;
    final conMarcador = p.estado == EstadoPartido.cerrado && (resumen?.marcador.isNotEmpty ?? false);

    final Widget subtitulo;
    if (conMarcador) {
      subtitulo = Row(children: [
        Text(resumen!.marcador, style: AppTheme.tabular(t.titleSmall)?.copyWith(fontWeight: FontWeight.w800)),
        if (nombreMvp != null) ...[
          const SizedBox(width: 10),
          Icon(Icons.star_rounded, size: 16, color: cs.tertiary),
          const SizedBox(width: 2),
          Flexible(child: Text('MVP $nombreMvp', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall)),
        ],
      ]);
    } else {
      subtitulo = Text(p.estado.etiqueta + (!p.horaConfirmada && p.estado.antesDeJugar ? ' · hora por confirmar' : ''));
    }

    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
        child: Icon(icono, color: color, size: 20),
      ),
      title: Text(fechaHora(p.fechaHora)),
      subtitle: subtitulo,
      trailing: porVotar
          ? FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
              onPressed: () => context.push('/partidos/${p.id}'),
              icon: const Icon(Icons.how_to_vote, size: 18),
              label: Text(tr('¡Vota ahora!')),
            )
          : const Icon(Icons.chevron_right),
      onTap: () => context.push('/partidos/${p.id}'),
    );
  }
}


/// Selector de Inicio: «Todas mis ligas» o una liga concreta (que pasa a ser la liga activa de la app).
class _SelectorLigaInicio extends ConsumerWidget {
  const _SelectorLigaInicio({required this.ligas, required this.filtro});
  final List<MiLiga> ligas;
  final String? filtro;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> elegir(String? id) async {
      ref.read(inicioLigaProvider.notifier).state = id;
      if (id != null) await ref.read(ligaActivaIdProvider.notifier).elegir(id);
    }

    // Punto ámbar en las ligas donde me falta decir Voy / No voy
    final pendientes = ligasPorResponder(ref);
    Widget conPunto(bool si, Widget chip) => Badge(
          isLabelVisible: si,
          smallSize: 10,
          backgroundColor: colorNoVoy,
          alignment: AlignmentDirectional.topEnd,
          offset: const Offset(-2, 2),
          child: chip,
        );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: Row(children: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            avatar: const Icon(Icons.layers_outlined, size: 18),
            label: const Tx('Todas mis ligas'),
            selected: filtro == null,
            onSelected: (_) => elegir(null),
          ),
        ),
        for (final l in ligas)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: conPunto(pendientes.contains(l.liga.id), ChoiceChip(
              avatar: l.liga.logoUrl != null
                  ? LogoLiga(l.liga, tamano: 20)
                  : CircleAvatar(radius: 6, backgroundColor: colorDeLiga(ligas, l.liga.id)),
              label: Text(l.liga.nombre),
              selected: filtro == l.liga.id,
              onSelected: (_) => elegir(l.liga.id),
            )),
          ),
      ]),
    );
  }
}


/// Si la persona activó «Guardar en el calendario del móvil», lo actualiza al ver la lista (una vez por sesión).
class _SincronizarCalendario extends StatefulWidget {
  const _SincronizarCalendario({required this.liga, required this.partidos});
  final Liga liga;
  final List<Partido> partidos;
  @override
  State<_SincronizarCalendario> createState() => _SincronizarCalendarioState();
}

class _SincronizarCalendarioState extends State<_SincronizarCalendario> {
  @override
  void initState() {
    super.initState();
    CalendarioMovil.sincronizar(widget.liga, widget.partidos);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
