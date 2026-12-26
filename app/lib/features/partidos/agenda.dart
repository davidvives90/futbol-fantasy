import 'package:flutter/material.dart';
import '../../core/deportes.dart';
import '../../core/analitica.dart';
import '../../core/apertura.dart';
import '../../core/guia_tactil.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/celebracion.dart';
import '../../core/compartir.dart';
import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../core/tiempo.dart';
import '../../core/utils.dart';
import '../../core/ui.dart';
import '../../core/widget_inicio.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/partidos_repo.dart';

/// Un partido de cualquiera de mis ligas, con mi estado (0043, `mi_agenda`).
class CitaAgenda {
  CitaAgenda.fromMap(Map<String, dynamic> m)
      : partidoId = m['partido_id'] as String,
        ligaId = m['liga_id'] as String,
        liga = (m['liga'] ?? '') as String,
        fecha = DateTime.parse(m['fecha'] as String).toLocal(),
        horaConfirmada = (m['hora_confirmada'] ?? true) as bool,
        campo = m['campo'] as String?,
        plazas = toInt(m['plazas'], 10),
        ocupadas = toInt(m['ocupadas'], 0),
        miembroId = m['miembro_id'] as String,
        fijo = m['rango'] == 'fijo',
        miEstado = m['mi_estado'] == null
            ? null
            : EstadoInscripcion.values.firstWhere((e) => e.name == m['mi_estado'], orElse: () => EstadoInscripcion.duda),
        puesto = m['puesto'] == null ? null : toInt(m['puesto']),
        abreEn = m['abre_en'] == null ? null : DateTime.parse(m['abre_en'] as String).toLocal();

  final String partidoId, ligaId, liga, miembroId;
  final DateTime fecha;
  final bool horaConfirmada, fijo;
  final String? campo;
  final int plazas, ocupadas;
  final EstadoInscripcion? miEstado;
  final int? puesto;
  final DateTime? abreEn;
}

/// Los próximos 3 semanas de todas mis ligas.
final agendaProvider = FutureProvider.autoDispose<List<CitaAgenda>>((ref) async {
  final r = await sb.rpc('mi_agenda', params: {'p_dias': 21});
  return [for (final m in r as List) CitaAgenda.fromMap(Map<String, dynamic>.from(m as Map))];
});

/// Estado «visual» de una cita: color, icono y texto corto.
enum _Situacion { vas, responde, duda, suplente, noVas, cerrada, completo, sinResponder }

({Color color, IconData icono, String texto}) _aspecto(BuildContext context, _Situacion s, int? puesto) {
  final c = AppColores.of(context);
  final cs = Theme.of(context).colorScheme;
  return switch (s) {
    _Situacion.vas => (color: c.exito, icono: Icons.check_circle, texto: tr('Vas')),
    _Situacion.responde => (color: c.aviso, icono: Icons.notifications_active, texto: tr('¡Responde!')),
    _Situacion.duda => (color: Colors.amber.shade700, icono: Icons.help, texto: tr('Duda')),
    _Situacion.suplente => (
        color: cs.tertiary,
        icono: Icons.hourglass_top,
        texto: puesto == null ? tr('Suplente') : trf('Suplente nº {n}', {'n': puesto})
      ),
    _Situacion.noVas => (color: cs.outline, icono: Icons.cancel, texto: tr('No vas')),
    _Situacion.cerrada => (color: cs.outline, icono: Icons.lock_clock, texto: tr('Aún cerrada')),
    _Situacion.completo => (color: cs.onSurfaceVariant, icono: Icons.groups, texto: tr('Completo')),
    _Situacion.sinResponder => (color: cs.onSurfaceVariant, icono: Icons.radio_button_unchecked, texto: tr('Sin responder')),
  };
}

_Situacion _situacion(EstadoInscripcion? e, bool fijo, DateTime? abreEn) => switch (e) {
      EstadoInscripcion.confirmado => _Situacion.vas,
      EstadoInscripcion.pendiente => _Situacion.responde,
      EstadoInscripcion.duda => _Situacion.duda,
      EstadoInscripcion.espera => _Situacion.suplente,
      EstadoInscripcion.baja => _Situacion.noVas,
      // 0050: el servidor ya da la apertura de cada persona (en «turnos» no es la misma para todos)
      null => (abreEn != null && abreEn.isAfter(DateTime.now())) ? _Situacion.cerrada : _Situacion.responde,
    };

/// Colores fijos por liga (en el orden de mis ligas), para distinguirlas de un vistazo.
const _coloresLiga = [Color(0xFF1E88E5), Color(0xFF8E24AA), Color(0xFFF4511E), Color(0xFF00897B), Color(0xFF6D4C41)];

/// Color de una liga (el mismo en la agenda y en lo pendiente).
Color colorDeLiga(List<MiLiga> ligas, String ligaId) {
  final i = ligas.indexWhere((l) => l.liga.id == ligaId);
  // 0061: si la liga tiene color propio, ese
  final propio = i < 0 ? null : ligas[i].liga.colorPropio;
  return propio ?? _coloresLiga[(i < 0 ? 0 : i) % _coloresLiga.length];
}

