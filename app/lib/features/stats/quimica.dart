import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/theme.dart';

/// 0071: química de un jugador: con quién gana más, con quién menos, su víctima favorita y su bestia negra.
final quimicaProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, miembroId) async {
  final r = await sb.rpc('quimica_jugador', params: {'p_miembro': miembroId});
  return Map<String, dynamic>.from(r as Map);
});

class QuimicaJugador extends ConsumerWidget {
  const QuimicaJugador({super.key, required this.miembroId, this.esYo = false});
  final String miembroId;
  final bool esYo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(quimicaProvider(miembroId)).valueOrNull;
    if (d == null) return const SizedBox.shrink();
    final comp = [for (final x in (d['companeros'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final riv = [for (final x in (d['rivales'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final col = AppColores.of(context);
    if (comp.isEmpty && riv.isEmpty) {
      if (!esYo) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tx('Química', style: t.titleMedium),
          const SizedBox(height: 4),
          Tx('Aparece al jugar 3 partidos con (o contra) el mismo compañero.', style: t.bodySmall),
        ]),
      );
    }
    Widget dato(IconData icono, Color color, String titulo, Map<String, dynamic> x, String texto) => Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: ListTile(
            leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.14), child: Icon(icono, color: color)),
            title: Text(tr(titulo), style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
            subtitle: Text(trf(texto, {'n': x['nombre'], 'p': x['pct'], 'j': x['partidos']}),
                style: t.titleSmall?.copyWith(color: cs.onSurface)),
            trailing: Text('${x['pct']} %', style: AppTheme.tabular(t.titleLarge)?.copyWith(color: color, fontWeight: FontWeight.w800)),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 16),
      Tx('Química', style: t.titleMedium),
      const SizedBox(height: 4),
      if (comp.isNotEmpty) dato(Icons.favorite, col.exito, 'Pareja ideal', comp.first, 'Con {n} ganas el {p} % ({j} partidos juntos)'),
      if (comp.length > 1 && (comp.last['pct'] as num) < (comp.first['pct'] as num))
        dato(Icons.heart_broken_outlined, cs.onSurfaceVariant, 'Os cuesta', comp.last, 'Con {n} ganas el {p} % ({j} partidos juntos)'),
      if (riv.isNotEmpty) dato(Icons.sports_kabaddi, col.exito, 'Víctima favorita', riv.first, 'Contra {n} ganas el {p} % ({j} partidos)'),
      if (riv.length > 1 && (riv.last['pct'] as num) < (riv.first['pct'] as num))
        dato(Icons.psychology_alt_outlined, col.aviso, 'Bestia negra', riv.last, 'Contra {n} solo ganas el {p} % ({j} partidos)'),
      if (comp.length > 2)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Tx('Con cada compañero', style: t.titleSmall),
          children: [
            for (final x in comp)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${x['nombre']}'),
                subtitle: LinearProgressIndicator(value: ((x['pct'] as num) / 100).clamp(0, 1).toDouble(), minHeight: 6),
                trailing: Text('${x['ganados']}/${x['partidos']} · ${x['pct']} %', style: AppTheme.tabular(t.bodyMedium)),
              ),
          ],
        ),
    ]);
  }
}
