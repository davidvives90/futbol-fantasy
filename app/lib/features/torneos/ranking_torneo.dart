import 'package:flutter/material.dart';

import '../../core/idioma.dart';
import '../../core/tabla_clasificacion.dart';
import '../../core/theme.dart';
import 'palabras_torneo.dart';

/// Una fila de `torneo_clasificacion` en la tabla común.
FilaTabla filaDeTorneo(Map<String, dynamic> f, {required String deporte, bool mio = false, Color? zona}) {
  int n(String k) => (f[k] as num?)?.toInt() ?? 0;
  final d = TablaDeporte.de(deporte);
  return FilaTabla(
    id: f['equipo'] as String,
    nombre: f['nombre'] as String,
    pts: d.porcentaje ? ((f['pct'] as num?) ?? 0).toStringAsFixed(0) : '${n('pts')}',
    pj: n('pj'),
    g: n('g'),
    e: n('e'),
    p: n('p'),
    gf: n('gf'),
    gc: n('gc'),
    ultimos: (f['ultimos'] as String? ?? '').split('').reversed.join(),
    antes: (f['antes'] as num?)?.toInt(),
    mio: mio,
    zona: zona,
    escudo: EscudoIniciales(f['nombre'] as String),
  );
}

/// Los rankings de jugadores de un torneo, con lo propio de cada deporte. Igual dentro que en el enlace público
/// (donde no salen los sancionados).
class RankingTorneo extends StatefulWidget {
  const RankingTorneo({super.key, required this.jugadores, required this.deporte, this.publico = false});
  final List<Map<String, dynamic>> jugadores;
  final String deporte;
  final bool publico;

  @override
  State<RankingTorneo> createState() => _RankingTorneoState();
}

class _RankingTorneoState extends State<RankingTorneo> {
  String _vista = 'goles';
  bool _todos = false;

  @override
  Widget build(BuildContext context) {
    final js = widget.jugadores;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
        if (js.isEmpty) {
          return ListView(children: [
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                  tr('Aún no hay actas. Las apuntan el árbitro, la organización o el delegado de cada equipo desde cada partido del calendario.'),
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ),
          ]);
        }
        final pal = PalabrasTorneo(widget.deporte);
        num n(Map<String, dynamic> j, String k) => (j[k] as num?) ?? 0;
        num jugada(Map<String, dynamic> j, String k) => ((j['jugadas'] as Map?)?[k] as num?) ?? 0;
        String porPartido(num v, Map<String, dynamic> j) => trf('{n} por partido',
            {'n': (v / (n(j, 'partidos') == 0 ? 1 : n(j, 'partidos'))).toStringAsFixed(1).replaceAll('.', ',')});
        double media(Map<String, dynamic> j) => n(j, 'porteria_gc') / n(j, 'porteria_pj');
        final vistas = <String, (String, List<Map<String, dynamic>>, String Function(Map<String, dynamic>))>{
          'goles': (pal.tantos, [...js.where((j) => n(j, 'goles') > 0)], (j) => '${j['goles']}'),
          'asistencias': (
            'Asist.',
            [...js.where((j) => n(j, 'asistencias') > 0)]..sort((a, b) => n(b, 'asistencias').compareTo(n(a, 'asistencias'))),
            (j) => '${j['asistencias']}'
          ),
          for (final e in pal.jugadasRanking.entries)
            'j:${e.key}': (
              e.value,
              [...js.where((j) => jugada(j, e.key) > 0)]..sort((a, b) => jugada(b, e.key).compareTo(jugada(a, e.key))),
              (j) => '${jugada(j, e.key)}'
            ),
          'mvp': ('MVP', [...js.where((j) => n(j, 'mvp') > 0)]..sort((a, b) => n(b, 'mvp').compareTo(n(a, 'mvp'))), (j) => '${j['mvp']}'),
          if (pal.portero) 'porteria': (
            'Portería',
            [...js.where((j) => n(j, 'porteria_pj') > 0)]
              ..sort((a, b) {
                final c = media(a).compareTo(media(b));
                return c != 0 ? c : n(b, 'porteria_pj').compareTo(n(a, 'porteria_pj'));
              }),
            (j) => trf('{n} / partido', {'n': media(j).toStringAsFixed(1).replaceAll('.', ',')})
          ),
          'tarjetas': (
            pal.tarjetas ? 'Tarjetas' : 'Expulsiones',
            [...js.where((j) => n(j, 'amarillas') + n(j, 'rojas') > 0)]
              ..sort((a, b) => (n(b, 'rojas') * 3 + n(b, 'amarillas')).compareTo(n(a, 'rojas') * 3 + n(a, 'amarillas'))),
            (j) => pal.tarjetas ? '🟨 ${j['amarillas']}${n(j, 'rojas') > 0 ? '  🟥 ${j['rojas']}' : ''}' : '${j['rojas']}'
          ),
          if (!widget.publico) 'sancion': (
            'Sancionados',
            [...js.where((j) => n(j, 'sancion') > 0)],
            (j) => nPartidos(j['sancion'])
          ),
        };
        final (_, lista, valor) = vistas[_vista]!;
        return ListView(padding: const EdgeInsets.only(bottom: 48), children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(children: [
              for (final e in vistas.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(tr(e.value.$1)),
                    selected: _vista == e.key,
                    onSelected: (_) => setState(() {
                      _vista = e.key;
                      _todos = false;
                    }),
                  ),
                ),
            ]),
          ),
          if (_vista == 'porteria')
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(tr('Goles en contra por partido de quien estuvo de portero en el acta.'),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          if (_vista == 'sancion')
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(tr('Partidos que les quedan por cumplir. Se cuentan solos con las tarjetas de las actas.'),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          if (_vista.startsWith('j:'))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(tr('Lo que se apunta con el modo árbitro.'), style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          if (lista.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(tr(_vista == 'sancion' ? 'Nadie tiene sanciones pendientes' : 'Aún no hay datos'),
                  textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            )
          else
            Card(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(children: [
                for (final (i, j) in lista.take(_todos ? lista.length : 10).indexed)
                  ListTile(
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: i == 0 && _vista != 'sancion' && _vista != 'tarjetas' ? AppTheme.oro : cs.surfaceContainerHighest,
                      child: Text('${i + 1}',
                          style: t.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: i == 0 && _vista != 'sancion' && _vista != 'tarjetas' ? AppTheme.sobreOro : null)),
                    ),
                    title: Text(j['nombre'] as String, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                    subtitle: Text([
                      j['equipo'] as String,
                      if (_vista == 'sancion') tr(motivoSancion(j['sancion_motivo'] as String?))
                      else if (_vista == 'porteria') nPartidos(j['porteria_pj'])
                      else nPartidos(j['partidos']),
                    ].join(' · ')),
                    trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(valor(j), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      if (_vista == 'goles' || _vista == 'asistencias' || _vista.startsWith('j:'))
                        Text(porPartido(_vista.startsWith('j:') ? jugada(j, _vista.substring(2)) : n(j, _vista), j),
                            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    ]),
                  ),
                if (lista.length > 10) TextButton(onPressed: () => setState(() => _todos = !_todos), child: Tx(_todos ? 'Ver menos' : 'Ver todos')),
              ]),
            ),
        ]);
  }
}

