import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';
import 'palabras_torneo.dart';

/// 0111: los próximos partidos de torneo de mis ligas, en Inicio, con el mismo Voy / No voy.
class PartidosTorneoInicio extends ConsumerWidget {
  const PartidosTorneoInicio({super.key, required this.ligas, this.antesDe, this.desde});
  final List<String> ligas;

  /// Lo primero de Inicio es lo primero que se juega: los de antes del próximo partido de liga van encima.
  final DateTime? antesDe, desde;

  bool _toca(Map<String, dynamic> p) {
    final f = DateTime.tryParse(p['fecha_hora'] as String? ?? '');
    if (antesDe != null) return f != null && f.isBefore(antesDe!);
    if (desde != null) return f == null || !f.isBefore(desde!);
    return true;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final partidos = <Map<String, dynamic>>[
      for (final l in ligas) ...?ref.watch(partidosTorneoLigaProvider(l)).valueOrNull,
    ];
    if (partidos.isEmpty) return const SizedBox.shrink();
    final vistos = <Object?>{};
    final unicos = [for (final p in partidos) if (vistos.add(p['id']) && _toca(p)) p]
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
            if (p['sancion'] != null)
              AvisoSancionado(motivo: (p['sancion'] as Map)['motivo'] as String?, pendientes: (p['sancion'] as Map)['pendientes'])
            else
              BotonesVoyTorneo(mi: mi, onResponder: responder),
          ]),
        ),
      ),
    );
  }
}

/// 0113: en lugar de Voy / No voy, cuando no puedes jugar por sanción.
class AvisoSancionado extends StatelessWidget {
  const AvisoSancionado({super.key, required this.motivo, required this.pendientes});
  final String? motivo;
  final Object? pendientes;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: colorNoVoy, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const Icon(Icons.block, color: textoNoVoy),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Estás sancionado: no juegas este partido'),
                style: t.titleSmall?.copyWith(color: textoNoVoy, fontWeight: FontWeight.w800)),
            Text('${tr(motivoSancion(motivo))} · ${trf('sanción: {n}', {'n': nPartidos(pendientes)})}',
                style: t.bodySmall?.copyWith(color: textoNoVoy)),
          ]),
        ),
      ]),
    );
  }
}

/// Voy / No voy de un partido de torneo. Sin responder, los dos llenos («No voy» en ámbar: ni rojo ni gris);
/// al responder, el elegido queda lleno y el otro con borde, para poder cambiar.
class BotonesVoyTorneo extends StatelessWidget {
  const BotonesVoyTorneo({super.key, required this.mi, required this.onResponder, this.sobreOscuro = false});
  final bool? mi;
  final Future<void> Function(bool va) onResponder;
  final bool sobreOscuro;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final borde = sobreOscuro ? cs.onPrimary : cs.onSurface;
    Widget boton(bool va) {
      final elegido = mi == va;
      final icono = Icon(va ? Icons.check : Icons.close);
      final texto = Tx(va ? 'Voy' : 'No voy');
      const alto = Size.fromHeight(48);
      if (mi != null && !elegido) {
        return OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              foregroundColor: borde, side: BorderSide(color: va ? borde.withValues(alpha: 0.6) : colorNoVoy, width: 1.5), minimumSize: alto),
          icon: icono,
          label: texto,
          onPressed: () => onResponder(va),
        );
      }
      final (fondo, letra) = !va
          ? (colorNoVoy, textoNoVoy)
          : elegido
              ? (AppColores.of(context).exito, textoSobre(AppColores.of(context).exito))
              : sobreOscuro
                  ? (cs.onPrimary, cs.primary)
                  : (cs.primary, cs.onPrimary);
      return FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: fondo, foregroundColor: letra, minimumSize: alto),
        icon: icono,
        label: texto,
        onPressed: () => onResponder(va),
      );
    }

    return Row(children: [Expanded(child: boton(true)), const SizedBox(width: 10), Expanded(child: boton(false))]);
  }
}
