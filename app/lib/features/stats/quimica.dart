import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../data/models.dart';

/// 0071: química de un jugador: con quién gana más, con quién menos, su víctima favorita y su bestia negra.
final quimicaProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, miembroId) async {
  final r = await sb.rpc('quimica_jugador', params: {'p_miembro': miembroId});
  return Map<String, dynamic>.from(r as Map);
});

class QuimicaJugador extends ConsumerWidget {
  const QuimicaJugador(
      {super.key, required this.miembroId, this.esYo = false, this.destacados = const {}, this.caraACara = const []});
  final String miembroId;
  final bool esYo;

  /// En qué destacó según sus compañeros, y su balance contra cada uno.
  final Map<String, dynamic> destacados;
  final List<Map<String, dynamic>> caraACara;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(quimicaProvider(miembroId)).valueOrNull;
    if (d == null) return const SizedBox.shrink();
    final comp = [for (final x in (d['companeros'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final riv = [for (final x in (d['rivales'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final contra = caraACara.where((x) => ((x['contra'] as num?) ?? 0) > 0).toList()
      ..sort((a, b) => (b['contra'] as num).compareTo(a['contra'] as num));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (comp.isEmpty && riv.isEmpty && contra.isEmpty && destacados.isEmpty && !esYo) return const SizedBox.shrink();

    Widget dato(String titulo, Map<String, dynamic> x, String texto) => ListTile(
          title: Text(tr(titulo)),
          subtitle: Text(trf(texto, {'p': x['pct'], 'n': x['partidos']})),
          trailing: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text('${x['nombre']}',
                textAlign: TextAlign.end, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          ),
        );
    Widget desplegable(String titulo, List<Widget> hijos) => Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            title: Text(tr(titulo), style: t.titleSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w700)),
            children: hijos,
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Tx(esYo ? 'Con quién juegas' : 'Con quién juega', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      ),
      Card(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (comp.isEmpty && riv.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Tx('Aparece al jugar 3 partidos con (o contra) el mismo compañero.', style: t.bodyMedium),
            ),
          if (comp.isNotEmpty) dato('Mejor pareja', comp.first, '{p} % de victorias juntos ({n} partidos)'),
          if (riv.isNotEmpty) dato('Víctima favorita', riv.first, '{p} % de victorias en contra ({n} partidos)'),
          if (riv.length > 1 && (riv.last['pct'] as num) < (riv.first['pct'] as num))
            dato('Bestia negra', riv.last, '{p} % de victorias en contra ({n} partidos)'),
          if (destacados.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Tx('Destacó en', style: t.titleSmall),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final d in destacados.entries)
                    Chip(label: Text('${tr(nombresAspectos[d.key] ?? d.key)} ×${d.value}'), visualDensity: VisualDensity.compact),
                ]),
              ]),
            ),
          if (comp.length > 2)
            desplegable('Con cada compañero', [
              for (final x in comp)
                ListTile(
                  dense: true,
                  title: Text('${x['nombre']}'),
                  subtitle: LinearProgressIndicator(value: ((x['pct'] as num) / 100).clamp(0, 1).toDouble(), minHeight: 6),
                  trailing: Text('${x['ganados']}/${x['partidos']} · ${x['pct']} %', style: AppTheme.tabular(t.bodyMedium)),
                ),
            ]),
          if (contra.isNotEmpty)
            desplegable('Contra cada rival', [
              for (final x in contra)
                ListTile(
                  dense: true,
                  title: Text('${x['nombre']}'),
                  trailing: Text(
                      '${x['v']} ${tr('G')} · ${x['e']} ${tr('E')} · ${x['d']} ${tr('P')}',
                      style: AppTheme.tabular(t.bodyMedium)),
                ),
            ]),
        ]),
      ),
    ]);
  }
}
