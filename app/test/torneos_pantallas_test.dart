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
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:futbol_fantasy/core/liga_activa.dart' show prefsProvider;
import 'package:futbol_fantasy/core/theme.dart';
import 'package:futbol_fantasy/features/arbitro/arbitro_screen.dart';
import 'package:futbol_fantasy/features/torneos/torneos_screen.dart';
import 'package:futbol_fantasy/features/torneos/torneo_en_liga.dart';
import 'package:futbol_fantasy/data/repos/torneos_repo.dart';
import 'package:futbol_fantasy/features/torneos/acta_torneo.dart';
import 'package:futbol_fantasy/features/torneos/cuentas_torneo.dart';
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
            'id': 'e$i', 'nombre': n, 'division_id': i < 4 ? 'd1' : 'd2', 'liga_id': 'l$i', 'estado': 'inscrito',
            'pagado': i.isEven, 'pagado_importe': i.isEven ? 120 : (i == 1 ? 60 : 0), 'jugadores': 12, 'delegado_yo': i == 0, 'mio': i == 0, 'juego': i == 0, 'delegado': 'David',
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
      'equipo': 'e$i', 'nombre': _nombres[i], 'liga_id': 'l$i', 'pj': 9, 'g': 6 - i, 'e': 1, 'p': 2 + i, 'gf': 612 - i, 'gc': 540 + i,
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
    {'equipo_id': 'e2', 'clave': 'oriol', 'nombre': 'Oriol', 'pendientes': 1, 'motivo': 'roja', 'yo': false},
    {'equipo_id': 'e0', 'clave': 'oriol', 'nombre': 'Oriol', 'pendientes': 2, 'motivo': 'doble_amarilla', 'yo': true},
  ],
  'puedo_local': true, 'puedo_visitante': true, 'juez': true, 'revisado': true, 'juegan': [7, 8],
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

/// Lo que contesta el servidor al modo árbitro.
Map<String, dynamic> _arbitro(String deporte) => {
      'partido_id': 'm3', 'liga': 'Copa de Primavera', 'fecha': '2027-01-09T10:00:00+00:00', 'estado': 'equipos_hechos',
      'oficial': true, 'torneo': true, 'torneo_id': 't1', 'deporte': deporte, 'decide': true, 'previo_local': 0, 'previo_visitante': 0,
      'reglas': {
        'marcador': deporte == 'futbol' ? 'goles' : 'puntos', 'min_periodo': deporte == 'futbol' ? 25 : 10,
        'jugadas': [
          if (deporte != 'futbol') ...[
            {'id': 'tiro2', 'nombre': 'Canasta de 2', 'marcador': 2, 'activa': true},
            {'id': 'rebote', 'nombre': 'Rebote', 'marcador': 0, 'activa': true},
          ],
          if (deporte == 'futbol') ...[
            {'id': '_amarilla', 'nombre': 'Amarilla', 'marcador': 0, 'activa': true},
            {'id': '_portero', 'nombre': 'Portero', 'marcador': 0, 'activa': true},
          ],
          {'id': '_roja', 'nombre': deporte == 'futbol' ? 'Roja' : 'Expulsión', 'marcador': 0, 'activa': true},
        ],
      },
      'equipaciones': [
        {'nombre': 'Partit de dilluns', 'color': '#F5F5F5'},
        {'nombre': 'Los Galácticos de Poblenou', 'color': '#2F80ED'},
      ],
      'encuentros': [
        {'n': 1, 'local': 1, 'visitante': 2},
      ],
      'jugadores': [
        {'id': 'a', 'nombre': 'Tià', 'dorsal': 7, 'equipo': 1},
        {'id': 'b', 'nombre': 'Marc Rodríguez de la Fuente', 'dorsal': null, 'equipo': 2},
      ],
      'sancionados': [
        {'nombre': 'Oriol', 'equipo': 1},
      ],
      'eventos': [],
    };
