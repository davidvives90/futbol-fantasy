import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/bloqueos.dart';
import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/reportes_repo.dart';

// 0124: reportar y bloquear. Todo en hojas desde abajo, como en la maqueta aprobada.

Future<T?> _hoja<T>(BuildContext context, Widget hijo) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => hijo,
    );

/// Reportar a un jugador. [soloEquipo]: el reportado es administrador, así que no lo verá la liga.
Future<void> reportarJugador(BuildContext context,
        {required String perfilId, required String nombre, required String ligaId, bool soloEquipo = false}) =>
    _reportar(context, _Reportar(ligaId: ligaId, perfilId: perfilId, nombre: nombre), soloEquipo: soloEquipo);

/// Reportar una liga (nombre, escudo o normas): solo lo ve el equipo de la app.
Future<void> reportarLiga(BuildContext context, {required String ligaId, required String nombre}) =>
    _reportar(context, _Reportar(ligaId: ligaId, nombre: nombre), soloEquipo: true);

Future<void> _reportar(BuildContext context, _Reportar r, {required bool soloEquipo}) async {
  if (await _hoja<bool>(context, r) != true || !context.mounted) return;
  final perfilId = r.perfilId;
  final ofrecer = perfilId != null && !Bloqueos.ids.value.contains(perfilId);
  final bloquear = await _hoja<bool>(context, _Enviado(nombre: ofrecer ? r.nombre : null, soloEquipo: soloEquipo));
  if (bloquear == true && perfilId != null && context.mounted) {
    await bloquearPersona(context, perfilId: perfilId, nombre: r.nombre, ligaId: r.ligaId);
  }
}

Future<bool> bloquearPersona(BuildContext context,
    {required String perfilId, required String nombre, required String ligaId}) async {
  if (await _hoja<bool>(context, _Bloquear(nombre: nombre)) != true || !context.mounted) return false;
  return ejecutar(context, () => Bloqueos.bloquear(perfilId, ligaId), ok: trf('Has bloqueado a {n}', {'n': nombre}));
}

Future<bool> desbloquearPersona(BuildContext context, {required String perfilId, required String nombre}) =>
    ejecutar(context, () => Bloqueos.desbloquear(perfilId), ok: trf('Has desbloqueado a {n}', {'n': nombre}));

/// ⋮ de la ficha de un jugador.
class MenuPersona extends StatelessWidget {
  const MenuPersona({super.key, required this.perfilId, required this.nombre, required this.ligaId, this.esAdmin = false});
  final String perfilId, nombre, ligaId;
  final bool esAdmin;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
        valueListenable: Bloqueos.ids,
        builder: (context, ids, _) {
          final bloqueado = ids.contains(perfilId);
          PopupMenuItem<String> op(String v, IconData i, String t) => PopupMenuItem(
              value: v, child: Row(children: [Icon(i, size: 22), const SizedBox(width: 14), Flexible(child: Tx(t))]));
          return PopupMenuButton<String>(
            tooltip: tr('Más opciones'),
            onSelected: (v) => switch (v) {
              'reportar' =>
                reportarJugador(context, perfilId: perfilId, nombre: nombre, ligaId: ligaId, soloEquipo: esAdmin),
              'bloquear' => bloquearPersona(context, perfilId: perfilId, nombre: nombre, ligaId: ligaId),
              _ => desbloquearPersona(context, perfilId: perfilId, nombre: nombre),
            },
            itemBuilder: (_) => [
              op('reportar', Icons.flag_outlined, 'Reportar'),
              bloqueado ? op('desbloquear', Icons.lock_open_outlined, 'Desbloquear') : op('bloquear', Icons.block, 'Bloquear'),
            ],
          );
        },
      );
}

class _Cuerpo extends StatelessWidget {
  const _Cuerpo({required this.titulo, required this.hijos});
  final String titulo;
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            header: true,
            child: Text(titulo, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 6),
          ...hijos,
        ]),
      );
}

class _Reportar extends StatefulWidget {
  const _Reportar({required this.ligaId, this.perfilId, required this.nombre});
  final String ligaId, nombre;
  final String? perfilId;

  @override
  State<_Reportar> createState() => _ReportarState();
}

