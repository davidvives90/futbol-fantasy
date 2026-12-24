import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/anuncios.dart';
import '../../core/ventajas.dart';
import '../fantasy/tarjetas_jugador.dart';
import '../partidos/agenda.dart';
import '../../core/liga_activa.dart';
import '../../core/guia_tactil.dart';
import '../arbitro/arbitro_screen.dart' show vincularReloj;
import '../../core/push.dart';
import '../../core/supabase.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SignOutScope;
import '../../core/tema.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';
import '../master/master_screen.dart';
import '../shell/home_shell.dart';
import '../stats/ficha_screen.dart';
import '../../core/cache.dart';
import 'avisos_prefs_screen.dart';
import '../../core/guias.dart';
import '../../core/ui.dart';
import '../../core/deportes.dart';

/// Pantalla suelta de Mi perfil (ruta /perfil). El contenido es [PerfilCuerpo], que también es la pestaña «Mi perfil» de Liga.
class PerfilScreen extends StatelessWidget {
  const PerfilScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Tx('Mi perfil'),
          actions: [
            TextButton.icon(
              onPressed: () => context.push('/perfil/editar'),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Tx('Editar'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: const PerfilCuerpo(),
      );
}

/// Datos propios del usuario: su carta, sus ligas, preferencias, cuenta y ayuda.
class PerfilCuerpo extends ConsumerWidget {
  const PerfilCuerpo({super.key, this.conEditar = false});

  /// En la pestaña (sin AppBar propia) se muestra un botón «Editar mi perfil» arriba.
  final bool conEditar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    final perfil = ref.watch(miPerfilProvider).valueOrNull;
    final ligas = ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[];
    if (mi == null || perfil == null) return const Cargando();

    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final resumen = ref.watch(resumenFantasyProvider(mi.liga.id)).valueOrNull?[mi.yo.id];
    final ventajas = ref.watch(ventajasProvider).valueOrNull ?? const Ventajas();
    Widget seccion(String texto) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 6),
          child: Text(tr(texto).toUpperCase(),
              style: t.labelMedium?.copyWith(letterSpacing: 1, color: cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
        );

    return ListView(children: [
        // Mi carta de jugador en la liga activa
        if (conEditar)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(children: [
              Expanded(child: Text(perfil.nombre, style: t.titleLarge, overflow: TextOverflow.ellipsis)),
              BotonSecundario(icono: Icons.edit_outlined, texto: 'Editar mi perfil', onPressed: () => context.push('/perfil/editar')),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: CartaJugador(miembro: mi.yo, resumen: resumen),
        ),
        Center(
          child: TextButton.icon(
            onPressed: () => context.push('/ficha/${mi.yo.id}'),
            icon: const Icon(Icons.insights_outlined, size: 18),
            label: Text(trf('Ver mi ficha completa en {liga}', {'liga': mi.liga.nombre})),
          ),
        ),

        // 0105: en deportes que no son fútbol, la posición es la del deporte (una o dos)
        if (!mi.liga.esFutbol) _MisPosiciones(mi: mi),

        // 0084: quien entró con un enlace no tiene contraseña: su enlace es la forma de volver a entrar
        if (ref.watch(_cuentaEnlaceProvider).valueOrNull == true) _MiEnlace(ligaId: mi.liga.id),

        seccion('Mis ligas'),
        for (final l in ligas)
          ListTile(
            leading: CircleAvatar(radius: 8, backgroundColor: colorDeLiga(ligas, l.liga.id)),
            title: Text(l.liga.nombre),
            subtitle: Text('${l.liga.esFutbol ? '' : '${tr(nombreDeporte(ref, l.liga.deporte))} · '}${l.liga.formato}${l.soyAdmin ? ' · ${tr('Administrador')}' : ''}'),
            trailing: l.liga.id == mi.liga.id
                ? Chip(label: Tx('Activa'), visualDensity: VisualDensity.compact)
                : TextButton(
                    onPressed: () => ref.read(ligaActivaIdProvider.notifier).elegir(l.liga.id),
                    child: const Tx('Ver esta'),
                  ),
          ),
        Opcion(
          icono: Icons.add_circle_outline,
          titulo: 'Crear o unirse a otra liga',
          onTap: () => context.push('/onboarding'),
        ),
        Opcion(
          icono: Icons.travel_explore,
          titulo: 'Buscar partido o liga',
          texto: 'Partidos de tu ciudad que necesitan gente y ligas abiertas',
          onTap: () => context.push('/buscar-juego'),
        ),
        Opcion(
          icono: Icons.event_available_outlined,
          titulo: 'Disponible para jugar',
          texto: 'Tu ciudad, deportes, días y hora',
          onTap: () => context.push('/disponible'),
        ),

        // 13: «Tu temporada» aparece cuando ya hay temporada que contar
        if ((ref.watch(partidosProvider(mi.liga.id)).valueOrNull ?? const <Partido>[])
                .where((p) => p.estado == EstadoPartido.cerrado)
                .length >=
            3)
        Opcion(
          icono: Icons.celebration_outlined,
          titulo: 'Tu temporada',
          texto: 'La gala: premios de la liga y tus números de la temporada',
          onTap: () => context.push('/gala'),
        ),

        seccion('Tienda'),
        ListTile(
          leading: Icon(ventajas.sinAnuncios ? Icons.verified_rounded : Icons.storefront_outlined,
              color: ventajas.sinAnuncios ? const Color(0xFF2E7D32) : cs.tertiary),
          title: const Tx('Tienda y códigos'),
          subtitle: Tx(ventajas.sinAnuncios ? 'Sin anuncios' : 'Quitar anuncios, dinero Fantasy y canjear códigos'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/tienda'),
        ),

        seccion('Ayuda'),
        if (ref.watch(esMasterProvider).valueOrNull == true)
          ListTile(
            leading: Icon(Icons.shield_outlined, color: cs.tertiary),
            title: const Tx('Panel máster'),
            subtitle: const Text('Control interno, códigos promocionales y registro'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/master'),
          ),
        Opcion(
          icono: Icons.watch_outlined,
          titulo: 'Vincular reloj',
          texto: 'Galaxy Watch y otros relojes Wear OS: modo árbitro en la muñeca',
          onTap: () => vincularReloj(context),
        ),
        Opcion(
          icono: Icons.touch_app_outlined,
          titulo: 'Ver la guía de primeros pasos',
          texto: 'Te señalamos otra vez los botones principales',
          onTap: () async {
            await GuiaTactil.reiniciar(ref.read(prefsProvider));
            if (context.mounted) context.go('/partidos');
          },
        ),
        Opcion(
          icono: Icons.lightbulb_outline,
          titulo: 'Cómo funciona',
          texto: 'Tarjetas explicativas de cada pantalla, para leer o compartir',
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => GuiasScreen(fantasy: mi.liga.fantasyActivo, porra: mi.liga.porraActiva))),
        ),
        Opcion(
          icono: Icons.help_outline,
          titulo: 'Preguntas frecuentes',
          texto: 'Respuestas rápidas con buscador',
          onTap: () => context.push('/ayuda'),
        ),
        Opcion(
          icono: Icons.menu_book_outlined,
          titulo: 'Guía y normas',
          texto: 'Palabras de la app, puntos y reglas de tu liga',
          onTap: () => context.push('/guia'),
        ),

        Opcion(
          icono: Icons.rate_review_outlined,
          titulo: 'Enviar comentarios',
          texto: '¿Algo no se entiende o falla? Cuéntanoslo',
          onTap: () => _comentarios(context),
        ),

        seccion('Preferencias'),
        FutureBuilder<bool>(
          future: Anuncios.hayOpcionesPrivacidad(),
          builder: (_, s) => s.data == true
              ? Opcion(
                  icono: Icons.privacy_tip_outlined,
                  titulo: 'Privacidad y anuncios',
                  texto: 'Cambia tu consentimiento de anuncios personalizados',
                  onTap: Anuncios.abrirOpcionesPrivacidad,
                )
              : const SizedBox.shrink(),
        ),
        ListTile(
          leading: const Icon(Icons.translate),
          title: const Text('Idioma · Language'),
          subtitle: Row(children: [
            BanderaIdioma(ref.watch(idiomaProvider), alto: 13),
            const SizedBox(width: 8),
            Text(idiomas[ref.watch(idiomaProvider)] ?? ''),
          ]),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showDialog<void>(
            context: context,
            builder: (c) => SimpleDialog(
              title: const Text('Idioma · Language'),
              children: [
                for (final e in idiomas.entries)
                  RadioListTile<String>(
                    value: e.key,
                    groupValue: ref.read(idiomaProvider),
                    title: Row(children: [BanderaIdioma(e.key, alto: 16), const SizedBox(width: 10), Text(e.value)]),
                    onChanged: (v) {
                      Navigator.pop(c);
                      if (v != null) ref.read(idiomaProvider.notifier).elegir(v);
                    },
                  ),
              ],
            ),
          ),
        ),
        Opcion(
          icono: Icons.notifications_active_outlined,
          titulo: 'Avisos',
          texto: 'Qué te llega al momento, en resumen o nada',
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AvisosPrefsScreen())),
        ),
        if (mi.liga.fantasyActivo || mi.liga.porraActiva)
          SwitchListTile(
            secondary: const Icon(Icons.visibility_off_outlined),
            title: const Tx('Solo lo mío'),
            subtitle: Text(trf('Oculta el Fantasy y la porra de {l} en este móvil', {'l': mi.liga.nombre})),
            value: ref.watch(soloLoMioProvider(mi.liga.id)),
            onChanged: (v) => cambiarSoloLoMio(ref, mi.liga.id, v),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.sentiment_very_satisfied_outlined),
          title: const Tx('Avisos con humor'),
          subtitle: const Tx('Títulos con gracia en las notificaciones (la información no cambia)'),
          value: ref.watch(avisosHumorProvider).valueOrNull ?? true,
          onChanged: (v) async {
            final uid = sb.auth.currentUser?.id;
            if (uid == null) return;
            await sb.from('perfiles').update({'avisos_humor': v}).eq('id', uid);
            ref.invalidate(avisosHumorProvider);
          },
        ),
        ListTile(
          leading: const Icon(Icons.palette_outlined),
          title: const Tx('Apariencia'),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: Tx('Claro')),
                ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: Tx('Oscuro')),
                ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_outlined), label: Tx('Sistema')),
              ],
              selected: {ref.watch(temaProvider)},
              onSelectionChanged: (s) => ref.read(temaProvider.notifier).elegir(s.first),
            ),
          ),
        ),
        seccion('Cuenta'),
        ListTile(
          leading: const Icon(Icons.mail_outline),
          title: Text(sb.auth.currentUser?.email ?? ''),
          subtitle: Text(etiquetaPosicion(perfil.posicion)),
        ),
        Opcion(
          icono: Icons.key_outlined,
          titulo: 'Contraseña',
          texto: 'Crea o cambia tu contraseña para entrar con email',
          onTap: () => context.push('/contrasena'),
        ),
        Opcion(
          icono: Icons.logout,
          titulo: 'Cerrar sesión',
          onTap: () async {
            if (!await confirmar(context, 'Cerrar sesión', '¿Seguro que quieres salir?')) return;
            await ref.read(ligaActivaIdProvider.notifier).elegir(null);
            await Push.desactivar();
            await CacheLocal.borrar();
            await sb.auth.signOut();
          },
        ),
        Opcion(
          icono: Icons.policy_outlined,
          titulo: 'Privacidad y datos',
          texto: 'Política, permisos opcionales y eliminar la cuenta',
          onTap: () => context.push('/privacidad'),
        ),
        const SizedBox(height: 24),
      ]);
  }
}

