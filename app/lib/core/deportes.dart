import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'idioma.dart';
import 'supabase.dart';
import 'utils.dart';

/// 0100: base multideporte. Cada deporte es una ficha (tabla `deportes`): formatos, cómo se gana, periodos
/// y las jugadas que se apuntan, con lo que valen en el marcador y en el Fantasy. La liga puede cambiar
/// parte de la ficha (`ligas.reglas_deporte`); [reglasDe] las mezcla igual que `reglas_deporte()` en el servidor.

class FormatoDeporte {
  FormatoDeporte(Map m)
      : id = m['id'] as String,
        nombre = m['nombre'] as String,
        jugadores = toInt(m['jugadores'], 5);
  final String id, nombre;
  final int jugadores;
}

class Jugada {
  Jugada(Map m)
      : id = m['id'] as String,
        nombre = m['nombre'] as String,
        marcador = toDouble(m['marcador']) ?? 0,
        fantasy = toDouble(m['fantasy']) ?? 0,
        activa = (m['activa'] ?? true) as bool;
  final String id, nombre;
  /// Lo que suma al marcador (una canasta, 2; un rebote, 0).
  final double marcador;
  /// Puntos Fantasy por cada una.
  final double fantasy;
  final bool activa;
}

class Deporte {
  Deporte(this.id, this.nombre, this.ficha)
      : formatos = [for (final f in (ficha['formatos'] as List? ?? const [])) FormatoDeporte(f as Map)];
  final String id, nombre;
  final Map<String, dynamic> ficha;
  final List<FormatoDeporte> formatos;

  IconData get icono => iconoDeporte(id);
}

/// Las reglas que valen en una liga: la ficha del deporte con lo que la liga haya cambiado.
class ReglasDeporte {
  ReglasDeporte(this.deporte, Map<String, dynamic> cambios)
      : _r = {...deporte.ficha, ...Map<String, dynamic>.from(cambios)..remove('jugadas')},
        jugadas = [
          for (final j in (deporte.ficha['jugadas'] as List? ?? const []))
            Jugada({...(j as Map), ...((cambios['jugadas'] as Map?)?[j['id']] as Map? ?? const {})}),
        ];
  final Deporte deporte;
  final Map<String, dynamic> _r;
  final List<Jugada> jugadas;

  /// goles · puntos · carreras
  String get unidad => (_r['unidad'] ?? 'goles') as String;
  /// marcador (por defecto) · sets · entradas
  String get tipoMarcador => (_r['marcador'] ?? 'marcador') as String;
  bool get empate => (_r['empate'] ?? true) as bool;
  String? get desempate => _r['desempate'] as String?;
  int? get periodos => _r['periodos'] == null ? null : toInt(_r['periodos']);
  int? get minPeriodo => _r['min_periodo'] == null ? null : toInt(_r['min_periodo']);
  int? get faltasEliminacion => _r['faltas_eliminacion'] == null ? null : toInt(_r['faltas_eliminacion']);
  int? get exclusionesEliminacion => _r['exclusiones_eliminacion'] == null ? null : toInt(_r['exclusiones_eliminacion']);
  int? get entradas => _r['entradas'] == null ? null : toInt(_r['entradas']);
  Map? get sets => _r['sets'] as Map?;
  bool get portero => (_r['portero'] ?? false) as bool;
  String? get formatoId => _r['formato'] as String?;
  /// 0105: posiciones del deporte (id, nombre).
  List<({String id, String nombre})> get posiciones => [
        for (final p in (_r['posiciones'] as List? ?? const []))
          (id: (p as Map)['id'] as String, nombre: p['nombre'] as String),
      ];
  String nombrePosicion(String id) => posiciones.where((p) => p.id == id).firstOrNull?.nombre ?? id;

  /// 0105: campo · pista · piscina
  String get lugar => (_r['lugar'] ?? 'campo') as String;
  /// 0105: petos · gorros · guante
  String get material => (_r['material'] ?? 'petos') as String;
  /// 0105: parte · cuarto · set · parcial · entrada
  String get periodo => (_r['periodo'] ?? 'parte') as String;

