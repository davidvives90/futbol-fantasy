import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';
import '../shell/home_shell.dart';

/// 0100: Reglas del deporte de la liga. Todos las ven; el admin las cambia (formato, periodos,
/// empate, qué jugadas se apuntan y cuántos puntos Fantasy da cada una).
class ReglasDeporteScreen extends ConsumerWidget {
  const ReglasDeporteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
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
          title: Text(titulo),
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
          trailing: Text(valor, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          onTap: admin ? onTap : null,
        );

    return Scaffold(
      appBar: AppBar(title: Tx('Reglas del deporte')),
      body: r == null
          ? const Cargando()
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 48), children: [
              Row(children: [
                Icon(r.deporte.icono, size: 36, color: cs.primary),
                const SizedBox(width: 12),
                Expanded(child: Text(tr(r.deporte.nombre), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
              ]),
              const SizedBox(height: 12),
              if (r.deporte.formatos.length > 1 && !mi.liga.esFutbol) ...[
                Tx('Formato', style: t.titleSmall),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final f in r.deporte.formatos)
                    ChoiceChip(
                      label: Text(tr(f.nombre)),
                      selected: r.formato?.id == f.id,
                      onSelected: !admin || r.formato?.id == f.id
                          ? null
                          : (_) => guardar({'formato': f.id}, extra: {'jugadores_por_equipo': f.jugadores}),
                    ),
                ]),
                const SizedBox(height: 12),
              ],
              Card(
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Align(
                        alignment: Alignment.centerLeft,
                        child: Tx('Partido', style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant))),
                  ),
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
                  fila('Jugadores por equipo', '${mi.liga.jugadoresPorEquipo}'),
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
              if (r.jugadas.isEmpty)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Tx('En fútbol, lo que se apunta y cómo puntúa está en el Reglamento y en los ajustes del Fantasy.'),
                  ),
                )
              else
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
              if (!admin)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Tx('Solo el administrador puede cambiar estas reglas.',
                      style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ),
            ]),
    );
  }
}