/// El color de una liga, para texto: aclarado de noche y oscurecido de día si hace falta, para que se lea.
Color textoDeLiga(BuildContext context, Color c) => Theme.of(context).brightness == Brightness.dark
    ? Color.lerp(c, Colors.white, 0.55)!
    : c.computeLuminance() > 0.18
        ? Color.lerp(c, Colors.black, 0.45)!
        : c;

/// Inicio: mi agenda de TODAS mis ligas. Un calendario de 2 semanas con un punto por partido (de color según
/// si voy o no) y, debajo, cada partido con Voy / Duda / No voy a un toque. Tocar un partido lleva a él.
class AgendaPersonal extends ConsumerStatefulWidget {
  const AgendaPersonal({super.key, this.ligaId, this.trasProximo});
  /// Va justo debajo del próximo partido (lo que tengo pendiente).
  final Widget? trasProximo;
  /// Si no es null, solo los partidos de esa liga.
  final String? ligaId;

  @override
  ConsumerState<AgendaPersonal> createState() => _AgendaPersonalState();
}

class _AgendaPersonalState extends ConsumerState<AgendaPersonal> {
  @override
  Widget build(BuildContext context) {
    final agenda = ref.watch(agendaProvider);
    final ligas = ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[];
    final orden = [for (final l in ligas) l.liga.id];
    Color colorLiga(String id) {
      final i = orden.indexOf(id);
      return _coloresLiga[(i < 0 ? 0 : i) % _coloresLiga.length];
    }

    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return agenda.when(
      loading: () => Column(children: [const Padding(padding: EdgeInsets.all(16), child: Cargando(filas: 2)), if (widget.trasProximo != null) widget.trasProximo!]),
      error: (e, _) => Column(children: [ErrorVista(e, onRetry: () => ref.invalidate(agendaProvider)), if (widget.trasProximo != null) widget.trasProximo!]),
      data: (todas) {
        _actualizarWidget(todas); // el widget de la pantalla de inicio del móvil siempre con todas
        final citas = widget.ligaId == null ? todas : todas.where((c) => c.ligaId == widget.ligaId).toList();
        final variasLigas = citas.map((c) => c.ligaId).toSet().length > 1 || ligas.length > 1;
        if (citas.isEmpty) {
          return Column(children: [
            if (widget.trasProximo != null) widget.trasProximo!,
            Padding(
            padding: const EdgeInsets.all(16),
            child: Vacio(
              'Cuando haya partido en alguna de tus ligas, lo verás aquí con un toque para apuntarte.',
              titulo: 'Sin partidos a la vista',
              icono: Icons.event_available,
            ),
          ),
          ]);
        }
        // 0097: solo el partido que toca. De las demás ligas, solo su siguiente partido (más pequeño).
        final primera = citas.first;
        final vistas = {primera.ligaId};
        final otras = [for (final c in citas) if (vistas.add(c.ligaId)) c];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TarjetaProximo(cita: primera, mostrarLiga: variasLigas),
          if (widget.trasProximo != null) widget.trasProximo!,
          for (final c in otras) _TarjetaCita(cita: c, colorLiga: colorLiga(c.ligaId), mostrarLiga: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 4, 32, 8),
            child: Text(tr('Cuando acabe este partido se abrirá el siguiente. Te avisamos.'),
                textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        ]);
      },
    );
  }

  /// El widget del móvil muestra el primer partido de la agenda.
  void _actualizarWidget(List<CitaAgenda> citas) {
    if (citas.isEmpty) return;
    final c = citas.first;
    final a = _aspecto(context, _situacion(c.miEstado, c.fijo, c.abreEn), c.puesto);
    WidgetInicio.actualizar(
      ref.read(prefsProvider),
      titulo: fechaHora(c.fecha),
      linea: '${c.ocupadas}/${c.plazas} · ${c.liga}',
      estado: a.texto,
    );
  }
}

