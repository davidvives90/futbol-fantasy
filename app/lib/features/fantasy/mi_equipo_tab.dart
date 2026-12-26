import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/providers.dart';
import 'alineacion_lista.dart';
import 'fantasy_providers.dart';
import 'widgets_fantasy.dart';
import 'tarjetas_jugador.dart';
import '../../core/avatar.dart';
import '../../data/repos/fantasy_repo.dart';
import '../../core/supabase.dart';
import '../../core/graficas.dart';
import '../../core/info.dart';
import '../../core/guias.dart';
import '../../core/deportes.dart';


/// Saldo, plantilla (fichas propias + la recibida en cesión) y alineación del próximo partido.
class MiEquipoTab extends ConsumerWidget {
  const MiEquipoTab({super.key, required this.mi});
  final MiLiga mi;

  LigaMiembro get _k => (ligaId: mi.liga.id, miembroId: mi.yo.id);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = _k;
    final resumen = ref.watch(resumenFantasyProvider(mi.liga.id)).valueOrNull ?? const <String, ResumenFantasy>{};
    final manager = ref.watch(miManagerProvider(k));
    // La primera visita crea el mánager (y puede arrancar el Fantasy): hay que volver a mirar el mercado
    ref.listen(miManagerProvider(k), (antes, ahora) {
      if (antes?.isLoading == true && ahora.hasValue) {
        ref.invalidate(mercadoAbiertoProvider(mi.liga.id));
        ref.invalidate(mercadoProvider(mi.liga.id));
      }
    });
    final plantilla = ref.watch(miPlantillaProvider(k));
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    final abierto = ref.watch(mercadoAbiertoProvider(mi.liga.id)).valueOrNull ?? false;
    final proximo = ref.watch(proximoPartidoProvider(mi.liga.id));
    final params = mi.liga.fantasy;
    final t = Theme.of(context).textTheme;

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
    final recibida = lista.where((j) => j.cedidaAMi).toList();
    final valor = propias.fold<double>(0, (s, j) => s + j.precio);

    return RefreshIndicator(
      onRefresh: () async {
        refrescarFantasy(ref, k);
        ref.invalidate(partidosProvider(mi.liga.id));
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
        const ConsejoUnaVez('fantasy_equipo', 'Aquí está tu equipo: elige titulares y banquillo antes de cada partido. Tus puntos de la jornada salen arriba en grande.'),
        // 0100: cabecera premium: puntos de la temporada, la última jornada, saldo y valor
        _Cabecera(m: m, valor: valor, ultima: ref.watch(_ultimaJornadaProvider(k)).valueOrNull),
        _MisJornadas(k: k),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
          child: Row(children: [
            Text(trf('Plantilla ({a}/{b})', {'a': propias.length, 'b': params.maxPlantilla}), style: t.titleMedium),
            const Spacer(),
            PopupMenuButton<(String, String)>(
              tooltip: tr('Ayuda del Fantasy'),
              icon: const Icon(Icons.help_outline),
              onSelected: (a) => mostrarAyuda(context, a),
              itemBuilder: (_) => [
                const PopupMenuItem(value: Ayuda.alineacion, child: Tx('Alineación')),
                PopupMenuItem(value: Ayuda.clausula, child: Tx('Cláusula')),
                if (mi.liga.fantasy.cesionesActivas) const PopupMenuItem(value: Ayuda.cesion, child: Tx('Cesión')),
                PopupMenuItem(value: Ayuda.valorMercado, child: Tx('Valor de mercado')),
                PopupMenuItem(value: Ayuda.fichas, child: Tx('Copias de cada jugador')),
                PopupMenuItem(value: Ayuda.rolesBonus, child: Tx('Bonus por rol')),
                PopupMenuItem(value: Ayuda.multiplicadorInvitado, child: Tx('Invitados')),
              ],
            ),
            if (!abierto) const Chip(avatar: Icon(Icons.lock_clock, size: 16), label: Tx('Mercado cerrado')),
          ]),
        ),
        if (propias.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Tx('Aún no tienes jugadores. Ficha en la pestaña Mercado.'),
          ),
        // 0100: la plantilla con fotos sobre el césped; el número dorado son sus puntos del último partido.
        // Toca a un jugador para ver su ficha (estadísticas, gráficas, cláusula, vender…).
        if (propias.isNotEmpty)
          _Campo(
            deporte: mi.liga.deporte,
            reglas: ref.watch(reglasLigaProvider((deporte: mi.liga.deporte, cambios: mi.liga.reglasDeporte))),
            jugadores: [
              for (final j in propias)
                (
                  miembro: miembros[j.jugadorId],
                  id: j.jugadorId,
                  precio: j.precio,
                  ultimos: resumen[j.jugadorId]?.ultimos.firstOrNull?.total,
                  nota: [
                    if (j.protegida) tr('protegida'),
                    if (j.cedidaAOtro) tr('cedida'),
                    if (j.noHabitual) tr('invitado'),
                  ].join(' · '),
                ),
            ],
          ),
        if (recibida.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Tx('Cedido a ti esta jornada (plaza extra)', style: t.titleMedium),
          ),
          for (final j in recibida)
            Card(
              child: ListTile(
                leading: AvatarMiembro(miembros[j.jugadorId]),
                title: Row(children: [
                  Flexible(child: Text(miembros[j.jugadorId]?.nombre ?? '…', overflow: TextOverflow.ellipsis)),
                  if (j.noHabitual) ...[const SizedBox(width: 6), InsigniaNoHabitual(bonus: params.bonusNoHabitual)],
                ]),
                subtitle: const Tx('Solo para alinearlo en el próximo partido; luego vuelve a su dueño.'),
                trailing: Text(millones(j.precio), style: t.titleSmall),
                onTap: () => context.push('/fantasy/jugador/${j.jugadorId}'),
              ),
            ),
        ],
        const SizedBox(height: 16),
        if (proximo == null)
          const Card(child: ListTile(leading: Icon(Icons.event_busy), title: Tx('No hay ningún partido convocado para alinear.')))
        else
          AlineacionLista(mi: mi, partido: proximo, plantilla: lista),
      ]),
    );
  }
}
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
  const _Cabecera({required this.m, required this.valor, this.ultima});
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
        Text(tr('Puntos de la temporada').toUpperCase(),
            style: t.labelMedium?.copyWith(color: suave, letterSpacing: 0.8, fontWeight: FontWeight.w700)),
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