/// Versión de pruebas: el comentario llega al panel máster (Errores), con la pantalla «comentario».
Future<void> _comentarios(BuildContext context) async {
  final c = TextEditingController();
  final texto = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Tx('Enviar comentarios'),
      content: TextField(
        controller: c,
        autofocus: true,
        minLines: 4,
        maxLines: 8,
        maxLength: 2000,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: tr('Qué estabas haciendo, qué esperabas y qué pasó')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Tx('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Tx('Enviar')),
      ],
    ),
  );
  if (texto == null || texto.isEmpty || !context.mounted) return;
  await ejecutar(
    context,
    () => sb.rpc('registrar_error', params: {
      'p_mensaje': 'Comentario: ${texto.length > 480 ? '${texto.substring(0, 480)}…' : texto}',
      'p_traza': texto,
      'p_pantalla': 'comentario',
    }),
    ok: tr('¡Gracias! Lo leeremos.'),
  );
}


Future<void> eliminarCuenta(BuildContext context, WidgetRef ref) async {
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Tx('Eliminar mi cuenta'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Se borrarán tu perfil, tu foto y tu acceso. Tus partidos se conservan como «Exjugador» '
              'para no alterar las clasificaciones de tus compañeros. No se puede deshacer.'),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            onChanged: (_) => setState(() {}),
            decoration:  InputDecoration(labelText: tr('Escribe ELIMINAR para confirmar')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Tx('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: ctrl.text.trim() == 'ELIMINAR' ? () => Navigator.pop(ctx, true) : null,
            child: const Tx('Eliminar'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final uid = sb.auth.currentUser?.id;
  await ejecutar(context, () async {
    // primero la foto (el almacenamiento no se puede borrar desde SQL); si falla, seguimos
    if (uid != null) {
      try {
        final fotos = await sb.storage.from('avatares').list(path: uid);
        if (fotos.isNotEmpty) await sb.storage.from('avatares').remove([for (final f in fotos) '$uid/${f.name}']);
      } catch (_) {}
    }
    await sb.rpc('eliminar_mi_cuenta', params: {'p_confirmacion': 'ELIMINAR'});
    await ref.read(ligaActivaIdProvider.notifier).elegir(null);
    try {
      await Push.desactivar();
    } catch (_) {}
    try {
      await sb.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
  });
}


/// 0056: si el jugador quiere avisos con humor.
final avisosHumorProvider = FutureProvider.autoDispose<bool>((ref) async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return true;
  final m = await sb.from('perfiles').select('avisos_humor').eq('id', uid).maybeSingle();
  return (m?['avisos_humor'] ?? true) as bool;
});

final _cuentaEnlaceProvider = FutureProvider.autoDispose<bool>((ref) => LigasRepo.miCuentaEsDeEnlace());
final _miEnlaceProvider = FutureProvider.autoDispose.family<String?, String>((ref, liga) => LigasRepo.miEnlace(liga));

class _MiEnlace extends ConsumerWidget {
  const _MiEnlace({required this.ligaId});
  final String ligaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final codigo = ref.watch(_miEnlaceProvider(ligaId)).valueOrNull;
    if (codigo == null) return const SizedBox.shrink();
    final enlace = 'pachangafantasy.com/i/$codigo';
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.key_outlined),
            const SizedBox(width: 8),
            Expanded(child: Tx('Tu enlace para entrar', style: t.titleSmall)),
            const IconoAyuda('Has entrado sin contraseña. Guarda este enlace: con él entras en otro móvil o si cierras sesión. No lo compartas.',
                titulo: 'Tu enlace para entrar'),
          ]),
          const SizedBox(height: 8),
          SelectableText(enlace, style: t.titleMedium),
          const SizedBox(height: 8),
          Row(children: [
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 18),
              label: const Tx('Copiar'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: 'https://$enlace'));
                if (context.mounted) mostrarOk(context, tr('Enlace copiado'));
              },
            ),
          ]),
        ]),
      ),
    );
  }
}