  FormatoDeporte? get formato =>
      deporte.formatos.where((f) => f.id == formatoId).firstOrNull ?? deporte.formatos.firstOrNull;
}

final deportesProvider = FutureProvider<List<Deporte>>((ref) async {
  final rows = await sb.from('deportes').select().order('orden', ascending: true);
  return [
    for (final r in rows as List)
      Deporte(r['id'] as String, r['nombre'] as String, Map<String, dynamic>.from(r['ficha'] as Map)),
  ];
});

/// Reglas de una liga (null mientras carga el catálogo).
final reglasLigaProvider = Provider.family<ReglasDeporte?, ({String deporte, Map<String, dynamic> cambios})>((ref, k) {
  final d = ref.watch(deportesProvider).valueOrNull?.where((x) => x.id == k.deporte).firstOrNull;
  return d == null ? null : ReglasDeporte(d, k.cambios);
});

IconData iconoDeporte(String id) => switch (id) {
      'futbol' => Icons.sports_soccer,
      'futbol_sala' => Icons.sports_soccer_outlined,
      'baloncesto' => Icons.sports_basketball,
      'voleibol' => Icons.sports_volleyball,
      'waterpolo' => Icons.pool,
      'futbol_americano' => Icons.sports_football,
      'beisbol' => Icons.sports_baseball,
      'balonmano' => Icons.sports_handball,
      'rugby' => Icons.sports_rugby,
      'hockey' => Icons.sports_hockey,
      'ultimate' => Icons.album_outlined,
      _ => Icons.add_circle_outline,
    };

/// Una opción de la cuadrícula «¿A qué jugáis?». El fútbol sala es fútbol con el formato de sala.
typedef OpcionDeporte = ({String clave, String deporte, String nombre, String? formato});

List<OpcionDeporte> opcionesDeporte(List<Deporte> ds) => [
      for (final d in ds) ...[
        (clave: d.id, deporte: d.id, nombre: d.nombre, formato: null),
        if (d.id == 'futbol') (clave: 'futbol_sala', deporte: 'futbol', nombre: 'Fútbol sala', formato: 'sala'),
      ],
    ];

/// Cuadrícula de 3 columnas: icono y nombre, sin subtítulos.
class CuadriculaDeportes extends ConsumerWidget {
  const CuadriculaDeportes({super.key, required this.elegida, required this.onElegir});
  final String elegida;
  final ValueChanged<OpcionDeporte> onElegir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ds = ref.watch(deportesProvider);
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return ds.when(
      loading: () => const SizedBox(height: 200, child: Center(child: CircularProgressIndicator())),
      error: (e, _) => Text(mensajeError(e)),
      data: (ds) => GridView.count(
        // En tableta y ordenador, más por fila y no más grandes
        crossAxisCount: MediaQuery.sizeOf(context).width < 600 ? 3 : 5,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: MediaQuery.sizeOf(context).width < 600 ? 0.92 : 1.05,
        children: [
          for (final o in opcionesDeporte(ds))
            Builder(builder: (context) {
              final sel = o.clave == elegida;
              return Material(
                color: sel ? cs.primary : cs.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: sel ? cs.primary : cs.outlineVariant),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => onElegir(o),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(iconoDeporte(o.clave), size: 32, color: sel ? cs.onPrimary : cs.primary),
                      const SizedBox(height: 8),
                      // Una palabra larga («Baloncesto») se encoge en vez de partirse
                      Text(tr(o.nombre),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          textScaler: MediaQuery.sizeOf(context).width < 360 ? const TextScaler.linear(0.84) : null,
                          style: t.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800, color: sel ? cs.onPrimary : null, height: 1.15)),
                    ]),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

/// Nombre del deporte [id] («Baloncesto»), sin traducir.
String nombreDeporte(WidgetRef ref, String id) =>
    (ref.watch(deportesProvider).valueOrNull ?? const <Deporte>[]).where((d) => d.id == id).firstOrNull?.nombre ?? '';