typedef _JugadorCampo = ({Miembro? miembro, String id, double precio, double? ultimos, String nota});

/// La plantilla con fotos sobre un césped sencillo, en filas de 3.
class _Campo extends StatelessWidget {
  const _Campo({required this.jugadores, this.deporte = 'futbol', this.reglas});
  final List<_JugadorCampo> jugadores;

  /// 0105: cada deporte con su superficie (césped, parqué, pista, piscina) y, fuera del fútbol,
  /// la posición del jugador bajo su nombre.
  final String deporte;
  final ReglasDeporte? reglas;

  Color get _fondo => switch (deporte) {
        'baloncesto' => const Color(0xFF8A5A2B),
        'voleibol' || 'balonmano' => const Color(0xFF2C5A8C),
        'waterpolo' => const Color(0xFF1B6C94),
        'hockey' => const Color(0xFF2F4F6F),
        _ => const Color(0xFF1F5A3A),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 10),
      decoration: BoxDecoration(
        color: _fondo,
        borderRadius: BorderRadius.circular(24),
      ),
      child: CustomPaint(
        painter: _LineasCampo(deporte),
        child: Wrap(
          alignment: WrapAlignment.center,
          runSpacing: 14,
          children: [
            for (final j in jugadores)
              SizedBox(
                width: 104,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => context.push('/fantasy/jugador/${j.id}'),
                  child: Column(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: AvatarMiembro(j.miembro, radio: 30),
                      ),
                      if (j.ultimos != null)
                        Positioned(
                          right: -8,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: cs.tertiary, borderRadius: BorderRadius.circular(12)),
                            child: Text(j.ultimos!.toStringAsFixed(j.ultimos! % 1 == 0 ? 0 : 1),
                                style: t.labelMedium?.copyWith(color: cs.onTertiary, fontWeight: FontWeight.w800)),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 6),
                    Text(j.miembro?.nombre.split(' ').first ?? '…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                    if (deporte != 'futbol' && reglas != null && (j.miembro?.posiciones.isNotEmpty ?? false))
                      Text(tr(reglas!.nombrePosicion(j.miembro!.posiciones.first)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                    Text(millones(j.precio), style: t.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
                    if (j.nota.isNotEmpty)
                      Text(j.nota,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.7))),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LineasCampo extends CustomPainter {
  _LineasCampo([this.deporte = 'futbol']);
  final String deporte;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final w = size.width, h = size.height;
    switch (deporte) {
      case 'baloncesto':
        // Media pista: zona, tiro libre y línea de triple
        final zona = Rect.fromLTWH(w * 0.34, 0, w * 0.32, h * 0.36);
        canvas.drawRect(zona, p);
        canvas.drawCircle(Offset(w / 2, h * 0.36), w * 0.1, p);
        canvas.drawArc(Rect.fromCenter(center: Offset(w / 2, 0), width: w * 0.86, height: h * 1.1), 0, 3.1416, false, p);
      case 'voleibol':
        // La red en medio y las líneas de 3 metros
        canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), p..strokeWidth = 3);
        p.strokeWidth = 1.5;
        canvas.drawLine(Offset(0, h * 0.33), Offset(w, h * 0.33), p);
        canvas.drawLine(Offset(0, h * 0.67), Offset(w, h * 0.67), p);
      case 'waterpolo':
        // Calles de la piscina
        for (var i = 1; i < 4; i++) {
          canvas.drawLine(Offset(0, h * i / 4), Offset(w, h * i / 4), p);
        }
      default:
        canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), p);
        canvas.drawCircle(Offset(w / 2, h / 2), size.shortestSide * 0.16, p);
    }
  }

  @override
  bool shouldRepaint(covariant _LineasCampo oldDelegate) => oldDelegate.deporte != deporte;
}

extension on String {
  String? get ifEmptyNull => isEmpty ? null : this;
}
