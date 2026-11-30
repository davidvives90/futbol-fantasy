import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

final _cerradoProvider = StateProvider.family<bool, String>((ref, id) => false);

/// 0069: «Primeros pasos» del administrador en una liga nueva. Cada paso se marca solo al hacerlo;
/// la tarjeta desaparece al completarlos (o si se cierra con la X).
class PrimerosPasos extends ConsumerWidget {
  const PrimerosPasos({super.key, required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!mi.soyAdmin) return const SizedBox.shrink();
    final prefs = ref.watch(prefsProvider);
    final clave = 'primeros_pasos_${mi.liga.id}';
    if ((prefs.getBool(clave) ?? false) || ref.watch(_cerradoProvider(clave))) return const SizedBox.shrink();
    final miembros = ref.watch(miembrosProvider(mi.liga.id)).valueOrNull;
    final partidos = ref.watch(partidosProvider(mi.liga.id)).valueOrNull;
    if (miembros == null || partidos == null) return const SizedBox.shrink();

    final jugadores = miembros
        .where((m) => m.estado == EstadoMiembro.activo || m.estado == EstadoMiembro.pendiente_registro)
        .length;
    final pasos = <(IconData, String, bool, VoidCallback)>[
      (Icons.group_add_outlined, 'Invita a los jugadores', jugadores >= 4, () => context.go('/liga')),
      (Icons.event_repeat, 'Programa la temporada', partidos.any((p) => p.temporadaId != null) || partidos.length >= 3,
          () => context.push('/temporada')),
      (Icons.payments_outlined, 'Pon el precio y el Bizum', mi.liga.bizumTelefono != null,
          () => context.push('/liga/convocatoria')),
      (Icons.sports_soccer, 'Crea el primer partido', partidos.isNotEmpty, () => context.push('/partidos/nuevo')),
    ];
    final hechos = pasos.where((p) => p.$3).length;
    if (hechos == pasos.length) return const SizedBox.shrink();

    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final ok = AppColores.of(context).exito;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tr('Primeros pasos'), style: t.titleMedium)),
            Text('$hechos/${pasos.length}', style: t.labelLarge?.copyWith(color: cs.primary)),
            IconButton(
              tooltip: tr('Cerrar'),
              icon: const Icon(Icons.close, size: 20),
              onPressed: () {
                prefs.setBool(clave, true);
                ref.read(_cerradoProvider(clave).notifier).state = true;
              },
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 12, bottom: 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: hechos / pasos.length, minHeight: 6),
            ),
          ),
          for (final (icono, texto, hecho, ir) in pasos)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(right: 8),
              leading: Icon(hecho ? Icons.check_circle : icono, color: hecho ? ok : cs.primary),
              title: Text(
                tr(texto),
                style: hecho
                    ? t.bodyMedium?.copyWith(color: cs.onSurfaceVariant, decoration: TextDecoration.lineThrough)
                    : t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              trailing: hecho ? null : const Icon(Icons.chevron_right),
              onTap: hecho ? null : ir,
            ),
        ]),
      ),
    );
  }
}
