import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/compartir.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../caja/bote_tab.dart' show DesgloseCobro;
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/partidos_repo.dart';
import '../../data/models_fantasy.dart';
import '../../data/repos/fantasy_repo.dart';
import '../../data/repos/post_partido_repo.dart';
import '../fantasy/widgets_fantasy.dart';
import '../../core/avatar.dart';
import '../../core/equipaciones.dart';
import '../shell/sincronizacion.dart';
import 'parte_widgets.dart';

class _DatosResultado {
  _DatosResultado(this.encuentros, this.puntos, this.acta, this.equipoJornada);
  final List<Encuentro> encuentros;
  final List<PuntosFantasy> puntos;
  final Map<String, Map<String, dynamic>> acta;
  final List<Map<String, dynamic>> equipoJornada;
}

final _resultadoProvider = FutureProvider.autoDispose.family<_DatosResultado, String>((ref, partidoId) async {
  ref.watch(latidoProvider('partido:$partidoId')); // 0062: en vivo
  final r = await Future.wait([
    PartidosRepo.encuentros(partidoId),
    PostPartidoRepo.puntos(partidoId),
    PostPartidoRepo.acta(partidoId),
    PostPartidoRepo.equipoJornada(partidoId).catchError((_) => <Map<String, dynamic>>[]),
  ]);
  return _DatosResultado(
    r[0] as List<Encuentro>,
    r[1] as List<PuntosFantasy>,
    r[2] as Map<String, Map<String, dynamic>>,
    r[3] as List<Map<String, dynamic>>,
  );
});

/// Marcador, MVP y puntos Fantasy con su desglose.
class ResultadoTab extends ConsumerWidget {
  const ResultadoTab({super.key, required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  static String _etiqueta(String clave) => switch (clave) {
        'jugado' => 'Jugado',
        'resultado' => 'Resultado',
        'goles' => 'Goles',
        'asistencias' => 'Asistencias',
        'porteria_cero' => 'Portería a cero',
        'goles_encajados' => 'Goles encajados',
        'paradas' => 'Paradas',
        'penaltis_parados' => 'Penaltis parados',
        'penaltis_fallados' => 'Penaltis fallados',
        'autogoles' => 'Autogoles',
        'valoracion' || 'nota' => 'Valoración',
        'mvp' => 'MVP',
        'podio' => 'Podio (2.º / 3.º)',
        _ => clave,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(_resultadoProvider(partido.id));
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));

    return datos.when(
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(_resultadoProvider(partido.id))),
      data: (d) {
        final podio = d.puntos.where((p) => p.puesto != null).toList()..sort((a, b) => a.puesto!.compareTo(b.puesto!));
        return ListView(padding: const EdgeInsets.all(16), children: [
          // Primero, cómo quedó
          for (final e in d.encuentros) _Marcador(e),
          if (podio.isNotEmpty)
            _TarjetaPodio(podio: podio, miembros: miembros, acta: d.acta, porVotos: mi.liga.votaPodio),
          const SizedBox(height: 8),
          BotonPrincipal(
            texto: 'Compartir la crónica',
            icono: Icons.ios_share,
            onPressed: () => compartirPartidoId(context, partido.id, mi.liga),
          ),
          const SizedBox(height: 8),
          BotonSecundario(
            texto: 'Ver los votos y cómo puntuó cada uno',
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => ResumenJornadaScreen(partidoId: partido.id))),
          ),
          const SizedBox(height: 12),
          if (d.equipoJornada.isNotEmpty)
            _TarjetaEquipoJornada(filas: d.equipoJornada, miembros: miembros),
          // 0068: cuentas del partido (coste, invitados, cuota, redondeo y bote)
          if (partido.desgloseCobro != null) DesgloseCobro(d: partido.desgloseCobro!),
          _PuntosManagerSeccion(partido: partido, mi: mi, puntos: d.puntos),
          const SizedBox(height: 8),
          Tx('Puntos Fantasy', style: Theme.of(context).textTheme.titleMedium),
          for (final (i, p) in d.puntos.indexed)
            ExpansionTile(
              leading: AvatarMiembro(miembros[p.miembroId], anillo: p.esMvp ? Theme.of(context).colorScheme.tertiary : null),
              title: Text('${i + 1}. ${miembros[p.miembroId]?.nombre ?? '…'}${_medalla(p.puesto)}'),
              subtitle: Text([
                if ((d.acta[p.miembroId]?['goles'] ?? 0) as num > 0) '⚽ ${d.acta[p.miembroId]!['goles']}',
                if ((d.acta[p.miembroId]?['asistencias'] ?? 0) as num > 0) '👟 ${d.acta[p.miembroId]!['asistencias']}',
                if (p.notaMedia != null) 'nota ${decimal(p.notaMedia!, 1)}',
                if (((p.desglose['votos_mvp'] ?? 0) as num) > 0) '⭐ ${p.desglose['votos_mvp']}',
                if (_destacados(p).isNotEmpty) _destacados(p),
              ].join('  ')),
              trailing: Text(decimal(p.total, p.total % 1 == 0 ? 0 : 1),
                  style: AppTheme.numero(context, size: 22)),
              children: [
                for (final e in p.desglose.entries.where((e) =>
                    (e.value is num) && e.value != 0 && !const {'votos_mvp', 'votos_podio', 'votos_primero'}.contains(e.key)))
                  ListTile(
                    dense: true,
                    title: Text(_etiqueta(e.key)),
                    trailing: Text('${(e.value as num) > 0 ? '+' : ''}${e.value}',
                        style: AppTheme.tabular(Theme.of(context).textTheme.bodyMedium)),
                  ),
              ],
            ),
        ]);
      },
    );
  }
}

