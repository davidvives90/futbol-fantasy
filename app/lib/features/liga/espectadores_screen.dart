import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';
import '../shell/home_shell.dart';

/// 0102: Ajustes › Espectadores. Gente que juega al Fantasy de la liga pero no viene a jugar:
/// no salen en la convocatoria, ni en los equipos, ni en la caja, y nadie puede ficharlos.
class EspectadoresScreen extends ConsumerWidget {
  const EspectadoresScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final l = mi.liga;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final espectadores = (ref.watch(miembrosProvider(l.id)).valueOrNull ?? const <Miembro>[])
        .where((m) => m.espectador && m.estado == EstadoMiembro.activo)
        .toList();

    Future<void> guardar(Map<String, dynamic> cambio) async {
      if (await ejecutar(context, () => LigasRepo.actualizarLiga(l.id, cambio))) refrescarLigas(ref);
    }

    return Scaffold(
      appBar: AppBar(title: Tx('Espectadores')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 48), children: [
        Text(tr('Gente que juega al Fantasy de la liga pero no viene a jugar: no salen en la convocatoria ni en los equipos.'),
            style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        if (!l.fantasyActivo)
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: Tx('Activa antes el Fantasy'),
              subtitle: Tx('Los espectadores solo juegan al Fantasy.'),
            ),
          ),
        Card(
          child: Column(children: [
            SwitchListTile(
              title: Tx('Permitir espectadores'),
              value: l.espectadoresPermitidos,
              onChanged: l.fantasyActivo ? (v) => guardar({'espectadores_permitidos': v}) : null,
            ),
            ListTile(
              title: Tx('Máximo'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: tr('Menos'),
                  onPressed: l.espectadoresMax > 1 ? () => guardar({'espectadores_max': l.espectadoresMax - 1}) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('${l.espectadoresMax}', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                IconButton(
                  tooltip: tr('Más'),
                  onPressed: l.espectadoresMax < 200 ? () => guardar({'espectadores_max': l.espectadoresMax + 1}) : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ]),
            ),
            SwitchListTile(
              title: Tx('El admin aprueba a cada uno'),
              subtitle: Tx('Si no, entran directamente con el código de la liga'),
              value: l.espectadoresAprobacion,
              onChanged: (v) => guardar({'espectadores_aprobacion': v}),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Tx('Qué pueden hacer', style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
            ),
            ListTile(leading: const Icon(Icons.check), title: Tx('Jugar al Fantasy: fichar, alinear y sumar puntos')),
            ListTile(leading: const Icon(Icons.check), title: Tx('Ver la convocatoria, sin Voy / No voy')),
            ListTile(leading: const Icon(Icons.close), title: Tx('Votar al mejor del partido: no lo han visto')),
            ListTile(leading: const Icon(Icons.close), title: Tx('Ser fichados: no juegan')),
          ]),
        ),
        const SizedBox(height: 8),
        Text(
            tr('Para invitarlos, comparte el código o el enlace de la liga: al entrar eligen «Solo Fantasy (espectador)». '
                'También puedes pasar a alguien a espectador desde la lista de jugadores.'),
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        if (espectadores.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(trf('Espectadores ({n})', {'n': espectadores.length}), style: t.titleSmall),
          for (final m in espectadores) ListTile(leading: const Icon(Icons.visibility_outlined), title: Text(m.nombre)),
        ],
      ]),
    );
  }
}
