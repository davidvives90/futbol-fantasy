import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analitica.dart';
import '../../core/idioma.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../liga/marca_liga_screen.dart' show LogoLiga;
import '../partidos/selector_asistencia.dart';

/// 0070: lo primero que ve un jugador que entra por un enlace: la liga y una sola pregunta,
/// «¿Vienes al próximo partido?». Lo demás lo irá descubriendo cuando lo necesite.
class BienvenidaJugadorScreen extends ConsumerWidget {
  const BienvenidaJugadorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (mi == null) return const Scaffold(body: Cargando());
    final partidos = ref.watch(partidosProvider(mi.liga.id)).valueOrNull;
    final proximo = partidos
        ?.where((p) => p.estado.antesDeJugar && p.fechaHora.isAfter(DateTime.now()))
        .fold<Partido?>(null, (a, p) => a == null || p.fechaHora.isBefore(a.fechaHora) ? p : a);
    final conv = proximo == null ? null : ref.watch(convocatoriaProvider(proximo.id)).valueOrNull;
    final yo = conv?.where((i) => i.miembroId == mi.yo.id).firstOrNull;

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 32, 24, 24), children: [
          Center(child: LogoLiga(mi.liga, tamano: 88)),
          const SizedBox(height: 16),
          Text(trf('¡Ya estás en {l}!', {'l': mi.liga.nombre}),
              textAlign: TextAlign.center, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Tx('Aquí te apuntas a los partidos, ves los equipos y votáis al mejor.',
              textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 32),
          if (partidos == null)
            const Cargando()
          else if (proximo == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(children: [
                  Icon(Icons.event_available, size: 40, color: cs.primary),
                  const SizedBox(height: 8),
                  Tx('Aún no hay partido convocado. Te avisaremos en cuanto lo haya.', textAlign: TextAlign.center),
                ]),
              ),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Tx('¿Vienes al próximo partido?', textAlign: TextAlign.center, style: t.titleLarge),
                  const SizedBox(height: 4),
                  Text(fechaHora(proximo.fechaHora), textAlign: TextAlign.center, style: t.titleMedium?.copyWith(color: cs.primary)),
                  if (mi.liga.campoNombre != null)
                    Text(mi.liga.campoNombre!, textAlign: TextAlign.center, style: t.bodySmall),
                  const SizedBox(height: 16),
                  SelectorAsistencia(partido: proximo, mi: mi, actual: yo?.estado),
                ]),
              ),
            ),
          const SizedBox(height: 24),
          BotonPrincipal(
            texto: 'Entrar',
            icono: Icons.arrow_forward,
            onPressed: () {
              Analitica.evento('bienvenida_entrar');
              context.go('/partidos');
            },
          ),
        ]),
      ),
    );
  }
}