class _DatosManager {
  _DatosManager(this.alineados, this.puntos);
  final List<Alineado> alineados;
  final PuntosManager? puntos;
}

final _managerProvider =
    FutureProvider.autoDispose.family<_DatosManager, ({String partidoId, String managerId})>((ref, k) async {
  final r = await Future.wait([
    FantasyRepo.alineacion(k.partidoId, k.managerId),
    FantasyRepo.puntosManager(k.partidoId, k.managerId),
  ]);
  return _DatosManager(r[0] as List<Alineado>, r[1] as PuntosManager?);
});

/// "Tus puntos de mánager": puntos de cada alineado (×1,5 si era invitado) e ingreso de la jornada.
class _PuntosManagerSeccion extends ConsumerWidget {
  const _PuntosManagerSeccion({required this.partido, required this.mi, required this.puntos});
  final Partido partido;
  final MiLiga mi;
  final List<PuntosFantasy> puntos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(_managerProvider((partidoId: partido.id, managerId: mi.yo.id))).valueOrNull;
    if (datos == null || datos.alineados.isEmpty) return const SizedBox.shrink();
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    final porJugador = {for (final p in puntos) p.miembroId: p.total};
    final t = Theme.of(context).textTheme;
    String fmt(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

    // Liquidado: el desglose del backend (rol, bonus de rol, ×1,5, cedidos). Si no, cálculo provisional
    // con los puntos ya publicados (el bonus de rol se calcula al liquidar).
    final lineas = (datos.puntos?.desglose.isNotEmpty ?? false)
        ? datos.puntos!.desglose
        : [
            for (final a in datos.alineados)
              LineaDesglose(
                jugadorId: a.jugadorId,
                rol: a.rol,
                puntos: porJugador[a.jugadorId] ?? 0,
                bonusRol: a.bonusRol ?? 0,
                multiplicador: a.multiplicador,
                jugo: porJugador.containsKey(a.jugadorId),
                total: porJugador.containsKey(a.jugadorId)
                    ? ((porJugador[a.jugadorId] ?? 0) + (a.bonusRol ?? 0)) * a.multiplicador
                    : 0,
              ),
          ];
    final total = datos.puntos?.puntos ?? lineas.fold<double>(0, (s, l) => s + l.total);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.shield_outlined),
            const SizedBox(width: 8),
            Expanded(child: Tx('Tus puntos de mánager', style: t.titleMedium)),
            Text(fmt(total), style: t.headlineSmall),
          ]),
          const SizedBox(height: 4),
          DesgloseManager(lineas: lineas, nombres: {for (final e in miembros.entries) e.key: e.value.nombre}),
          if (datos.puntos?.ingreso != null)
            Text(trf('Ingreso para el mercado: {m}', {'m': millones(datos.puntos!.ingreso)}), style: t.bodySmall)
          else if (datos.puntos == null)
            Tx('Provisional: se liquida al cerrar el partido.', style: t.bodySmall),
        ]),
      ),
    );
  }
}

const _nombreDestacado = {
  'ataque': 'ataque',
  'defensa': 'defensa',
  'pase_vision': 'pase',
  'esfuerzo': 'esfuerzo',
  'juego_limpio': 'juego limpio',
  'porteria': 'portería',
};

/// «Destacó en defensa ×3, pase ×1» (v0.3b), a partir de desglose.destacados.
String _destacados(PuntosFantasy p) {
  final d = p.desglose['destacados'];
  if (d is! Map || d.isEmpty) return '';
  final e = d.entries.toList()..sort((a, b) => (b.value as num).compareTo(a.value as num));
  return trf('Destacó en {a}', {'a': e.map((x) => '${tr(_nombreDestacado[x.key] ?? x.key)} ×${x.value}').join(', ')});
}


String _medalla(int? puesto) => switch (puesto) { 1 => '  🥇', 2 => '  🥈', 3 => '  🥉', _ => '' };

