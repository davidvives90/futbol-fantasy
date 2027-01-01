import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/idioma.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';
import '../shell/home_shell.dart';
import 'liga_publica_screen.dart';

/// 0130 (admin): el enlace público de la liga: se enciende, se comparte y se decide cómo salen los nombres.
class EnlacePublicoScreen extends ConsumerWidget {
  const EnlacePublicoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final l = mi.liga;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final token = l.tokenPublico;
    Future<void> guardar({bool? publico, String? nombres, bool? solicitudes}) async {
      if (await ejecutar(context, () => LigasRepo.enlacePublico(l.id, publico: publico, nombres: nombres, solicitudes: solicitudes))) {
        refrescarLigas(ref);
      }
    }

    Widget opcion(String v, String titulo, String texto) => ListTile(
          leading: Icon(l.publicoNombres == v ? Icons.radio_button_checked : Icons.radio_button_off,
              color: l.publicoNombres == v ? cs.primary : null),
          title: Tx(titulo),
          subtitle: Tx(texto),
          onTap: l.publicoNombres == v ? null : () => guardar(nombres: v),
        );

    return Scaffold(
      appBar: AppBar(title: const Tx('Enlace público de la liga')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 48), children: [
        Card(
          margin: EdgeInsets.zero,
          child: SwitchListTile(
            title: const Tx('Cualquiera con el enlace puede verla'),
            subtitle: const Tx('Sin cuenta y sin instalar nada'),
            value: l.publico,
            onChanged: (v) => guardar(publico: v),
          ),
        ),
        if (l.publico && token != null) ...[
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Tx('Enlace', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                SelectableText('pachangafantasy.com/l/$token', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                      child: FilledButton(
                          onPressed: () => Share.share('${l.nombre}\n${enlacePublicoLiga(token)}'), child: const Tx('Compartir'))),
                  const SizedBox(width: 10),
                  Expanded(
                      child: OutlinedButton(
                          onPressed: () => context.push('/ver-liga?c=$token'), child: const Tx('Ver como lo ven'))),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: Tx('Cómo salen los nombres', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
              opcion('inicial', 'Nombre e inicial', 'Marc S. · lo recomendado'),
              opcion('completo', 'Como en la app', 'Marc Soler'),
            ]),
          ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: SwitchListTile(
              title: const Tx('Se puede pedir entrar'),
              subtitle: const Tx('Tú aceptas a cada uno'),
              value: l.publicoSolicitudes,
              onChanged: (v) => guardar(solicitudes: v),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tx('Se ve: clasificación, estadísticas, calendario y resultados.', style: t.bodyMedium),
            const SizedBox(height: 6),
            Tx('No sale nunca: teléfonos, correos, pagos, quién va o no va, las notas que os ponéis ni los avisos.', style: t.bodyMedium),
          ]),
        ),
      ]),
    );
  }
}