/// 0097: el próximo partido, en grande (azul marino): día y hora, cuántos van y la respuesta a un toque.
/// Dos botones iguales: «Voy» (blanco) y «No voy» (ámbar). Sin «Duda».
class TarjetaProximo extends ConsumerWidget {
  const TarjetaProximo({super.key, required this.cita, required this.mostrarLiga});
  final CitaAgenda cita;
  final bool mostrarLiga;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vivo = ref.watch(convocatoriaResumenProvider(cita.partidoId)).valueOrNull;
    final conv = (vivo == null || vivo.isEmpty) ? null : vivo;
    final mia = conv?.where((i) => i.miembroId == cita.miembroId).firstOrNull;
    final estado = conv == null ? cita.miEstado : mia?.estado;
    final ocupadas = conv == null ? cita.ocupadas : conv.where((i) => i.estado.ocupaPlaza).length;
    final mi = ref.watch(misLigasProvider).valueOrNull?.where((l) => l.liga.id == cita.ligaId).firstOrNull;
    int? puesto = cita.puesto;
    if (conv != null && estado == EstadoInscripcion.espera) {
      final miembros = ref.watch(miembrosPorIdProvider(cita.ligaId));
      final esp = ordenarEspera(conv.where((i) => i.estado == EstadoInscripcion.espera).toList(), miembros,
          porPrioridad: mi?.liga.fijosPrimero ?? true);
      puesto = esp.indexWhere((i) => i.miembroId == cita.miembroId) + 1;
    }
    final faltan = cita.plazas - ocupadas;
    final dentro = estado != null && estado.ocupaPlaza;
    final llenoSinMi = faltan <= 0 && !dentro && estado != EstadoInscripcion.espera && estado != EstadoInscripcion.baja;
    final aleatoria = mi?.liga.aperturaAleatoria ?? true;
    final abre = aperturaEfectiva(ref, cita.partidoId, cita.abreEn, aleatoria);
    final cerrada = _situacion(estado, cita.fijo, abre) == _Situacion.cerrada;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    const blanco = Colors.white;
    final suave = Colors.white.withValues(alpha: 0.75);
    final precio = mi?.liga.precioEstimado;

    Future<void> cambiar(EstadoInscripcion e) async {
      HapticFeedback.selectionClick();
      final antes = estado;
      final ok = await ejecutar(context, () => PartidosRepo.cambiarEstado(cita.partidoId, cita.miembroId, e));
      if (ok && context.mounted && e == EstadoInscripcion.confirmado) Celebracion.confeti(context, grande: false);
      if (ok && context.mounted && antes != null) {
        avisoDeshacer(context, tr('Cambiado'), () => PartidosRepo.cambiarEstado(cita.partidoId, cita.miembroId, antes));
      }
    }

