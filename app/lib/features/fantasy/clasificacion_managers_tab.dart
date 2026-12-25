import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/providers.dart';
import '../../data/repos/fantasy_repo.dart';
import 'fantasy_providers.dart';
import 'widgets_fantasy.dart';
import '../../core/guias.dart';

final _jornadasProvider = FutureProvider.autoDispose.family<List<({String partidoId, DateTime fecha})>, String>(
  (ref, ligaId) => FantasyRepo.jornadas(ligaId),
);
final _clasJornadaProvider = FutureProvider.autoDispose
    .family<List<({String managerId, double puntos})>, (String, String)>((ref, k) => FantasyRepo.clasificacionJornada(k.$1, k.$2));

String _pts(double p) => p.toStringAsFixed(p % 1 == 0 ? 0 : 1);

/// Clasificación de mánagers: la general (v_clasificacion_managers) o la de una jornada concreta.
class ClasificacionManagersTab extends ConsumerStatefulWidget {
  const ClasificacionManagersTab({super.key, required this.mi});
  final MiLiga mi;

  @override
  ConsumerState<ClasificacionManagersTab> createState() => _ClasificacionManagersTabState();
}

class _ClasificacionManagersTabState extends ConsumerState<ClasificacionManagersTab> {
  bool _porJornada = false;
  String? _partido;

  MiLiga get mi => widget.mi;

  void _detalle(String managerId) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _DetalleManager(mi: mi, managerId: managerId),
      );

  @override
  Widget build(BuildContext context) {
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    final t = Theme.of(context).textTheme;
    final jornadas = ref.watch(_jornadasProvider(mi.liga.id)).valueOrNull ?? const [];
    final partido = _partido ?? (jornadas.isEmpty ? null : jornadas.first.partidoId);

    final selector = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(tr('General')), icon: const Icon(Icons.emoji_events_outlined)),
            ButtonSegment(value: true, label: Text(tr('Por jornada')), icon: const Icon(Icons.event_outlined)),
          ],
          selected: {_porJornada},
          onSelectionChanged: (v) => setState(() => _porJornada = v.first),
        ),
        if (_porJornada && jornadas.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: partido,
            decoration: InputDecoration(labelText: tr('Jornada'), border: const OutlineInputBorder(), isDense: true),
            items: [
              for (final (i, j) in jornadas.indexed)
                DropdownMenuItem(
                  value: j.partidoId,
                  child: Text('${tr('Jornada')} ${jornadas.length - i} · ${fechaCorta(j.fecha)}'),
                ),
            ],
            onChanged: (v) => setState(() => _partido = v),
          ),
        ],
      ]),
    );

    if (_porJornada) {
      if (partido == null) {
        return ListView(children: [
          selector,
          const Vacio('Aún no se ha puntuado ninguna jornada.', icono: Icons.event_outlined),
        ]);
      }
      final v = ref.watch(_clasJornadaProvider((mi.liga.id, partido)));
      return v.when(
        loading: () => ListView(children: [selector, const SizedBox(height: 120, child: Cargando())]),
        error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(_clasJornadaProvider((mi.liga.id, partido)))),
        data: (lista) => RefreshIndicator(
          onRefresh: () => ref.refresh(_clasJornadaProvider((mi.liga.id, partido)).future),
          child: ListView(padding: const EdgeInsets.only(bottom: 96), children: [
            selector,
            for (final (i, c) in lista.indexed)
              ListTile(
                selected: c.managerId == mi.yo.id,
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text(miembros[c.managerId]?.nombre ?? '…'),
                trailing: Text(_pts(c.puntos), style: t.titleLarge),
                onTap: () => _detalle(c.managerId),
              ),
          ]),
        ),
      );
    }

    final clas = ref.watch(clasificacionManagersProvider(mi.liga.id));
    return clas.when(
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(clasificacionManagersProvider(mi.liga.id))),
      data: (lista) {
        if (lista.isEmpty) return const Vacio('Los puntos llegan al cerrar cada jornada. Prepara tu alineación antes del próximo partido.', titulo: 'Aún no hay puntos', icono: Icons.emoji_events_outlined);
        return RefreshIndicator(
          onRefresh: () => ref.refresh(clasificacionManagersProvider(mi.liga.id).future),
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: lista.length + 2,
            itemBuilder: (_, i0) {
              // 0063: consejo la primera vez
              if (i0 == 0) {
                return const ConsejoUnaVez(
                    'fantasy_clasificacion', 'La tabla de mánagers: puntos de la temporada y lo que vale cada equipo.');
              }
              if (i0 == 1) return selector;
              final i = i0 - 2;
              final c = lista[i];
              final m = miembros[c.managerId];
              final yo = c.managerId == mi.yo.id;
              return ListTile(
                selected: yo,
                leading: CircleAvatar(child: Text('${c.posicion ?? i + 1}')),
                title: Text(m?.nombre ?? '…'),
                subtitle: Text([
                  if (c.puntosUltima != null) trf('última jornada {p}', {'p': c.puntosUltima!.toStringAsFixed(0)}),
                  if (c.valorPlantilla != null) trf('plantilla {x}', {'x': millones(c.valorPlantilla)}),
                ].join(' · ')),
                trailing: Text(_pts(c.puntos), style: t.titleLarge),
                onTap: () => _detalle(c.managerId),
              );
            },
          ),
        );
      },
    );
  }
}

