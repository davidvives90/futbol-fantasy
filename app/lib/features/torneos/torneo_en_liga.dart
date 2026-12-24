import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';

/// 0111: los próximos partidos de torneo de mis ligas, en Inicio, con el mismo Voy / No voy.
class PartidosTorneoInicio extends ConsumerWidget {
  const PartidosTorneoInicio({super.key, required this.ligas});
  final List<String> ligas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final partidos = <Map<String, dynamic>>[
      for (final l in ligas) ...?ref.watch(partidosTorneoLigaProvider(l)).valueOrNull,
    ];
    if (partidos.isEmpty) return const SizedBox.shrink();
    final vistos = <Object?>{};
    final unicos = [for (final p in partidos) if (vistos.add(p['id'])) p]
      ..sort((a, b) => (a['fecha_hora'] as String? ?? '9').compareTo(b['fecha_hora'] as String? ?? '9'));
    return Column(children: [for (final p in unicos.take(3)) _Tarjeta(p: p, ligas: ligas)]);
  }
}

class _Tarjeta extends ConsumerWidget {
  const _Tarjeta({required this.p, required this.ligas});
  final Map<String, dynamic> p;
  final List<String> ligas;

  String _que() {
    if (p['fase'] == 'playoff') {
      return switch ((p['ronda'] as num?)?.toInt()) {
        2 => tr('Final'),
        0 => tr('3.er puesto'),
        4 => tr('Semifinales'),
        8 => tr('Cuartos'),
        _ => tr('Eliminatoria'),
      };
    }
    if (p['fase'] == 'promocion') return tr('Promoción');
    return trf('Jornada {n}', {'n': p['jornada']});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final mi = p['mi'] as bool?;
    Future<void> responder(bool va) async {
      if (await ejecutar(context, () => TorneosRepo.responder(p['id'] as String, va))) {
        for (final l in ligas) {
          ref.invalidate(partidosTorneoLigaProvider(l));
        }
      }
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/torneos/${p['torneo_id']}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.emoji_events_outlined, size: 18, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text('${p['torneo']} · ${_que()}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelLarge?.copyWith(color: cs.primary)),
              ),
            ]),
            const SizedBox(height: 8),
            Text(
              [
                if (p['fecha_hora'] != null) fechaHora(DateTime.parse(p['fecha_hora'] as String)) else tr('Sin fecha'),
                trf('contra {r}', {'r': p['rival']}),
              ].join(' · '),
              style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              [
                if (p['campo'] != null) p['campo'] as String,
                trf('{n} van', {'n': p['van']}),
              ].join(' · '),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: mi == true
                    ? FilledButton.icon(onPressed: null, icon: const Icon(Icons.check), label: const Tx('Voy'))
                    : FilledButton(onPressed: () => responder(true), child: const Tx('Voy')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: mi == false ? colorNoVoy : colorNoVoy.withValues(alpha: 0.22),
                    foregroundColor: textoNoVoy,
                  ),
                  onPressed: mi == false ? null : () => responder(false),
                  child: const Tx('No voy'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