    Future<void> elegirOtra() async {
      final r = await showModalBottomSheet<EstadoInscripcion>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: Icon(Icons.check_circle_outline, color: AppColores.of(c).exito),
              title: Tx('Voy'),
              onTap: () => Navigator.pop(c, EstadoInscripcion.confirmado),
            ),
            ListTile(
              leading: const Icon(Icons.close),
              title: Tx('No voy'),
              onTap: () => Navigator.pop(c, EstadoInscripcion.baja),
            ),
          ]),
        ),
      );
      if (r != null && r != estado) await cambiar(r);
    }

    Widget etiqueta(IconData icono, String txt, {Color? color, Color? texto}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: color ?? Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, size: 20, color: texto ?? blanco),
            const SizedBox(width: 8),
            Text(txt, style: t.titleMedium?.copyWith(color: texto ?? blanco, fontWeight: FontWeight.w800)),
          ]),
        );
    final botonPrincipal = FilledButton.styleFrom(
      backgroundColor: blanco,
      foregroundColor: fondoDestacado(cs),
      minimumSize: const Size.fromHeight(58),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      textStyle: t.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 18),
    );

    final Widget respuesta;
    if (mi?.yo.espectador ?? false) {
      // 0102: un espectador no juega: en su lugar, su alineación del Fantasy
      respuesta = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        etiqueta(Icons.visibility_outlined, tr('Espectador')),
        const SizedBox(height: 12),
        if (mi!.liga.fantasyActivo)
          FilledButton.icon(
            style: botonPrincipal,
            onPressed: () async {
              await ref.read(ligaActivaIdProvider.notifier).elegir(cita.ligaId);
              if (context.mounted) context.go('/fantasy');
            },
            icon: const Icon(Icons.shield_outlined),
            label: Text(tr('Hacer mi alineación')),
          ),
      ]);
    } else if (cerrada) {
      respuesta = Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          const Icon(Icons.lock_clock, color: blanco),
          const SizedBox(width: 12),
          Expanded(
            child: Text(textoApertura(abre!, aleatoria), style: t.bodyMedium?.copyWith(color: blanco, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
    } else if (llenoSinMi) {
      respuesta = FilledButton.icon(
        style: botonPrincipal,
        onPressed: () => cambiar(EstadoInscripcion.confirmado),
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(tr('Apuntarme de suplente')),
      );
    } else if (estado == EstadoInscripcion.espera) {
      respuesta = Row(children: [
        etiqueta(Icons.hourglass_top, puesto == null ? tr('Suplente') : trf('Suplente nº {n}', {'n': puesto})),
        const Spacer(),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: blanco),
          onPressed: () => cambiar(EstadoInscripcion.baja),
          child: Text(tr('Quitarme')),
        ),
      ]);
    } else if (estado == EstadoInscripcion.confirmado || estado == EstadoInscripcion.baja) {
      final voy = estado == EstadoInscripcion.confirmado;
      respuesta = Row(children: [
        etiqueta(voy ? Icons.check_circle : Icons.cancel, tr(voy ? 'Vas' : 'No vas'),
            color: voy ? AppColores.of(context).exito : colorNoVoy, texto: voy ? textoSobre(AppColores.of(context).exito) : textoNoVoy),
        const Spacer(),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: blanco),
          onPressed: elegirOtra,
          child: Text(tr('Cambiar')),
        ),
      ]);
    } else {
      // Solo «Voy» y «No voy», del mismo tamaño. «No voy» en ámbar: ni rojo (errores) ni gris.
      respuesta = Row(children: [
        Expanded(
          child: FilledButton.icon(
            style: botonPrincipal,
            onPressed: () => cambiar(EstadoInscripcion.confirmado),
            icon: Icon(Icons.check, color: AppColores.of(context).exito),
            label: Text(tr('Voy')),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            style: botonPrincipal.copyWith(
              backgroundColor: const WidgetStatePropertyAll(colorNoVoy),
              foregroundColor: const WidgetStatePropertyAll(textoNoVoy),
            ),
            onPressed: () => cambiar(EstadoInscripcion.baja),
            icon: const Icon(Icons.close),
            label: Text(tr('No voy')),
          ),
        ),
      ]);
    }

    return GuiaObjetivo(
      id: 'inicio.tarjeta',
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: BoxDecoration(
          color: fondoDestacado(cs),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [BoxShadow(color: fondoDestacado(cs).withValues(alpha: 0.28), blurRadius: 28, offset: const Offset(0, 12))],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () async {
              await ref.read(ligaActivaIdProvider.notifier).elegir(cita.ligaId);
              if (context.mounted) context.push('/partidos/${cita.partidoId}');
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  tr('Próximo partido').toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.labelMedium?.copyWith(color: suave, fontWeight: FontWeight.w700, letterSpacing: 0.8),
                ),
                const SizedBox(height: 8),
                // En una línea; en móviles estrechos o con letra grande, encoge en vez de cortarse
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(fechaHora(cita.fecha),
                      maxLines: 1,
                      style: t.headlineMedium?.copyWith(color: blanco, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                ),
                if (mostrarLiga)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(cita.liga, style: t.titleMedium?.copyWith(color: blanco, fontWeight: FontWeight.w700)),
                  ),
                if (!cita.horaConfirmada)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(tr('Hora por confirmar'), style: t.labelLarge?.copyWith(color: const Color(0xFFF5C46B))),
                  ),
                const SizedBox(height: 8),
                Text(
                  [if (cita.campo != null) cita.campo!, if (precio != null) euros(precio)].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyLarge?.copyWith(color: suave),
                ),
                // 0105: cada deporte con sus palabras (pista, piscina; petos, gorros…)
                Builder(builder: (context) {
                  final liga = (ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[])
                      .where((l) => l.liga.id == cita.ligaId)
                      .firstOrNull
                      ?.liga;
                  if (liga == null || liga.esFutbol) return const SizedBox.shrink();
                  final r = ref.watch(reglasLigaProvider((deporte: liga.deporte, cambios: liga.reglasDeporte)));
                  if (r == null) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(trf('{d} en {l} · trae {m}', {'d': tr(r.deporte.nombre), 'l': tr(r.lugar), 'm': tr(r.material)}),
                        style: t.bodySmall?.copyWith(color: suave)),
                  );
                }),
                const SizedBox(height: 16),
                // Completo: basta con decirlo. Si faltan, cuántos y la barra
                if (faltan <= 0)
                  Text(trf('Completo: {n} de {p}', {'n': ocupadas, 'p': cita.plazas}),
                      style: t.titleMedium?.copyWith(color: blanco, fontWeight: FontWeight.w700))
                else ...[
                  Row(children: [
                    Text(trf('{n} de {p}', {'n': ocupadas, 'p': cita.plazas}),
                        style: t.titleMedium?.copyWith(color: blanco, fontWeight: FontWeight.w800)),
                    const Spacer(),
                    Text(plural(faltan, 'queda {n} plaza', 'quedan {n} plazas'),
                        style: t.bodySmall?.copyWith(color: suave)),
                  ]),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      color: blanco,
                      backgroundColor: Colors.white.withValues(alpha: 0.16),
                      value: cita.plazas == 0 ? 0 : (ocupadas / cita.plazas).clamp(0.0, 1.0).toDouble(),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                GuiaObjetivo(id: 'inicio.voy', child: respuesta),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una cita: liga (color), día y hora en grande, cuántos van, mi estado y los botones.
/// Escucha la convocatoria en tiempo real: lo que cambie cualquiera se ve al momento.
class _TarjetaCita extends ConsumerWidget {
  const _TarjetaCita(
      {super.key, required this.cita, required this.colorLiga, required this.mostrarLiga, this.destacada = false});
  final CitaAgenda cita;
  final Color colorLiga;
  final bool mostrarLiga, destacada;

  /// «Hoy», «Mañana» o «En 3 días»
  static String cuando(DateTime f) {
    final hoy = DateTime.now();
    final d = DateTime(f.year, f.month, f.day).difference(DateTime(hoy.year, hoy.month, hoy.day)).inDays;
    if (d <= 0) return tr('Hoy');
    if (d == 1) return tr('Mañana');
    return trf('En {n} días', {'n': d});
  }

  Future<void> _compartir(BuildContext context, WidgetRef ref) async {
    final mi = ref.read(misLigasProvider).valueOrNull?.where((l) => l.liga.id == cita.ligaId).firstOrNull;
    if (mi == null) return;
    try {
      final r = Map<String, dynamic>.from(await sb.rpc('resumen_compartir', params: {'p_partido': cita.partidoId}) as Map);
      if (!context.mounted) return;
      await compartirTexto(context, textoPartido(r, mi.liga, cita.partidoId), tarjeta: TarjetaPartido(r: r, liga: mi.liga));
    } catch (e) {
      if (context.mounted) mostrarError(context, e);
    }
  }

  Future<void> _abrir(BuildContext context, WidgetRef ref) async {
    await ref.read(ligaActivaIdProvider.notifier).elegir(cita.ligaId);
    if (context.mounted) context.push('/partidos/${cita.partidoId}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Mientras llega el tiempo real (o si viene vacío), vale lo que dijo el servidor
    final vivo = ref.watch(convocatoriaResumenProvider(cita.partidoId)).valueOrNull;
    final conv = (vivo == null || vivo.isEmpty) ? null : vivo;
    final mia = conv?.where((i) => i.miembroId == cita.miembroId).firstOrNull;
    final estado = conv == null ? cita.miEstado : mia?.estado;
    final ocupadas = conv == null ? cita.ocupadas : conv.where((i) => i.estado.ocupaPlaza).length;
    int? puesto = cita.puesto;
    if (conv != null && estado == EstadoInscripcion.espera) {
      final miembros = ref.watch(miembrosPorIdProvider(cita.ligaId));
      final esp = ordenarEspera(conv.where((i) => i.estado == EstadoInscripcion.espera).toList(), miembros,
          porPrioridad: ref.watch(misLigasProvider).valueOrNull?.where((l) => l.liga.id == cita.ligaId).firstOrNull
                  ?.liga.fijosPrimero ?? true);
      puesto = esp.indexWhere((i) => i.miembroId == cita.miembroId) + 1;
    }
    final faltan = cita.plazas - ocupadas;
    // Lo que se enseña: los que han confirmado; los fijos sin contestar y los «en duda», aparte
    final confirmados = conv == null ? ocupadas : conv.where((i) => i.estado == EstadoInscripcion.confirmado).length;
    final porConfirmar = ocupadas - confirmados;
    final dentro = estado != null && estado.ocupaPlaza;
    // 0069: cupo completo y no soy titular → solo «Apuntarme de suplente» (sin Voy/Duda/No voy ni «¡Responde!»)
    final llenoSinMi = faltan <= 0 && !dentro && estado != EstadoInscripcion.espera && estado != EstadoInscripcion.baja;
    final aleatoria = ref.watch(misLigasProvider).valueOrNull?.where((l) => l.liga.id == cita.ligaId).firstOrNull
            ?.liga.aperturaAleatoria ?? true;
    final abre = aperturaEfectiva(ref, cita.partidoId, cita.abreEn, aleatoria);
    var sit = _situacion(estado, cita.fijo, abre);
    if (llenoSinMi && sit == _Situacion.responde) sit = _Situacion.completo;
    // 0069: «¡Responde!» (y su borde) solo en el próximo partido; en los siguientes, una etiqueta tranquila
    if (!destacada && sit == _Situacion.responde) sit = _Situacion.sinResponder;
    final a = _aspecto(context, sit, puesto);
    // «¡Responde!» (y el borde de color) solo en el próximo partido; en los demás, la tarjeta va sin etiqueta
    final verEstado = !(sit == _Situacion.responde && !destacada);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final dia = DateFormat('EEEE d MMM', idiomaActual).format(cita.fecha);
    final hora = DateFormat('HH:mm').format(cita.fecha);

    Future<void> cambiar(EstadoInscripcion e) async {
      HapticFeedback.selectionClick();
      final antes = estado;
      final ok = await ejecutar(context, () => PartidosRepo.cambiarEstado(cita.partidoId, cita.miembroId, e));
      if (ok && context.mounted && e == EstadoInscripcion.confirmado) Celebracion.confeti(context, grande: false);
      if (ok && context.mounted && antes != null) {
        avisoDeshacer(context, tr('Cambiado'), () => PartidosRepo.cambiarEstado(cita.partidoId, cita.miembroId, antes));
      }
    }

    Widget mini(EstadoInscripcion e, String texto, IconData icono, Color color) {
      final sel = estado == e;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: SizedBox(
            height: 44,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (c, an) => ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(an), child: c),
              layoutBuilder: (actual, previos) => Stack(fit: StackFit.expand, children: [...previos, if (actual != null) actual]),
              child: KeyedSubtree(key: ValueKey(sel), child: sel
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: color,
                        foregroundColor: e == EstadoInscripcion.baja ? textoNoVoy : textoSobre(color),
                        padding: EdgeInsets.zero),
                    onPressed: () {},
                    icon: Icon(icono, size: 18),
                    label: Text(tr(texto)),
                  )
                : OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: color, side: BorderSide(color: color.withValues(alpha: 0.45)), padding: EdgeInsets.zero),
                    onPressed: () => cambiar(e),
                    icon: Icon(icono, size: 18),
                    label: Text(tr(texto)),
                  )),
            ),
          ),
        ),
      );
    }

    // Admin de esa liga: cuántos activos no han respondido (con la convocatoria abierta)
    var sinResponder = 0;
    final soyAdmin =
        ref.watch(misLigasProvider).valueOrNull?.where((l) => l.liga.id == cita.ligaId).firstOrNull?.soyAdmin ?? false;
    if (soyAdmin && conv != null && sit != _Situacion.cerrada) {
      final activos = ref
          .watch(miembrosProvider(cita.ligaId))
          .valueOrNull
          ?.where((m) => m.estado == EstadoMiembro.activo && m.perfilId != null)
          .map((m) => m.id)
          .toSet();
      if (activos != null) {
        final respondieron = {
          for (final i in conv)
            if (i.estado != EstadoInscripcion.pendiente) i.miembroId,
        };
        sinResponder = activos.difference(respondieron).length;
      }
    }
    final Widget acciones;
    final soyEspectador = ref.watch(misLigasProvider).valueOrNull?.where((l) => l.liga.id == cita.ligaId).firstOrNull
            ?.yo.espectador ?? false;
    if (soyEspectador) {
      acciones = Text(tr('Eres espectador: juegas al Fantasy desde la grada'), style: t.bodySmall);
    } else if (sit == _Situacion.cerrada) {
      acciones = Text(textoApertura(abre!, aleatoria), style: t.bodySmall);
    } else if (llenoSinMi) {
      acciones = SizedBox(
        width: double.infinity,
        height: 44,
        child: FilledButton.icon(
          onPressed: () => cambiar(EstadoInscripcion.confirmado),
          icon: const Icon(Icons.person_add_alt_1, size: 18),
          label: Text(tr('Apuntarme de suplente')),
        ),
      );
    } else if (cita.fijo || dentro) {
      acciones = Row(children: [
        mini(EstadoInscripcion.confirmado, 'Voy', Icons.check, AppColores.of(context).exito),
        mini(EstadoInscripcion.baja, 'No voy', Icons.close, estado == EstadoInscripcion.baja ? colorNoVoy : noVoySinElegir(context)),
      ]);
    } else if (estado == EstadoInscripcion.espera) {
      acciones = Align(
        alignment: Alignment.centerRight,
        child: TextButton(onPressed: () => cambiar(EstadoInscripcion.baja), child: Text(tr('Quitarme'))),
      );
    } else {
      acciones = SizedBox(
        width: double.infinity,
        height: 44,
        child: FilledButton.icon(
          onPressed: () => cambiar(EstadoInscripcion.confirmado),
          icon: const Icon(Icons.person_add_alt_1, size: 18),
          label: Text(tr('Apuntarme de suplente')),
        ),
      );
    }

    final cabecera = !destacada
        ? null
        : Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [cs.primary, Color.lerp(cs.primary, Colors.black, 0.3)!]),
            ),
            child: Row(children: [
              Icon(Icons.sports_soccer, size: 18, color: cs.onPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${tr('Tu próximo partido')} · ${cuando(cita.fecha)}',
                    style: t.labelLarge?.copyWith(color: cs.onPrimary, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
              ),
              IconButton(
                tooltip: tr('Compartir en WhatsApp'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.share, size: 20, color: cs.onPrimary),
                onPressed: () => _compartir(context, ref),
              ),
            ]),
          );
    return GuiaObjetivo(id: destacada ? 'inicio.tarjeta' : null, child: Card(
      margin: EdgeInsets.fromLTRB(16, destacada ? 8 : 6, 16, destacada ? 10 : 6),
      elevation: destacada ? 3 : null,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(destacada ? 20 : 16),
        side: sit == _Situacion.responde && destacada ? BorderSide(color: a.color, width: 2) : BorderSide.none,
      ),
      child: InkWell(
        onTap: () => _abrir(context, ref),
        // 9: mantener pulsado = acciones rápidas sin entrar al partido
        onLongPress: sit == _Situacion.cerrada
            ? null
            : () async {
                HapticFeedback.mediumImpact();
                Analitica.evento('acciones_rapidas');
                final r = await showModalBottomSheet<String>(
                  context: context,
                  showDragHandle: true,
                  builder: (c) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                        child: Text('$dia · $hora', style: Theme.of(c).textTheme.titleMedium),
                      ),
                      if (llenoSinMi)
                        ListTile(
                          leading: const Icon(Icons.hourglass_top_outlined),
                          title: Tx('Apuntarme de suplente'),
                          onTap: () => Navigator.pop(c, 'espera'),
                        )
                      else ...[
                        ListTile(
                          leading: Icon(Icons.check_circle_outline, color: AppColores.of(c).exito),
                          title: Tx('Voy'),
                          selected: estado == EstadoInscripcion.confirmado,
                          onTap: () => Navigator.pop(c, 'voy'),
                        ),
                      ],
                      ListTile(
                        leading: const Icon(Icons.cancel_outlined),
                        title: Tx('No voy'),
                        selected: estado == EstadoInscripcion.baja,
                        onTap: () => Navigator.pop(c, 'baja'),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.share_outlined),
                        title: Tx('Compartir por WhatsApp'),
                        onTap: () => Navigator.pop(c, 'compartir'),
                      ),
                      ListTile(
                        leading: const Icon(Icons.open_in_new),
                        title: Tx('Abrir el partido'),
                        onTap: () => Navigator.pop(c, 'abrir'),
                      ),
                    ]),
                  ),
                );
                if (!context.mounted || r == null) return;
                switch (r) {
                  case 'voy':
                    await cambiar(EstadoInscripcion.confirmado);
                  case 'duda':
                    await cambiar(EstadoInscripcion.duda);
                  case 'baja':
                    await cambiar(EstadoInscripcion.baja);
                  case 'espera':
                    await cambiar(EstadoInscripcion.espera);
                  case 'compartir':
                    await _compartir(context, ref);
                  case 'abrir':
                    await _abrir(context, ref);
                }
              },
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (cabecera != null) cabecera,
          // Franja de color de la liga a la izquierda (sin IntrinsicHeight: en la web daba «RenderBox was not laid out»)
          DecoratedBox(
          decoration: BoxDecoration(border: Border(left: BorderSide(color: colorLiga, width: 7))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (mostrarLiga)
                      Expanded(
                        child: Text(cita.liga.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.labelMedium?.copyWith(color: textoDeLiga(context, colorLiga), fontWeight: FontWeight.w800, letterSpacing: 0.4)),
                      )
                    else
                      const Spacer(),
                    // Mi estado, bien visible
                    if (verEstado)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: a.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(a.icono, size: 16, color: a.color),
                        const SizedBox(width: 4),
                        Text(a.texto, style: t.labelLarge?.copyWith(color: a.color, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text('${dia[0].toUpperCase()}${dia.substring(1)}', style: t.titleMedium),
                  Row(children: [
                    Text(hora, style: (destacada ? t.displaySmall : t.headlineMedium)?.copyWith(fontWeight: FontWeight.w800, height: 1.1)),
                    if (!cita.horaConfirmada) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: tr('Hora por confirmar'),
                        child: Icon(Icons.schedule, size: 18, color: AppColores.of(context).aviso),
                      ),
                    ],
                    const Spacer(),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      CifraAnimada('$confirmados/${cita.plazas}',
                          style: (destacada ? t.headlineMedium : t.titleLarge)?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                          porConfirmar > 0
                              ? trf('{n} sin confirmar', {'n': porConfirmar})
                              : (faltan > 0 ? trf('faltan {n}', {'n': faltan}) : tr('completo')),
                          style: t.labelSmall?.copyWith(
                              color: porConfirmar > 0 || faltan > 0 ? AppColores.of(context).aviso : cs.onSurfaceVariant)),
                    ]),
                  ]),
                  if ((cita.campo ?? '').isNotEmpty)
                    Row(children: [
                      Icon(Icons.place_outlined, size: 14, color: cs.onSurfaceVariant),
                      const SizedBox(width: 2),
                      Expanded(child: Text(cita.campo!, style: t.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ]),
                  // 0071: el tiempo a la hora del partido y, si puede llover, «¿Se juega?»
                  TiempoCita(cita: cita),
                  const SizedBox(height: 8),
                  GuiaObjetivo(id: destacada ? 'inicio.voy' : null, child: acciones),
                  // 0069: el admin ve cuántos no han respondido y les insiste con un toque
                  if (sinResponder > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        Icon(Icons.hourglass_empty, size: 16, color: cs.onSurfaceVariant),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                              sinResponder == 1 ? tr('1 sin responder') : trf('{n} sin responder', {'n': sinResponder}),
                              style: t.bodySmall),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: () => ejecutar(context, () async {
                            final n = await PartidosRepo.insistirConvocatoria(cita.partidoId);
                            if (context.mounted) {
                              mostrarOk(context, n == 1 ? tr('Aviso enviado a 1 jugador') : trf('Avisos enviados a {n} jugadores', {'n': n}));
                            }
                          }),
                          icon: const Icon(Icons.notifications_active_outlined, size: 18),
                          label: Text(tr('Insistir')),
                        ),
                      ]),
                    ),
                ]),
              ),
            ),
          ]),
          ),
        ]),
      ),
    ));
  }
}

