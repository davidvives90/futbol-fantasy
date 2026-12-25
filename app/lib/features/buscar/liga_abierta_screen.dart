import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/buscar_repo.dart';
import '../../data/repos/ligas_repo.dart';

/// Pide la ciudad de la liga y la guarda (con [otros] cambios, si los hay). True si se ha guardado.
/// Sin ciudad, una liga abierta no sale en «Buscar».
Future<bool> pedirCiudadLiga(BuildContext context, WidgetRef ref, Liga liga, {Map<String, dynamic> otros = const {}}) async {
  final c = TextEditingController(text: liga.ciudad ?? '');
  final ciudad = await showDialog<String>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: const Tx('¿En qué ciudad jugáis?'),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => set(() {}),
          decoration: InputDecoration(
            labelText: tr('Ciudad'),
            hintText: tr('Ej.: Barcelona'),
            helperText: tr('Así os encuentra la gente en «Buscar»'),
            helperMaxLines: 2,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Tx('Cancelar')),
          FilledButton(
            onPressed: c.text.trim().length < 2 ? null : () => Navigator.pop(d, c.text.trim()),
            child: const Tx('Guardar'),
          ),
        ],
      ),
    ),
  );
  if (ciudad == null || !context.mounted) return false;
  final ok = await ejecutar(context, () => LigasRepo.actualizarLiga(liga.id, {'ciudad': ciudad, ...otros}));
  if (ok) refrescarLigas(ref);
  return ok;
}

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
              subtitle: Tx(l.publica
                  ? 'Está abierta, pero sin ciudad no sale en «Buscar». Toca para ponerla.'
                  : 'Hace falta para abrirla: se busca por ciudad. Toca para ponerla.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => pedirCiudadLiga(context, ref, l),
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
              // Para abrirla hace falta la ciudad: si no está, se pide aquí mismo
              onChanged: (v) => v && sinCiudad
                  ? pedirCiudadLiga(context, ref, l, otros: {'visibilidad': 'publica'})
                  : cambiar({'visibilidad': v ? 'publica' : 'privada'}),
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
