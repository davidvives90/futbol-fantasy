import 'package:flutter/material.dart';
import 'quimica.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/stats_repo.dart';
import '../../core/avatar.dart';
import '../../data/repos/reglamento_repo.dart';
import '../liga/asistencia_screen.dart';
import '../perfil/reportar.dart';
import 'datos_estadisticas.dart';
import 'estadisticas_screen.dart';
import 'logros_screen.dart';

final premiosMiembroProvider = FutureProvider.autoDispose.family<List<Premio>, String>(
  (ref, miembroId) => StatsRepo.premiosDe(miembroId),
);

final statsJugadorProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, miembroId) => StatsRepo.jugador(miembroId),
);

/// 0060: estadísticas del jugador en todas las ligas que compartes con él (y el total).
final rendimientoPerfilProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, miembroId) async {
  final r = await sb.rpc('rendimiento_perfil', params: {'p_miembro': miembroId});
  return r == null ? null : Map<String, dynamic>.from(r as Map);
});

/// 0060: balance contra y con cada compañero.
final caraACaraProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, miembroId) async {
  final r = await sb.rpc('cara_a_cara', params: {'p_miembro': miembroId});
  return [for (final x in (r as List)) Map<String, dynamic>.from(x as Map)];
});

/// Liga elegida en la ficha (null = la liga activa; [_todas] = la suma de todas). Por ficha abierta.
const _todas = 'todas';
final fichaLigaProvider = StateProvider.autoDispose.family<String?, String>((ref, miembroId) => null);

/// La ficha de un jugador, una sola en toda la app: sus números y gráficas (como en Estadísticas),
/// con quién juega, logros y partidos.
class FichaScreen extends ConsumerWidget {
  const FichaScreen({super.key, required this.miembroId, this.todas = false});
  final String miembroId;

