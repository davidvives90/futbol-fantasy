import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/celebracion.dart';
import '../../core/compartir.dart';
import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/stats_repo.dart';

/// 0071: gala de fin de temporada. temporada null = la temporada en curso.
final galaProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, ({String liga, String? temporada})>((ref, k) async {
  final r = await sb.rpc('gala_temporada', params: {'p_liga': k.liga, 'p_temporada': k.temporada});
  return Map<String, dynamic>.from(r as Map);
});

class GalaScreen extends ConsumerStatefulWidget {
  const GalaScreen({super.key, this.temporadaId});
  final String? temporadaId;

  @override
  ConsumerState<GalaScreen> createState() => _GalaScreenState();
}

class _GalaScreenState extends ConsumerState<GalaScreen> {
  final _pag = PageController();
  int _i = 0;

  @override
  void dispose() {
    _pag.dispose();
    super.dispose();
  }

  String _num(dynamic v) {
    final n = v is num ? v : num.tryParse('$v');
    if (n == null) return '';
    return n % 1 == 0 ? '${n.toInt()}' : decimal(n, 1);
  }

  String _texto(String liga, Map<String, dynamic> g, List<Map<String, dynamic>> premios) {
    final b = StringBuffer('🎉 *${trf('Gala de {liga}', {'liga': liga})}*${g['nombre'] == null ? '' : ' · ${g['nombre']}'}\n');
    b.writeln(plural(g['partidos'] as num? ?? 0, '{n} partido', '{n} partidos'));
    b.writeln();
    for (final p in premios) {
      final i = premiosInfo[p['tipo']];
      if (i == null) continue;
      b.writeln('${i.icono} ${tr(i.titulo)}: ${p['nombre']} (${tr(i.dato(p['valor'] as num?))})');
    }
    return b.toString().trimRight();
  }

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final datos = ref.watch(galaProvider((liga: mi.liga.id, temporada: widget.temporadaId)));
    return Scaffold(
      backgroundColor: const Color(0xFF14120F),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle?.copyWith(color: Colors.white),
        title: const Tx('Gala de la temporada'),
        actions: [
          if (datos.valueOrNull != null)
            IconButton(
              tooltip: tr('Compartir'),
              icon: const Icon(Icons.share_outlined),
              onPressed: () => compartirTexto(context, _texto(mi.liga.nombre, datos.value!, _premios(datos.value!))),
            ),
        ],
      ),
      body: datos.when(
        loading: () => const Cargando(),
        error: (e, _) => ErrorVista(e),
        data: (g) {
          final premios = _premios(g);
          final yo = g['yo'] == null ? null : Map<String, dynamic>.from(g['yo'] as Map);
          if ((g['partidos'] ?? 0) == 0) {
            return const Vacio('La gala aparece cuando la temporada tenga partidos cerrados', icono: Icons.celebration_outlined);
          }
          final paginas = <Widget>[
            _Pagina(
              emoji: '🎉',
              arriba: tr(g['en_curso'] == true ? 'Así va la temporada' : 'Gala de fin de temporada'),
              titulo: (g['nombre'] as String?) ?? mi.liga.nombre,
              abajo: trf('{n} partidos · desliza para ver los premios', {'n': g['partidos']}),
            ),
            for (final p in premios)
              _Pagina(
                emoji: premiosInfo[p['tipo']]?.icono ?? '🏅',
                arriba: tr(premiosInfo[p['tipo']]?.titulo ?? '${p['tipo']}'),
                titulo: '${p['nombre']}',
                abajo: tr(premiosInfo[p['tipo']]?.dato(p['valor'] as num?) ?? ''),
                yo: p['miembro_id'] != null && p['miembro_id'] == mi.yo.id,
              ),
            if (yo != null)
              _TuTemporada(yo: yo, num: _num),
          ];
          return Column(children: [
            Expanded(
              child: PageView(
                controller: _pag,
                onPageChanged: (i) {
                  setState(() => _i = i);
                  HapticFeedback.selectionClick();
                  final esPremio = i >= 1 && i <= premios.length;
                  if (esPremio && premios[i - 1]['miembro_id'] == mi.yo.id) Celebracion.confeti(context);
                  if (i == paginas.length - 1) Celebracion.confeti(context, grande: false);
                },
                children: paginas,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text('${_i + 1} / ${paginas.length}', style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                          value: (_i + 1) / paginas.length, minHeight: 5, color: Colors.white, backgroundColor: Colors.white24),
                    ),
                  ]),
                ),
                const SizedBox(width: 20),
                FilledButton(
                  onPressed: () => _i >= paginas.length - 1
                      ? Navigator.of(context).maybePop()
                      : _pag.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic),
                  child: Tx(_i >= paginas.length - 1 ? 'Cerrar' : 'Siguiente'),
                ),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  List<Map<String, dynamic>> _premios(Map<String, dynamic> g) =>
      [for (final x in (g['premios'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
}

class _Pagina extends StatelessWidget {
  const _Pagina({required this.emoji, required this.arriba, required this.titulo, required this.abajo, this.yo = false});
  final String emoji, arriba, titulo, abajo;
  final bool yo;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.4, end: 1),
          duration: const Duration(milliseconds: 600),
          curve: Curves.elasticOut,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Text(emoji, style: const TextStyle(fontSize: 84)),
        ),
        const SizedBox(height: 16),
        Text(arriba.toUpperCase(),
            textAlign: TextAlign.center,
            style: t.labelLarge?.copyWith(color: const Color(0xFFE8B64C), letterSpacing: 2, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Text(tr(titulo),
            textAlign: TextAlign.center,
            style: t.displaySmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        Text(abajo, textAlign: TextAlign.center, style: t.titleMedium?.copyWith(color: Colors.white70)),
        if (yo) ...[
          const SizedBox(height: 18),
          const Chip(label: Tx('¡Eres tú!'), avatar: Text('🥳')),
        ],
      ]),
    );
  }
}

class _TuTemporada extends StatelessWidget {
  const _TuTemporada({required this.yo, required this.num});
  final Map<String, dynamic> yo;
  final String Function(dynamic) num;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final pareja = yo['pareja'] == null ? null : Map<String, dynamic>.from(yo['pareja'] as Map);
    Widget cifra(String valor, String etiqueta) => Container(
          width: 140,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            (double.tryParse(valor.replaceAll(',', '.')) ?? 0) % 1 == 0
                ? NumeroAnimado((double.tryParse(valor.replaceAll(',', '.')) ?? 0).toInt(),
                    style: t.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w900))
                : Text(valor, style: t.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(tr(etiqueta), textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: Colors.white70)),
          ]),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        const Text('🙌', style: TextStyle(fontSize: 64)),
        const SizedBox(height: 8),
        Text(tr('Tu temporada').toUpperCase(),
            style: t.labelLarge?.copyWith(color: const Color(0xFFE8B64C), letterSpacing: 2, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(trf('Puesto {p} de {n}', {'p': yo['puesto'], 'n': yo['jugadores']}),
            style: t.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w900)),
        const SizedBox(height: 20),
        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
          cifra(num(yo['partidos']), 'Partidos'),
          cifra(num(yo['goles']), 'Goles'),
          cifra(num(yo['asistencias']), 'Asistencias'),
          cifra(num(yo['mvps']), 'MVPs'),
          cifra(num(yo['puntos_total']), 'Puntos'),
          cifra(num(yo['racha']), 'Mejor racha de victorias'),
        ]),
        if (pareja != null) ...[
          const SizedBox(height: 20),
          Text(trf('Tu pareja ideal: {n} ({p} % de victorias juntos)', {'n': pareja['nombre'], 'p': pareja['pct']}),
              textAlign: TextAlign.center, style: t.titleMedium?.copyWith(color: Colors.white)),
        ],
      ]),
    );
  }
}
