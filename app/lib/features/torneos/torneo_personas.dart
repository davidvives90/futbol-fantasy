import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/idioma.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';
import 'palabras_torneo.dart';

Map<String, dynamic> _m(Object? x) => Map<String, dynamic>.from(x as Map);
List<Map<String, dynamic>> _l(Object? x) => [for (final e in (x as List? ?? const [])) _m(e)];

/// 0108: quién organiza, arbitra y sigue el torneo. Solo para la organización.
class TorneoPersonasScreen extends ConsumerWidget {
  const TorneoPersonasScreen({super.key, required this.torneoId});
  final String torneoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(torneoProvider(torneoId));
    return Scaffold(
      appBar: AppBar(title: const Tx('Personas del torneo')),
      body: datos.when(
        loading: () => const Cargando(),
        error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(torneoProvider(torneoId))),
        data: (d) {
          final t = _m(d['torneo']);
          final personas = _l(d['personas']);
          final principal = t['principal'] == true;
          final organizan = [for (final p in personas) if (p['rol'] == 'coorganizador') p];
          final arbitros = [for (final p in personas) if (p['rol'] == 'arbitro' || p['rol'] == 'juez') p];
          final espectadores = [for (final p in personas) if (p['rol'] == 'espectador') p];
          final codigo = t['codigo_staff'] as String? ?? '';
          final tt = Theme.of(context).textTheme;
          final cs = Theme.of(context).colorScheme;

          Future<void> accion(Map<String, dynamic> p, String a) async {
            if (a == 'quitar' &&
                !await confirmar(context, 'Quitar del torneo', trf('{n} dejará de ver el torneo.', {'n': p['nombre']}),
                    accion: 'Quitar')) {
              return;
            }
            if (!context.mounted) return;
            if (await ejecutar(context, () => TorneosRepo.accionPersona(torneoId, p['perfil'] as String, a))) {
              ref.invalidate(torneoProvider(torneoId));
            }
          }

          Widget persona(Map<String, dynamic> p) {
            final rol = p['rol'] as String;
            final n = (p['partidos'] as num?)?.toInt() ?? 0;
            return ListTile(
              leading: CircleAvatar(child: Text((p['nombre'] as String? ?? '?').characters.first.toUpperCase())),
              title: Text(p['nombre'] as String? ?? ''),
              subtitle: Text([
                tr(nombreRolTorneo(rol)),
                if (rol == 'arbitro' || rol == 'juez') trf('asignado: {n}', {'n': nPartidos(n)}),
                if (rol == 'juez') tr('Puede apuntar cualquier resultado'),
              ].join(' · ')),
              trailing: PopupMenuButton<String>(
                onSelected: (a) => accion(p, a),
                itemBuilder: (_) => [
                  if (principal && rol != 'coorganizador') PopupMenuItem(value: 'coorganizador', child: Text(tr('Hacer co-organizador'))),
                  if (rol != 'arbitro' && (principal || rol != 'coorganizador'))
                    PopupMenuItem(value: 'arbitro', child: Text(tr('Pasar a árbitro'))),
                  if (rol != 'juez' && (principal || rol != 'coorganizador'))
                    PopupMenuItem(value: 'juez', child: Text(tr('Pasar a juez'))),
                  if (principal || rol != 'coorganizador') PopupMenuItem(value: 'quitar', child: Text(tr('Quitar del torneo'))),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(torneoProvider(torneoId)),
            child: ListView(padding: const EdgeInsets.only(bottom: 48), children: [
              Card(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Código para árbitros y jueces'), style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                    Row(children: [
                      SelectableText(codigo, style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 2)),
                      const Spacer(),
                      IconButton(
                        tooltip: tr('Copiar'),
                        icon: const Icon(Icons.copy),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: codigo));
                          mostrarOk(context, tr('Código copiado'));
                        },
                      ),
                      IconButton(
                        tooltip: tr('Compartir'),
                        icon: const Icon(Icons.share_outlined),
                        onPressed: () => Share.share(trf(
                            'Arbitra en «{t}» con Pachanga Fantasy: Torneos › Tengo un código › {c}', {'t': t['nombre'], 'c': codigo})),
                      ),
                    ]),
                    Text(tr('Entran como árbitros: apuntan resultados y actas. Desde aquí puedes hacerlos jueces o co-organizadores.'),
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    TextButton(
                      onPressed: () async {
                        if (await ejecutar(context, () => TorneosRepo.compartir(torneoId, nuevoCodigo: true),
                            ok: tr('Código cambiado: el anterior ya no sirve'))) {
                          ref.invalidate(torneoProvider(torneoId));
                        }
                      },
                      child: const Tx('Cambiar el código'),
                    ),
                  ]),
                ),
              ),
              Seccion(trf('Organizan · {n}', {'n': organizan.length + 1})),
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.emoji_events_outlined)),
                title: Text(t['organizador_nombre'] as String? ?? ''),
                subtitle: const Tx('Organizador · creó el torneo'),
              ),
              for (final p in organizan) persona(p),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(tr('Los co-organizadores pueden hacer todo menos borrar el torneo y nombrar a otros co-organizadores.'),
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ),
              Seccion(trf('Árbitros y jueces · {n}', {'n': arbitros.length})),
              if (arbitros.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(tr('Pasa el código de arriba a quien vaya a arbitrar. El árbitro apunta los partidos que le asignes (o los que no tienen árbitro); el juez, cualquiera.'),
                      style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                ),
              for (final p in arbitros) persona(p),
              Seccion(trf('Espectadores · {n}', {'n': espectadores.length})),
              SwitchListTile(
                title: const Tx('Dejar seguir el torneo'),
                subtitle: const Tx('Con el código del torneo: ven todo, reciben avisos y juegan al Fantasy'),
                value: t['espectadores'] != false,
                onChanged: (v) async {
                  if (await ejecutar(context, () => TorneosRepo.compartir(torneoId, espectadores: v))) {
                    ref.invalidate(torneoProvider(torneoId));
                  }
                },
              ),
              for (final p in espectadores) persona(p),
            ]),
          );
        },
      ),
    );
  }
}