  /// Empieza por la suma de todas sus ligas (desde Mi perfil).
  final bool todas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final miembro = ref.watch(miembrosPorIdProvider(mi.liga.id))[miembroId];
    // 0060: las ligas que comparto con él; por defecto, la que estoy viendo
    final perfil = ref.watch(rendimientoPerfilProvider(miembroId)).valueOrNull;
    final ligasJugador = [for (final x in (perfil?['ligas'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    // En la mía salen todas mis ligas, aunque en alguna aún no haya jugado
    if (miembroId == mi.yo.id && perfil != null) {
      for (final l in ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[]) {
        if (l.yo.espectador || ligasJugador.any((x) => x['liga_id'] == l.liga.id)) continue;
        ligasJugador.add({'liga_id': l.liga.id, 'miembro_id': l.yo.id, 'nombre': l.liga.nombre, 'partidos': 0, 'goles': 0, 'asistencias': 0});
      }
    }
    final ligaSel = ref.watch(fichaLigaProvider(miembroId)) ?? (this.todas ? _todas : null);
    final todas = ligaSel == _todas && ligasJugador.length > 1;
    final filaSel = todas ? null : ligasJugador.where((x) => x['liga_id'] == (ligaSel ?? mi.liga.id)).firstOrNull;
    // Miembro de la liga elegida (el mismo jugador puede tener otra ficha en otra liga)
    final ver = (filaSel?['miembro_id'] as String?) ?? miembroId;
    final ligaVer = (filaSel?['liga_id'] as String?) ?? mi.liga.id;
    final fantasy = (ref.watch(misLigasProvider).valueOrNull ?? const <MiLiga>[])
            .where((l) => l.liga.id == ligaVer)
            .firstOrNull
            ?.liga
            .fantasyActivo ??
        mi.liga.fantasyActivo;
    final datos = ref.watch(estadisticasProvider(ligaVer));
    final extra = ref.watch(statsJugadorProvider(ver)).valueOrNull ?? const <String, dynamic>{};
    final esYo = miembroId == mi.yo.id;
    void elegir(String? l) => ref.read(fichaLigaProvider(miembroId).notifier).state = l;

    final cuerpo = ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 48), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        child: Row(children: [
          AvatarMiembro(miembro, radio: 36, dorsal: true),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(miembro?.nombre ?? '…', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text(
                  [
                    etiquetaPosicion(miembro?.posicion),
                    if (miembro != null && !todas) miembro.rango.etiqueta,
                    if (textoEdad(miembro) != null) textoEdad(miembro)!,
                  ].join(' · '),
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
      if (ligasJugador.length > 1)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                  label: Tx(esYo ? 'Todas mis ligas' : 'Todas sus ligas'), selected: todas, onSelected: (_) => elegir(_todas)),
            ),
            for (final l in ligasJugador)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text('${l['nombre']}'),
                  selected: !todas && ligaVer == l['liga_id'],
                  onSelected: (_) => elegir(l['liga_id'] as String),
                ),
              ),
          ]),
        ),
      if (todas) ...[
        _TotalLigas(Map<String, dynamic>.from((perfil?['total'] as Map?) ?? const {})),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (i, l) in ligasJugador.indexed) ...[
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                title: Text('${l['nombre']}', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                subtitle: Text([
                  plural((l['partidos'] as num?) ?? 0, '{n} partido', '{n} partidos'),
                  plural((l['goles'] as num?) ?? 0, '{n} gol', '{n} goles'),
                  plural((l['asistencias'] as num?) ?? 0, '{n} asistencia', '{n} asistencias'),
                ].join(' · ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => elegir(l['liga_id'] as String),
              ),
            ],
          ]),
        ),
      ] else ...[
        const SelectorPeriodo(),
        ...datos.when(
          loading: () => [const Cargando(filas: 5)],
          error: (e, _) => [ErrorVista(e, onRetry: () => ref.invalidate(estadisticasProvider(ligaVer)))],
          data: (d) => [
            PanelJugador(
              datos: d,
              miembroId: ver,
              fantasy: fantasy,
              esYo: esYo,
              compacto: true,
              masNumeros: _numerosExtra(extra, filaSel),
              ligaId: ligaVer,
            ),
          ],
        ),
        QuimicaJugador(
          miembroId: ver,
          esYo: esYo,
          destacados: Map<String, dynamic>.from((extra['destacados'] as Map?) ?? const {}),
          caraACara: ref.watch(caraACaraProvider(ver)).valueOrNull ?? const [],
        ),
      ],
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Logros (0056: 150, con pantalla propia)
      ...() {
        // 0061: con «Todas sus ligas», agrupados (cada logro una vez, con las ligas donde lo tiene)
        final todasLigas = todas;
        final l = ref.watch(todasLigas ? logrosPerfilProvider(miembroId) : logrosProvider(ver)).valueOrNull;
        final rutaLogros = todasLigas ? '/logros/$miembroId?todas=1' : '/logros/$ver';
        if (l == null) return const <Widget>[];
        final recientes = l.recientes.take(6).toList();
        return <Widget>[
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Text(trf('Logros ({x}/{y})', {'x': l.conseguidos, 'y': l.total}),
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
            TextButton(onPressed: () => context.push(rutaLogros), child: const Tx('Ver todos')),
          ]),
          const SizedBox(height: 6),
          if (recientes.isEmpty)
            Tx('Aún sin logros. ¡El primer gol ya cuenta!', style: Theme.of(context).textTheme.bodySmall)
          else
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final x in recientes)
                Tooltip(
                  message: [trf('Conseguido el {x}', {'x': fechaCorta(x.conseguidoEn!)}), if (todasLigas) ...x.enLigas].join(' · '),
                  child: ActionChip(
                    avatar: Text(x.emoji),
                    label: Text('${x.nombre} ${x.medalla}'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => context.push(rutaLogros),
                  ),
                ),
            ]),
        ];
      }(),
      // Palmarés del jugador
      ...() {
        final premios = ref.watch(premiosMiembroProvider(ver)).valueOrNull ?? const <Premio>[];
        if (premios.isEmpty) return const <Widget>[];
        return <Widget>[
          const SizedBox(height: 16),
          Tx('Palmarés', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in premios)
              Chip(
                avatar: Text(p.info.icono),
                label: Text('${tr(p.info.titulo)}${p.temporada == null ? '' : ' · ${p.temporada}'}'),
                visualDensity: VisualDensity.compact,
              ),
          ]),
        ];
      }(),
      // Bajas (lesiones, viajes…)
      ...() {
        final bajas = ref.watch(ausenciasMiembroProvider(ver)).valueOrNull ?? const <Ausencia>[];
        if (bajas.isEmpty) return const <Widget>[];
        return <Widget>[
          const SizedBox(height: 16),
          Tx('Bajas', style: Theme.of(context).textTheme.titleMedium),
          for (final a in bajas.take(5))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(a.actual ? Icons.healing : Icons.history,
                  color: a.actual ? Colors.amber.shade700 : null),
              title: Text(textoBaja(a)),
              subtitle: a.nota == null ? null : Text(a.nota!),
            ),
        ];
      }(),
        ]),
      ),
      if (!todas && datos.hasValue)
        PartidosJugador(datos: datos.requireValue, miembroId: ver, fantasy: fantasy, esYo: esYo, resumen: true),
    ]);

    return Scaffold(
      appBar: AppBar(title: Text(miembro?.nombre ?? tr('Jugador')), actions: [
        // 0124: solo personas con cuenta
        if (miembro?.perfil != null && !esYo)
          MenuPersona(perfilId: miembro!.perfil!.id, nombre: miembro.nombre, ligaId: mi.liga.id, esAdmin: miembro.esAdmin),
      ]),
      body: cuerpo,
    );
  }

  /// Lo que se abre con «Ver todos sus números»: las rachas y lo de la portería, de siempre.
  List<(IconData, String, String)> _numerosExtra(Map<String, dynamic> e, Map<String, dynamic>? liga) {
    final nota = toDouble(liga?['nota_media']);
    return [
      if (nota != null) (Icons.grade_outlined, 'Nota media', decimal(nota, 1)),
      if (e.isNotEmpty) ...[
        (Icons.bolt_outlined, 'Invicto ahora', '${e['racha_invicto_actual'] ?? 0}'),
        (Icons.trending_up, 'Mejor racha invicto', '${e['racha_invicto_max'] ?? 0}'),
        (Icons.local_fire_department_outlined, 'Victorias seguidas', '${e['racha_victorias_max'] ?? 0}'),
        (Icons.sports_handball_outlined, 'Porterías a cero', '${e['porterias_cero'] ?? 0}'),
        if (e['goles_encajados_partido'] != null)
          (Icons.sports_soccer, 'Encajados por partido', decimal(e['goles_encajados_partido'] as num, 2)),
        (Icons.how_to_vote_outlined, 'Votos MVP', '${e['votos_mvp'] ?? 0}'),
      ],
    ];
  }
}

