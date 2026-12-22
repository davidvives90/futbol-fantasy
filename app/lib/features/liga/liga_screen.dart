import 'package:flutter/material.dart';
import 'marca_liga_screen.dart' show LogoLiga;
import '../../core/idioma.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'asistencia_screen.dart';
import '../../data/repos/reglamento_repo.dart';

import '../../core/liga_activa.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';
import '../shell/home_shell.dart';
import 'chip_rango.dart';
import '../../core/avatar.dart';
import '../../core/info.dart';
import '../../core/contactos.dart';
import '../../core/ui.dart';
import '../../core/deportes.dart';
import '../../core/guia_tactil.dart';
import '../onboarding/guias_tactiles.dart';
import '../perfil/perfil_screen.dart' show PerfilCuerpo;

/// 0084: enlaces cortos, fáciles de leer en WhatsApp (pachangafantasy.com/i/K7M2QXA)
String enlaceCorto(String ruta, String codigo) => 'pachangafantasy.com/$ruta/$codigo';

/// Texto breve para WhatsApp. Con el código personal (7) se entra sin contraseña; con el de la liga, uniéndose.
String _textoInvitacion(String liga, String? nombre, String codigo) => codigo.length == 7
    ? trf('¡Hola, {n}! Te apunto a «{l}» ⚽\nEntra con tu enlace, sin contraseña:\n{e}',
        {'n': nombre ?? '', 'l': liga, 'e': enlaceCorto('i', codigo)}).replaceFirst(', !', '!')
    : trf('¡Únete a «{l}» en Pachanga Fantasy! ⚽\n{e}', {'l': liga, 'e': enlaceCorto('i', codigo)});

/// Tercera pestaña: «Mi liga» (lo de todos), «Mi perfil» (lo tuyo) y «Ajustes» (solo administradores).
class LigaScreen extends ConsumerWidget {
  const LigaScreen({super.key, this.pestana});

  /// 'perfil' o 'ajustes' para abrir directamente esa pestaña.
  final String? pestana;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final admin = mi.soyAdmin;
    // 3: «Ajustes» ya no es una pestaña: el admin lo abre con «Gestionar»
    if (pestana == 'ajustes' && admin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.push('/liga/ajustes');
      });
    }
    final pestanas = ['liga', 'perfil'];
    final inicial = pestanas.indexOf(pestana ?? 'liga').clamp(0, pestanas.length - 1);
    return DefaultTabController(
      key: ValueKey('${mi.liga.id}-$admin-$pestana'),
      length: pestanas.length,
      initialIndex: inicial,
      child: Scaffold(
        appBar: LigaAppBar(
          mostrarPerfil: false,
          actions: [if (admin) BotonGestionar(onPressed: () => context.push('/liga/ajustes'))],
          bottom: TabBar(tabs: [
            Tab(icon: const Icon(Icons.groups_outlined), text: tr('Mi liga')),
            Tab(icon: const GuiaObjetivo(id: 'liga.perfil', child: Icon(Icons.person_outline)), text: tr('Mi perfil')),
          ]),
        ),
        body: TabBarView(children: [
          _MiLiga(mi: mi),
          const PerfilCuerpo(conEditar: true),
        ]),
      ),
    );
  }
}

