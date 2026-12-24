// Monta las pantallas de torneo en un móvil pequeño y recorre pestañas y hojas: cualquier desbordamiento
// o excepción de pintado hace fallar la prueba. Con CAPTURAS=1 escribe las imágenes en el registro.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:futbol_fantasy/core/theme.dart';
import 'package:futbol_fantasy/data/repos/torneos_repo.dart';
import 'package:futbol_fantasy/features/torneos/palabras_torneo.dart';
import 'package:futbol_fantasy/features/torneos/torneo_personas.dart';
import 'package:futbol_fantasy/features/torneos/torneo_publico_screen.dart';
import 'package:futbol_fantasy/features/torneos/torneo_screen.dart';

Map<String, dynamic> _partido(String id, String l, String v,
        {int j = 1, String fase = 'liga', int? ronda, int? llave, int? gl, int? gv}) =>
    {
      'id': id, 'jornada': j, 'fase': fase, 'ronda': ronda, 'llave': llave, 'vuelta': false, 'division_id': 'd1',
      'local': l, 'visitante': v, 'fecha_hora': '2027-01-09T10:00:00+00:00', 'campo': 'Polideportivo Municipal La Salle 2',
      'goles_local': gl, 'goles_visitante': gv, 'penaltis_local': null, 'penaltis_visitante': null,
      'tarjetas_local': 1, 'tarjetas_visitante': 0, 'arbitro': 'p1', 'arbitro_nombre': 'Francisco Javier', 'puedo_resultado': true,
    };

const _nombres = ['Partit de dilluns', 'Los Galácticos de Poblenou', 'Sants FC', 'Atlètic Gràcia', 'Gòtic', 'Poble Sec'];

Map<String, dynamic> _torneo(String deporte) => {
      'torneo': {
        'id': 't1', 'nombre': 'Copa de Primavera de Barcelona', 'deporte': deporte, 'estado': 'en_curso', 'formato': 'liga',
        'organizo': true, 'principal': true, 'rol': 'organizador', 'juez': true, 'codigo': '7F3A2C', 'codigo_staff': 'K7Q2MD4X',
        'token_publico': 'abcdef1234', 'publico': true, 'espectadores': true, 'organizador_nombre': 'David', 'cuota_equipo': 120,
        'jugadores_min': 5, 'jugadores_max': 20, 'playoff_ida_vuelta': false, 'playoff_tercer': false, 'fantasy': true,
        'sancion_roja': 1, 'amarillas_ciclo': 3, 'desempates': ['directo', 'diferencia', 'goles_favor', 'juego_limpio'],
      },
      'personas': [
        {'perfil': 'p1', 'rol': 'arbitro', 'nombre': 'Francisco Javier', 'yo': false, 'partidos': 6},
        {'perfil': 'p2', 'rol': 'coorganizador', 'nombre': 'Laura', 'yo': false, 'partidos': 0},
        {'perfil': 'p3', 'rol': 'espectador', 'nombre': 'Marta', 'yo': false, 'partidos': 0},
      ],
      'divisiones': [
        {'id': 'd1', 'nombre': 'Primera', 'orden': 1, 'suben': 0, 'bajan': 1, 'promocion': 1},
        {'id': 'd2', 'nombre': 'Segunda', 'orden': 2, 'suben': 1, 'bajan': 0, 'promocion': 0},
      ],
      'equipos': [
        for (final (i, n) in _nombres.indexed)
          {
            'id': 'e$i', 'nombre': n, 'division_id': i < 4 ? 'd1' : 'd2', 'liga_id': i == 0 ? 'l1' : null, 'estado': 'inscrito',
            'pagado': i.isEven, 'jugadores': 12, 'delegado_yo': i == 0, 'mio': i == 0, 'juego': i == 0, 'delegado': 'David',
          },
      ],
      'partidos': [
        _partido('m1', 'e0', 'e1', gl: deporte == 'futbol' ? 3 : 78, gv: deporte == 'futbol' ? 2 : 65),
        _partido('m2', 'e2', 'e3', gl: 1, gv: 0),
        _partido('m3', 'e0', 'e2', j: 2),
        _partido('m4', 'e2', 'e0', j: 9, fase: 'playoff', ronda: 8, llave: 2, gl: 1, gv: 0),
        _partido('m5', 'e3', 'e1', j: 9, fase: 'playoff', ronda: 8, llave: 3),
        _partido('m6', 'e4', 'e3', j: 9, fase: 'promocion', ronda: 1, llave: 1),
      ],
      'exentos': [
        {'ronda': 8, 'llave': 1, 'equipo': 'e1'},
        {'ronda': 8, 'llave': 4, 'equipo': 'e0'},
      ],
      'asistencia': [
        {'partido': 'm3', 'equipo': 'e0', 'van': 8, 'no_van': 2, 'mi': true},
      ],
    };

