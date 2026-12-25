import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/avatar.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/reglamento_repo.dart';
import 'reglamento_screen.dart';

final votacionesProvider = FutureProvider.autoDispose.family<List<Votacion>, String>(
  (ref, ligaId) => ReglamentoRepo.votaciones(ligaId),
);
final resultadoVotacionProvider = FutureProvider.autoDispose.family<ResultadoVotacion, String>(
  (ref, id) => ReglamentoRepo.resultados(id),
);

/// Votaciones de la liga: las crea el admin (preguntas libres o cambios del reglamento) y votan todos.
class VotacionesScreen extends ConsumerWidget {
  const VotacionesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final lista = ref.watch(votacionesProvider(mi.liga.id));
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Tx('Votaciones')),
      floatingActionButton: mi.soyAdmin
          ? FloatingActionButton.extended(
              onPressed: () async {
                final tipo = await showModalBottomSheet<String>(
                  context: context,
                  showDragHandle: true,
                  builder: (c) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ListTile(
                        leading: const Icon(Icons.how_to_vote_outlined),
                        title: const Tx('Votación'),
                        subtitle: const Tx('Una pregunta, cada uno elige una opción'),
                        onTap: () => Navigator.pop(c, 'votacion'),
                      ),
                      ListTile(
                        leading: const Icon(Icons.event_note_outlined),
                        title: const Tx('Encuesta de día y hora'),
                        subtitle: const Tx('Propón fechas; cada uno marca todas las que le van bien'),
                        onTap: () => Navigator.pop(c, 'fechas'),
                      ),
                    ]),
                  ),
                );
                if (!context.mounted || tipo == null) return;
                tipo == 'fechas' ? await nuevaEncuestaFechas(context, ref, mi) : await nuevaVotacion(context, ref, mi);
              },
              icon: const Icon(Icons.add),
              label: const Tx('Nueva votación'),
            )
          : null,
      body: lista.when(
        loading: () => const Cargando(),
        error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(votacionesProvider(mi.liga.id))),
        data: (vs) {
          if (vs.isEmpty) {
            return Vacio(
              mi.soyAdmin
                  ? 'Pregunta a la liga lo que quieras o somete a votación un cambio del reglamento.'
                  : 'Cuando el administrador abra una votación, aparecerá aquí.',
              icono: Icons.how_to_vote_outlined,
              titulo: 'Sin votaciones',
            );
          }
          final abiertas = vs.where((v) => v.abierta).toList();
          final cerradas = vs.where((v) => !v.abierta).toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(votacionesProvider(mi.liga.id)),
            child: ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 96), children: [
              if (abiertas.isNotEmpty)
                Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Tx('Abiertas', style: t.titleMedium)),
              for (final v in abiertas) _TarjetaVotacion(v: v, mi: mi),
              if (cerradas.isNotEmpty)
                Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Tx('Cerradas', style: t.titleMedium)),
              for (final v in cerradas) _TarjetaVotacion(v: v, mi: mi),
            ]),
          );
        },
      ),
    );
  }
}

class _TarjetaVotacion extends ConsumerWidget {
  const _TarjetaVotacion({required this.v, required this.mi});
  final Votacion v;
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(resultadoVotacionProvider(v.id)).valueOrNull;
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final abierta = v.abierta;
    // Mientras está abierta, los resultados se ven después de votar (para no condicionar)
    final verResultados = !abierta || (res?.heVotado ?? false);