/// Lo que ve todo el mundo de la liga.
class _MiLiga extends ConsumerWidget {
  const _MiLiga({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liga = mi.liga;
    final miembros = ref.watch(miembrosProvider(liga.id));
    return DisparadorGuia(
      id: 'liga',
      ancla: 'liga.datos',
      prefs: ref.read(prefsProvider),
      pasos: pasosLiga,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(miembrosProvider(liga.id));
          refrescarLigas(ref);
        },
        child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          GuiaObjetivo(id: 'liga.datos', child: _Datos(mi: mi)),
          _Accesos(mi: mi),
          const Seccion('La liga'),
          // 0100: reglas del deporte (formato, periodos, qué se apunta y cuánto vale en el Fantasy)
          Opcion(
            icono: iconoDeporte(mi.liga.deporte),
            titulo: 'Reglas del deporte',
            texto: mi.liga.esFutbol ? tr('Fútbol · formato y partido') : tr('Formato, partido y qué se apunta'),
            onTap: () => context.push('/reglas-deporte'),
          ),
          GuiaObjetivo(id: 'liga.reglamento', child: Opcion(
            icono: Icons.gavel_outlined,
            titulo: 'Reglamento',
            texto: '${mi.liga.nombreModalidad}: cesión, saques, cambios, calzado…',
            onTap: () => context.push('/reglamento'),
          )),
          Opcion(
            icono: Icons.how_to_vote_outlined,
            titulo: 'Votaciones',
            texto: 'Lo que se decide entre todos',
            onTap: () => context.push('/votaciones'),
          ),
          GuiaObjetivo(id: 'liga.asistencia', child: Opcion(
            icono: Icons.event_busy_outlined,
            titulo: 'Asistencia y bajas',
            texto: 'Quién viene, quién falta y quién está lesionado',
            onTap: () => context.push('/asistencia'),
          )),
          Opcion(
            icono: Icons.menu_book_outlined,
            titulo: 'Guía y normas de la liga',
            texto: 'Lo acordado, cómo puntúa y cómo funciona el Fantasy',
            onTap: () => context.push('/guia'),
          ),
          miembros.when(
            loading: () => const Cargando(),
            error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(miembrosProvider(liga.id))),
            data: (lista) => _Miembros(mi: mi, miembros: lista),
          ),
          const Seccion('Invitar'),
          _Invitar(mi: mi),
          const SizedBox(height: 16),
          Center(
            child: TextButton.icon(
              style: AppButtons.peligroTexto(context),
              icon: const Icon(Icons.logout, size: 18),
              label: const Tx('Abandonar la liga'),
              onPressed: () async {
              if (!await confirmar(context, 'Abandonar ${liga.nombre}',
                  'Dejarás de ver sus partidos. Tu historial y tus deudas se conservan.', accion: 'Abandonar', tipo: TipoConfirmacion.peligro)) {
                return;
              }
              if (!context.mounted) return;
              final ok = await ejecutar(context, () => LigasRepo.abandonar(liga.id), ok: 'Has salido de la liga');
              if (ok) {
                await ref.read(ligaActivaIdProvider.notifier).elegir(null);
                refrescarLigas(ref);
              }
            },
            ),
          ),
        ]),
    ));
  }
}

/// Cabecera de la liga: quién es, dónde se juega y cuánto cuesta. Lo demás (reglamento, normas…) va debajo.
class _Datos extends StatelessWidget {
  const _Datos({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context) {
    final l = mi.liga;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final lugar = [if (l.campoNombre != null) l.campoNombre!, if (l.ciudad != null) l.ciudad!].join(' · ');
    final precio = [
      if (l.precioEstimado != null) trf('{x} por jugador', {'x': euros(l.precioEstimado)}),
      if ((l.precioInvitado ?? 0) > 0) trf('invitados {x}', {'x': euros(l.precioInvitado)}),
    ].join(' · ');
    Widget fila(IconData icono, String texto, {VoidCallback? onTap, IconData? accion}) => ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          leading: Icon(icono, size: 22, color: cs.primary),
          title: Text(texto, style: t.bodyLarge),
          trailing: accion == null ? null : Icon(accion, size: 20, color: cs.onSurfaceVariant),
          onTap: onTap,
        );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(children: [
            LogoLiga(l, tamano: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.nombre, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(trf('Fútbol {n} · {p} plazas', {'n': l.jugadoresPorEquipo, 'p': l.plazas}),
                    style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
          ]),
        ),
        if (l.descripcion != null && l.descripcion!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(l.descripcion!, style: t.bodyMedium, maxLines: 3, overflow: TextOverflow.ellipsis),
          ),
        const Divider(height: 1),
        fila(
          Icons.place_outlined,
          lugar.isEmpty ? tr('Campo sin indicar') : lugar,
          accion: l.campoMapsUrl == null ? null : Icons.directions_outlined,
          onTap: l.campoMapsUrl == null ? null : () => abrirUrl(context, l.campoMapsUrl),
        ),
        if (precio.isNotEmpty) fila(Icons.euro, precio),
        const SizedBox(height: 4),
      ]),
    );
  }
}