final _convocados = {
  'revisado': false,
  'equipos': [
    {
      'n': 1, 'nombre': 'Partit de dilluns', 'de_liga': true,
      'jugadores': [
        {'id': 'a', 'nombre': 'Tià', 'dorsal': 7, 'va': true, 'juega': true},
        {'id': 'c', 'nombre': 'Jordi', 'dorsal': null, 'va': null, 'juega': false},
        {'id': 'd', 'nombre': 'Pau', 'dorsal': null, 'va': false, 'juega': false},
      ],
      'sancionados': ['Oriol'],
    },
    {
      'n': 2, 'nombre': 'Los Galácticos de Poblenou', 'de_liga': true,
      'jugadores': [
        {'id': 'm', 'nombre': 'Marc', 'dorsal': null, 'va': null, 'juega': true},
      ],
      'sancionados': [],
    },
  ],
};
String _deporteArbitro = 'futbol';
Map<String, dynamic> _info = {};
Map<String, dynamic> _cuentas = {};
Map<String, dynamic> _cuentasDe(String metodo, Map<String, num> importes, {bool admin = true, bool guardado = false}) => {
      'torneo': 'Copa de Primavera de Barcelona', 'equipo': 'Partit de dilluns', 'cuota': 80, 'pagado_importe': 40, 'pagado': false,
      'bote_saldo': 95.5, 'bote_ya': 0, 'admin': admin, 'metodo': metodo, 'guardado': guardado, 'aplicado_en': guardado ? '2026-12-20T10:00:00Z' : null, 'partidos': 6, 'jugados': 2,
      'jugadores': [
        for (final (i, e) in importes.entries.indexed)
          {'miembro_id': 'j$i', 'nombre': e.key, 'fijo': i.isEven, 'partidos': i, 'importe': e.value, 'ya': guardado ? e.value : 0, 'yo': i == 0},
      ],
    };
