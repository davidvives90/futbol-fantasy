import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/idioma.dart';

/// 0112: un torneo habla como su deporte. Fijo aquí (y no de la tabla `deportes`) para que valga también
/// en el enlace público, sin cuenta. Los puntos Fantasy son los de `_torneo_valor()` en el servidor.
class PalabrasTorneo {
  const PalabrasTorneo(this.deporte);
  final String deporte;

  bool get _goles => const {'futbol', 'balonmano', 'hockey', 'waterpolo'}.contains(deporte);

  /// Lo que apunta un jugador: Goles · Puntos · Carreras
  String get tantos => _goles ? 'Goles' : (deporte == 'beisbol' ? 'Carreras' : 'Puntos');

  /// El marcador del partido: en voleibol son sets.
  String get marcador => deporte == 'voleibol' ? 'Sets' : tantos;
  String get ranking => _goles ? 'Goleadores' : 'Anotadores';

  /// 0130: lo que apunta el árbitro y tiene ranking propio.
  Map<String, String> get jugadasRanking => switch (deporte) {
        'baloncesto' => const {'rebote': 'Rebotes', 'triple': 'Triples', 'robo': 'Robos', 'tapon': 'Tapones', 'falta': 'Faltas', 'perdida': 'Pérdidas'},
        'voleibol' => const {'remate': 'Remates', 'ace': 'Aces', 'bloqueo': 'Bloqueos', 'defensa': 'Defensas'},
        'waterpolo' => const {
            'parada': 'Paradas',
            'penalti_parado': 'Penaltis parados',
            'exclusion_provocada': 'Exclusiones provocadas',
            'exclusion': 'Exclusiones'
          },
        'balonmano' => const {'parada': 'Paradas', 'robo': 'Robos', 'exclusion': 'Exclusiones'},
        'hockey' => const {'parada': 'Paradas'},
        'rugby' => const {'ensayo': 'Ensayos', 'conversion': 'Conversiones', 'placaje': 'Placajes'},
        'futbol_americano' => const {
            'touchdown': 'Touchdowns',
            'pase_td': 'Pases de touchdown',
            'field_goal': 'Field goals',
            'intercepcion': 'Intercepciones',
            'sack': 'Sacks',
            'placaje': 'Placajes'
          },
        'beisbol' => const {
            'hit': 'Hits',
            'home_run': 'Home runs',
            'impulsada': 'Carreras impulsadas',
            'base_bolas': 'Bases por bolas',
            'ponche': 'Ponches',
            'robo_base': 'Bases robadas'
          },
        'ultimate' => const {'defensa': 'Defensas', 'perdida': 'Pérdidas'},
        _ => const {},
      };

  bool get portero => _goles;
  bool get tarjetas => const {'futbol', 'balonmano', 'hockey', 'rugby', 'voleibol'}.contains(deporte);
  bool get empate => !const {'baloncesto', 'beisbol', 'ultimate', 'voleibol'}.contains(deporte);

  /// Con penaltis (deportes de goles) o con otro desempate.
  String get desempate => _goles ? 'Se decidió en los penaltis' : 'Se decidió en el desempate';

  IconData get icono => switch (deporte) {
        'baloncesto' => Icons.sports_basketball,
        'voleibol' => Icons.sports_volleyball,
        'balonmano' => Icons.sports_handball,
        'waterpolo' => Icons.pool,
        'futbol_americano' => Icons.sports_football,
        'beisbol' => Icons.sports_baseball,
        'rugby' => Icons.sports_rugby,
        'hockey' => Icons.sports_hockey,
        'futbol' => Icons.sports_soccer,
        _ => Icons.scoreboard_outlined,
      };

  double get fantasyTanto => switch (deporte) {
        'futbol' || 'hockey' => 3,
        'waterpolo' || 'beisbol' || 'ultimate' => 2,
        'balonmano' || 'otro' => 1,
        _ => 0.5,
      };
  int get fantasyAsistencia => deporte == 'baloncesto' || deporte == 'balonmano' ? 1 : 2;

  /// «jugar 1 · gol 3 · …» con lo que tiene este deporte.
  String get reglasFantasy {
    final v = fantasyTanto % 1 == 0 ? fantasyTanto.toStringAsFixed(0) : fantasyTanto.toString().replaceAll('.', ',');
    return [
      '${tr('Jugar')} 1',
      '${tr(_goles ? 'gol' : (deporte == 'beisbol' ? 'carrera' : 'punto'))} $v',
      '${tr('asistencia')} $fantasyAsistencia',
      'MVP 5',
      if (portero) '${tr('portería a cero')} 3',
      if (tarjetas) '${tr('amarilla')} −1',
      '${tr(tarjetas ? 'roja' : 'expulsión')} −3',
    ].join(' · ');
  }
}

String motivoSancion(String? m) => switch (m) {
      'roja' => 'roja directa',
      'doble_amarilla' => 'doble amarilla',
      _ => 'acumulación de amarillas',
    };

/// «1 partido» · «3 partidos»
String nPartidos(Object? n) => '$n' == '1' ? tr('1 partido') : trf('{n} partidos', {'n': n ?? 0});

/// Escribir un número (para marcadores altos: nadie pulsa «+» 78 veces). Null si se cancela.
Future<int?> pedirNumero(BuildContext context, String titulo, int valor, {int max = 300}) async {
  final ctrl = TextEditingController(text: '$valor')..selection = TextSelection(baseOffset: 0, extentOffset: '$valor'.length);
  final r = await showDialog<int>(
    context: context,
    builder: (c) {
      void listo() => Navigator.pop(c, (int.tryParse(ctrl.text) ?? valor).clamp(0, max));
      return AlertDialog(
        title: Text(tr(titulo)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
          textAlign: TextAlign.center,
          style: Theme.of(c).textTheme.headlineMedium,
          onSubmitted: (_) => listo(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
          FilledButton(onPressed: listo, child: const Tx('Aceptar')),
        ],
      );
    },
  );
  return r;
}

/// El número de un contador: se ve que se puede tocar para escribirlo.
class NumeroTocable extends StatelessWidget {
  const NumeroTocable({super.key, required this.titulo, required this.valor, required this.onCambio, this.max = 300, this.estilo, this.ancho = 56});
  final String titulo;
  final int valor, max;
  final ValueChanged<int> onCambio;
  final TextStyle? estilo;
  final double ancho;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '$titulo: $valor',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          final n = await pedirNumero(context, titulo, valor, max: max);
          if (n != null) onCambio(n);
        },
        child: Container(
          constraints: BoxConstraints(minWidth: ancho, minHeight: 44),
          alignment: Alignment.center,
          decoration: BoxDecoration(border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(10)),
          child: Text('$valor', style: estilo),
        ),
      ),
    );
  }
}