/// Admin: crear jugadores que aún no tienen la app y enviarles su enlace personal.
Future<void> precrearJugadores(BuildContext context, WidgetRef ref, MiLiga mi) async {
    final ctrl = TextEditingController();
    final nombres = await showDialog<List<String>>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Tx('Pre-crear jugadores'),
        content: TextField(
          controller: ctrl,
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(hintText: 'Un nombre por línea\nPepe\nLuis\nCarlos'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(
              c,
              ctrl.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().toList(),
            ),
            child: const Tx('Crear'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (nombres == null || nombres.isEmpty || !context.mounted) return;

    try {
      final filas = await LigasRepo.precrearJugadores(mi.liga.id, nombres);
      ref.invalidate(miembrosProvider(mi.liga.id));
      if (!context.mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            const ListTile(
              title: Tx('Envía a cada uno su enlace'),
              subtitle: Tx('Al registrarse con él heredará su ficha y su historial.'),
            ),
            for (final f in filas)
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(f['nombre'] as String),
                trailing: IconButton(tooltip: tr('Compartir'), 
                  icon: const Icon(Icons.share),
                  onPressed: () => Share.share(
                    _textoInvitacion(mi.liga.nombre, f['nombre'] as String, f['token'] as String),
                  ),
                ),
              ),
          ]),
        ),
      );
    } catch (e) {
      if (context.mounted) mostrarError(context, e);
    }
  }


/// 0069: invitar eligiendo personas de la agenda del móvil (Android). El admin crea su ficha y les manda su enlace
/// personal por WhatsApp; un jugador les manda el enlace de la liga.
Future<void> invitarDesdeAgenda(BuildContext context, WidgetRef ref, MiLiga mi) async {
  final elegidos = <({String nombre, String telefono})>[];
  Future<void> anadir(void Function(void Function()) setS) async {
    try {
      final c = await Contactos.elegir();
      if (c != null && !elegidos.any((e) => Contactos.internacional(e.telefono) == Contactos.internacional(c.telefono))) {
        setS(() => elegidos.add(c));
      }
    } catch (e) {
      if (context.mounted) mostrarError(context, e);
    }
  }

  // Primera persona directamente; luego se pueden añadir más
  ({String nombre, String telefono})? primero;
  try {
    primero = await Contactos.elegir();
  } catch (e) {
    if (context.mounted) mostrarError(context, e);
    return;
  }
  if (primero == null || !context.mounted) return;
  elegidos.add(primero);
  final seguir = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Tx('Invitar a la liga', style: Theme.of(c).textTheme.titleLarge),
              subtitle: Tx(mi.soyAdmin
                  ? 'Se crea su ficha y le llega su enlace personal por WhatsApp.'
                  : 'Le llegará el enlace de la liga por WhatsApp.'),
            ),
            for (final e in elegidos)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(e.nombre),
                subtitle: Text(e.telefono),
                trailing: IconButton(
                  tooltip: tr('Quitar'),
                  icon: const Icon(Icons.close),
                  onPressed: () => setS(() => elegidos.remove(e)),
                ),
              ),
            BotonSecundario(icono: Icons.contacts_outlined, texto: 'Añadir otro contacto', onPressed: () => anadir(setS)),
            const SizedBox(height: 8),
            BotonPrincipal(
              texto: mi.soyAdmin ? 'Crear e invitar' : 'Invitar',
              icono: Icons.send,
              onPressed: elegidos.isEmpty ? null : () => Navigator.pop(c, true),
            ),
          ]),
        ),
      ),
    ),
  );
  if (seguir != true || elegidos.isEmpty || !context.mounted) return;

  // Enlaces: personales (admin, con ficha creada) o el de la liga (jugador)
  final envios = <({String nombre, String telefono, String texto})>[];
  if (mi.soyAdmin) {
    try {
      final filas = await LigasRepo.precrearJugadores(mi.liga.id, [for (final e in elegidos) e.nombre]);
      ref.invalidate(miembrosProvider(mi.liga.id));
      for (final e in elegidos) {
        final f = filas.where((f) => f['nombre'] == e.nombre).firstOrNull;
        envios.add((nombre: e.nombre, telefono: e.telefono,
            texto: _textoInvitacion(mi.liga.nombre, e.nombre.split(' ').first, (f?['token'] as String?) ?? mi.liga.codigoInvitacion)));
      }
    } catch (e) {
      if (context.mounted) mostrarError(context, e);
      return;
    }
  } else {
    for (final e in elegidos) {
      envios.add((nombre: e.nombre, telefono: e.telefono,
          texto: _textoInvitacion(mi.liga.nombre, e.nombre.split(' ').first, mi.liga.codigoInvitacion)));
    }
  }
  if (!context.mounted) return;
  if (envios.length == 1) {
    await Contactos.whatsapp(envios.first.telefono, envios.first.texto);
    return;
  }
  // Varios: un botón de WhatsApp por persona (WhatsApp solo abre un chat cada vez)
  final enviados = <String>{};
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Tx('Envía a cada uno su invitación'), subtitle: Tx('Toca cada nombre para abrir su chat de WhatsApp.')),
          for (final e in envios)
            ListTile(
              leading: Icon(enviados.contains(e.telefono) ? Icons.check_circle : Icons.chat_outlined,
                  color: enviados.contains(e.telefono) ? AppColores.of(c).exito : null),
              title: Text(e.nombre),
              subtitle: Text(e.telefono),
              trailing: const Icon(Icons.send),
              onTap: () async {
                await Contactos.whatsapp(e.telefono, e.texto);
                setS(() => enviados.add(e.telefono));
              },
            ),
        ]),
      ),
    ),
  );
}