/// 0105: mis posiciones en el deporte de la liga activa (una o dos).
class _MisPosiciones extends ConsumerStatefulWidget {
  const _MisPosiciones({required this.mi});
  final MiLiga mi;

  @override
  ConsumerState<_MisPosiciones> createState() => _MisPosicionesState();
}

class _MisPosicionesState extends ConsumerState<_MisPosiciones> {
  late List<String> _sel = [...widget.mi.yo.posiciones];

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(reglasLigaProvider((deporte: widget.mi.liga.deporte, cambios: widget.mi.liga.reglasDeporte)));
    if (r == null || r.posiciones.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(iconoDeporte(widget.mi.liga.deporte), size: 20),
            const SizedBox(width: 8),
            Text(tr('¿Dónde juegas?'), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 4),
          Text(tr('Elige una o dos. Sirve para hacer equipos nivelados y para tu alineación del Fantasy.'), style: t.bodySmall),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in r.posiciones)
              FilterChip(
                label: Text(tr(p.nombre)),
                selected: _sel.contains(p.id),
                onSelected: (v) async {
                  final antes = [..._sel];
                  setState(() {
                    if (v) {
                      if (_sel.length >= 2) _sel.removeAt(0);
                      _sel.add(p.id);
                    } else {
                      _sel.remove(p.id);
                    }
                  });
                  final ok = await ejecutar(context, () => sb.rpc('mis_posiciones', params: {'p_liga': widget.mi.liga.id, 'p_posiciones': _sel}));
                  if (!ok && mounted) {
                    setState(() => _sel = antes);
                  } else {
                    refrescarLigas(ref);
                    ref.invalidate(miembrosProvider(widget.mi.liga.id));
                  }
                },
              ),
          ]),
        ]),
      ),
    );
  }
}
