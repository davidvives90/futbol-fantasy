import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/idioma.dart';
import '../../core/instalar_web.dart';
import '../../core/liga_activa.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../fantasy/fantasy_providers.dart';
import 'agenda.dart';

final _cerradoProvider = StateProvider.family<bool, String>((ref, id) => false);

/// 0069: «Primeros pasos» en una liga. 0084: también para los jugadores, no solo para el admin.
/// Cada paso se marca solo al hacerlo; la tarjeta desaparece al completarlos (o si se cierra con la X).
class PrimerosPasos extends ConsumerWidget {
  const PrimerosPasos({super.key, required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsProvider);
    final clave = mi.soyAdmin ? 'primeros_pasos_${mi.liga.id}' : 'primeros_pasos_jugador_${mi.liga.id}';
    if ((prefs.getBool(clave) ?? false) || ref.watch(_cerradoProvider(clave))) return const SizedBox.shrink();
    final miembros = ref.watch(miembrosProvider(mi.liga.id)).valueOrNull;
    final partidos = ref.watch(partidosProvider(mi.liga.id)).valueOrNull;
    if (miembros == null || partidos == null) return const SizedBox.shrink();

    final jugadores = miembros
        .where((m) => m.estado == EstadoMiembro.activo || m.estado == EstadoMiembro.pendiente_registro)
        .length;
    // iPhone desde el navegador: instalarla para tenerla como una app
    final instalar = sugerirInstalarIphone
        ? <(IconData, String, bool, VoidCallback)>[
            (Icons.install_mobile, 'Añádela a tu pantalla de inicio', false, () => _comoInstalar(context)),
          ]
        : const <(IconData, String, bool, VoidCallback)>[];
    final pasos = mi.soyAdmin ? _pasosAdmin(context, mi, jugadores, partidos) + instalar : _pasosJugador(context, ref, mi, prefs) + instalar;
    if (pasos.isEmpty) return const SizedBox.shrink();
    return _tarjeta(context, ref, prefs, clave, pasos);
  }

  List<(IconData, String, bool, VoidCallback)> _pasosAdmin(BuildContext context, MiLiga mi, int jugadores, List<Partido> partidos) =>
      <(IconData, String, bool, VoidCallback)>[
      (Icons.group_add_outlined, 'Invita a los jugadores', jugadores >= 4, () => context.go('/liga')),
      (Icons.event_repeat, 'Programa la temporada', partidos.any((p) => p.temporadaId != null) || partidos.length >= 3,
          () => context.push('/temporada')),
      (Icons.payments_outlined, 'Pon el precio y el Bizum', mi.liga.bizumTelefono != null,
          () => context.push('/liga/pagos')),
        (Icons.sports_soccer, 'Crea el primer partido', partidos.isNotEmpty, () => context.push('/partidos/nuevo')),
      ];

  /// Para cualquier jugador: lo justo para entender la app y empezar.
  List<(IconData, String, bool, VoidCallback)> _pasosJugador(BuildContext context, WidgetRef ref, MiLiga mi, dynamic prefs) {
    final perfil = ref.watch(miPerfilProvider).valueOrNull;
    final citas = ref.watch(agendaProvider).valueOrNull ?? const <CitaAgenda>[];
    final respondido = citas.any((c) => c.ligaId == mi.liga.id && c.miEstado != null);
    final guia = prefs.getBool('paso_guia') == true;
    final plantilla = mi.liga.fantasyActivo
        ? (ref.watch(miPlantillaProvider((ligaId: mi.liga.id, miembroId: mi.yo.id))).valueOrNull ?? const [])
        : const [];
    return [
      (Icons.menu_book_outlined, 'Mira cómo funciona (1 minuto)', guia, () {
        prefs.setBool('paso_guia', true);
        context.push('/guia');
      }),
      (Icons.person_outline, 'Completa tu perfil: posición y foto', perfil?.posicion != null || perfil?.avatarUrl != null,
          () => context.push('/perfil/editar')),
      (Icons.how_to_reg_outlined, 'Di si vienes al próximo partido', respondido, () {
        final c = citas.where((c) => c.ligaId == mi.liga.id).firstOrNull;
        if (c != null) context.push('/partidos/${c.partidoId}');
      }),
      if (mi.liga.fantasyActivo)
        (Icons.shield_outlined, 'Ficha tu primer jugador en el Fantasy', plantilla.isNotEmpty, () => context.go('/fantasy')),
    ];
  }

  void _comoInstalar(BuildContext context) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Tx('Añádela a tu pantalla de inicio'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, paso) in [
              'En Safari, toca Compartir (el cuadrado con la flecha).',
              'Elige «Añadir a pantalla de inicio».',
              'Ábrela desde el icono, como cualquier app.',
            ].indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(radius: 11, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
                  const SizedBox(width: 10),
                  Expanded(child: Tx(paso)),
                ]),
              ),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Entendido'))],
        ),
      );

  Widget _tarjeta(BuildContext context, WidgetRef ref, dynamic prefs, String clave,
      List<(IconData, String, bool, VoidCallback)> pasos) {
    final hechos = pasos.where((p) => p.$3).length;
    if (hechos == pasos.length) return const SizedBox.shrink();

    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final ok = AppColores.of(context).exito;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tr('Primeros pasos'), style: t.titleMedium)),
            Text('$hechos/${pasos.length}', style: t.labelLarge?.copyWith(color: cs.primary)),
            IconButton(
              tooltip: tr('Cerrar'),
              icon: const Icon(Icons.close, size: 20),
              onPressed: () {
                prefs.setBool(clave, true);
                ref.read(_cerradoProvider(clave).notifier).state = true;
              },
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 12, bottom: 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: hechos / pasos.length, minHeight: 6),
            ),
          ),
          for (final (icono, texto, hecho, ir) in pasos)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(right: 8),
              leading: Icon(hecho ? Icons.check_circle : icono, color: hecho ? ok : cs.primary),
              title: Text(
                tr(texto),
                style: hecho
                    ? t.bodyMedium?.copyWith(color: cs.onSurfaceVariant, decoration: TextDecoration.lineThrough)
                    : t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              trailing: hecho ? null : const Icon(Icons.chevron_right),
              onTap: hecho ? null : ir,
            ),
        ]),
      ),
    );
  }
}