/// 0071: previsión del tiempo de la cita (si la liga tiene la ubicación del campo) y votación «¿Se juega?» si llueve.
class TiempoCita extends StatelessWidget {
  const TiempoCita({super.key, required this.cita});
  final CitaAgenda cita;

  @override
  Widget build(BuildContext context) => TiempoPartido(ligaId: cita.ligaId, partidoId: cita.partidoId, fecha: cita.fecha);
}

/// La previsión a la hora del partido: con la ubicación del campo y, si no la hay, el centro de la ciudad de la liga.
Tiempo? _tiempoDe(WidgetRef ref, String ligaId, DateTime fecha) {
  final liga = ref.watch(misLigasProvider).valueOrNull?.where((l) => l.liga.id == ligaId).firstOrNull?.liga;
  if (liga == null) return null;
  var lat = liga.campoLat, lon = liga.campoLon;
  if (lat == null || lon == null) {
    final ciudad = liga.ciudad?.trim() ?? '';
    if (ciudad.isEmpty) return null;
    final c = ref.watch(coordsCiudadProvider(ciudad)).valueOrNull;
    if (c == null) return null;
    lat = c.lat;
    lon = c.lon;
  }
  return ref.watch(tiempoProvider((lat: lat, lon: lon, fecha: fecha))).valueOrNull;
}

