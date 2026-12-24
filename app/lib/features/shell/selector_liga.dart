import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../liga/marca_liga_screen.dart';
import '../partidos/agenda.dart';

/// Estadísticas › «Todas tus ligas» (primera tarjeta del selector).
final estadisticasTodasProvider = StateProvider<bool>((ref) => false);

/// Ligas con algún partido abierto en el que aún no he dicho Voy / No voy.
Set<String> ligasPorResponder(WidgetRef ref) {
  final citas = ref.watch(agendaProvider).valueOrNull ?? const <CitaAgenda>[];
  return {for (final c in citas) if (c.miEstado == null && c.abreEn == null) c.ligaId};
}

/// Hoja de abajo: tú, tus ligas (opcional) y las acciones (buscar, crear, código…).
Future<void> abrirMisLigas(BuildContext context, WidgetRef ref, {bool conLigas = true}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _HojaLigas(conLigas: conLigas),
  );
}

class _HojaLigas extends ConsumerWidget {
  const _HojaLigas({required this.conLigas});
  final bool conLigas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);
    final perfil = ref.watch(miPerfilProvider).valueOrNull;
    final ligas = ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[];
    final actual = ref.watch(ligaActualProvider);
    final pendientes = ligasPorResponder(ref);
    final avatar = perfil?.avatarUrl;
    void ir(String ruta) {
      Navigator.pop(context);
      context.push(ruta);
    }

    Widget accion(IconData i, String texto, String ruta) => Expanded(
          child: Card(
            margin: const EdgeInsets.all(4),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => ir(ruta),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
                child: Column(children: [
                  Icon(i, color: cs.primary),
                  const SizedBox(height: 6),
                  Text(tr(texto), textAlign: TextAlign.center, maxLines: 2, style: t.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
        );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 0, 12, 16), children: [
          ListTile(
            leading: CircleAvatar(
              radius: 22,
              backgroundImage: (avatar == null || avatar.isEmpty) ? null : NetworkImage(avatar),
              child: (avatar == null || avatar.isEmpty) ? const Icon(Icons.person) : null,
            ),
            title: Text(perfil?.nombre ?? '', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            subtitle: Text(tr('Mi perfil y avisos ›')),
            onTap: () => ir('/perfil'),
          ),
          const Divider(),
          if (conLigas)
            for (final l in ligas)
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                selected: l.liga.id == actual?.liga.id,
                selectedTileColor: cs.primaryContainer.withValues(alpha: 0.5),
                leading: LogoLiga(l.liga, tamano: 40),
                title: Text(l.liga.nombre, style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: pendientes.contains(l.liga.id)
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: colores.avisoClaro, borderRadius: BorderRadius.circular(8)),
                        child: Text(tr('Responde'), style: t.labelSmall?.copyWith(color: textoNoVoy, fontWeight: FontWeight.w800)),
                      )
                    : (l.liga.id == actual?.liga.id ? const Icon(Icons.check) : null),
                onTap: () {
                  ref.read(ligaActivaIdProvider.notifier).elegir(l.liga.id);
                  ref.read(estadisticasTodasProvider.notifier).state = false;
                  Navigator.pop(context);
                },
              ),
          const SizedBox(height: 8),
          Row(children: [
            accion(Icons.travel_explore, 'Buscar partido', '/buscar-juego'),
            accion(Icons.add_circle_outline, 'Crear liga', '/crear-liga'),
            accion(Icons.vpn_key_outlined, 'Tengo un código', '/unirse'),
          ]),
          Row(children: [
            accion(Icons.emoji_events_outlined, 'Torneos', '/torneos'),
            accion(Icons.event_available_outlined, 'Disponible para jugar', '/disponible'),
            accion(Icons.search, 'Buscar ligas', '/buscar-ligas'),
          ]),
        ]),
      ),
    );
  }
}

/// Inicio: barra fija abajo para buscar partido, crear liga, entrar con código…
class BarraAccionesInicio extends ConsumerWidget {
  const BarraAccionesInicio({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final ligas = ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[];
    final pendientes = ligasPorResponder(ref).length;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: GestureDetector(
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < 0) abrirMisLigas(context, ref, conLigas: false);
          },
          child: Material(
          color: cs.surface,
          elevation: 3,
          shadowColor: Colors.black26,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => abrirMisLigas(context, ref, conLigas: false),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.travel_explore, color: cs.onPrimary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(tr('Buscar partido, crear o unirte'), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    Text(
                      pendientes > 0
                          ? trf('Tienes {n} ligas · {p} sin responder', {'n': ligas.length, 'p': pendientes})
                          : trf('Tienes {n} ligas', {'n': ligas.length}),
                      style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ]),
                ),
                // Crear partido (admin): aquí y no flotando, que tapaba «No voy»
                if (ref.watch(ligaActualProvider)?.soyAdmin ?? false) ...[
                  IconButton.filled(
                    tooltip: tr('Nuevo partido'),
                    icon: const Icon(Icons.add),
                    onPressed: () => context.push('/partidos/nuevo'),
                  ),
                  const SizedBox(width: 6),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(12)),
                  child: Text('${tr('Más')} ⌃', style: t.labelLarge?.copyWith(color: cs.onPrimaryContainer, fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
          ),
        ),
        ),
      ),
    );
  }
}