class _ReportarState extends State<_Reportar> {
  final _texto = TextEditingController();
  String? _motivo;
  bool _enviando = false;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    setState(() => _enviando = true);
    try {
      await ReportesRepo.enviar(ligaId: widget.ligaId, perfilId: widget.perfilId, motivo: _motivo!, texto: _texto.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      // La hoja tapa los avisos de abajo: se cierra para que el error se lea
      final fuera = Navigator.of(context).context;
      Navigator.pop(context);
      mostrarError(fuera, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final liga = widget.perfilId == null;
    final motivos = liga ? const ['foto', 'texto', 'engano', 'otra'] : const ['foto', 'texto', 'acoso', 'suplantacion', 'otra'];
    return _Cuerpo(titulo: trf('¿Qué pasa con {n}?', {'n': widget.nombre}), hijos: [
      Tx(liga ? 'La liga no sabrá que has sido tú.' : 'No sabrá que has sido tú.',
          style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 8),
      for (final m in motivos)
        RadioListTile<String>(
          contentPadding: EdgeInsets.zero,
          value: m,
          groupValue: _motivo,
          title: Tx(liga && m == 'foto' ? 'Escudo ofensivo' : motivosReporte[m]!),
          onChanged: _enviando ? null : (v) => setState(() => _motivo = v),
        ),
      const SizedBox(height: 8),
      TextField(
        controller: _texto,
        enabled: !_enviando,
        minLines: 2,
        maxLines: 4,
        maxLength: 500,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: tr('Cuéntanos más (opcional)'), alignLabelWithHint: true),
      ),
      const SizedBox(height: 8),
      BotonPrincipal(texto: 'Enviar', cargando: _enviando, onPressed: _motivo == null ? null : _enviar),
    ]);
  }
}

class _Enviado extends StatelessWidget {
  const _Enviado({required this.nombre, required this.soloEquipo});

  /// null: no se ofrece bloquear (es una liga o ya está bloqueado).
  final String? nombre;
  final bool soloEquipo;

  @override
  Widget build(BuildContext context) => _Cuerpo(titulo: tr('Gracias, lo hemos recibido'), hijos: [
        Tx(
            soloEquipo
                ? 'Lo revisará el equipo de Pachanga Fantasy. Te avisaremos cuando lo resuelva.'
                : 'Lo revisarán el administrador de la liga y el equipo de Pachanga Fantasy. Te avisaremos cuando lo resuelvan.',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 20),
        BotonPrincipal(texto: 'Hecho', onPressed: () => Navigator.pop(context)),
        if (nombre != null) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(trf('Bloquear también a {n}', {'n': nombre!}), textAlign: TextAlign.center),
          ),
        ],
      ]);
}

class _Bloquear extends StatelessWidget {
  const _Bloquear({required this.nombre});
  final String nombre;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Widget punto(IconData i, String texto) => Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 22, color: cs.primary),
            const SizedBox(width: 14),
            Expanded(child: Tx(texto, style: t.bodyLarge)),
          ]),
        );
    return _Cuerpo(titulo: trf('¿Bloquear a {n}?', {'n': nombre}), hijos: [
      punto(Icons.visibility_off_outlined, 'No verás su foto: solo su nombre, para saber quién juega.'),
      punto(Icons.notifications_off_outlined, 'No te llegarán avisos ni ofertas del Fantasy suyos.'),
      punto(Icons.do_not_disturb_on_outlined, 'No lo sabrá. Puedes desbloquearlo cuando quieras.'),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColores.of(context).avisoClaro, borderRadius: BorderRadius.circular(14)),
        child: Tx('Seguiréis en la misma liga. Si no quieres que esté, habla con el administrador.', style: t.bodyMedium),
      ),
      const SizedBox(height: 20),
      FilledButton(
        style: AppButtons.peligroRelleno(context).copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48))),
        onPressed: () => Navigator.pop(context, true),
        child: const Tx('Bloquear'),
      ),
      const SizedBox(height: 8),
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Tx('Cancelar')),
    ]);
  }
}

/// Mi perfil › Personas bloqueadas.
class BloqueadosScreen extends StatefulWidget {
  const BloqueadosScreen({super.key});

  @override
  State<BloqueadosScreen> createState() => _BloqueadosScreenState();
}

class _BloqueadosScreenState extends State<BloqueadosScreen> {
  late Future<List<Map<String, dynamic>>> _lista = Bloqueos.lista();

  void _recargar() => setState(() => _lista = Bloqueos.lista());

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Tx('Personas bloqueadas')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _lista,
        builder: (context, s) {
          if (s.hasError) return ErrorVista(s.error!, onRetry: _recargar);
          if (!s.hasData) return const Cargando();
          if (s.data!.isEmpty) {
            return const Vacio('No has bloqueado a nadie. Se hace desde la ficha de un jugador, en el menú de arriba.',
                icono: Icons.block);
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              margin: EdgeInsets.zero,
              child: Column(children: [
                for (final p in s.data!)
                  ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    leading: CircleAvatar(
                        radius: 24,
                        backgroundColor: cs.surfaceContainerHighest,
                        child: Icon(Icons.person, color: cs.onSurfaceVariant)),
                    title: Text(p['nombre'] as String? ?? ''),
                    subtitle: p['liga'] == null ? null : Text(p['liga'] as String),
                    trailing: TextButton(
                      onPressed: () async {
                        if (await desbloquearPersona(context, perfilId: p['id'] as String, nombre: p['nombre'] as String? ?? '')) {
                          _recargar();
                        }
                      },
                      child: const Tx('Desbloquear'),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
              child: Tx('No ves su foto ni te llegan avisos ni ofertas suyos. No saben que los has bloqueado.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ),
          ]);
        },
      ),
    );
  }
}