/// Admin: el código actual deja de funcionar y se crea otro.
Future<void> regenerarCodigoLiga(BuildContext context, WidgetRef ref, MiLiga mi) async {
  if (!await confirmar(context, 'Regenerar código', 'El código actual dejará de funcionar.',
      accion: 'Regenerar', tipo: TipoConfirmacion.peligro)) {
    return;
  }
  if (!context.mounted) return;
  await ejecutar(context, () => LigasRepo.regenerarCodigo(mi.liga.id), ok: 'Código regenerado');
  refrescarLigas(ref);
}

class _Invitar extends ConsumerWidget {
  const _Invitar({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final codigo = mi.liga.codigoInvitacion;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(children: [
        ListTile(
          leading: const Icon(Icons.vpn_key_outlined),
          title: const Tx('Código de la liga'),
          subtitle: SelectableText(codigo, style: Theme.of(context).textTheme.titleLarge?.copyWith(letterSpacing: 4)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              tooltip: tr('Copiar'),
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: codigo));
                if (context.mounted) mostrarOk(context, 'Código copiado');
              },
            ),
            IconButton(
              tooltip: tr('Compartir'),
              icon: const Icon(Icons.share),
              onPressed: () => Share.share(_textoInvitacion(mi.liga.nombre, null, codigo)),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Tx('Pásalo por WhatsApp: con el enlace se instala la app y entran directos a la liga.',
              style: Theme.of(context).textTheme.bodySmall),
        ),
        if (Contactos.disponible)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: BotonSecundario(
              icono: Icons.contacts_outlined,
              texto: 'Elegir de mis contactos',
              onPressed: () => invitarDesdeAgenda(context, ref, mi),
            ),
          ),
      ]),
    );
  }
}

class _Miembros extends ConsumerWidget {
  const _Miembros({required this.mi, required this.miembros});
  final MiLiga mi;
  final List<Miembro> miembros;

