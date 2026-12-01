import 'package:flutter/material.dart';

import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/utils.dart';
import '../../data/models.dart';

/// 0074: coste de un partido: con luz o sin luz, un extra con nota (balones, alquiler de petos…) o un importe a mano.
/// Devuelve true si se ha guardado.
Future<bool> editarCostePartido(BuildContext context, Partido p, Liga liga) async {
  var luz = p.conLuz;
  var aMano = !p.costeAuto;
  final extra = TextEditingController(text: p.costeExtra > 0 ? p.costeExtra.toStringAsFixed(2) : '');
  final nota = TextEditingController(text: p.costeNota ?? '');
  final manual = TextEditingController(text: p.costeTotal > 0 ? p.costeTotal.toStringAsFixed(2) : '');
  double? num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  double base() {
    final pista = liga.pistaImporte ?? 0;
    return liga.pistaPeriodo == 'mes' ? 0 : pista; // al mes, el reparto lo hace el servidor
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final t = Theme.of(c).textTheme;
        final estimado = base() + (luz ? (liga.luzImporte ?? 0) : 0) + (num(extra) ?? 0);
        return AlertDialog(
          title: const Tx('Coste del partido'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (liga.pistaImporte == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tx('Pon el precio de la pista en Ajustes › Pagos y el coste saldrá solo.',
                      style: t.bodySmall),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: luz,
                onChanged: aMano ? null : (v) => set(() => luz = v),
                title: const Tx('Con luz'),
                subtitle: Text(liga.luzImporte == null
                    ? tr('Sin suplemento de luz configurado')
                    : trf('+{e} por la luz', {'e': euros(liga.luzImporte!)})),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: extra,
                enabled: !aMano,
                onChanged: (_) => set(() {}),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Otro gasto de este partido'), suffixText: '€'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: nota,
                maxLength: 80,
                decoration: InputDecoration(labelText: tr('¿Qué es? (opcional)'), hintText: tr('Balones, petos, árbitro…')),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: aMano,
                onChanged: (v) => set(() => aMano = v ?? false),
                title: const Tx('Poner el coste total a mano'),
              ),
              if (aMano)
                TextField(
                  controller: manual,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Coste total del partido'), suffixText: '€'),
                )
              else if (liga.pistaPeriodo != 'mes')
                Text(trf('Coste estimado: {e}', {'e': euros(estimado)}), style: t.titleMedium)
              else
                Tx('La pista del mes se reparte entre los partidos del mes; la luz y los extras se suman a este.',
                    style: t.bodySmall),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Guardar')),
          ],
        );
      },
    ),
  );
  if (ok != true || !context.mounted) return false;
  final e = num(extra) ?? 0;
  final m = aMano ? num(manual) : null;
  if (e < 0 || (aMano && (m == null || m < 0))) {
    mostrarError(context, 'Importe no válido');
    return false;
  }
  return ejecutar(
    context,
    () => sb.rpc('costes_partido', params: {
      'p_partido': p.id,
      'p_con_luz': luz,
      'p_extra': e,
      'p_nota': nota.text.trim(),
      'p_coste': m,
    }),
    ok: 'Coste guardado',
  );
}