/// «Todas sus ligas»: la suma, en grande.
class _TotalLigas extends StatelessWidget {
  const _TotalLigas(this.m);
  final Map<String, dynamic> m;

  @override
  Widget build(BuildContext context) {
    if (((m['partidos'] as num?) ?? 0) == 0) {
      return const Padding(
          padding: EdgeInsets.all(24), child: Vacio('Aún no ha jugado ningún partido.', icono: Icons.event_busy_outlined));
    }
    final r = Rendimiento.fromMap({...m, 'miembro_id': ''});
    final t = Theme.of(context).textTheme;
    Widget grande(String valor, String etiqueta) => Expanded(
          child: Column(children: [
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(valor, style: t.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800))),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(tr(etiqueta), style: t.labelMedium?.copyWith(color: Colors.white.withValues(alpha: 0.75)))),
          ]),
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
      decoration: BoxDecoration(color: fondoDestacado(Theme.of(context).colorScheme), borderRadius: BorderRadius.circular(24)),
      child: Row(children: [
        grande('${r.goles}', 'Goles'),
        grande('${r.asistencias}', 'Asistencias'),
        grande('${r.partidos}', 'Partidos'),
        grande(r.pctVictorias == null ? '–' : '${r.pctVictorias!.round()} %', 'Ganados'),
      ]),
    );
  }
}