  Future<void> _accion(BuildContext context, WidgetRef ref, Miembro m, String accion) async {
    Future<void> Function()? op;
    String? ok;
    switch (accion) {
      case 'admin':
        op = () => LigasRepo.cambiarRol(m.id, RolLiga.admin);
        ok = '${m.nombre} ahora es administrador';
      case 'quitar_admin':
        op = () => LigasRepo.cambiarRol(m.id, RolLiga.jugador);
        ok = '${m.nombre} ya no es administrador';
      case 'expulsar':
        if (!await confirmar(
          context,
          'Expulsar a ${m.nombre}',
          'Perderá el acceso a la liga y no podrá volver con el código. '
              'Sus inscripciones a próximos partidos se cancelarán. Su historial y sus deudas se conservan, '
              'y puedes readmitirlo cuando quieras desde Ajustes › Jugadores expulsados.',
          accion: 'Expulsar',
          tipo: TipoConfirmacion.peligro,
        )) {
          return;
        }
        op = () => LigasRepo.expulsar(m.id);
        ok = '${m.nombre} expulsado';
      case 'rango_fijo' || 'rango_reserva' || 'rango_invitado':
        final rango = RangoMiembro.values.firstWhere((r) => 'rango_${r.name}' == accion);
        if (rango == m.rango) return;
        op = () => LigasRepo.cambiarRango(m.id, rango);
        ok = '${m.nombre} ahora es ${rango.etiqueta.toLowerCase()}';
      case 'baja':
        // Lesión o ausencia larga: no se le apunta solo hasta que vuelva
        await registrarBaja(context, ref, mi, miembroId: m.id);
        return;
      case 'invitar':
        // El token no es legible por columna: solo los admins lo obtienen con enlaces_invitacion().
        try {
          final enlaces = await LigasRepo.enlacesInvitacion(mi.liga.id);
          final fila = enlaces.where((e) => e['miembro_id'] == m.id).firstOrNull;
          if (fila == null || fila['token'] == null) {
            if (context.mounted) mostrarError(context, tr('Ya tiene cuenta propia: entra con su correo o con Google'));
            return;
          }
          await Share.share(_textoInvitacion(mi.liga.nombre, m.nombre, fila['token'] as String));
        } catch (e) {
          if (context.mounted) mostrarError(context, e);
        }
        return;
    }
    if (op == null || !context.mounted) return;
    await ejecutar(context, op, ok: ok);
    ref.invalidate(miembrosProvider(mi.liga.id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final solicitudes = miembros.where((m) => m.estado == EstadoMiembro.solicitud).toList();
    final activos = miembros
        .where((m) => m.estado == EstadoMiembro.activo || m.estado == EstadoMiembro.pendiente_registro)
        .toList()
      ..sort((a, b) {
        if (a.esAdmin != b.esAdmin) return a.esAdmin ? -1 : 1;
        return a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
      });
    final deBaja = {
      for (final a in ref.watch(bajasLigaProvider(mi.liga.id)).valueOrNull ?? const <Ausencia>[])
        if (a.actual) a.miembroId
    };
    final t = Theme.of(context).textTheme;
    final numFijos = activos.where((m) => m.rango == RangoMiembro.fijo).length;
    final plazasFijas = mi.liga.plazasFijas ?? mi.liga.plazas;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (mi.soyAdmin && solicitudes.isNotEmpty) ...[
        Padding(padding: const EdgeInsets.fromLTRB(16, 24, 16, 4), child: Text('Solicitudes (${solicitudes.length})', style: t.titleSmall)),
        for (final m in solicitudes)
          ListTile(
            leading: AvatarMiembro(m),
            title: Text(m.nombre),
            subtitle: Text([etiquetaPosicion(m.posicion), if (textoEdad(m) != null) textoEdad(m)!].join(' · ')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: tr('Rechazar'),
                icon: const Icon(Icons.close),
                onPressed: () async {
                  await ejecutar(context, () => LigasRepo.aprobarSolicitud(m.id, false));
                  ref.invalidate(miembrosProvider(mi.liga.id));
                },
              ),
              IconButton(
                tooltip: tr('Aceptar'),
                icon: const Icon(Icons.check),
                onPressed: () async {
                  await ejecutar(context, () => LigasRepo.aprobarSolicitud(m.id, true), ok: '${m.nombre} aceptado');
                  ref.invalidate(miembrosProvider(mi.liga.id));
                },
              ),
            ]),
          ),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 4, 4),
        child: Row(children: [
          Expanded(
            child: Text(
              'Jugadores (${activos.length}) · $numFijos fijos · '
              '${activos.where((m) => m.rango == RangoMiembro.reserva).length} reservas · '
              '${activos.where((m) => m.rango == RangoMiembro.invitado).length} invitados',
              style: t.titleSmall,
            ),
          ),
          const InfoBoton(Ayuda.rangos),
        ]),
      ),
      if (numFijos > plazasFijas)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.warning_amber),
              title: Text('Hay $numFijos fijos y $plazasFijas plazas'),
              subtitle: const Tx('Los que no quepan quedarán en la lista de espera de cada partido.'),
            ),
          ),
        ),
      for (final m in activos)
        ListTile(
          leading: AvatarMiembro(m),
          onTap: () => context.push('/ficha/${m.id}'),
          title: Row(children: [
            Flexible(child: Text(m.nombre + (m.id == mi.yo.id ? ' (tú)' : ''), overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 8),
            ChipRango(m.rango),
            if (deBaja.contains(m.id)) ...[
              const SizedBox(width: 6),
              Tooltip(message: 'De baja', child: Icon(Icons.healing, size: 18, color: Colors.amber.shade700)),
            ],
          ]),
          subtitle: Text([
            if (m.esAdmin) 'Administrador',
            if (!m.registrado) 'Pendiente de registro' else etiquetaPosicion(m.posicion),
            if (textoEdad(m) != null) textoEdad(m)!,
          ].join(' · ')),
          trailing: mi.soyAdmin
              ? PopupMenuButton<String>(
                  onSelected: (a) => _accion(context, ref, m, a),
                  itemBuilder: (_) => [
                    for (final r in RangoMiembro.values)
                      CheckedPopupMenuItem(value: 'rango_${r.name}', checked: m.rango == r, child: Text(r.etiqueta)),
                    if (m.id != mi.yo.id) ...[
                      const PopupMenuDivider(),
                      const PopupMenuItem(value: 'baja', child: Tx('Baja larga (lesión…)')),
                      const PopupMenuItem(value: 'invitar', child: Tx('Enviar su enlace')),
                      if (m.registrado && !m.esAdmin) const PopupMenuItem(value: 'admin', child: Tx('Nombrar administrador')),
                      if (m.esAdmin) const PopupMenuItem(value: 'quitar_admin', child: Tx('Quitar administrador')),
                      const PopupMenuItem(value: 'expulsar', child: Tx('Expulsar')),
                    ],
                  ],
                )
              : null,
        ),
    ]);
  }
}