/// Fantasy, Estadísticas y Liga: tarjeta de la liga que se desliza para cambiar.
/// Tocarla (o mantenerla) abre la hoja con todas las ligas y las acciones.
class SelectorLigaDeslizable extends ConsumerStatefulWidget {
  const SelectorLigaDeslizable({super.key, this.conTodas = false});

  /// Estadísticas: la primera tarjeta es «Todas tus ligas».
  final bool conTodas;

  static const alto = 92.0;

  @override
  ConsumerState<SelectorLigaDeslizable> createState() => _SelectorLigaDeslizableState();
}

class _SelectorLigaDeslizableState extends ConsumerState<SelectorLigaDeslizable> {
  PageController? _ctrl;
  int _pagina = 0;

  int _deseada(List<MiLiga> ligas) {
    final actual = ref.read(ligaActualProvider)?.liga.id;
    final i = ligas.indexWhere((l) => l.liga.id == actual);
    if (widget.conTodas && ref.read(estadisticasTodasProvider)) return 0;
    return (i < 0 ? 0 : i) + (widget.conTodas ? 1 : 0);
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ligas = ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[];
    ref.watch(ligaActualProvider);
    ref.watch(estadisticasTodasProvider);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final total = ligas.length + (widget.conTodas ? 1 : 0);
    final deseada = _deseada(ligas);
    _ctrl ??= PageController(viewportFraction: 0.86, initialPage: deseada);
    _pagina = _ctrl!.hasClients ? (_ctrl!.page?.round() ?? deseada) : deseada;
    if (_ctrl!.hasClients && _pagina != deseada) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _ctrl!.hasClients) _ctrl!.jumpToPage(deseada);
      });
    }
    final reglas = ref.watch(deportesProvider).valueOrNull ?? const <Deporte>[];
    String deporte(String id) => tr(reglas.where((d) => d.id == id).firstOrNull?.nombre ?? '');

    Widget tarjeta({required Widget icono, required String arriba, required String nombre, Gradient? degradado}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Material(
            color: fondoDestacado(cs),
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => abrirMisLigas(context, ref),
              onLongPress: () => abrirMisLigas(context, ref),
              child: Ink(
                decoration: BoxDecoration(gradient: degradado),
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                child: Row(children: [
                  icono,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(arriba.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.8), letterSpacing: 0.5)),
                      Text(nombre,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                  Icon(Icons.unfold_more, color: Colors.white.withValues(alpha: 0.7)),
                ]),
              ),
            ),
          ),
        );

    return SizedBox(
      height: SelectorLigaDeslizable.alto,
      child: Column(children: [
        SizedBox(
          height: 64,
          child: PageView.builder(
            controller: _ctrl,
            itemCount: total,
            onPageChanged: (i) {
              setState(() => _pagina = i);
              if (widget.conTodas && i == 0) {
                ref.read(estadisticasTodasProvider.notifier).state = true;
                return;
              }
              ref.read(estadisticasTodasProvider.notifier).state = false;
              final l = ligas[i - (widget.conTodas ? 1 : 0)];
              ref.read(ligaActivaIdProvider.notifier).elegir(l.liga.id);
            },
            itemBuilder: (_, i) {
              if (widget.conTodas && i == 0) {
                return tarjeta(
                  icono: CircleAvatar(
                      radius: 18, backgroundColor: Colors.white.withValues(alpha: 0.15), child: Icon(Icons.layers, color: Colors.white)),
                  arriba: trf('{n} ligas', {'n': ligas.length}),
                  nombre: tr('Todas tus ligas'),
                  degradado: LinearGradient(colors: [fondoDestacado(cs), Color.lerp(fondoDestacado(cs), Colors.white, 0.18)!]),
                );
              }
              final l = ligas[i - (widget.conTodas ? 1 : 0)].liga;
              return tarjeta(
                icono: LogoLiga(l, tamano: 36),
                arriba: [deporte(l.deporte), if (ligas[i - (widget.conTodas ? 1 : 0)].soyAdmin) tr('Admin')]
                    .where((s) => s.isNotEmpty)
                    .join(' · '),
                nombre: l.nombre,
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        if (total > 1)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < total; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: i == _pagina ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == _pagina ? cs.primary : cs.outlineVariant,
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
          ]),
      ]),
    );
  }
}
