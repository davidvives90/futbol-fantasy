import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/providers.dart';
import 'mi_alineacion.dart';
import 'fantasy_providers.dart';
import '../../data/repos/fantasy_repo.dart';
import '../../core/supabase.dart';
import '../../core/graficas.dart';
import '../../core/guias.dart';


/// Saldo, plantilla (fichas propias + la recibida en cesión) y alineación del próximo partido.
class MiEquipoTab extends ConsumerWidget {
  const MiEquipoTab({super.key, required this.mi});
  final MiLiga mi;

  LigaMiembro get _k => (ligaId: mi.liga.id, miembroId: mi.yo.id);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = _k;
    final manager = ref.watch(miManagerProvider(k));
    // La primera visita crea el mánager (y puede arrancar el Fantasy): hay que volver a mirar el mercado
    ref.listen(miManagerProvider(k), (antes, ahora) {
      if (antes?.isLoading == true && ahora.hasValue) {
        ref.invalidate(mercadoAbiertoProvider(mi.liga.id));
        ref.invalidate(mercadoProvider(mi.liga.id));
      }
    });
    final plantilla = ref.watch(miPlantillaProvider(k));
    final proximo = ref.watch(proximoPartidoProvider(mi.liga.id));

    if ((manager.isLoading && !manager.hasValue) || (plantilla.isLoading && !plantilla.hasValue)) return const Cargando();
    if (manager.hasError) return ErrorVista(manager.error!, onRetry: () => refrescarFantasy(ref, k));
    if (manager.value == null) {
      return Vacio(
        'No se ha podido preparar tu equipo. Desliza hacia abajo para reintentarlo.',
        icono: Icons.sports_soccer,
        accion: 'Reintentar',
        onAccion: () => refrescarFantasy(ref, k),
      );
    }
    final m = manager.value!;
    final lista = plantilla.valueOrNull ?? const <JugadorPlantilla>[];
    final propias = lista.where((j) => j.propia).toList();
    final valor = propias.fold<double>(0, (s, j) => s + j.precio);

    return RefreshIndicator(
      onRefresh: () async {
        refrescarFantasy(ref, k);
        ref.invalidate(partidosProvider(mi.liga.id));
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
        const ConsejoUnaVez('fantasy_equipo', 'Aquí está tu equipo: en el campo, los alineados; debajo, todos tus jugadores. Toca a uno para alinearlo, venderlo o subastarlo.'),
        // 0100: cabecera premium: puntos de la temporada, la última jornada, saldo y valor
        _Cabecera(m: m, valor: valor, jornadas: ref.watch(_jornadasProvider(mi.liga.id)), ultima: ref.watch(_ultimaJornadaProvider(k)).valueOrNull),
        if (m.puntosTotales == 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Row(children: [
              Icon(Icons.lightbulb_outline, size: 18, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Tx('Todos empiezan con un valor parecido. Después de cada partido, quien juega bien sube '
                    'de precio y quien no, baja. Si no haces la alineación, juegan tus mejores jugadores.'),
              ),
            ]),
          ),
        // 0131: el campo con los alineados y, debajo, todos mis jugadores
        MiAlineacionVista(mi: mi, partido: proximo, plantilla: lista),
        _MisJornadas(k: k),
      ]),
    );
  }
}

/// Jornadas de la liga: las ya jugadas y las que quedan en el calendario.
final _jornadasProvider = Provider.autoDispose.family<({int jugadas, int quedan}), String>((ref, ligaId) {
  final l = ref.watch(partidosProvider(ligaId)).valueOrNull ?? const <Partido>[];
  final ahora = DateTime.now();
  return (
    jugadas: l.where((p) => !p.estado.antesDeJugar && p.estado != EstadoPartido.cancelado).length,
    quedan: l.where((p) => p.estado.antesDeJugar && p.fechaHora.isAfter(ahora)).length,
  );
});

final _ultimaJornadaProvider = FutureProvider.autoDispose.family<PuntosManager?, LigaMiembro>(
    (ref, k) => FantasyRepo.ultimaJornada(k.ligaId, k.miembroId));

/// Mis puntos de mánager en cada jornada (las 15 últimas, de la más antigua a la más reciente).
final _misJornadasProvider = FutureProvider.autoDispose.family<List<({double puntos, DateTime fecha})>, LigaMiembro>((ref, k) async {
  final rows = await sb
      .from('v_jornada_managers')
      .select('puntos, fecha_hora')
      .eq('liga_id', k.ligaId)
      .eq('manager_id', k.miembroId)
      .order('fecha_hora', ascending: false)
      .limit(15);
  return [
    for (final r in (rows as List).reversed)
      (puntos: toDouble((r as Map)['puntos']) ?? 0, fecha: DateTime.parse(r['fecha_hora'] as String).toLocal()),
  ];
});

class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.m, required this.valor, required this.jornadas, this.ultima});
  final ({int jugadas, int quedan}) jornadas;
  final Manager m;
  final double valor;
  final PuntosManager? ultima;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final suave = Colors.white.withValues(alpha: 0.72);
    String pts(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);
    Widget cifra(String etiqueta, String valor) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(valor, style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
            Text(tr(etiqueta), style: t.labelMedium?.copyWith(color: suave)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(color: fondoDestacado(cs), borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(tr('Puntos de la temporada').toUpperCase(),
                style: t.labelMedium?.copyWith(color: suave, letterSpacing: 0.8, fontWeight: FontWeight.w700)),
          ),
          // 0131: jornadas jugadas y las que faltan
          if (jornadas.quedan > 0)
            Text(trf('Jornada {a} de {b}', {'a': jornadas.jugadas, 'b': jornadas.jugadas + jornadas.quedan}),
                style: t.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
        ]),
        if (jornadas.quedan > 0)
          Align(
            alignment: Alignment.centerRight,
            child: Text(plural(jornadas.quedan, 'queda {n}', 'quedan {n}'), style: t.labelMedium?.copyWith(color: suave)),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(pts(m.puntosTotales),
              style: t.displayMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, height: 1.1)),
          const SizedBox(width: 12),
          if (ultima != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: cs.tertiary, borderRadius: BorderRadius.circular(20)),
                child: Text(trf('+{n} última jornada', {'n': pts(ultima!.puntos)}),
                    style: t.labelMedium?.copyWith(color: cs.onTertiary, fontWeight: FontWeight.w800)),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          cifra(tr('Saldo'), millones(m.saldo)),
          cifra(tr('Valor plantilla'), millones(valor)),
        ]),
      ]),
    );
  }
}

class _MisJornadas extends ConsumerWidget {
  const _MisJornadas({required this.k});
  final LigaMiembro k;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(_misJornadasProvider(k)).valueOrNull ?? const <({double puntos, DateTime fecha})>[];
    if (v.length < 2) return const SizedBox(height: 8);
    final media = v.fold<double>(0, (a, b) => a + b.puntos) / v.length;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tr('Mis puntos por jornada'), style: Theme.of(context).textTheme.titleSmall)),
            Text(trf('media {n}', {'n': decimal(media, 1)}), style: Theme.of(context).textTheme.labelMedium),
          ]),
          const SizedBox(height: 12),
          Grafica.barras(
            [
              for (final x in v)
                DatoGrafica(x.puntos,
                    texto: x.puntos == x.puntos.roundToDouble() ? '${x.puntos.round()}' : decimal(x.puntos, 1),
                    pie: '${x.fecha.day}/${x.fecha.month}'),
            ],
            alto: 110,
            media: media,
            eje: (n) => '${n.round()}',
            descripcion: tr('Mis puntos por jornada'),
          ),
        ]),
      ),
    );
  }
}