/// Clasificación y Caja (antes pestañas propias): dos accesos grandes arriba de Liga.
/// Caja solo aparece si la liga mueve dinero (precio, saldo o admin).
class _Accesos extends ConsumerWidget {
  const _Accesos({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saldos = ref.watch(saldosProvider(mi.liga.id)).valueOrNull ?? const [];
    final miSaldo = saldos.where((s) => s.miembroId == mi.yo.id).firstOrNull?.saldo ?? 0;
    final usaCaja = mi.soyAdmin || mi.liga.precioEstimado != null || miSaldo.abs() > 0.005;
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    Widget acceso(IconData icono, String titulo, String sub, String ruta, {Color? color, String? guia}) => Expanded(
          child: GuiaObjetivo(id: guia, child: Card(
            margin: const EdgeInsets.all(4),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => context.go(ruta),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(icono, color: color ?? cs.primary),
                  const SizedBox(height: 8),
                  Text(tr(titulo), style: t.titleMedium),
                  Text(sub, style: t.bodySmall?.copyWith(color: color ?? cs.onSurfaceVariant)),
                ]),
              ),
            ),
          )),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(children: [
        acceso(Icons.insights_outlined, 'Estadísticas', tr('Goles, asistencias y gráficas'), '/clasificacion', guia: 'liga.clasificacion'),
        if (usaCaja)
          acceso(
            Icons.account_balance_wallet_outlined,
            'Caja',
            miSaldo < -0.005 ? trf('Debes {x}', {'x': euros(-miSaldo)}) : tr('Al día'),
            '/caja',
            guia: 'liga.caja',
            color: miSaldo < -0.005 ? AppColores.of(context).aviso : null,
          ),
      ]),
    );
  }
}
