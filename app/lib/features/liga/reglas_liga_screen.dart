import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/idioma.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/reglamento_repo.dart';
import 'guia_screen.dart';
import 'reglamento_screen.dart';
import 'reglas_deporte_screen.dart';

/// Todas las reglas de la liga en una pantalla: lo acordado, el partido, el juego y la convivencia.
/// Los chips de arriba llevan a cada bloque.
class ReglasLigaScreen extends ConsumerStatefulWidget {
  const ReglasLigaScreen({super.key});

  @override
  ConsumerState<ReglasLigaScreen> createState() => _ReglasLigaScreenState();
}

class _ReglasLigaScreenState extends ConsumerState<ReglasLigaScreen> {
  final _claves = {for (final b in ['normas', 'partido', 'juego', 'convivencia']) b: GlobalKey()};

  void _irA(String bloque) {
    final c = _claves[bloque]?.currentContext;
    if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final l = mi.liga;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final reglas = ref.watch(reglamentoProvider(l.id));
    final lista = reglas.valueOrNull ?? const <ReglaJuego>[];
    // El reglamento de juego es de fútbol: en los demás deportes valen las reglas de su deporte
    List<ReglaJuego> grupo(String g) => [for (final r in lista) if (r.grupo == g) r];
    final sinNormas = (l.normas ?? '').trim().isEmpty;
    final bloques = [
      ('normas', 'Normas'),
      ('partido', 'Partido'),
      if (l.esFutbol && grupo('juego').isNotEmpty) ('juego', 'Juego'),
      if (grupo('convivencia').isNotEmpty) ('convivencia', 'Convivencia'),
    ];

    Widget titulo(String bloque, String texto, {Widget? accion}) => Padding(
          key: _claves[bloque],
          padding: const EdgeInsets.fromLTRB(20, 20, 12, 8),
          child: Row(children: [
            Expanded(child: Tx(texto, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
            if (accion != null) accion,
          ]),
        );

    return Scaffold(
      appBar: AppBar(title: const Tx('Reglas')),
      body: Column(children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: [
              for (final (id, texto) in bloques)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ActionChip(labelPadding: const EdgeInsets.symmetric(horizontal: 4), label: Tx(texto), onPressed: () => _irA(id)),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(reglamentoProvider(l.id).future),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 40),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                titulo('normas', 'Nuestras normas',
                    accion: mi.soyAdmin && !sinNormas
                        ? TextButton.icon(
                            onPressed: () => editarNormas(context, ref, l.id, l.normas),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Tx('Editar'),
                          )
                        : null),
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: sinNormas
                        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Tx(mi.soyAdmin
                                ? 'Apunta aquí lo acordado: puntualidad, bajas, pagos…'
                                : 'El administrador aún no ha escrito las normas de la liga.'),
                            if (mi.soyAdmin) ...[
                              const SizedBox(height: 8),
                              FilledButton.tonalIcon(
                                onPressed: () => editarNormas(context, ref, l.id, l.normas),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: const Tx('Escribir normas'),
                              ),
                            ],
                          ])
                        : Text(l.normas!.trim(), style: t.bodyLarge?.copyWith(height: 1.5)),
                  ),
                ),
                titulo('partido', 'El partido'),
                if (l.esFutbol)
                  if (reglas.hasError && !reglas.hasValue)
                    ErrorVista(reglas.error!, onRetry: () => ref.invalidate(reglamentoProvider(l.id)))
                  else if (!reglas.hasValue)
                    const Cargando(filas: 4)
                  else
                    GrupoReglas(mi: mi, reglas: grupo('partido'), antes: [
                      ListTile(
                        title: const Tx('Modalidad'),
                        trailing: Text(tr(l.nombreModalidad), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                        onTap: mi.soyAdmin ? () => elegirModalidad(context, ref, mi) : null,
                      ),
                      ListTile(
                        title: const Tx('Jugadores por equipo'),
                        trailing: Text('${l.jugadoresPorEquipo} × ${l.jugadoresPorEquipo}',
                            style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                        onTap: mi.soyAdmin ? () => cambiarFormatoLiga(context, ref, mi) : null,
                      ),
                    ])
                else
                  const ReglasDelDeporte(),
                if (l.esFutbol && grupo('juego').isNotEmpty) ...[
                  titulo('juego', 'El juego'),
                  GrupoReglas(mi: mi, reglas: grupo('juego')),
                ],
                if (grupo('convivencia').isNotEmpty) ...[
                  titulo('convivencia', 'Convivencia'),
                  GrupoReglas(mi: mi, reglas: grupo('convivencia')),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  child: Tx(
                    mi.soyAdmin
                        ? 'Toca una regla para cambiarla o someterla a votación. Con • las que habéis cambiado.'
                        : 'Con • lo que ha decidido la liga; el resto es lo habitual.',
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                for (final (icono, tit, sub, ruta) in const [
                  (Icons.how_to_vote_outlined, 'Votaciones', 'Lo que se decide entre todos', '/votaciones'),
                  (Icons.menu_book_outlined, 'Cómo funciona', 'Las palabras de la app, los puntos y el Fantasy', '/guia'),
                ])
                  Card(
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: ListTile(
                      leading: Icon(icono, color: cs.primary),
                      title: Tx(tit, style: t.titleMedium),
                      subtitle: Tx(sub),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(ruta),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
