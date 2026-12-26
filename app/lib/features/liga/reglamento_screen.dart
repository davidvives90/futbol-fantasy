import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/reglamento_repo.dart';
import 'votaciones_screen.dart';

final reglamentoProvider = FutureProvider.autoDispose.family<List<ReglaJuego>, String>(
  (ref, ligaId) => ReglamentoRepo.reglamento(ligaId),
);

/// Las reglas de un grupo (partido, juego o convivencia) en una tarjeta. Todos las ven; el admin toca una
/// para cambiarla o someterla a votación.
class GrupoReglas extends ConsumerWidget {
  const GrupoReglas({super.key, required this.mi, required this.reglas, this.antes = const []});
  final MiLiga mi;
  final List<ReglaJuego> reglas;

  /// Filas que van delante (la modalidad).
  final List<Widget> antes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        ...antes,
        for (final r in reglas)
          ListTile(
            title: Text(r.titulo),
            subtitle: r.descripcion == null ? null : Text(r.descripcion!),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (r.personalizada) Text('• ', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w800)),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(r.textoValor, textAlign: TextAlign.end, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              ),
            ]),
            onTap: mi.soyAdmin ? () => _editar(context, ref, mi, r) : null,
          ),
      ]),
    );
  }

  Future<void> _editar(BuildContext context, WidgetRef ref, MiLiga mi, ReglaJuego r) async {
    dynamic valor = r.valor;
    final accion = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(r.titulo, style: Theme.of(ctx).textTheme.titleLarge),
              if (r.descripcion != null) Text(r.descripcion!),
              const SizedBox(height: 12),
              if (r.tipo == 'si_no')
                SegmentedButton<bool>(
                  segments: const [ButtonSegment(value: true, label: Tx('Sí')), ButtonSegment(value: false, label: Tx('No'))],
                  selected: {valor == true},
                  onSelectionChanged: (s) => setState(() => valor = s.first),
                )
              else if (r.tipo == 'opcion')
                for (final o in r.opciones)
                  RadioListTile<String>(
                    value: o.valor,
                    groupValue: valor as String?,
                    title: Text(o.texto),
                    onChanged: (v) => setState(() => valor = v),
                  )
              else
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton.filledTonal(tooltip: tr('Menos'), 
                    onPressed: (valor as num) > r.minimo ? () => setState(() => valor = (valor as num).toInt() - 1) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  SizedBox(
                    width: 120,
                    child: Text(r.texto(valor), textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.titleLarge),
                  ),
                  IconButton.filledTonal(tooltip: tr('Más'), 
                    onPressed: (valor as num) < r.maximo ? () => setState(() => valor = (valor as num).toInt() + 1) : null,
                    icon: const Icon(Icons.add),
                  ),
                ]),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(ctx, 'guardar'), child: const Tx('Guardar cambio')),
              if (r.tipo != 'numero') ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'votar'),
                  icon: const Icon(Icons.how_to_vote_outlined),
                  label: const Tx('Mejor, que vote la liga'),
                ),
              ],
              if (r.personalizada) ...[
                const SizedBox(height: 8),
                TextButton(onPressed: () => Navigator.pop(ctx, 'estandar'), child: const Tx('Volver al valor estándar')),
              ],
            ]),
          ),
        ),
      ),
    );
    if (accion == null || !context.mounted) return;
    if (accion == 'votar') {
      await nuevaVotacion(context, ref, mi, regla: r);
      return;
    }
    final ok = await ejecutar(
      context,
      () => ReglamentoRepo.cambiarRegla(mi.liga.id, r.clave, accion == 'estandar' ? null : valor),
      ok: 'Reglamento actualizado',
    );
    if (ok) ref.invalidate(reglamentoProvider(mi.liga.id));
  }
}

/// Fútbol: 3, sala, 7, 8 u 11. Al cambiar, las reglas pasan a las estándar de esa modalidad.
Future<void> elegirModalidad(BuildContext context, WidgetRef ref, MiLiga mi) async {
  final m = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final e in nombresModalidad.entries)
          ListTile(
            leading: Icon(mi.liga.modalidad == e.key ? Icons.radio_button_checked : Icons.radio_button_off,
                color: mi.liga.modalidad == e.key ? Theme.of(c).colorScheme.primary : null),
            title: Text(tr(e.value)),
            onTap: () => Navigator.pop(c, e.key),
          ),
      ]),
    ),
  );
  if (m == null || m == mi.liga.modalidad || !context.mounted) return;
  final nombre = tr(nombresModalidad[m]!);
  if (!await confirmar(context, trf('Cambiar a {m}', {'m': nombre}),
      trf('Las reglas pasan a las estándar de {m}. Se conservan las que hayáis cambiado y existan en esa modalidad.', {'m': nombre}),
      accion: 'Cambiar')) {
    return;
  }
  if (!context.mounted) return;
  if (await ejecutar(context, () => ReglamentoRepo.cambiarModalidad(mi.liga.id, m))) {
    refrescarLigas(ref);
    ref.invalidate(reglamentoProvider(mi.liga.id));
  }
}