/// El tiempo en una línea junto a la hora del partido: icono, grados y, si puede llover, la probabilidad.
class TiempoCorto extends ConsumerWidget {
  const TiempoCorto({super.key, required this.ligaId, required this.fecha});
  final String ligaId;
  final DateTime fecha;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final x = _tiempoDe(ref, ligaId, fecha);
    if (x == null) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final color = x.puedeLlover ? AppColores.of(context).aviso : Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: '${x.temperatura.round()}° · ${x.texto}',
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 8),
        Icon(x.icono, size: 16, color: color),
        const SizedBox(width: 3),
        Text('${x.temperatura.round()}°${x.probLluvia >= 20 ? ' · ${x.probLluvia} %' : ''}', style: t.bodySmall?.copyWith(color: color)),
      ]),
    );
  }
}

/// El tiempo a la hora del partido y, si puede llover, la votación «¿Se juega?».
class TiempoPartido extends ConsumerWidget {
  const TiempoPartido({super.key, required this.ligaId, required this.partidoId, required this.fecha, this.soloVoto = false});
  final String ligaId, partidoId;
  final DateTime fecha;

  /// En el partido el tiempo ya sale arriba: aquí, solo la votación.
  final bool soloVoto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(misLigasProvider).valueOrNull?.where((l) => l.liga.id == ligaId).firstOrNull;
    final tiempo = _tiempoDe(ref, ligaId, fecha);
    if (mi == null || tiempo == null || (soloVoto && !tiempo.puedeLlover)) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final col = AppColores.of(context);
    final fila = Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        Icon(tiempo.icono, size: 18, color: tiempo.puedeLlover ? col.aviso : cs.onSurfaceVariant),
        const SizedBox(width: 6),
        Flexible(
          child: Text('${tiempo.temperatura.round()}° · ${tiempo.texto}', style: t.bodySmall, overflow: TextOverflow.ellipsis),
        ),
        if (tiempo.probLluvia > 0) ...[
          const SizedBox(width: 8),
          Icon(Icons.water_drop_outlined, size: 14, color: tiempo.puedeLlover ? col.aviso : cs.onSurfaceVariant),
          Text(' ${tiempo.probLluvia} %', style: t.bodySmall),
        ],
      ]),
    );
    if (!tiempo.puedeLlover) return fila;

    final votos = ref.watch(seJuegaProvider((partido: partidoId, yo: mi.yo.id))).valueOrNull;
    Future<void> votar(bool juega) async {
      final ok = await ejecutar(context, () => sb.rpc('votar_se_juega', params: {'p_partido': partidoId, 'p_juega': juega}));
      if (ok) ref.invalidate(seJuegaProvider((partido: partidoId, yo: mi.yo.id)));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!soloVoto) fila,
      Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
        decoration: BoxDecoration(color: col.aviso.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Puede llover. ¿Se juega?'), style: t.titleSmall),
              if (votos != null && votos.si + votos.no > 0)
                Text(trf('Sí {s} · No {n}', {'s': votos.si, 'n': votos.no}), style: t.bodySmall),
              if (mi.soyAdmin)
                Text(tr('Si se suspende, cancélalo desde el partido.'), style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ),
          for (final (juega, texto) in [(true, 'Sí'), (false, 'No')])
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: (votos?.mio == juega)
                  ? FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size(52, 36), padding: EdgeInsets.zero),
                      onPressed: () => votar(juega),
                      child: Text(tr(texto)))
                  : OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(52, 36), padding: EdgeInsets.zero),
                      onPressed: () => votar(juega),
                      child: Text(tr(texto))),
            ),
        ]),
      ),
    ]);
  }
}