final _llamadas = <(String, Map<String, dynamic>)>[];
late SharedPreferences _prefs;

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
        prefsProvider.overrideWithValue(_prefs),
        torneoProvider.overrideWith((ref, id) async => _torneo(deporte)),
        clasificacionTorneoProvider.overrideWith((ref, d) async => _tabla),
        jugadoresTorneoProvider.overrideWith((ref, id) async => _jugadores()),
        golesPartidoTorneoProvider.overrideWith((ref, id) async => _acta),
        convocadosTorneoProvider.overrideWith((ref, id) async => _convocados),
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
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
    await Supabase.initialize(
        httpClient: MockClient((p) async {
          final f = p.url.pathSegments.last;
          _llamadas.add((f, p.body.isEmpty ? <String, dynamic>{} : (jsonDecode(p.body) as Map).cast<String, dynamic>()));
          final r = switch (f) { 'arbitro_datos' => _arbitro(_deporteArbitro), 'arbitro_anotar' => 1, 'torneo_info' => _info, 'inscribir_equipo' => 'e9', 'torneo_cuentas_equipo' => _cuentas, _ => <String, dynamic>{} };
          return http.Response.bytes(utf8.encode(jsonEncode(r)), 200, headers: {'content-type': 'application/json; charset=utf-8'}, request: p);
        }),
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
      expect(find.text('Quién juega: 7 y 8'), findsOneWidget);
      expect(find.textContaining('Acta de'), findsNothing);
      final fecha = find.text('Cambiar fecha, campo o árbitro');
      await t.ensureVisible(fecha);
      await t.tap(fecha);
      await t.pumpAndSettle();
      await _foto(t, '${deporte}_8_fecha');
      expect(find.text('Guardar fecha y campo'), findsOneWidget);
    });

    testWidgets('quién juega ($deporte)', (t) async {
      _llamadas.clear();
      await _abrir(t, deporte, const QuienJuegaScreen(partidoId: 'm3'));
      expect(find.text('Ha dicho que va'), findsOneWidget);
      expect(find.widgetWithText(CheckboxListTile, 'Oriol'), findsNothing);
      await _foto(t, '${deporte}_9_quien_juega');
      await t.tap(find.text('Jordi'));
      // 0116: no se escriben nombres a mano
      expect(find.byType(TextField), findsNothing);
      await t.tap(find.text('Confirmar quién juega'));
      await t.pumpAndSettle();
      final lista = _llamadas.where((x) => x.$1 == 'torneo_convocados_guardar').single.$2['p_lista'] as List;
      expect(lista.map((x) => x['id']).toSet(), {'a', 'c', 'm'});
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('acta única de $deporte', (t) async {
      _deporteArbitro = deporte;
      _llamadas.clear();
      await _prefs.clear();
      await _abrir(t, deporte, const ActaTorneoScreen(partidoId: 'm3'));
      final futbol = deporte == 'futbol';
      expect(find.text('Oriol'), findsNothing);
      // Sin elegir nada arriba, tocar a un jugador no hace nada
      await _foto(t, '${deporte}_f_acta_apagada');
      await t.tap(find.text('Tià'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.text('0'), findsNWidgets(2));
      // Dos tantos de Tià (el botón sigue elegido) y uno sin saber de quién
      await t.tap(find.text(futbol ? 'Gol' : 'Canasta de 2 +2'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tià'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tià'));
      await t.pumpAndSettle();
      await t.tap(find.text('No sé quién').last);
      await t.pumpAndSettle();
      await _foto(t, '${deporte}_g_acta');
      expect(find.text(futbol ? '2' : '4'), findsWidgets);
      await t.tap(find.text('MVP'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tià'));
      await t.pumpAndSettle();
      await _foto(t, '${deporte}_h_acta_mvp');
      await t.tap(find.text('Guardar el acta'));
      await t.pumpAndSettle();
      expect(_llamadas.where((x) => x.$1 == 'arbitro_enviar'), hasLength(1));
      final sub = [for (final x in _llamadas.where((x) => x.$1 == 'arbitro_anotar')) ...(x.$2['p_eventos'] as List)];
      expect(sub.where((x) => x['jugada'] == '_mvp' && x['autor_id'] == 'a'), isNotEmpty);
      expect(sub.where((x) => x['autor_id'] == null && x['equipo'] == 2), isNotEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('modo árbitro de $deporte en un torneo', (t) async {
      _deporteArbitro = deporte;
      _llamadas.clear();
      await _prefs.clear();
      await _abrir(t, deporte, const ArbitroScreen(partidoId: 'm3'));
      Future<void> toca(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      // Expulsión de un jugador: deja de salir en las listas
      await toca(find.widgetWithText(ActionChip, deporte == 'futbol' ? 'Roja' : 'Expulsión'));
      await _foto(t, '${deporte}_c_arbitro_quien');
      await toca(find.textContaining('Marc Rodríguez').last);
      expect(find.textContaining('Marc Rodríguez'), findsWidgets);
      await _foto(t, '${deporte}_d_arbitro');
      // 0116: solo los de la liga, sin escribir nombres
      await toca(find.widgetWithText(ActionChip, deporte == 'futbol' ? 'Amarilla' : 'Rebote'));
      expect(find.textContaining('Marc Rodríguez de la Fuente ·'), findsNothing);
      expect(find.textContaining('Otro jugador'), findsNothing);
      await t.tapAt(const Offset(180, 8));
      await t.pumpAndSettle();
      // Terminar: el acta única, ya rellena; decide y va 0-0 → desempate
      await toca(find.text('Terminar y repasar el acta'));
      expect(find.text('Acta del partido'), findsOneWidget);
      await toca(find.text('MVP'));
      await toca(find.text('Tià'));
      await _foto(t, '${deporte}_e_arbitro_acta');
      await toca(find.text('Guardar el acta'));
      await t.enterText(find.byType(TextField).last, '5');
      await toca(find.text('Aceptar'));
      await t.enterText(find.byType(TextField).last, '4');
      await toca(find.text('Aceptar'));
      final envio = _llamadas.where((x) => x.$1 == 'arbitro_enviar').single.$2;
      expect(envio['p_extra'], {'penaltis_local': 5, 'penaltis_visitante': 4});
      final subidos = [for (final x in _llamadas.where((x) => x.$1 == 'arbitro_anotar')) ...(x.$2['p_eventos'] as List)];
      expect(subidos.where((x) => x['jugada'] == '_mvp' && x['autor_id'] == 'a'), isNotEmpty);
      expect(subidos.where((x) => x['jugada'] == '_roja' && x['autor_id'] == 'b'), isNotEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('enlace público de $deporte', (t) async {
      await _abrir(t, deporte, const TorneoPublicoScreen(token: 'x'));
      await _foto(t, '${deporte}_a_publico');
      await _pestana(t, 'Calendario');
      await _foto(t, '${deporte}_b_publico');
      // 0130: los exentos salen en su ronda
      final ronda = find.text('Cuartos de final').last;
      await t.ensureVisible(ronda);
      await t.tap(ronda);
      await t.pumpAndSettle();
      expect(find.textContaining('Pasa directo'), findsWidgets);
      // y el calendario de un solo equipo
      await t.ensureVisible(find.text('Un equipo'));
      await t.tap(find.text('Un equipo'));
      await t.pumpAndSettle();
      expect(find.text('Próximos partidos'), findsOneWidget);
      await _foto(t, '${deporte}_c_publico_equipo');
    });
  }

  testWidgets('sancionado: aviso en lugar de Voy', (t) async {
    await _abrir(t, 'futbol', const Scaffold(body: Column(children: [SizedBox(height: 100), AvisoSancionado(motivo: 'roja', pendientes: 1)])));
    await _foto(t, 'sancionado');
    expect(find.text('Estás sancionado: no juegas este partido'), findsOneWidget);
  });

  // 0116: la organización, por equipos; cada equipo, su reparto
  testWidgets('equipos: el botón de cuentas se lee entero, también con letra grande', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _abrir(t, 'futbol', const TorneoScreen(id: 't1'));
    await _pestana(t, 'Equipos');
    await _foto(t, 'equipos_letra_grande');
    final r = t.renderObject<RenderParagraph>(find.descendant(of: find.text('Cuentas del equipo'), matching: find.byType(RichText)));
    expect(r.didExceedMaxLines, isFalse);
    expect(r.size.width, greaterThanOrEqualTo(r.getMinIntrinsicWidth(double.infinity)));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('cuentas del torneo por equipos', (t) async {
    await _abrir(t, 'futbol', const CuentasTorneoScreen(torneoId: 't1'));
    await _foto(t, 'cuentas_organizacion');
    _llamadas.clear();
    await t.tap(find.text(_nombres[1]));
    await t.pumpAndSettle();
    await _foto(t, 'cuentas_pago');
    await t.enterText(find.byType(TextField), '500');
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    expect(find.textContaining('Pon un importe entre'), findsOneWidget);
    await t.tap(find.text('Ha pagado todo'));
    await t.pumpAndSettle();
    expect(_llamadas.where((x) => x.$1 == 'torneo_equipo_pago').single.$2['p_importe'], 120);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('cuentas del equipo: el admin elige el reparto', (t) async {
    _cuentas = _cuentasDe('iguales', {'Bartomeu Casadevall i Puigdomènech': 20, 'Jordi': 20, 'Pau': 20, 'Tià': 20});
    await _abrir(t, 'futbol', const CuentasEquipoScreen(equipoId: 'e0'));
    await _foto(t, 'cuentas_equipo_iguales');
    expect(find.text('Pasar a las cuentas'), findsOneWidget);
    _llamadas.clear();
    await t.ensureVisible(find.text('Pau'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pau'));
    await t.pumpAndSettle();
    expect((_llamadas.last.$2['p_miembros'] as List).length, 3);
    _cuentas = _cuentasDe('partidos', {'Bartomeu Casadevall i Puigdomènech': 6.67, 'Jordi': 10, 'Pau': 5, 'Tià': 5});
    await t.ensureVisible(find.text('Por partido'));
    await t.pumpAndSettle();
    await t.tap(find.text('Por partido'));
    await t.pumpAndSettle();
    expect(find.textContaining('de los partidos sin jugar'), findsOneWidget);
    await _foto(t, 'cuentas_equipo_partidos');
    await t.ensureVisible(find.text('A mano'));
    await t.pumpAndSettle();
    await t.tap(find.text('A mano'));
    await t.pumpAndSettle();
    expect(find.textContaining('Por repartir'), findsOneWidget);
    // Sin cuadrar no se puede pasar a las cuentas
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Pasar a las cuentas')).onPressed, isNull);
    // Con el bote: nadie paga
    _cuentas = _cuentasDe('bote', {'Bartomeu Casadevall i Puigdomènech': 0, 'Jordi': 0, 'Pau': 0, 'Tià': 0});
    await t.ensureVisible(find.text('Con el bote'));
    await t.pumpAndSettle();
    await t.tap(find.text('Con el bote'));
    await t.pumpAndSettle();
    expect(find.text('Jordi'), findsNothing);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Pasar a las cuentas')).onPressed, isNotNull);
    await _foto(t, 'cuentas_equipo_bote');
    await t.tap(find.text('A mano'));
    await t.pumpAndSettle();
    final campos = find.byType(TextField);
    for (final (i, v) in ['30', '20,5', '29,5', ''].indexed) {
      await t.ensureVisible(campos.at(i));
      await t.pumpAndSettle();
      await t.enterText(campos.at(i), v);
    }
    await t.pumpAndSettle();
    expect(find.textContaining('cuadra'), findsOneWidget);
    await _foto(t, 'cuentas_equipo_mano');
    await t.tap(find.text('Pasar a las cuentas'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Pasar a las cuentas').last);
    await t.pumpAndSettle();
    final p = _llamadas.where((x) => x.$1 == 'torneo_reparto_aplicar').single.$2;
    expect(p['p_metodo'], 'mano');
    expect(p['p_manual'], {'j0': 30, 'j1': 20.5, 'j2': 29.5});
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('cuentas del equipo: un jugador solo mira', (t) async {
    _cuentas = _cuentasDe('iguales', {'Marc': 40, 'Jordi': 40, 'Pau': 0}, admin: false, guardado: true);
    await _abrir(t, 'futbol', const CuentasEquipoScreen(equipoId: 'e0'));
    await _foto(t, 'cuentas_equipo_jugador');
    expect(find.text('Pasar a las cuentas'), findsNothing);
    expect(find.text('Pau'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  // 0115: en un torneo solo entran ligas de la app
  testWidgets('inscribirse: con mi liga, y nunca con un nombre suelto', (t) async {
    for (final ligas in [
      <Map<String, dynamic>>[],
      [
        {'id': 'l1', 'nombre': 'Pachanga de los Jueves'},
      ],
    ]) {
      _llamadas.clear();
      _info = {
        'id': 't1', 'nombre': 'Copa de Invierno', 'deporte': 'futbol', 'tipo': 'equipos', 'cuota_equipo': 80, 'jugadores_min': 7,
        'jugadores_max': 15, 'abierta': true, 'equipos': 3, 'ya_dentro': false, 'puedo_seguir': true, 'mis_ligas': ligas,
      };
      await _abrir(
          t,
          'futbol',
          Scaffold(
              body: Consumer(
                  builder: (c, ref, _) => Center(child: FilledButton(onPressed: () => entrarConCodigo(c, ref), child: const Text('abre'))))));
      await t.tap(find.text('abre'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'ABC123');
      await t.tap(find.text('Seguir'));
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await _foto(t, 'inscribir_${ligas.length}');
      if (ligas.isEmpty) {
        expect(find.text('Crear mi liga'), findsOneWidget);
        expect(find.textContaining('Deporte del torneo'), findsNothing); // sin catálogo cargado no queda la frase a medias
      } else {
        await t.tap(find.text('Inscribir'));
        await t.pumpAndSettle();
        expect(_llamadas.where((x) => x.$1 == 'inscribir_equipo').single.$2['p_liga'], 'l1');
      }
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('personas del torneo', (t) async {
    await _abrir(t, 'futbol', const TorneoPersonasScreen(torneoId: 't1'));
    await _foto(t, 'personas');
    expect(find.text('Laura'), findsOneWidget);
  });
}
