import 'package:flutter/material.dart';

import 'idioma.dart';
import 'ui.dart';

const minPorEquipo = 2, maxPorEquipo = 15;

const notaFormatoLiga =
    'Los próximos partidos que tenían el formato anterior pasan al nuevo. Nadie que ya esté apuntado se queda fuera.';

/// 0129: formato a mano, de 2 a 15 jugadores por equipo y de 2 a 4 equipos. Los formatos típicos son solo atajos.
class SelectorFormato extends StatelessWidget {
  const SelectorFormato({super.key, required this.jugadores, required this.equipos, required this.onCambio, this.atajos = const []});
  final int jugadores, equipos;
  final void Function(int jugadores, int equipos) onCambio;

  /// Tamaños típicos que se ofrecen con un toque (5 × 5, 6 × 6…).
  final List<int> atajos;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (atajos.isNotEmpty) ...[
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final n in atajos)
            ChoiceChip(label: Text('$n × $n'), selected: jugadores == n, onSelected: (_) => onCambio(n, equipos)),
        ]),
        const SizedBox(height: 8),
      ],
      Row(children: [
        Expanded(child: Tx('Jugadores por equipo', style: t.bodyLarge)),
        IconButton(
            tooltip: tr('Menos'),
            onPressed: jugadores > minPorEquipo ? () => onCambio(jugadores - 1, equipos) : null,
            icon: const Icon(Icons.remove_circle_outline)),
        SizedBox(width: 32, child: Text('$jugadores', textAlign: TextAlign.center, style: t.titleLarge)),
        IconButton(
            tooltip: tr('Más'),
            onPressed: jugadores < maxPorEquipo ? () => onCambio(jugadores + 1, equipos) : null,
            icon: const Icon(Icons.add_circle_outline)),
      ]),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: Tx('Número de equipos', style: t.bodyLarge)),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 2, label: Text('2')),
            ButtonSegment(value: 3, label: Text('3')),
            ButtonSegment(value: 4, label: Text('4')),
          ],
          selected: {equipos},
          onSelectionChanged: (s) => onCambio(jugadores, s.first),
        ),
      ]),
      const SizedBox(height: 8),
      Text('${trf('{a} contra {a} · {b} equipos', {'a': jugadores, 'b': equipos})} · ${trf('{p} plazas', {'p': jugadores * equipos})}',
          style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ]);
  }
}

/// Hoja para elegir el formato. Devuelve null si se cierra sin guardar.
Future<({int jugadores, int equipos})?> elegirFormato(BuildContext context,
    {required int jugadores, required int equipos, required String nota, List<int> atajos = const [5, 6, 7, 8, 11]}) {
  var j = jugadores.clamp(minPorEquipo, maxPorEquipo), e = equipos;
  return showModalBottomSheet<({int jugadores, int equipos})>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Tx('Formato', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 12),
            SelectorFormato(
              jugadores: j,
              equipos: e,
              atajos: atajos,
              onCambio: (a, b) => setState(() {
                j = a;
                e = b;
              }),
            ),
            const SizedBox(height: 12),
            Text(tr(nota), style: Theme.of(c).textTheme.bodySmall),
            const SizedBox(height: 16),
            BotonPrincipal(
              texto: 'Guardar',
              onPressed: j == jugadores && e == equipos ? null : () => Navigator.pop(c, (jugadores: j, equipos: e)),
            ),
          ]),
        ),
      ),
    ),
  );
}