final _tabla = [
  for (final i in [0, 1, 2, 3])
    {
      'equipo': 'e$i', 'nombre': _nombres[i], 'liga_id': null, 'pj': 9, 'g': 6 - i, 'e': 1, 'p': 2 + i, 'gf': 612 - i, 'gc': 540 + i,
      'dif': 72 - i, 'pts': 19 - 3 * i, 'tarjetas': i, 'ultimos': 'GGEPG',
    },
];

List<Map<String, dynamic>> _jugadores() => [
      for (final (i, n) in ['Tià', 'Marc Rodríguez de la Fuente', 'Oriol', 'Gus'].indexed)
        {
          'nombre': n, 'equipo': _nombres[i], 'equipo_id': 'e$i', 'goles': 14 - i, 'asistencias': i, 'partidos': 9, 'amarillas': i,
          'rojas': i == 2 ? 1 : 0, 'mvp': 3 - i, 'porteria_pj': i == 3 ? 9 : 0, 'porteria_gc': i == 3 ? 11 : 0,
          'sancion': i == 2 ? 1 : 0, 'sancion_motivo': i == 2 ? 'roja' : null,
        },
    ];

final _fantasy = {
  'activo': true, 'presupuesto': 40, 'max': 5, 'grupo': 'Partit de dilluns',
  'mi_equipo': [
    {'equipo_id': 'e0', 'clave': 'a', 'nombre': 'Tià', 'capitan': true, 'equipo': 'Partit de dilluns', 'precio': 12, 'puntos_torneo': 40, 'mis_puntos': 24},
    {'equipo_id': 'e1', 'clave': 'b', 'nombre': 'Marc Rodríguez de la Fuente', 'capitan': false, 'equipo': _nombres[1], 'precio': 9, 'puntos_torneo': 31, 'mis_puntos': 9},
  ],
  'ranking': [
    {'perfil': 'p1', 'nombre': 'Carles', 'puntos': 41, 'grupo': 'Partit de dilluns', 'yo': false},
    {'perfil': 'p2', 'nombre': 'David', 'puntos': 33, 'grupo': 'Partit de dilluns', 'yo': true},
    {'perfil': 'p3', 'nombre': 'Marta', 'puntos': 12, 'grupo': 'Espectadores', 'yo': false},
  ],
  'mercado': [
    {'equipo_id': 'e2', 'equipo': 'Sants FC', 'clave': 'c', 'nombre': 'Oriol', 'puntos': 28, 'partidos': 9, 'precio': 7},
    {'equipo_id': 'e0', 'equipo': 'Partit de dilluns', 'clave': 'a', 'nombre': 'Tià', 'puntos': 40, 'partidos': 9, 'precio': 12},
  ],
};

final _acta = {
  'filas': [
    {'equipo_id': 'e0', 'miembro_id': null, 'nombre': 'Tià', 'goles': 2, 'asistencias': 1, 'amarillas': 1, 'roja': false, 'mvp': true, 'portero': false},
    {'equipo_id': 'e1', 'miembro_id': null, 'nombre': 'Marc Rodríguez de la Fuente', 'goles': 23, 'asistencias': 0, 'amarillas': 0, 'roja': true, 'mvp': false, 'portero': true},
  ],
  'sancionados': [
    {'equipo_id': 'e2', 'nombre': 'Oriol', 'pendientes': 1, 'motivo': 'roja'},
  ],
  'puedo_local': true, 'puedo_visitante': true, 'juez': true,
};

Map<String, dynamic> _publico(String deporte) {
  final d = _torneo(deporte);
  return {
    'torneo': d['torneo'],
    'divisiones': [
      {...(d['divisiones'] as List).first as Map, 'clasificacion': _tabla},
    ],
    'equipos': d['equipos'], 'partidos': d['partidos'], 'exentos': d['exentos'], 'jugadores': _jugadores(),
  };
}

final _raiz = GlobalKey();
late ThemeData _tema;

Future<void> _foto(WidgetTester t, String nombre) async {
  if (Platform.environment['CAPTURAS'] != '1') return;
  await t.runAsync(() async {
    final b = _raiz.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final datos = await img.toByteData(format: ui.ImageByteFormat.png);
    // En el registro (se decodifica al revisar): así no hace falta guardar nada en el repositorio
    // ignore: avoid_print
    print('CAPTURA|$nombre|${base64Encode(datos!.buffer.asUint8List())}');
  });
}

Future<void> _abrir(WidgetTester t, String deporte, Widget pantalla) async {
  t.view.physicalSize = const Size(360, 640);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
    key: _raiz,
    child: ProviderScope(
      overrides: [
        torneoProvider.overrideWith((ref, id) async => _torneo(deporte)),
        clasificacionTorneoProvider.overrideWith((ref, d) async => _tabla),
        jugadoresTorneoProvider.overrideWith((ref, id) async => _jugadores()),
        golesPartidoTorneoProvider.overrideWith((ref, id) async => _acta),
        fantasyTorneoProvider.overrideWith((ref, id) async => _fantasy),
        torneoPublicoProvider.overrideWith((ref, x) async => _publico(deporte)),
      ],
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: _tema, home: pantalla),
    ),
  ));
  await t.pumpAndSettle();
}

