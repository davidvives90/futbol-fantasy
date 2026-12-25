import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/repos/buscar_repo.dart';
import 'liga_abierta_screen.dart';

/// 0106 (admin): abrir plazas de este partido a gente de fuera de la liga y responder a quien las pide.
/// Solo vale para este partido: el resto de la liga sigue cerrada (salvo que sea una liga abierta).
class PlazasPublicasAdmin extends ConsumerWidget {
  const PlazasPublicasAdmin({super.key, required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!mi.soyAdmin || partido.fechaHora.isBefore(DateTime.now())) return const SizedBox.shrink();
    if (partido.estado != EstadoPartido.abierto && partido.estado != EstadoPartido.completo) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);

    Future<void> publicar() async {
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _Publicar(partido: partido, mi: mi),
      );
    }

    if (partido.plazasPublicas == 0) {
      return Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: ListTile(
          leading: const Icon(Icons.person_search_outlined),
          title: const Tx('¿Faltan jugadores? Búscalos fuera'),
          subtitle: const Tx('Abre plazas de este partido a gente de tu ciudad. Entran como reservas.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: publicar,
        ),
      );
    }

    final solicitudes = ref.watch(solicitudesPlazaProvider(partido.id));
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.public, color: colores.exito),
            const SizedBox(width: 8),
            Expanded(
              child: Text(trf('{n} plazas abiertas a gente de fuera', {'n': partido.plazasPublicas}),
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            ),
            TextButton(onPressed: publicar, child: const Tx('Cambiar')),
          ]),
          solicitudes.when(
            loading: () => const Padding(padding: EdgeInsets.all(12), child: Cargando()),
            error: (e, _) => Text(mensajeError(e)),
            data: (ss) => ss.isEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: 4, right: 8),
                    child: Text(tr('Aún no ha pedido plaza nadie.'), style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  )
                : Column(children: [
                    for (final s in ss) _Solicitud(s: s, partido: partido, mi: mi),
                  ]),
          ),
        ]),
      ),
    );
  }
}

class _Solicitud extends ConsumerWidget {
  const _Solicitud({required this.s, required this.partido, required this.mi});
  final Map<String, dynamic> s;
  final Partido partido;
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final colores = AppColores.of(context);
    final f = s['fiabilidad'] as Map<String, dynamic>?;
    final dijo = (f?['dijo'] as num?)?.toInt() ?? 0;
    final vino = (f?['vino'] as num?)?.toInt() ?? 0;
    final buena = dijo > 0 && vino / dijo >= 0.8;
    final deportes = [for (final d in ((s['disponibilidad'] as Map?)?['deportes'] as List? ?? const [])) d as Map];
    final dep = deportes.where((d) => d['deporte'] == mi.liga.deporte).firstOrNull;
    void refrescar() => ref.invalidate(solicitudesPlazaProvider(partido.id));

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            radius: 18,
            backgroundImage: (s['avatar'] as String?) == null ? null : NetworkImage(s['avatar'] as String),
            child: (s['avatar'] as String?) == null
                ? Text((s['nombre'] as String? ?? '?').characters.first.toUpperCase())
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s['nombre'] as String? ?? '', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              Text(
                  [
                    if (dep?['nivel'] != null) trf('Nivel {n}', {'n': tr(nivelesJuego[dep!['nivel']] ?? '')}),
                    if ((f?['ligas'] as num? ?? 0) > 0) trf('en {n} ligas', {'n': f!['ligas']}),
                  ].join(' · '),
                  style: t.bodySmall),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
                color: buena ? colores.exitoClaro : colores.avisoClaro, borderRadius: BorderRadius.circular(8)),
            child: Text(textoFiabilidad(f),
                style: t.labelSmall?.copyWith(color: buena ? colores.exito : textoNoVoy, fontWeight: FontWeight.w800)),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: FilledButton(
              onPressed: () async {
                if (await ejecutar(context, () => BuscarRepo.responder(s['id'] as String, true), ok: tr('Dentro como reserva'))) refrescar();
              },
              child: const Tx('Aceptar'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (await ejecutar(context, () => BuscarRepo.responder(s['id'] as String, false))) refrescar();
              },
              child: const Tx('Ahora no'),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'bloquear') {
                if (!await confirmar(context, trf('Bloquear a {n}', {'n': s['nombre']}),
                    'No volverá a ver tu liga en «Buscar» ni podrá pedir plaza.',
                    accion: 'Bloquear', tipo: TipoConfirmacion.peligro)) {
                  return;
                }
                if (!context.mounted) return;
                if (await ejecutar(context, () => BuscarRepo.bloquear(mi.liga.id, s['perfil'] as String))) refrescar();
              } else if (v == 'reportar') {
                final motivo = await pedirMotivo(context);
                if (motivo == null || !context.mounted) return;
                await ejecutar(context, () => BuscarRepo.reportar(s['perfil'] as String, mi.liga.id, motivo),
                    ok: tr('Gracias: lo revisaremos'));
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'bloquear', child: Text(tr('Bloquear'))),
              PopupMenuItem(value: 'reportar', child: Text(tr('Reportar'))),
            ],
          ),
        ]),
      ]),
    );
  }
}