    Future<void> votar(int i) async {
      if (v.multiple) {
        final mias = {...?res?.misOpciones};
        mias.contains(i) ? mias.remove(i) : mias.add(i);
        final ok = await ejecutar(context, () => ReglamentoRepo.votarEncuesta(v.id, mias));
        if (ok) ref.invalidate(resultadoVotacionProvider(v.id));
        return;
      }
      final ok = await ejecutar(context, () => ReglamentoRepo.votar(v.id, i), ok: 'Voto guardado');
      if (ok) ref.invalidate(resultadoVotacionProvider(v.id));
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(v.titulo, style: t.titleMedium)),
            if (mi.soyAdmin && abierta)
              PopupMenuButton<String>(
                onSelected: (a) async {
                  final cancelar = a == 'cancelar';
                  if (!await confirmar(context, cancelar ? 'Cancelar votación' : 'Cerrar ya',
                      cancelar ? 'Se anula sin resultado.' : (v.reglaClave != null ? 'Se cierra ahora con los votos que hay y, si gana una opción, se aplica al reglamento.' : 'Se cierra ahora con los votos que hay.'),
                      accion: cancelar ? 'Cancelar votación' : 'Cerrar',
                      tipo: cancelar ? TipoConfirmacion.peligro : TipoConfirmacion.normal)) {
                    return;
                  }
                  if (!context.mounted) return;
                  final ok = await ejecutar(context, () => ReglamentoRepo.cerrar(v.id, cancelar: cancelar));
                  if (ok) {
                    ref.invalidate(votacionesProvider(mi.liga.id));
                    ref.invalidate(reglamentoProvider(mi.liga.id));
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'cerrar', child: Tx('Cerrar ya')),
                  PopupMenuItem(value: 'cancelar', child: Tx('Cancelar votación')),
                ],
              ),
          ]),
          if (v.descripcion != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(v.descripcion!)),
          const SizedBox(height: 4),
          Text(
            [
              if (v.reglaClave != null) tr('Cambia el reglamento'),
              if (v.multiple) tr('Marca todas las que te vayan bien'),
              tr(v.anonima ? 'Anónima' : 'Voto público'),
              abierta ? trf('Cierra {a}', {'a': fechaHora(v.cierraEn)}) : tr(v.estado == 'cerrada' ? 'Cerrada' : 'Cancelada'),
              if (res != null) trf('{a} de {b} han votado', {'a': res.total, 'b': res.censo}),
            ].join(' · '),
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < v.opciones.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6, right: 8),
              child: _Opcion(
                texto: v.opciones[i],
                elegida: v.multiple ? (res?.misOpciones.contains(i) ?? false) : res?.miVoto == i,
                multiple: v.multiple,
                ganadora: !abierta && v.ganadora == i,
                pct: verResultados && res != null && res.total > 0 ? res.votos(i) / res.total : null,
                votos: verResultados ? res?.votos(i) : null,
                quien: verResultados && !v.anonima && res != null
                    ? [for (final id in res.quien(i)) miembros[id]]
                    : const [],
                onTap: abierta ? () => votar(i) : null,
              ),
            ),
          if (!abierta && v.estado == 'cerrada')
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                v.ganadora == null
                    ? tr('Sin ganadora (empate o sin votos): no cambia nada.')
                    : v.aplicada
                        ? trf('Ganó «{a}» y ya está en el reglamento.', {'a': v.opciones[v.ganadora!]})
                        : trf('Ganó «{a}».', {'a': v.opciones[v.ganadora!]}),
                style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Opcion extends StatelessWidget {
  const _Opcion({required this.texto, required this.elegida, required this.ganadora, this.pct, this.votos,
      this.quien = const [], this.onTap, this.multiple = false});
  final String texto;
  final bool elegida, ganadora, multiple;
  final double? pct;
  final int? votos;
  final List<Miembro?> quien;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final borde = elegida || ganadora ? cs.primary : cs.outlineVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(border: Border.all(color: borde, width: elegida ? 2 : 1), borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          if (pct != null)
            Positioned.fill(
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: pct!.clamp(0.0, 1.0),
                child: ColoredBox(color: cs.primary.withValues(alpha: ganadora ? 0.22 : 0.10)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(multiple
                      ? (elegida ? Icons.check_box : Icons.check_box_outline_blank)
                      : (elegida ? Icons.check_circle : Icons.radio_button_unchecked),
                  size: 20, color: elegida ? cs.primary : cs.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(child: Text(texto, style: TextStyle(fontWeight: ganadora ? FontWeight.w700 : null))),
              if (quien.isNotEmpty) PilaAvatares(quien.whereType<Miembro>().toList(), radio: 10, max: 4),
              if (votos != null) ...[
                const SizedBox(width: 8),
                Text('$votos${pct != null ? ' · ${(pct! * 100).round()} %' : ''}'),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Formulario de nueva votación (admin). Con [regla], las opciones salen de los valores posibles de la regla.
Future<void> nuevaVotacion(BuildContext context, WidgetRef ref, MiLiga mi, {ReglaJuego? regla}) async {
  final titulo = TextEditingController(text: regla == null ? '' : trf('¿Cómo jugamos: {a}?', {'a': regla.titulo.toLowerCase()}));
  final descripcion = TextEditingController(
      text: regla == null ? '' : trf('Ahora: {a}. La opción ganadora pasará al reglamento.', {'a': regla.textoValor}));
  final opciones = regla == null
      ? [TextEditingController(text: tr('Sí')), TextEditingController(text: tr('No'))]
      : <TextEditingController>[];
  var horas = 48;
  var anonima = true;
  final creada = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(regla == null ? tr('Nueva votación') : trf('Votar: {a}', {'a': regla.titulo}), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(controller: titulo, maxLength: 140, decoration:  InputDecoration(labelText: tr('Pregunta'))),
            const SizedBox(height: 12),
            TextField(controller: descripcion, maxLines: 3, minLines: 1, decoration:  InputDecoration(labelText: tr('Detalle (opcional)'))),
            const SizedBox(height: 12),
            Tx('Opciones', style: Theme.of(ctx).textTheme.labelLarge),
            if (regla != null)
              for (final v in regla.valoresPosibles)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.radio_button_unchecked, size: 18),
                  title: Text(regla.texto(v)),
                  trailing: v == regla.valor ? const Tx('actual') : null,
                )
            else ...[
              for (var i = 0; i < opciones.length; i++)
                Row(children: [
                  Expanded(child: TextField(controller: opciones[i], decoration: InputDecoration(hintText: trf('Opción {a}', {'a': i + 1})))),
                  if (opciones.length > 2)
                    IconButton(tooltip: tr('Quitar'), onPressed: () => setState(() => opciones.removeAt(i)), icon: const Icon(Icons.close)),
                ]),
              if (opciones.length < 6)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => opciones.add(TextEditingController())),
                    icon: const Icon(Icons.add),
                    label: const Tx('Añadir opción'),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Tx('Duración', style: Theme.of(ctx).textTheme.labelLarge),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final h in const [24, 48, 72, 168])
                ChoiceChip(
                  label: Text(h == 168 ? tr('1 semana') : (h == 24 ? tr('1 día') : trf('{a} días', {'a': h ~/ 24}))),
                  selected: horas == h,
                  onSelected: (_) => setState(() => horas = h),
                ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Tx('Voto anónimo'),
              subtitle: Tx(anonima ? 'Solo se ve el recuento' : 'Se ve quién votó qué'),
              value: anonima,
              onChanged: (v) => setState(() => anonima = v),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () async {
                final ops = regla == null
                    ? [for (final c in opciones) c.text.trim()].where((s) => s.isNotEmpty).toList()
                    : [for (final v in regla.valoresPosibles) regla.texto(v)];
                if (titulo.text.trim().length < 3 || ops.length < 2) {
                  mostrarError(ctx, 'Escribe la pregunta y al menos dos opciones');
                  return;
                }
                final ok = await ejecutar(
                  ctx,
                  () => ReglamentoRepo.crearVotacion(
                    ligaId: mi.liga.id,
                    titulo: titulo.text.trim(),
                    descripcion: descripcion.text.trim(),
                    opciones: ops,
                    cierraEn: DateTime.now().add(Duration(hours: horas)),
                    reglaClave: regla?.clave,
                    reglaValores: regla?.valoresPosibles,
                    anonima: anonima,
                  ),
                );
                if (ok && ctx.mounted) Navigator.pop(ctx, true);
              },
              icon: const Icon(Icons.send),
              label: const Tx('Abrir votación'),
            ),
          ]),
        ),
      ),
    ),
  );
  if (creada == true && context.mounted) {
    mostrarOk(context, 'Votación abierta: se ha avisado a la liga');
    ref.invalidate(votacionesProvider(mi.liga.id));
  }
}

