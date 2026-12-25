import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';

/// 0103: mis torneos (los que organizo y en los que juega mi equipo), crear uno o entrar con un código.
class TorneosScreen extends ConsumerWidget {
  const TorneosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(misTorneosProvider);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Tx('Torneos')),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(misTorneosProvider),
        child: ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 48), children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Tx('Crear torneo'),
                  onPressed: () async {
                    final id = await context.push<String>('/torneos/nuevo');
                    ref.invalidate(misTorneosProvider);
                    if (id != null && context.mounted) context.push('/torneos/$id');
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.vpn_key_outlined),
                  label: const Tx('Tengo un código'),
                  onPressed: () => entrarConCodigo(context, ref),
                ),
              ),
            ]),
          ),
          lista.when(
            loading: () => const Padding(padding: EdgeInsets.all(32), child: Cargando()),
            error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(misTorneosProvider)),
            data: (ts) => ts.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
                    child: Column(children: [
                      Icon(Icons.emoji_events_outlined, size: 56, color: cs.primary),
                      const SizedBox(height: 12),
                      Text(tr('Aún no estás en ningún torneo'), style: t.titleMedium, textAlign: TextAlign.center),
                      const SizedBox(height: 6),
                      Text(
                          tr('Crea uno e invita a los equipos, o entra con el código que te pase el organizador. Tu liga puede inscribirse como equipo.'),
                          textAlign: TextAlign.center,
                          style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                    ]),
                  )
                : Column(children: [
                    const Seccion('Mis torneos'),
                    for (final x in ts)
                      Card(
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: ListTile(
                          contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                          leading: CircleAvatar(
                            backgroundColor: cs.primaryContainer,
                            child: Icon(iconoDeporte(x['deporte'] as String? ?? 'futbol'), color: cs.onPrimaryContainer),
                          ),
                          title: Text(x['nombre'] as String, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                          subtitle: Text([
                            plural(x['equipos'] as num? ?? 0, '{n} equipo', '{n} equipos'),
                            if (x['rol'] == 'organizador') tr('Organizas tú')
                            else if (x['rol'] != null && x['rol'] != 'delegado' && x['rol'] != 'jugador')
                              tr(nombreRolTorneo(x['rol'] as String?)),
                            if (x['mi_equipo'] != null) x['mi_equipo'] as String,
                            tr(estadoTorneo(x['estado'] as String?)),
                          ].join(' · ')),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/torneos/${x['id']}'),
                        ),
                      ),
                  ]),
          ),
        ]),
      ),
    );
  }
}

String estadoTorneo(String? e) => switch (e) {
      'en_curso' => 'En juego',
      'terminado' => 'Terminado',
      _ => 'Inscripción abierta',
    };

/// Pide el código, enseña el torneo y deja inscribir una liga mía (0115: solo entran ligas de la app).
Future<void> entrarConCodigo(BuildContext context, WidgetRef ref) async {
  final ctrl = TextEditingController();
  final codigo = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Tx('Código del torneo'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(hintText: tr('Ej.: 7F3A2C')),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Tx('Seguir')),
      ],
    ),
  );
  if (codigo == null || codigo.trim().isEmpty || !context.mounted) return;
  Map<String, dynamic>? info;
  if (!await ejecutar(context, () async => info = await TorneosRepo.info(codigo.trim()))) return;
  if (!context.mounted || info == null) return;
  final i = info!;
  if (i['ya_dentro'] == true) {
    context.push('/torneos/${i['id']}');
    return;
  }
  // 0108: el código de árbitros y jueces
  if (i['tipo'] == 'staff') {
    if (!await confirmar(context, i['nombre'] as String,
        'Entras como árbitro: podrás apuntar resultados y actas de los partidos. La organización puede hacerte juez o co-organizador.',
        accion: 'Entrar como árbitro')) {
      return;
    }
    if (!context.mounted) return;
    String? id;
    if (await ejecutar(context, () async => id = await TorneosRepo.unirse(codigo.trim())) && context.mounted && id != null) {
      ref.invalidate(misTorneosProvider);
      context.push('/torneos/$id');
    }
    return;
  }
  final elegido = await showModalBottomSheet<({String? liga, bool seguir, bool crear})>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => _Inscribirse(info: i),
  );
  if (elegido == null || !context.mounted) return;
  if (elegido.seguir) {
    String? id;
    if (await ejecutar(context, () async => id = await TorneosRepo.unirse(codigo.trim())) && context.mounted && id != null) {
      ref.invalidate(misTorneosProvider);
      context.push('/torneos/$id');
    }
    return;
  }
  if (elegido.crear) {
    context.push('/crear-liga');
    return;
  }
  final ok = await ejecutar(context, () => TorneosRepo.inscribir(codigo.trim(), ligaId: elegido.liga!),
      ok: tr('Inscripción enviada: el organizador tiene que aceptarla'));
  if (ok) ref.invalidate(misTorneosProvider);
}