/// Pide el motivo de un reporte.
Future<String?> pedirMotivo(BuildContext context) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Tx('Reportar'),
      content: TextField(
        controller: ctrl,
        maxLength: 300,
        maxLines: 3,
        decoration: InputDecoration(hintText: tr('¿Qué ha pasado?')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Tx('Enviar')),
      ],
    ),
  );
}

class _Publicar extends ConsumerStatefulWidget {
  const _Publicar({required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  @override
  ConsumerState<_Publicar> createState() => _PublicarState();
}

class _PublicarState extends ConsumerState<_Publicar> {
  late int _plazas = widget.partido.plazasPublicas > 0 ? widget.partido.plazasPublicas : 2;
  late String _nivel = widget.partido.publicoNivel ?? widget.mi.liga.nivelJuego ?? 'medio';
  late bool _aprobar = widget.partido.publicoAprobar;
  late final _precio = TextEditingController(
      text: (widget.partido.publicoPrecio ?? widget.mi.liga.precioEstimado)?.toStringAsFixed(2).replaceAll('.00', '').replaceAll('.', ',') ?? '');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final sinCiudad = (widget.mi.liga.ciudad ?? '').trim().isEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Buscar jugadores'), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(tr('Solo para este partido. Salen en «Buscar» a la gente de tu ciudad y entran como reservas.'), style: t.bodySmall),
        if (sinCiudad)
          Card(
            margin: const EdgeInsets.only(top: 12),
            color: AppColores.of(context).avisoClaro,
            child: ListTile(
              leading: const Icon(Icons.location_city_outlined),
              title: const Tx('Falta la ciudad de la liga'),
              subtitle: const Tx('Hace falta para que os encuentren. Toca para ponerla.'),
              trailing: const Icon(Icons.chevron_right),
              // Al guardarla, esta hoja se cierra: al volver a abrirla ya tiene la ciudad
              onTap: () async {
                if (await pedirCiudadLiga(context, ref, widget.mi.liga) && context.mounted) Navigator.pop(context, false);
              },
            ),
          ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text(tr('Plazas que publico'))),
          IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: _plazas > 1 ? () => setState(() => _plazas--) : null),
          Text('$_plazas', style: t.titleMedium),
          IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: _plazas < 20 ? () => setState(() => _plazas++) : null),
        ]),
        Text(tr('Nivel que pedimos'), style: t.labelMedium),
        const SizedBox(height: 4),
        Wrap(spacing: 6, children: [
          for (final n in nivelesJuego.entries)
            ChoiceChip(label: Text(tr(n.value)), selected: _nivel == n.key, onSelected: (_) => setState(() => _nivel = n.key)),
        ]),
        const SizedBox(height: 8),
        TextField(
          controller: _precio,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Precio para ellos'), suffixText: '€'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Tx('Acepto yo a cada uno'),
          subtitle: const Tx('Verás cuántas veces vino cada uno cuando dijo que iba'),
          value: _aprobar,
          onChanged: (v) => setState(() => _aprobar = v),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(14)),
          child: Text(tr('Solo se publica la ciudad, el campo, el día y la hora. La lista de tu liga y los teléfonos no salen nunca.'),
              style: t.bodySmall),
        ),
        const SizedBox(height: 16),
        BotonPrincipal(
          texto: trf('Publicar {n} plazas', {'n': _plazas}),
          onPressed: sinCiudad
              ? null
              : () async {
                  final ok = await ejecutar(
                      context,
                      () => BuscarRepo.publicarPlazas(widget.partido.id,
                          plazas: _plazas,
                          hasta: widget.partido.fechaHora.subtract(const Duration(hours: 2)),
                          nivel: _nivel,
                          precio: double.tryParse(_precio.text.replaceAll(',', '.')),
                          aprobar: _aprobar),
                      ok: tr('Publicado'));
                  if (ok && context.mounted) Navigator.pop(context, true);
                },
        ),
        if (widget.partido.plazasPublicas > 0)
          TextButton(
            onPressed: () async {
              if (await ejecutar(context, () => BuscarRepo.publicarPlazas(widget.partido.id, plazas: 0), ok: tr('Ya no se busca gente')) &&
                  context.mounted) {
                Navigator.pop(context, true);
              }
            },
            child: const Tx('Dejar de buscar'),
          ),
      ]),
    );
  }
}
