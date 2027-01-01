import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/anuncios.dart';
import '../../core/bloqueos.dart';
import '../../core/cache.dart';
import '../../core/liga_activa.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../auth/perfil_form_screen.dart';
import '../onboarding/bienvenida.dart';
import '../../core/guia_tactil.dart';
import '../onboarding/onboarding_screen.dart';
import 'notificaciones_screen.dart';
import '../liga/marca_liga_screen.dart';
import 'sincronizacion.dart';
import 'selector_liga.dart';

/// Barra inferior + "puerta" de sesión: sin perfil → completar perfil;
/// sin liga → crear o unirse.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  bool _revisandoInvitacion = false;

  @override
  void initState() {
    super.initState();
    Bloqueos.cargar();
  }

  void _usarInvitacionPendiente() {
    final token = ref.read(invitacionPendienteProvider);
    if (token == null || _revisandoInvitacion) return;
    _revisandoInvitacion = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(invitacionPendienteProvider.notifier).state = null;
      _revisandoInvitacion = false;
      if (!mounted) return;
      // «l:<nombre>»: venía de una liga pública a pedir entrar
      context.push(token.startsWith('l:') ? '/ver-liga?c=${Uri.encodeComponent(token.substring(2))}' : '/unirse?codigo=${Uri.encodeComponent(token)}');
    });
  }

  @override
  Widget build(BuildContext context) {
    final perfil = ref.watch(miPerfilProvider);
    final ligas = ref.watch(misLigasProvider);

    // Solo la primera carga muestra «Cargando». Al recargar (tiempo real, volver a la app) se mantienen los datos
    // anteriores: si no, se desmontaría la pantalla abierta y la app «volvería atrás».
    if ((perfil.isLoading && !perfil.hasValue) || (ligas.isLoading && !ligas.hasValue)) {
      return const Scaffold(body: Cargando());
    }
    if (perfil.hasError && !perfil.hasValue) {
      return Scaffold(body: ErrorVista(perfil.error!, onRetry: () => ref.invalidate(miPerfilProvider)));
    }
    if (perfil.value == null) return const PerfilFormScreen(inicial: true);

    _usarInvitacionPendiente();

    if (ligas.hasError && !ligas.hasValue) {
      return Scaffold(body: ErrorVista(ligas.error!, onRetry: () => ref.invalidate(misLigasProvider)));
    }
    if (ligas.value!.isEmpty) return const OnboardingScreen();

    // 0095: primer uso en este móvil → guía táctil
    mostrarBienvenidaSiToca(context, ref.read(prefsProvider));

    // Inicio · Fantasy · Estadísticas · Liga. Caja (rama 3) se abre desde Liga. 0099: la rama 2 son las Estadísticas.
    // Con el Fantasy desactivado en la liga, su pestaña desaparece (rama 1 del shell).
    final ligaAct = ref.watch(ligaActualProvider)?.liga;
    final fantasy = (ligaAct?.fantasyActivo ?? false) && !(ligaAct != null && ref.watch(soloLoMioProvider(ligaAct.id)));
    final ramas = [0, if (fantasy) 1, 2, 4];
    const destinos = [
      (Icons.home_outlined, Icons.home, 'Inicio'),
      (Icons.shield_outlined, Icons.shield, 'Fantasy'),
      (Icons.insights_outlined, Icons.insights, 'Estadísticas'),
      (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Caja'),
      (Icons.groups_outlined, Icons.groups, 'Liga'),
    ];
    final actual = widget.shell.currentIndex;
    // Caja cuelga de Liga: se marca Liga
    final visible = actual == 3 ? ramas.indexOf(4) : ramas.indexOf(actual);
    if (visible < 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.shell.goBranch(0));
    }
    void ir(int i) {
      widget.shell.goBranch(ramas[i], initialLocation: ramas[i] == widget.shell.currentIndex);
      Anuncios.instancia.pausaNatural(); // cambiar de pestaña es una pausa natural
    }

    // Pantallas anchas (tableta horizontal, ordenador): menú lateral en vez de barra inferior.
    // 0062: tiempo real de todas mis ligas
    return SincronizacionLigas(child: LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 720) {
        return Scaffold(
          body: Row(children: [
            NavigationRail(
              selectedIndex: visible < 0 ? 0 : visible,
              onDestinationSelected: ir,
              labelType: NavigationRailLabelType.all,
              groupAlignment: -0.9,
              destinations: [
                for (final r in ramas)
                  NavigationRailDestination(
                    icon: GuiaObjetivo(id: 'nav.${destinos[r].$3}', child: Icon(destinos[r].$1)),
                    selectedIcon: GuiaObjetivo(id: 'nav.${destinos[r].$3}', child: Icon(destinos[r].$2)),
                    label: Text(tr(destinos[r].$3)),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: widget.shell),
          ]),
        );
      }
      return Scaffold(
        body: Column(children: [
          // 0070: sin cobertura se ve lo último guardado, con un aviso discreto
          ValueListenableBuilder<bool>(
            valueListenable: CacheLocal.sinConexion,
            builder: (context, sin, _) => sin
                ? Material(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        child: Row(children: [
                          const Icon(Icons.cloud_off, size: 18),
                          const SizedBox(width: 8),
                          Expanded(child: Tx('Sin conexión: ves lo último guardado', style: Theme.of(context).textTheme.bodySmall)),
                        ]),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(child: widget.shell),
        ]),
        bottomNavigationBar: NavigationBarTheme(
          data: _barra(context),
          child: NavigationBar(
          selectedIndex: visible < 0 ? 0 : visible,
          onDestinationSelected: ir,
          destinations: [
            for (final r in ramas)
              NavigationDestination(icon: GuiaObjetivo(id: 'nav.${destinos[r].$3}', child: Icon(destinos[r].$1)), selectedIcon: GuiaObjetivo(id: 'nav.${destinos[r].$3}', child: Icon(destinos[r].$2)), label: tr(destinos[r].$3)),
          ],
        )),
      );
    }));
  }
}