class _DatosManager {
  _DatosManager(this.ultima, this.alineados, this.plantilla);
  final PuntosManager? ultima;
  final List<Alineado> alineados;
  final List<({String jugadorId, double? clausula})> plantilla;
}

/// Plantilla (pública desde 0.2, por las cláusulas) y última jornada liquidada del mánager.
final _detalleProvider =
    FutureProvider.autoDispose.family<_DatosManager, LigaMiembro>((ref, k) async {
  final ultima = await FantasyRepo.ultimaJornada(k.ligaId, k.miembroId);
  final alineados = ultima == null ? <Alineado>[] : await FantasyRepo.alineacion(ultima.partidoId, k.miembroId);
  List<({String jugadorId, double? clausula})> plantilla;
  try {
    plantilla = await FantasyRepo.plantillaDe(k.ligaId, k.miembroId);
  } catch (_) {
    plantilla = const [];
  }
  return _DatosManager(ultima, alineados, plantilla);
});

/// Detalle de un mánager: su plantilla (con acceso a la ficha de mercado de cada jugador)
/// y el desglose de su última jornada.
class _DetalleManager extends ConsumerWidget {
  const _DetalleManager({required this.mi, required this.managerId});
  final MiLiga mi;
  final String managerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(_detalleProvider((ligaId: mi.liga.id, miembroId: managerId)));
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    final mercado = ref.watch(mercadoProvider(mi.liga.id)).valueOrNull ?? const <JugadorMercado>[];
    final precio = {for (final j in mercado) j.miembroId: j.precio};
    final t = Theme.of(context).textTheme;
    final nombres = {for (final e in miembros.entries) e.key: e.value.nombre};

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      builder: (_, scroll) => datos.when(
        loading: () => const Cargando(),
        error: (e, _) => ErrorVista(e),
        data: (d) {
          // Desglose del backend (rol, bonus, ×1,5, cedidos) o, si falta, el de la alineación.
          final lineas = (d.ultima?.desglose.isNotEmpty ?? false)
              ? d.ultima!.desglose
              : [
                  for (final a in d.alineados)
                    LineaDesglose(
                      jugadorId: a.jugadorId,
                      rol: a.rol,
                      puntos: 0,
                      bonusRol: a.bonusRol ?? 0,
                      multiplicador: a.multiplicador,
                      total: 0,
                    ),
                ];
          return ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
            Text(miembros[managerId]?.nombre ?? tr('Mánager'), style: t.titleLarge),
            const SizedBox(height: 12),
            Tx('Plantilla', style: t.titleMedium),
            if (d.plantilla.isEmpty) const Tx('Sin jugadores.'),
            for (final f in d.plantilla)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: AvatarMiembro(miembros[f.jugadorId], radio: 16),
                title: Text(miembros[f.jugadorId]?.nombre ?? '…'),
                subtitle: Text(trf('Cláusula {a}', {'a': millones(_clausula(f.clausula, precio[f.jugadorId]))})),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  final router = GoRouter.of(context);
                  Navigator.pop(context);
                  router.push('/fantasy/jugador/${f.jugadorId}');
                },
              ),
            const Divider(height: 24),
            Text(
              d.ultima == null
                  ? tr('Sin jornadas liquidadas')
                  : trf('Última jornada: {a} puntos', {'a': DesgloseManager.fmt(d.ultima!.puntos)}),
              style: t.titleMedium,
            ),
            const SizedBox(height: 4),
            if (lineas.isNotEmpty) DesgloseManager(lineas: lineas, nombres: nombres),
          ]);
        },
      ),
    );
  }

  /// 0083: la cláusula es fija (la de la compra o la que fijó su dueño); no sigue al mercado.
  static double? _clausula(double? guardada, double? precio) => guardada ?? precio;
}
