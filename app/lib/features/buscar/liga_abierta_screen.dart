import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/buscar_repo.dart';
import '../../data/repos/ligas_repo.dart';

/// 0106 (admin): liga abierta. Si lo está, sale en «Buscar» y la gente de tu ciudad puede pedir entrar
/// (siempre como reserva). Para abrir solo un partido, se hace desde su convocatoria.
class LigaAbiertaScreen extends ConsumerWidget {
  const LigaAbiertaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final l = mi.liga;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final sinCiudad = (l.ciudad ?? '').trim().isEmpty;
    Future<void> cambiar(Map<String, dynamic> datos) async {
      if (await ejecutar(context, () => LigasRepo.actualizarLiga(l.id, datos))) refrescarLigas(ref);
    }

    return Scaffold(
      appBar: AppBar(title: const Tx('Gente de fuera')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 48), children: [
        Text(tr('Para cubrir bajas con gente que aún no conocéis. Quien entra lo hace siempre como reserva.'),
            style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        if (sinCiudad)
          Card(
            margin: const EdgeInsets.only(top: 12),
            color: AppColores.of(context).avisoClaro,
            child: ListTile(
              leading: const Icon(Icons.location_city_outlined),
              title: const Tx('Falta la ciudad de la liga'),
              subtitle: const Tx('Ponla en Ajustes › Día, hora y campo: se busca por ciudad'),
            ),
          ),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: Column(children: [
            SwitchListTile(
              title: const Tx('Liga abierta'),
              subtitle: const Tx('Sale en «Buscar» y se puede pedir entrar'),
              value: l.publica,
              onChanged: sinCiudad ? null : (v) => cambiar({'visibilidad': v ? 'publica' : 'privada'}),
            ),
            SwitchListTile(
              title: const Tx('El admin aprueba a cada uno'),
              subtitle: const Tx('Verás cuántas veces vino cada uno cuando dijo que iba'),
              value: l.requiereAprobacion,
              onChanged: (v) => cambiar({'requiere_aprobacion': v}),
            ),
          ]),
        ),
        const Seccion('Nivel de juego'),
        Wrap(spacing: 8, children: [
          for (final n in nivelesJuego.entries)
            ChoiceChip(label: Text(tr(n.value)), selected: l.nivelJuego == n.key, onSelected: (_) => cambiar({'nivel_juego': n.key})),
        ]),
        const SizedBox(height: 20),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.event_outlined),
            title: const Tx('¿Solo un partido?'),
            subtitle: const Tx('Deja la liga cerrada y abre plazas desde la convocatoria de ese partido.'),
          ),
        ),
        const SizedBox(height: 12),
        Text(tr('Solo se publica la ciudad, el campo, el día y la hora. La lista de tu liga y los teléfonos no salen nunca.'),
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ]),
    );
  }
}