class _Inscribirse extends ConsumerWidget {
  const _Inscribirse({required this.info});
  final Map<String, dynamic> info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = info;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final ligas = [for (final l in (i['mis_ligas'] as List? ?? const [])) Map<String, dynamic>.from(l as Map)];
    final abierta = i['abierta'] == true;
    final deporte = tr(nombreDeporte(ref, i['deporte'] as String? ?? 'futbol')).toLowerCase();
    final cuota = (i['cuota_equipo'] as num?) ?? 0;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(iconoDeporte(i['deporte'] as String? ?? 'futbol'), color: cs.primary, size: 32),
          const SizedBox(width: 12),
          Expanded(child: Text(i['nombre'] as String, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 6),
        Text(
          [
            plural(i['equipos'] as num? ?? 0, '{n} equipo inscrito', '{n} equipos inscritos'),
            if (cuota > 0) trf('{e} por equipo', {'e': euros(cuota)}),
            trf('de {a} a {b} jugadores', {'a': i['jugadores_min'], 'b': i['jugadores_max']}),
            if (i['inscripcion_hasta'] != null)
              trf('inscripción hasta el {f}', {'f': fechaCorta(DateTime.parse(i['inscripcion_hasta'] as String))}),
          ].join(' · '),
          style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        if (!abierta)
          Card(child: ListTile(leading: const Icon(Icons.lock_outline), title: const Tx('La inscripción está cerrada')))
        else ...[
          if (ligas.isNotEmpty) ...[
            Text(tr('Inscribe tu liga: se trae su plantilla'), style: t.titleSmall),
            const SizedBox(height: 6),
            for (final l in ligas)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: Text(l['nombre'] as String),
                  trailing: FilledButton(
                    onPressed: () => Navigator.pop(context, (liga: l['id'] as String, seguir: false, crear: false)),
                    child: const Tx('Inscribir'),
                  ),
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (ligas.isEmpty) ...[
            Text(
                [
                  tr('En los torneos juegan ligas de la app. Para inscribir la tuya tienes que ser su administrador.'),
                  if (deporte.isNotEmpty) trf('Deporte del torneo: {d}.', {'d': deporte}),
                ].join(' '),
                style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () => Navigator.pop(context, (liga: null, seguir: false, crear: true)),
              child: const Tx('Crear mi liga'),
            ),
          ],
        ],
        if (i['puedo_seguir'] == true) ...[
          const Divider(height: 32),
          Text(tr('Seguirlo como espectador'), style: t.titleSmall),
          const SizedBox(height: 4),
          Text(tr('Ves resultados y clasificación, te llegan los avisos y juegas al Fantasy del torneo.'),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.visibility_outlined),
            label: const Tx('Seguir como espectador'),
            onPressed: () => Navigator.pop(context, (liga: null, seguir: true, crear: false)),
          ),
        ],
      ]),
    );
  }
}
