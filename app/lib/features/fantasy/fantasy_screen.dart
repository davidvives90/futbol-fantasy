import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../shell/home_shell.dart';
import '../../core/idioma.dart';
import '../../core/utils.dart';
import 'clasificacion_managers_tab.dart';
import 'fantasy_providers.dart';
import 'mercado_tab.dart';
import 'mi_equipo_tab.dart';
import 'actividad_tab.dart';
import '../../core/guias.dart';
import '../../core/guia_tactil.dart';
import '../../core/liga_activa.dart' show prefsProvider;
import '../onboarding/guias_tactiles.dart';

/// Pestaña inferior "Fantasy": Mi equipo · Mercado · Ofertas · Ranking.
class FantasyScreen extends ConsumerWidget {
  const FantasyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());

    final pendientes = ref.watch(ofertasRecibidasPendientesProvider(mi.liga.id));

    return DisparadorGuia(
      id: 'fantasy',
      ancla: 'fantasy.equipo',
      prefs: ref.read(prefsProvider),
      pasos: pasosFantasy,
      child: DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: LigaAppBar(
          soloFantasy: true,
          actions: const [BotonGuia('fantasy')],
          bottom: TabBar(labelPadding: const EdgeInsets.symmetric(horizontal: 2), tabs: [
            Tab(icon: const GuiaObjetivo(id: 'fantasy.equipo', child: Icon(Icons.shield_outlined)), child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Mi equipo')))),
            Tab(
              icon: GuiaObjetivo(
                id: 'fantasy.mercado',
                child: Badge(
                  isLabelVisible: pendientes > 0,
                  label: Text('$pendientes'),
                  child: const Icon(Icons.storefront_outlined),
                ),
              ),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Mercado'))),
            ),
            Tab(icon: const GuiaObjetivo(id: 'fantasy.actividad', child: Icon(Icons.history)), child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Actividad')))),
            Tab(icon: const GuiaObjetivo(id: 'fantasy.clasificacion', child: Icon(Icons.emoji_events_outlined)), child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Clasificación')))),
          ]),
        ),
        body: Column(children: [
          EncuestaPendienteCard(mi: mi),
          Expanded(
            child: TabBarView(children: [
              MiEquipoTab(mi: mi),
              MercadoTab(mi: mi),
              ActividadTab(mi: mi),
              ClasificacionManagersTab(mi: mi),
            ]),
          ),
        ]),
      ),
    ));
  }
}

/// Tarjeta destacada si hay una encuesta de valoración abierta que el usuario no ha completado.
/// Se muestra en Fantasy y en Partidos (inicio).
class EncuestaPendienteCard extends ConsumerWidget {
  const EncuestaPendienteCard({super.key, required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendientes =
        ref.watch(encuestasPendientesProvider((ligaId: mi.liga.id, miembroId: mi.yo.id))).valueOrNull ?? const [];
    if (pendientes.isEmpty) return const SizedBox.shrink();
    final e = pendientes.first;
    final cs = Theme.of(context).colorScheme;
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      color: cs.tertiaryContainer,
      child: ListTile(
        leading: Icon(Icons.how_to_vote_outlined, color: cs.onTertiaryContainer),
        title: Text(e.esMini ? trf('Coloca a {a}', {'a': miembros[e.sujetoId]?.nombre ?? tr('un jugador nuevo')}) : tr('Valora a los jugadores de la liga'),
            style: TextStyle(color: cs.onTertiaryContainer, fontWeight: FontWeight.w600)),
        subtitle: Text(
          tr(e.esMini
              ? 'Mini-encuesta: indica dónde lo pondrías en cada ranking.'
              : 'Opcional: ordénalos en 6 rankings para afinar las valoraciones.'),
          style: TextStyle(color: cs.onTertiaryContainer),
        ),
        trailing: Icon(Icons.chevron_right, color: cs.onTertiaryContainer),
        onTap: () => context.push('/fantasy/encuesta/${e.id}'),
      ),
    );
  }
}