/// Administrador: reportes de su liga, uno por persona.
class ReportesLigaScreen extends ConsumerWidget {
  const ReportesLigaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final t = Theme.of(context).textTheme;
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    final ligaId = mi.liga.id;

    Future<void> resolver(Map<String, dynamic> r, String accion, String titulo, String texto, String boton) async {
      if (accion != 'nada' && !await confirmar(context, titulo, texto, accion: boton, tipo: TipoConfirmacion.peligro)) return;
      if (!context.mounted) return;
      if (await ejecutar(context, () => ReportesRepo.resolver(ligaId, r['perfil'] as String, accion), ok: 'Hecho')) {
        ref.invalidate(reportesLigaProvider(ligaId));
        ref.invalidate(miembrosProvider(ligaId));
      }
    }

    Widget tarjeta(Map<String, dynamic> r) {
      final nombre = r['nombre'] as String? ?? '';
      final foto = r['foto'] as String?;
      final conFoto = foto != null && foto.isNotEmpty;
      final n = (r['n'] as num).toInt();
      final textos = [for (final x in r['textos'] as List? ?? const []) x as String];
      return Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              CircleAvatar(
                radius: 28,
                foregroundImage: conFoto ? NetworkImage(foto) : null,
                onForegroundImageError: conFoto ? (_, __) {} : null,
                child: Text(nombre.isEmpty ? '?' : nombre.characters.first.toUpperCase()),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(nombre, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  Text('${fechaCorta(DateTime.parse(r['fecha'] as String).toLocal())} · ${plural(n, '{n} reporte', '{n} reportes')}',
                      style: t.bodyMedium?.copyWith(color: gris)),
                ]),
              ),
            ]),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text([for (final m in r['motivos'] as List) tr(motivosReporte[m] ?? 'Otra cosa')].join(' · '),
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                for (final x in textos) Padding(padding: const EdgeInsets.only(top: 4), child: Text('«$x»', style: t.bodyLarge)),
              ]),
            ),
            const SizedBox(height: 16),
            if (conFoto) ...[
              BotonPrincipal(
                texto: 'Quitar la foto',
                onPressed: () => resolver(r, 'foto', trf('¿Quitar la foto de {n}?', {'n': nombre}),
                    'Desaparece de todas sus ligas y le avisamos. Podrá poner otra.', 'Quitar la foto'),
              ),
              const SizedBox(height: 8),
            ],
            if (r['miembro'] != null)
              OutlinedButton(
                onPressed: () => resolver(r, 'expulsado', trf('¿Expulsar a {n}?', {'n': nombre}),
                    'Sale de la liga y de los próximos partidos. Su historial se conserva y puedes readmitirlo.', 'Expulsar'),
                child: const Tx('Expulsar de la liga'),
              ),
            const SizedBox(height: 4),
            TextButton(onPressed: () => resolver(r, 'nada', '', '', ''), child: const Tx('No pasa nada')),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        // Desde un aviso se llega sin pantalla anterior
        leading: context.canPop() ? null : BackButton(onPressed: () => context.go('/liga')),
        title: const Tx('Reportes'),
      ),
      body: !mi.soyAdmin
          ? const Vacio('Solo lo ven los administradores.', icono: Icons.lock_outline)
          : ref.watch(reportesLigaProvider(ligaId)).when(
                loading: () => const Cargando(),
                error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(reportesLigaProvider(ligaId))),
                data: (lista) => RefreshIndicator(
                  onRefresh: () async => ref.invalidate(reportesLigaProvider(ligaId)),
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    if (lista.isEmpty)
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Vacio('No hay reportes por revisar.', icono: Icons.verified_user_outlined)),
                    for (final r in lista) tarjeta(r),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Tx(
                          'No se dice quién lo ha enviado. El equipo de Pachanga Fantasy también lo ve y puede cerrar la cuenta si es grave.',
                          style: t.bodyMedium?.copyWith(color: gris)),
                    ),
                  ]),
                ),
              ),
    );
  }
}