/// Encuesta de día y hora: el admin propone de 2 a 6 fechas; cada uno marca todas las que le van bien.
Future<void> nuevaEncuestaFechas(BuildContext context, WidgetRef ref, MiLiga mi) async {
  final titulo = TextEditingController(text: tr('¿Qué día y hora os viene bien?'));
  final fechas = <DateTime>[];
  var horas = 48;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Tx('Encuesta de día y hora', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            TextField(controller: titulo, maxLength: 140, decoration:  InputDecoration(labelText: tr('Pregunta'))),
            Text(trf('Opciones ({a}/6)', {'a': fechas.length}), style: Theme.of(ctx).textTheme.labelLarge),
            for (var i = 0; i < fechas.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(fechaHora(fechas[i])),
                trailing: IconButton(tooltip: tr('Quitar'), icon: const Icon(Icons.close), onPressed: () => setState(() => fechas.removeAt(i))),
              ),
            if (fechas.length < 6)
              OutlinedButton.icon(
                onPressed: () async {
                  final hoy = DateTime.now();
                  final base = fechas.isEmpty ? hoy.add(const Duration(days: 1)) : fechas.last.add(const Duration(days: 1));
                  final d = await showDatePicker(
                      context: ctx, initialDate: base, firstDate: hoy, lastDate: hoy.add(const Duration(days: 180)));
                  if (d == null || !ctx.mounted) return;
                  final h = await showTimePicker(
                      context: ctx,
                      initialTime: fechas.isEmpty ? const TimeOfDay(hour: 21, minute: 0) : TimeOfDay.fromDateTime(fechas.last));
                  if (h == null) return;
                  setState(() {
                    fechas.add(DateTime(d.year, d.month, d.day, h.hour, h.minute));
                    fechas.sort();
                  });
                },
                icon: const Icon(Icons.add),
                label: const Tx('Añadir día y hora'),
              ),
            const SizedBox(height: 12),
            Tx('Duración', style: Theme.of(ctx).textTheme.labelLarge),
            Wrap(spacing: 6, children: [
              for (final h in const [24, 48, 72, 168])
                ChoiceChip(
                  label: Text(h == 168 ? tr('1 semana') : (h == 24 ? tr('1 día') : trf('{a} días', {'a': h ~/ 24}))),
                  selected: horas == h,
                  onSelected: (_) => setState(() => horas = h),
                ),
            ]),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: fechas.length < 2
                  ? null
                  : () async {
                      final hecho = await ejecutar(
                        ctx,
                        () => ReglamentoRepo.crearEncuesta(
                          ligaId: mi.liga.id,
                          titulo: titulo.text.trim().isEmpty ? tr('¿Qué día y hora os viene bien?') : titulo.text.trim(),
                          descripcion: tr('Marca todas las opciones que te vengan bien.'),
                          opciones: [for (final f in fechas) fechaHora(f)],
                          cierraEn: DateTime.now().add(Duration(hours: horas)),
                        ),
                      );
                      if (hecho && ctx.mounted) Navigator.pop(ctx, true);
                    },
              icon: const Icon(Icons.send),
              label: Tx(fechas.length < 2 ? 'Añade al menos 2 opciones' : 'Abrir encuesta'),
            ),
          ]),
        ),
      ),
    ),
  );
  if (ok == true && context.mounted) {
    mostrarOk(context, 'Encuesta abierta: se ha avisado a la liga');
    ref.invalidate(votacionesProvider(mi.liga.id));
  }
}
