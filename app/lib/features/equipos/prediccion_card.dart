import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/equipaciones.dart';
import '../../core/info.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/fantasy_repo.dart';

final prediccionProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>(
  (ref, partidoId) => FantasyRepo.prediccion(partidoId),
);

const ayudaXg = ('Goles esperados (xG)',
    'Una estimación de cuántos goles marcará cada equipo según lo que ha pasado en vuestros partidos: '
        'los goles por partido de cada jugador, lo que encaja su equipo cuando juega y su valoración de la encuesta '
        '(que pesa más mientras alguien tiene pocos partidos).\n\n'
        'Con esos goles esperados se calculan las probabilidades de cada resultado. Es orientativo: con pocos '
        'partidos jugados la fiabilidad es baja y el fútbol es fútbol.');

/// «Resultado esperado» con los equipos hechos: xG de cada equipo, probabilidades, marcador más probable,
/// quién tiene más xG y un resumen en una frase. Solo si la liga lo tiene activado.
class PrediccionCard extends ConsumerWidget {
  const PrediccionCard({super.key, required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  String _resumen(BuildContext context, Map e, String? goleador) {
    final a = nombreEquipo(context, (e['local'] as num).toInt());
    final b = nombreEquipo(context, (e['visitante'] as num).toInt());
    final pa = (e['prob_local'] as num).toInt();
    final pb = (e['prob_visitante'] as num).toInt();
    final xa = (e['xg_local'] as num).toDouble();
    final xb = (e['xg_visitante'] as num).toDouble();
    final total = xa + xb;
    final ritmo = total >= 12 ? 'con muchos goles' : (total <= 6 ? 'cerrado, de pocos goles' : 'con goles');
    final quien = (pa - pb).abs() < 10
        ? trf('Partido igualado {a}', {'a': tr(ritmo)})
        : trf('{a} sale favorito ({b} %) en un partido {c}', {'a': pa > pb ? a : b, 'b': pa > pb ? pa : pb, 'c': tr(ritmo)});
    return goleador == null ? '$quien.' : trf('{a}. Más peligroso: {b}.', {'a': quien, 'b': goleador});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!mi.liga.prediccionActiva) return const SizedBox.shrink();
    final pred = ref.watch(prediccionProvider(partido.id)).valueOrNull;
    if (pred == null) return const SizedBox.shrink();
    final encuentros = (pred['encuentros'] as List? ?? const []).cast<Map>();
    if (encuentros.isEmpty) return const SizedBox.shrink();
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    // 0091: la información se va ampliando con los partidos jugados, para que sea fiable:
    // hasta 5, solo el resultado estimado; desde 5, las probabilidades; desde 10, goles esperados y el más peligroso.
    final base = (pred['partidos_base'] as num?)?.toInt() ?? 0;
    final conProbabilidades = base >= 5;
    final conXg = base >= 10;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.insights, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('Resultado estimado'), style: t.titleMedium)),
            if (conXg) const InfoBoton(ayudaXg),
          ]),
          for (final e in encuentros) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: EtiquetaEquipo((e['local'] as num).toInt())),
              Text(_marcador(e), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: EtiquetaEquipo((e['visitante'] as num).toInt())),
              ),
            ]),
            if (conXg)
              Center(
                child: Text(
                  trf('Goles esperados: {a} – {b}', {
                    'a': decimal(e['xg_local'] as num, 1),
                    'b': decimal(e['xg_visitante'] as num, 1),
                  }),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            if (conProbabilidades) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 22,
                  child: Row(children: [
                    for (final (clave, color) in [
                      ('prob_local', colorEquipo(context, (e['local'] as num).toInt())),
                      ('prob_empate', cs.surfaceContainerHighest),
                      ('prob_visitante', colorEquipo(context, (e['visitante'] as num).toInt())),
                    ])
                      if ((e[clave] as num) > 0)
                        Expanded(
                          flex: (e[clave] as num).toInt(),
                          child: Container(
                            color: color,
                            alignment: Alignment.center,
                            child: (e[clave] as num) >= 12
                                ? Text('${e[clave]} %',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: color.computeLuminance() > 0.5 ? Colors.black87 : Colors.white))
                                : null,
                          ),
                        ),
                  ]),
                ),
              ),
              const SizedBox(height: 4),
              Row(children: [
                Text(trf('Gana {e}', {'e': nombreEquipo(context, (e['local'] as num).toInt())}), style: t.labelSmall),
                const Spacer(),
                Tx('Empate', style: t.labelSmall),
                const Spacer(),
                Text(trf('Gana {e}', {'e': nombreEquipo(context, (e['visitante'] as num).toInt())}), style: t.labelSmall),
              ]),
            ],
            if (conXg)
              Builder(builder: (context) {
                final jugadores = ((e['jugadores'] as List?) ?? const []).cast<Map>().toList()
                  ..sort((a, b) => (b['xg'] as num).compareTo(a['xg'] as num));
                final goleador = jugadores.isEmpty ? null : miembros[jugadores.first['miembro_id']]?.nombre;
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_resumen(context, e, goleador), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                );
              }),
          ],
          const SizedBox(height: 8),
          Text(
            conXg
                ? trf('Basado en {n} partidos de la liga.', {'n': base})
                : trf('Con {n} partidos jugados es solo una idea: a partir de {m} verás más datos.',
                    {'n': base, 'm': conProbabilidades ? 10 : 5}),
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ]),
      ),
    );
  }

  /// «2 – 1» a partir del marcador más probable.
  String _marcador(Map e) {
    final m = '${e['marcador_probable'] ?? ''}';
    final partes = m.split(RegExp(r'\s*[-–]\s*'));
    return partes.length == 2 ? '${partes[0]}  –  ${partes[1]}' : m;
  }
}