/// En pantallas muy estrechas la letra de la barra baja un punto: «Estadísticas» se partía en dos.
NavigationBarThemeData _barra(BuildContext context) {
  final base = NavigationBarTheme.of(context);
  if (MediaQuery.sizeOf(context).width >= 360) return base;
  return base.copyWith(
    labelTextStyle: WidgetStateProperty.resolveWith((s) => base.labelTextStyle?.resolve(s)?.copyWith(fontSize: 10, letterSpacing: 0)),
  );
}

/// AppBar de las pestañas principales. Fuera de Inicio, debajo va la tarjeta de la liga que se desliza para
/// cambiar de liga (tocarla abre todas las ligas y las acciones). En Inicio, solo el saludo.
class LigaAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const LigaAppBar({super.key, this.actions, this.bottom, this.mostrarPerfil = true, this.titulo, this.conTodas = false, this.soloFantasy = false});
  final List<Widget>? actions;

  /// Título fijo en lugar del selector de liga (Inicio, que ya muestra todas las ligas).
  final String? titulo;

  /// false en la propia pantalla de perfil.
  final bool mostrarPerfil;
  final PreferredSizeWidget? bottom;

  /// Estadísticas: la primera tarjeta es «Todas tus ligas».
  final bool conTodas;

  /// Fantasy: solo las ligas que lo tienen.
  final bool soloFantasy;

  bool get _conSelector => titulo == null;

  @override
  Size get preferredSize => Size.fromHeight(
      kToolbarHeight + (_conSelector ? SelectorLigaDeslizable.alto : 0) + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final avatar = ref.watch(miPerfilProvider).valueOrNull?.avatarUrl;
    final abajo = _conSelector
        ? PreferredSize(
            preferredSize: Size.fromHeight(SelectorLigaDeslizable.alto + (bottom?.preferredSize.height ?? 0)),
            child: Column(children: [SelectorLigaDeslizable(conTodas: conTodas, soloFantasy: soloFantasy), if (bottom != null) bottom!]),
          )
        : bottom;

    return AppBar(
      title: titulo == null
          ? null
          // «Buenos días,» arriba y el nombre debajo: en una línea no cabía el nombre
          : titulo!.contains('\n')
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(titulo!.split('\n').first, maxLines: 1, style: Theme.of(context).textTheme.bodySmall),
                  Text(titulo!.split('\n').last, maxLines: 1, overflow: TextOverflow.ellipsis),
                ])
              : Text(titulo!, overflow: TextOverflow.ellipsis),
      actions: [
        ...?actions,
        // 0069: buscador global
        IconButton(tooltip: tr('Buscar'), icon: const Icon(Icons.search), onPressed: () => context.push('/buscar')),
        const GuiaObjetivo(id: 'app.avisos', child: CampanaAvisos()),
        // Perfil: fuera de la barra inferior para dejarla en 5 destinos (guía de Material 3).
        if (mostrarPerfil)
          Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GuiaObjetivo(id: 'app.perfil', child: IconButton(
            tooltip: tr('Mi perfil'),
            onPressed: () => context.push('/perfil'),
            icon: CircleAvatar(
              radius: 15,
              backgroundImage: (avatar == null || avatar.isEmpty) ? null : NetworkImage(avatar),
              child: (avatar == null || avatar.isEmpty) ? const Icon(Icons.person, size: 18) : null,
            ),
          )),
        ),
      ],
      bottom: abajo,
    );
  }
}
