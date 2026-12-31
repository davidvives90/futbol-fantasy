import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/deportes.dart';
import '../../core/formato_equipos.dart';
import '../../core/idioma.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/models.dart';
import '../../data/repos/ligas_repo.dart';

/// 0100: Reglas del deporte de la liga (dentro de Reglas, si no es fútbol). Todos las ven; el admin las cambia (formato, periodos,
/// empate, qué jugadas se apuntan y cuántos puntos Fantasy da cada una).
class ReglasDelDeporte extends ConsumerWidget {
  const ReglasDelDeporte({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const SizedBox.shrink();
    final r = ref.watch(reglasLigaProvider((deporte: mi.liga.deporte, cambios: mi.liga.reglasDeporte)));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final admin = mi.soyAdmin;

    Future<void> guardar(Map<String, dynamic> cambio, {Map<String, dynamic> extra = const {}}) async {
      final nuevo = {...mi.liga.reglasDeporte, ...cambio};
      final ok = await ejecutar(context, () => LigasRepo.actualizarLiga(mi.liga.id, {'reglas_deporte': nuevo, ...extra}));
      if (ok) refrescarLigas(ref);
    }

    Future<void> guardarJugada(Jugada j, Map<String, dynamic> cambio) {
      final js = Map<String, dynamic>.from((mi.liga.reglasDeporte['jugadas'] as Map?) ?? const {});
      js[j.id] = {...Map<String, dynamic>.from((js[j.id] as Map?) ?? const {}), ...cambio};
      return guardar({'jugadas': js});
    }

    Future<num?> pedirNumero(String titulo, num actual, {bool decimales = false}) async {
      final c = TextEditingController(text: '$actual'.replaceAll('.', ','));
      final v = await showDialog<String>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(tr(titulo)),
          content: TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.numberWithOptions(decimal: decimales, signed: decimales),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(decimales ? r'[-0-9,.]' : r'[0-9]'))],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Tx('Guardar')),
          ],
        ),
      );
      if (v == null) return null;
      return num.tryParse(v.trim().replaceAll(',', '.'));
    }

    String n(num v) => v % 1 == 0 ? '${v.toInt()}' : '$v'.replaceAll('.', ',');

    Widget fila(String titulo, String valor, {VoidCallback? onTap, String? sub}) => ListTile(
          title: Text(tr(titulo)),
          subtitle: sub == null ? null : Text(sub),
          trailing: Text(tr(valor), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          onTap: admin ? onTap : null,
        );

    if (r == null) return const Cargando();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (r.deporte.formatos.length > 1 && !mi.liga.esFutbol) ...[
                Tx('Formato', style: t.titleSmall),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final f in r.deporte.formatos)
                    ChoiceChip(
                      label: Text(tr(f.nombre)),
                      selected: r.formato?.id == f.id && mi.liga.jugadoresPorEquipo == f.jugadores,
                      onSelected: !admin || (r.formato?.id == f.id && mi.liga.jugadoresPorEquipo == f.jugadores)
                          ? null
                          : (_) => guardar({'formato': f.id}, extra: {'jugadores_por_equipo': f.jugadores}),
                    ),
                ]),
                const SizedBox(height: 12),
              ],
              Card(
                child: Column(children: [
                  if (r.periodos != null)
                    fila('Periodos', '${r.periodos} × ${r.minPeriodo ?? '–'} min', onTap: () async {
                      final p = await pedirNumero(tr('Periodos'), r.periodos!);
                      if (p == null || p < 1 || !context.mounted) return;
                      final m = await pedirNumero(tr('Minutos de cada periodo'), r.minPeriodo ?? 10);
                      if (m == null || m < 1) return;
                      await guardar({'periodos': p.toInt(), 'min_periodo': m.toInt()});
                    }),
                  if (r.sets != null)
                    fila('Sets', trf('al mejor de {n} · a {a} (el último a {u})',
                        {'n': r.sets!['al_mejor_de'], 'a': r.sets!['a'], 'u': r.sets!['ultimo']})),
                  if (r.entradas != null) fila('Entradas', '${r.entradas}', onTap: () async {
                    final e = await pedirNumero(tr('Entradas'), r.entradas!);
                    if (e != null && e > 0) await guardar({'entradas': e.toInt()});
                  }),
                  fila('Jugadores por equipo', '${mi.liga.jugadoresPorEquipo}', onTap: () => cambiarFormatoLiga(context, ref, mi)),
                  SwitchListTile(
                    title: Tx('Se puede empatar'),
                    subtitle: r.empate || r.desempate == null ? null : Text(tr(r.desempate!)),
                    value: r.empate,
                    onChanged: admin ? (v) => guardar({'empate': v}) : null,
                  ),
                  if (r.faltasEliminacion != null)
                    fila('Faltas para eliminar', '${r.faltasEliminacion}', onTap: () async {
                      final f = await pedirNumero(tr('Faltas para eliminar'), r.faltasEliminacion!);
                      if (f != null && f > 0) await guardar({'faltas_eliminacion': f.toInt()});
                    }),
                  if (r.exclusionesEliminacion != null)
                    fila('Exclusiones para eliminar', '${r.exclusionesEliminacion}', onTap: () async {
                      final f = await pedirNumero(tr('Exclusiones para eliminar'), r.exclusionesEliminacion!);
                      if (f != null && f > 0) await guardar({'exclusiones_eliminacion': f.toInt()});
                    }),
                ]),
              ),
              const SizedBox(height: 8),
              if (r.jugadas.isNotEmpty)
                Card(
                  child: Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Row(children: [
                        Expanded(child: Tx('Qué se apunta', style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant))),
                        Tx('Fantasy', style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                      ]),
                    ),
                    for (final j in r.jugadas)
                      ListTile(
                        title: Text(tr(j.nombre)),
                        subtitle: j.marcador == 0
                            ? null
                            : Text(trf('+{n} al marcador', {'n': n(j.marcador)})),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: !admin
                                ? null
                                : () async {
                                    final v = await pedirNumero(tr(j.nombre), j.fantasy, decimales: true);
                                    if (v != null) await guardarJugada(j, {'fantasy': v});
                                  },
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 48),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(10)),
                              child: Text(n(j.fantasy),
                                  textAlign: TextAlign.center,
                                  style: t.labelLarge?.copyWith(color: cs.onTertiaryContainer, fontWeight: FontWeight.w800)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Switch(value: j.activa, onChanged: admin ? (v) => guardarJugada(j, {'activa': v}) : null),
                        ]),
                      ),
                  ]),
                ),
      ]),
    );
  }
}

/// 0129: jugadores por equipo y número de equipos de la liga, a mano.
Future<void> cambiarFormatoLiga(BuildContext context, WidgetRef ref, MiLiga mi) async {
  final f = await elegirFormato(context,
      jugadores: mi.liga.jugadoresPorEquipo, equipos: mi.liga.numEquipos, nota: notaFormatoLiga);
  if (f == null || !context.mounted) return;
  if (await ejecutar(context,
      () => LigasRepo.actualizarLiga(mi.liga.id, {'jugadores_por_equipo': f.jugadores, 'num_equipos': f.equipos}),
      ok: 'Formato cambiado')) {
    refrescarLigas(ref);
    ref.invalidate(partidosProvider(mi.liga.id));
  }
}