/// El marcador, grande: lo primero que se busca al abrir un partido jugado.
class _Marcador extends StatelessWidget {
  const _Marcador(this.e);
  final Encuentro e;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final fondo = fondoDestacado(Theme.of(context).colorScheme), letra = textoSobre(fondo);
    Widget equipo(int n, TextAlign a) => Expanded(
        child: Text(nombreEquipo(context, n), textAlign: a, style: t.titleMedium?.copyWith(color: letra, fontWeight: FontWeight.w700)));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(20)),
      child: Row(children: [
        equipo(e.equipoLocal, TextAlign.end),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('${e.golesLocal} - ${e.golesVisitante}',
              style: AppTheme.tabular(t.displaySmall)?.copyWith(color: letra, fontWeight: FontWeight.w800)),
        ),
        equipo(e.equipoVisitante, TextAlign.start),
      ]),
    );
  }
}

/// El podio, uno solo: orden de la votación, con lo que hizo cada uno y sus puntos Fantasy.
/// El detalle de los votos está en «Ver los votos y cómo puntuó cada uno».
class _TarjetaPodio extends StatelessWidget {
  const _TarjetaPodio({required this.podio, required this.miembros, required this.acta, required this.porVotos});
  final List<PuntosFantasy> podio;
  final Map<String, Miembro> miembros;
  final Map<String, Map<String, dynamic>> acta;
  final bool porVotos;

  String _pts(num v) => decimal(v, v % 1 == 0 ? 0 : 1);

  String _detalle(PuntosFantasy p) {
    final a = acta[p.miembroId] ?? const {};
    final goles = (a['goles'] ?? 0) as num, asist = (a['asistencias'] ?? 0) as num;
    return [
      if (goles > 0) plural(goles, '{n} gol', '{n} goles'),
      if (asist > 0) plural(asist, '{n} pase de gol', '{n} pases de gol'),
      if (!porVotos && p.notaMedia != null) trf('nota {n}', {'n': decimal(p.notaMedia!)}),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final p in podio)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                AvatarMiembro(miembros[p.miembroId], radio: 20, anillo: p.puesto == 1 ? cs.tertiary : null),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                        [
                          '${ordinal(p.puesto ?? 0)} ${miembros[p.miembroId]?.nombre ?? '…'}',
                          if (p.puesto == 1) 'MVP',
                        ].join(' · '),
                        style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    if (_detalle(p).isNotEmpty) Text(_detalle(p), style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                ),
                const SizedBox(width: 8),
                Text(trf('{n} pts', {'n': _pts(p.total)}), style: AppTheme.tabular(t.titleMedium)?.copyWith(fontWeight: FontWeight.w800)),
              ]),
            ),
          const SizedBox(height: 4),
          Text(tr(porVotos ? 'En el orden de la votación. A la derecha, sus puntos Fantasy.' : 'En el orden de las notas. A la derecha, sus puntos Fantasy.'),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

/// Equipo de la jornada: los mejores por puntos Fantasy, colocados por posición si la liga las usa.
class _TarjetaEquipoJornada extends StatelessWidget {
  const _TarjetaEquipoJornada({required this.filas, required this.miembros});
  final List<Map<String, dynamic>> filas;
  final Map<String, Miembro> miembros;

  static const _orden = ['delantero', 'medio', 'defensa', 'portero'];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final conPosiciones = filas.any((f) => f['hueco'] != null);
    final total = filas.fold<num>(0, (s, f) => s + ((f['total'] ?? 0) as num));
    Widget jugador(Map<String, dynamic> f) {
      final m = miembros[f['miembro_id']];
      return Column(mainAxisSize: MainAxisSize.min, children: [
        AvatarMiembro(m, radio: 20, anillo: f['es_mvp'] == true ? cs.tertiary : null),
        const SizedBox(height: 2),
        Text(m?.nombre ?? '…', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelSmall, textAlign: TextAlign.center),
        Text('${f['total']}', style: AppTheme.tabular(t.labelMedium)),
      ]);
    }

    // Una fila con el mismo hueco para todos (hasta 6); si son más, en dos filas equilibradas
    Widget fila(List<Map<String, dynamic>> l) => Row(children: [
          for (final f in l) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: jugador(f))),
        ]);
    List<Widget> filasEquilibradas(List<Map<String, dynamic>> l) {
      if (l.length <= 6) return [fila(l)];
      final mitad = (l.length / 2).ceil();
      return [fila(l.sublist(0, mitad)), const SizedBox(height: 10), fila(l.sublist(mitad))];
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.stars_outlined, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(child: Tx('Equipo de la jornada', style: t.titleMedium)),
            Text(trf('{n} pts', {'n': total.toStringAsFixed(total % 1 == 0 ? 0 : 1)}), style: t.labelLarge),
          ]),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              if (conPosiciones) ...[
                for (final pos in _orden.where((pos) => filas.any((f) => f['hueco'] == pos)))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: fila([for (final f in filas.where((f) => f['hueco'] == pos)) f]),
                  ),
              ] else
                ...filasEquilibradas(filas),
            ]),
          ),
        ]),
      ),
    );
  }
}