Future<void> _pestana(WidgetTester t, String nombre) async {
  final f = find.widgetWithText(Tab, nombre);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _letras() async {
  final raiz = Platform.environment['FLUTTER_ROOT'];
  if (raiz == null) return;
  final dir = '$raiz/bin/cache/artifacts/material_fonts';
  for (final (familia, archivos) in [
    ('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']),
    ('MaterialIcons', ['MaterialIcons-Regular.otf']),
  ]) {
    final c = FontLoader(familia);
    for (final a in archivos) {
      final f = File('$dir/$a');
      if (f.existsSync()) c.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await c.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // La letra Inter se descarga de verdad (una vez), para que las medidas sean las del móvil
    HttpOverrides.global = null;
    await initializeDateFormatting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'), (m) async => m.method == 'getAll' ? <String, Object>{} : true);
    await Supabase.initialize(
        url: 'http://localhost',
        anonKey: 'x',
        authOptions: const FlutterAuthClientOptions(
            localStorage: EmptyLocalStorage(), detectSessionInUri: false, autoRefreshToken: false));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
    _tema = AppTheme.claro();
    await GoogleFonts.pendingFonts();
    await _letras();
  });

  for (final deporte in ['futbol', 'baloncesto']) {
    testWidgets('torneo de $deporte en móvil pequeño', (t) async {
      await _abrir(t, deporte, const TorneoScreen(id: 't1'));
      await _foto(t, '${deporte}_1_clasificacion');
      await t.tap(find.widgetWithText(ChoiceChip, 'Playoffs').first, warnIfMissed: false);
      await t.pumpAndSettle();
      await _foto(t, '${deporte}_2_cuadro');
      await _pestana(t, 'Calendario');
      await _foto(t, '${deporte}_3_calendario');
      await _pestana(t, 'Jugadores');
      expect(find.text(deporte == 'futbol' ? 'Goles' : 'Puntos'), findsWidgets);
      expect(find.text('Portería'), deporte == 'futbol' ? findsOneWidget : findsNothing);
      await _foto(t, '${deporte}_4_jugadores');
      await _pestana(t, 'Equipos');
      await _foto(t, '${deporte}_5_equipos');
      await _pestana(t, 'Fantasy');
      await _foto(t, '${deporte}_6_fantasy');
    });

    testWidgets('partido, resultado y acta de $deporte', (t) async {
      await _abrir(t, deporte, const TorneoScreen(id: 't1'));
      await _pestana(t, 'Calendario');
      final partido = find.text('Poble Sec').evaluate().isEmpty ? find.text('Sants FC') : find.text('Poble Sec');
      await t.ensureVisible(partido.first);
      await t.tap(partido.first, warnIfMissed: false);
      await t.pumpAndSettle();
      await _foto(t, '${deporte}_7_partido');
      final resultado = find.text('Resultado, fecha y campo');
      expect(resultado, findsOneWidget);
      await t.ensureVisible(resultado);
      await t.tap(resultado);
      await t.pumpAndSettle();
      await _foto(t, '${deporte}_8_resultado');
      expect(find.text('Guardar resultado'), findsOneWidget);
    });

    testWidgets('acta de $deporte', (t) async {
      TorneosRepo.plantilla = (_) async => [
            for (final n in ['Tià', 'Marc Rodríguez de la Fuente', 'Oriol']) {'miembro_id': null, 'nombre': n},
          ];
      await _abrir(t, deporte, const TorneoScreen(id: 't1'));
      await _pestana(t, 'Calendario');
      await t.ensureVisible(find.text('Poble Sec').evaluate().isEmpty ? find.text('Sants FC').first : find.text('Poble Sec').first);
      await t.tap(find.text('Sants FC').first, warnIfMissed: false);
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Acta de').first);
      await t.pumpAndSettle();
      await _foto(t, '${deporte}_9_acta');
      expect(find.text('Guardar el acta'), findsOneWidget);
      expect(find.text('Portero'), deporte == 'futbol' ? findsWidgets : findsNothing);
      // Escribir un número alto
      await t.tap(find.byType(NumeroTocable).first);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, '78');
      await t.tap(find.text('Aceptar'));
      await t.pumpAndSettle();
      expect(find.text('78'), findsOneWidget);
    });

    testWidgets('enlace público de $deporte', (t) async {
      await _abrir(t, deporte, const TorneoPublicoScreen(token: 'x'));
      await _foto(t, '${deporte}_a_publico');
      await _pestana(t, 'Partidos');
      expect(find.textContaining('Pasa directo'), findsWidgets);
      await _foto(t, '${deporte}_b_publico');
    });
  }

  testWidgets('personas del torneo', (t) async {
    await _abrir(t, 'futbol', const TorneoPersonasScreen(torneoId: 't1'));
    await _foto(t, 'personas');
    expect(find.text('Laura'), findsOneWidget);
  });
}