/// Activa o comparte el enlace público del torneo (se ve sin cuenta, en la web).
Future<void> compartirEnlaceTorneo(BuildContext context, WidgetRef ref, String torneoId, Map<String, dynamic> t) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _EnlacePublico(torneoId: torneoId),
  );
  ref.invalidate(torneoProvider(torneoId));
}

class _EnlacePublico extends ConsumerWidget {
  const _EnlacePublico({required this.torneoId});
  final String torneoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(torneoProvider(torneoId)).valueOrNull;
    if (d == null) return const SizedBox(height: 160, child: Cargando());
    final t = _m(d['torneo']);
    final organizo = t['organizo'] == true;
    final publico = t['publico'] == true;
    final token = t['token_publico'] as String?;
    final enlace = token == null ? '' : enlacePublicoTorneo(token);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Enlace público'), style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(tr('Cualquiera con el enlace ve, sin cuenta, la clasificación, los partidos y los nombres de los goleadores. Nunca teléfonos, pagos ni ligas.'),
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        if (organizo)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Tx('Torneo público'),
            value: publico,
            onChanged: (v) async {
              if (await ejecutar(context, () => TorneosRepo.compartir(torneoId, publico: v))) ref.invalidate(torneoProvider(torneoId));
            },
          ),
        if (publico && token != null) ...[
          const SizedBox(height: 8),
          SelectableText(enlace, style: tt.titleSmall),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.copy),
                label: const Tx('Copiar'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: enlace));
                  mostrarOk(context, tr('Enlace copiado'));
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.share_outlined),
                label: const Tx('Compartir'),
                onPressed: () => Share.share('${t['nombre']}: $enlace'),
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}
