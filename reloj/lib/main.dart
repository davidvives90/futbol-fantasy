// Pachanga Fantasy para el reloj (Wear OS): árbitro de bolsillo, lo más simple posible.
// 1) Vincular con el móvil · 2) Partido de hoy: sincronizar equipos, aviso de portero, «Iniciar»
// 3) Marcador partido en dos (blanco / color): toque = gol → bisel: goleador (o autogol) → bisel: asistencia
// 4) «Finalizar» → resumen para compartir.
import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:arbitro_core/arbitro_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

late final SharedPreferences prefs;
SupabaseClient get sb => Supabase.instance.client;
const _sistema = MethodChannel('reloj/sistema');
const _canalBisel = MethodChannel('reloj/bisel');

/// Pasos del bisel: +1 / -1 por cada clic.
final bisel = StreamController<int>.broadcast();
double _acumulado = 0;

/// 0 = toque corto · 1 = aviso largo · 2 = selección
Future<void> vibrar([int tipo = 0]) async {
  try {
    await _sistema.invokeMethod('vibrar', tipo);
  } catch (_) {
    HapticFeedback.heavyImpact();
  }
}

Future<void> pantallaEncendida(bool on) async {
  try {
    await _sistema.invokeMethod('pantallaEncendida', on);
  } catch (_) {}
}

Future<bool> compartir(String texto) async {
  try {
    return await _sistema.invokeMethod<bool>('compartir', texto) ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  _canalBisel.setMethodCallHandler((c) async {
    if (c.method != 'girar') return;
    _acumulado += (c.arguments as num).toDouble();
    while (_acumulado >= 0.9) {
      _acumulado -= 1;
      bisel.add(1);
    }
    while (_acumulado <= -0.9) {
      _acumulado += 1;
      bisel.add(-1);
    }
  });
  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    anonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
  );
  runApp(const RelojApp());
}

/// Color de la app en el reloj. El rojo queda solo para los errores.
const _acento = Color(0xFF2F80ED);
const _colorError = Color(0xFFFF5A5F);
const _gris = Color(0xFF1C1C1E);

/// Margen para la pantalla redonda: lo de las esquinas no se ve.
const _margen = EdgeInsets.symmetric(horizontal: 22, vertical: 28);

class RelojApp extends StatelessWidget {
  const RelojApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Pachanga',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: Colors.black,
          colorScheme: ColorScheme.fromSeed(seedColor: _acento, brightness: Brightness.dark, surface: Colors.black),
          visualDensity: VisualDensity.compact,
        ),
        home: const Inicio(),
      );
}

class Inicio extends StatelessWidget {
  const Inicio({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
        stream: sb.auth.onAuthStateChange,
        builder: (context, _) => sb.auth.currentSession == null ? const Vincular() : const Partidos(),
      );
}

// ---------------------------------------------------------------- Vincular

class Vincular extends StatefulWidget {
  const Vincular({super.key});

  @override
  State<Vincular> createState() => _VincularState();
}

class _VincularState extends State<Vincular> {
  final _c = TextEditingController();
  bool _cargando = false;
  String? _error;

  Future<void> _vincular() async {
    final codigo = _c.text.replaceAll(RegExp(r'\D'), '');
    if (codigo.length != 8) {
      setState(() => _error = 'El código tiene 8 cifras');
      return;
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await sb.functions.invoke('acceso', body: {'reloj': codigo});
      final m = (r.data as Map).cast<String, dynamic>();
      if (m['token'] == null) throw Exception(m['error'] ?? 'error');
      await sb.auth.verifyOTP(email: m['email'] as String, token: m['token'] as String, type: OtpType.email);
      vibrar();
    } catch (e) {
      setState(() => _error = 'Código no válido o caducado. Pide otro en el móvil.');
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListView(padding: _margen, children: [
          const Icon(Icons.sports, color: _acento, size: 28),
          const SizedBox(height: 4),
          const Text('Vincular con el móvil',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('En el móvil: Mi perfil → Vincular reloj',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.white70)),
          const SizedBox(height: 8),
          TextField(
            controller: _c,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 8,
            style: const TextStyle(fontSize: 20, letterSpacing: 3, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(hintText: '00000000', counterText: '', isDense: true),
            onSubmitted: (_) => _vincular(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: _colorError)),
            ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _cargando ? null : _vincular,
            child: _cargando
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Vincular'),
          ),
        ]),
      );
}

// ---------------------------------------------------------------- Partidos de hoy

class Partidos extends StatefulWidget {
  const Partidos({super.key});

  @override
  State<Partidos> createState() => _PartidosState();
}

class _PartidosState extends State<Partidos> {
  late Future<List<PartidoArbitrable>> _f = PartidoArbitrable.mios(sb);

  static String _hora(DateTime d) {
    const dias = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
    final hoy = DateTime.now();
    final mismo = d.year == hoy.year && d.month == hoy.month && d.day == hoy.day;
    final h = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return mismo ? 'Hoy $h' : '${dias[d.weekday - 1]} $h';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: FutureBuilder<List<PartidoArbitrable>>(
          future: _f,
          builder: (context, snap) {
            final lista = snap.data;
            return ListView(padding: _margen, children: [
              const Text('Partidos de hoy', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              if (snap.connectionState != ConnectionState.done)
                const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
              else if (snap.hasError)
                const Text('Sin conexión', textAlign: TextAlign.center, style: TextStyle(color: Colors.orangeAccent))
              else if (lista!.isEmpty)
                const Text('No hay partidos hoy con los equipos hechos.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.white70))
              else
                for (final p in lista)
                  Card(
                    color: _gris,
                    child: ListTile(
                      dense: true,
                      title: Text(p.liga, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(_hora(p.fecha)),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => Partido(partidoId: p.id)))
                          .then((_) => setState(() => _f = PartidoArbitrable.mios(sb))),
                    ),
                  ),
              TextButton.icon(
                onPressed: () => setState(() => _f = PartidoArbitrable.mios(sb)),
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('Sincronizar'),
              ),
              TextButton(
                onPressed: () async {
                  if (await _seguro(context, '¿Desvincular el reloj?')) await sb.auth.signOut();
                },
                child: const Text('Desvincular', style: TextStyle(fontSize: 12, color: Colors.white54)),
              ),
            ]);
          },
        ),
      );
}

Future<bool> _seguro(BuildContext context, String pregunta, {String si = 'Sí'}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (c) => Scaffold(
              body: Center(
                child: Padding(
                  padding: _margen,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(pregunta, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      IconButton.outlined(onPressed: () => Navigator.pop(c, false), icon: const Icon(Icons.close)),
                      const SizedBox(width: 16),
                      IconButton.filled(onPressed: () => Navigator.pop(c, true), icon: const Icon(Icons.check)),
                    ]),
                    const SizedBox(height: 4),
                    Text('No / $si', style: const TextStyle(fontSize: 10, color: Colors.white54)),
                  ]),
                ),
              ),
            ))) ==
    true;

// ---------------------------------------------------------------- Rueda (bisel)

/// Elegir con el bisel: girar para moverse, tocar (o ✓) para confirmar. Devuelve el id o null (atrás).
Future<String?> elegirConBisel(BuildContext context, String titulo, List<(String, String)> opciones) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => _Rueda(titulo: titulo, opciones: opciones)));

class _Rueda extends StatefulWidget {
  const _Rueda({required this.titulo, required this.opciones});
  final String titulo;
  final List<(String, String)> opciones;

  @override
  State<_Rueda> createState() => _RuedaState();
}

class _RuedaState extends State<_Rueda> {
  final _c = FixedExtentScrollController();
  StreamSubscription<int>? _s;
  int _sel = 0;

  @override
  void initState() {
    super.initState();
    _s = bisel.stream.listen((paso) {
      final n = (_sel + paso).clamp(0, widget.opciones.length - 1);
      if (n != _sel) _c.animateToItem(n, duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _s?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _ok() => Navigator.pop(context, widget.opciones[_sel].$1);

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          const SizedBox(height: 22),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 34),
            child: Text(widget.titulo,
                textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          Expanded(
            child: GestureDetector(
              onTap: _ok,
              child: Stack(alignment: Alignment.center, children: [
                // Franja de la opción elegida
                Container(
                  height: 38,
                  margin: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: _acento.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(19),
                    border: Border.all(color: _acento),
                  ),
                ),
                ListWheelScrollView.useDelegate(
                  controller: _c,
                  itemExtent: 38,
                  diameterRatio: 1.6,
                  perspective: 0.004,
                  physics: const FixedExtentScrollPhysics(),
                  onSelectedItemChanged: (i) {
                    setState(() => _sel = i);
                    vibrar(2);
                  },
                  childDelegate: ListWheelChildBuilderDelegate(
                    childCount: widget.opciones.length,
                    builder: (_, i) => Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        child: Text(widget.opciones[i].$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: i == _sel ? FontWeight.w800 : FontWeight.w400,
                                color: widget.opciones[i].$1.startsWith('_') ? Colors.white70 : Colors.white)),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          IconButton.filled(onPressed: _ok, icon: const Icon(Icons.check)),
          const SizedBox(height: 14),
        ]),
      );
}

// ---------------------------------------------------------------- Partido

class Partido extends StatefulWidget {
  const Partido({super.key, required this.partidoId});
  final String partidoId;

  @override
  State<Partido> createState() => _PartidoState();
}

class _PartidoState extends State<Partido> {
  late final s = SesionArbitro(sb, prefs, widget.partidoId);
  Timer? _t;
  String? _aviso;
  Timer? _tAviso;

  @override
  void initState() {
    super.initState();
    s.addListener(_cambio);
    s.cargar();
    pantallaEncendida(true);
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (s.tocaCambioPortero()) {
        vibrar(1);
        _mostrar('🧤 Cambio de portero', segundos: 6);
      }
      if (s.enMarcha) setState(() {});
      if (s.pendientes > 0 && DateTime.now().second % 15 == 0) s.sincronizar();
    });
  }

  void _cambio() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    pantallaEncendida(false);
    _t?.cancel();
    _tAviso?.cancel();
    s.removeListener(_cambio);
    s.dispose();
    super.dispose();
  }

  void _mostrar(String texto, {int segundos = 2}) {
    _tAviso?.cancel();
    setState(() => _aviso = texto);
    _tAviso = Timer(Duration(seconds: segundos), () {
      if (mounted) setState(() => _aviso = null);
    });
  }

  static String _mmss(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  /// Colores: el primer equipo en blanco y el segundo de color (el suyo, o rojo si también es claro).
  static Color _colorB(EquipoArbitro e) => Color(e.color).computeLuminance() > 0.6 ? _acento : Color(e.color);

  /// 0101, otros deportes: toque en un equipo → (si hay varias) qué jugada con el bisel → quién → asistencia.
  /// En deportes por sets, toque = punto (y, al llegar al final del set, se cierra solo).
  Future<void> _jugada(int equipo) async {
    final d = s.datos!;
    vibrar();
    if (d.porSets) {
      final ev = s.anotarJugada(equipo: equipo);
      _mostrar(s.describir(ev), segundos: 1);
      final g = s.ganadorSet();
      if (g != null) {
        s.ganarSet(g);
        vibrar(2);
        _mostrar('Set para ${d.equipo(g).nombre}');
      }
      return;
    }
    JugadaArbitro? j;
    if (d.puntuan.length > 1) {
      final r = await elegirConBisel(context, d.equipo(equipo).nombre, [
        for (final x in d.puntuan) (x.id, '+${x.valor} · ${x.nombre}'),
      ]);
      if (!mounted || r == null) return;
      j = d.jugada(r);
    } else if (d.puntuan.length == 1) {
      j = d.puntuan.first;
    }
    final r = await elegirConBisel(context, j?.nombre ?? 'Punto', [
      for (final x in d.de(equipo)) (x.id, x.etiqueta),
      ('_nose', 'No sé quién'),
    ]);
    if (!mounted) return;
    final autor = (r == null || r == '_nose') ? null : r;
    String? asis;
    if (r != null && d.jugadas.any((x) => x.id == 'asistencia')) {
      final a = await elegirConBisel(context, 'Asistencia', [
        ('_sin', 'Sin asistencia'),
        for (final x in d.de(equipo).where((x) => x.id != autor)) (x.id, x.etiqueta),
      ]);
      if (!mounted) return;
      asis = (a == null || a == '_sin') ? null : a;
    }
    final ev = s.anotarJugada(equipo: equipo, jugada: j?.id, autorId: autor, asistenteId: asis);
    vibrar();
    _mostrar('${ev.minuto == null ? '' : "${ev.minuto}' "}${s.describir(ev)}');
  }

  /// Pulsación larga en un equipo: lo que no suma (tarjetas, portero, rebotes, paradas…) → qué → quién.
  Future<void> _otra(int equipo) async {
    final d = s.datos!;
    if (d.otras.isEmpty) return;
    vibrar();
    final r = await elegirConBisel(context, d.equipo(equipo).nombre, [
      for (final x in d.otras)
        (x.id, '${switch (x.id) { '_amarilla' => '🟨 ', '_roja' => '🟥 ', '_portero' => '🧤 ', _ => '' }}${x.nombre}'),
    ]);
    if (r == null || !mounted) return;
    final j = d.jugada(r)!;
    final a = await elegirConBisel(context, j.nombre, [for (final x in d.de(equipo)) (x.id, x.etiqueta), ('_nose', 'No sé quién')]);
    if (a == null || !mounted) return;
    final ev = s.anotarJugada(equipo: equipo, jugada: j.id, autorId: a == '_nose' ? null : a);
    vibrar();
    _mostrar(a != '_nose' && j.id == '_amarilla' && s.expulsados.contains(a) ? 'Segunda amarilla:\nexpulsado' : s.describir(ev));
  }

  /// Desempate de una eliminatoria (torneo): penaltis de cada equipo con el bisel.
  Future<(int, int)?> _desempate() async {
    final d = s.datos!, e = s.actual!;
    final n = [for (var i = 0; i <= 20; i++) ('$i', '$i')];
    while (mounted) {
      final l = await elegirConBisel(context, 'Desempate\n${d.equipo(e.local).nombre}', n);
      if (l == null || !mounted) return null;
      final v = await elegirConBisel(context, 'Desempate\n${d.equipo(e.visitante).nombre}', n);
      if (v == null) return null;
      if (l != v) return (int.parse(l), int.parse(v));
    }
    return null;
  }

  Future<void> _mvp() async {
    final d = s.datos!, e = s.actual!;
    final r = await elegirConBisel(context, '¿MVP?', [
      ('_sin', 'Sin MVP'),
      for (final eq in [e.local, e.visitante])
        for (final x in d.de(eq)) ('$eq|${x.id}', x.etiqueta),
    ]);
    if (r == null || r == '_sin') return;
    s.elegirMvp(int.parse(r.substring(0, r.indexOf('|'))), r.substring(r.indexOf('|') + 1));
  }

  /// Toque en un equipo: gol. Luego bisel para el goleador (o autogol) y para la asistencia.
  Future<void> _gol(int equipo) async {
    final d = s.datos!;
    if (!d.esFutbol) return _jugada(equipo);
    final e = s.actual!;
    final rival = e.local == equipo ? e.visitante : e.local;
    vibrar();
    final r = await elegirConBisel(context, 'Gol de ${d.equipo(equipo).nombre}', [
      for (final j in d.de(equipo)) (j.id, j.etiqueta),
      ('_autogol', 'Autogol (rival)'),
      ('_nose', 'No sé quién'),
    ]);
    if (!mounted) return;
    var tipo = 'gol';
    String? autor = (r == null || r == '_nose' || r == '_autogol') ? null : r;
    if (r == '_autogol') {
      tipo = 'autogol';
      final a = await elegirConBisel(context, 'Autogol de…', [
        for (final j in d.de(rival)) (j.id, j.etiqueta),
        ('_nose', 'No sé quién'),
      ]);
      if (!mounted) return;
      autor = (a == null || a == '_nose') ? null : a;
    }
    String? asis;
    if (tipo == 'gol' && r != null) {
      final a = await elegirConBisel(context, 'Asistencia', [
        ('_sin', 'Sin asistencia'),
        for (final j in d.de(equipo).where((j) => j.id != autor)) (j.id, j.etiqueta),
      ]);
      if (!mounted) return;
      asis = (a == null || a == '_sin') ? null : a;
    }
    // Si se sale con «atrás» el gol queda apuntado igual (sin goleador): se puede deshacer
    final ev = s.anotar(equipo: equipo, tipo: tipo, autorId: autor, asistenteId: asis);
    vibrar();
    _mostrar('${ev.minuto == null ? '' : "${ev.minuto}' "}${s.describir(ev)}');
  }

  Future<void> _deshacer() async {
    final u = s.ultimo;
    if (u == null) return;
    if (await _seguro(context, 'Deshacer\n${s.describir(u)}', si: 'Deshacer')) {
      s.deshacer();
      vibrar();
    }
  }

  Future<void> _portero() async {
    final r = await elegirConBisel(context, 'Cambio de portero', [
      ('0', 'Sin aviso'),
      for (final m in const [3, 4, 5, 6, 7, 8, 10, 12, 15]) ('$m', 'Cada $m min'),
    ]);
    if (r != null) s.cambiarMinutosPortero(int.parse(r));
  }

  Future<void> _finalizar() async {
    if (!await _seguro(context, '¿Finalizar el partido?', si: 'Finalizar')) return;
    if (s.enMarcha) s.arrancarOParar();
    (int, int)? penaltis;
    if (s.datos!.torneo) {
      if (s.hayQueDesempatar) {
        penaltis = await _desempate();
        if (penaltis == null || !mounted) return;
      }
      if (s.mvp == null) await _mvp();
      if (!mounted) return;
    }
    final texto = s.resumen();
    String? error;
    try {
      await s.enviar(penaltis: penaltis);
      vibrar(1);
    } catch (e) {
      error = SesionArbitro.mensaje(e);
    }
    if (!mounted) return;
    final enviado = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => _Resumen(texto: texto, error: error, sesion: s)));
    if (mounted && (error == null || enviado == true)) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final d = s.datos;
    final e = s.actual;
    if (s.cargando) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (d == null || e == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: _margen,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(d == null ? 'Sin conexión' : 'Faltan los equipos', style: const TextStyle(fontWeight: FontWeight.w700)),
              TextButton.icon(onPressed: s.cargar, icon: const Icon(Icons.sync, size: 18), label: const Text('Sincronizar')),
            ]),
          ),
        ),
      );
    }
    return s.iniciado ? _marcador(d, e) : _previa(d, e);
  }

  /// Antes de empezar: equipos sincronizados, aviso de portero e «Iniciar partido».
  Widget _previa(DatosArbitro d, EncuentroArbitro e) => Scaffold(
        body: ListView(padding: _margen, children: [
          Text(d.liga, textAlign: TextAlign.center, maxLines: 1, style: const TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: _Chapa(nombre: d.equipo(e.local).nombre, n: d.de(e.local).length, fondo: Colors.white)),
            const SizedBox(width: 6),
            Expanded(child: _Chapa(nombre: d.equipo(e.visitante).nombre, n: d.de(e.visitante).length, fondo: _colorB(d.equipo(e.visitante)))),
          ]),
          TextButton.icon(
            onPressed: s.cargar,
            icon: const Icon(Icons.sync, size: 16),
            label: const Text('Sincronizar equipos', style: TextStyle(fontSize: 12)),
          ),
          OutlinedButton.icon(
            onPressed: _portero,
            icon: const Text('🧤'),
            label: Text(s.minutosPortero == 0 ? 'Portero: sin aviso' : 'Portero: cada ${s.minutosPortero} min',
                style: const TextStyle(fontSize: 12)),
          ),
          if (d.otras.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(d.torneo ? 'Mantén pulsado un equipo para tarjetas y portero' : 'Mantén pulsado un equipo para otras jugadas',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Colors.white70)),
            ),
          if (d.sancionados.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('No juegan (sanción): ${d.sancionados.map((x) => x.$1).join(', ')}',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Color(0xFFF0B429))),
            ),
          if (s.variosEncuentros)
            TextButton(
              onPressed: () async {
                final r = await elegirConBisel(context, 'Encuentro', [
                  for (final x in d.encuentros) ('${x.n}', '${d.equipo(x.local).nombre} – ${d.equipo(x.visitante).nombre}'),
                ]);
                if (r != null) s.elegirEncuentro(int.parse(r));
              },
              child: const Text('Cambiar encuentro', style: TextStyle(fontSize: 12)),
            ),
          const SizedBox(height: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.green.shade600, minimumSize: const Size.fromHeight(44)),
            onPressed: () {
              vibrar(1);
              s.arrancarOParar();
            },
            icon: const Icon(Icons.play_arrow),
            label: const Text('Iniciar partido', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      );

  /// Durante el partido: pantalla partida en dos, un toque = gol.
  Widget _marcador(DatosArbitro d, EncuentroArbitro e) => Scaffold(
        body: Stack(children: [
          Row(children: [
            Expanded(
              child: _Mitad(
                nombre: d.equipo(e.local).nombre,
                goles: d.porSets ? s.puntosSet(e.local) : s.goles(e.local),
                fondo: Colors.white,
                izquierda: true,
                onTap: () => _gol(e.local),
                onLongPress: d.otras.isEmpty ? null : () => _otra(e.local),
              ),
            ),
            Expanded(
              child: _Mitad(
                nombre: d.equipo(e.visitante).nombre,
                goles: d.porSets ? s.puntosSet(e.visitante) : s.goles(e.visitante),
                fondo: _colorB(d.equipo(e.visitante)),
                izquierda: false,
                onTap: () => _gol(e.visitante),
                onLongPress: d.otras.isEmpty ? null : () => _otra(e.visitante),
              ),
            ),
          ]),
          // Arriba: tiempo (toque = pausa)
          Align(
            alignment: const Alignment(0, -0.86),
            child: GestureDetector(
              onTap: () {
                vibrar();
                s.arrancarOParar();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(12)),
                child: Text(
                    '${d.porSets ? 'Sets ${s.goles(e.local)}-${s.goles(e.visitante)} · ' : ''}${s.enMarcha ? _mmss(s.tiempo) : '⏸ ${_mmss(s.tiempo)}'}',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
              ),
            ),
          ),
          // Abajo: deshacer · finalizar
          Align(
            alignment: const Alignment(0, 0.9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _BotonRedondo(icono: Icons.undo, onTap: s.ultimo == null ? null : _deshacer),
              const SizedBox(width: 10),
              _BotonRedondo(icono: Icons.flag, onTap: _finalizar, color: const Color(0xFF3A3A3C)),
            ]),
          ),
          if (s.pendientes > 0)
            const Align(alignment: Alignment(0, -0.62), child: Icon(Icons.cloud_off, size: 14, color: Colors.orangeAccent)),
          if (_aviso != null || s.enviando)
            Center(
              child: Container(
                margin: const EdgeInsets.all(26),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(color: const Color(0xF0202022), borderRadius: BorderRadius.circular(16)),
                child: s.enviando
                    ? const CircularProgressIndicator()
                    : Text(_aviso!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              ),
            ),
        ]),
      );
}

class _Chapa extends StatelessWidget {
  const _Chapa({required this.nombre, required this.n, required this.fondo});
  final String nombre;
  final int n;
  final Color fondo;

  @override
  Widget build(BuildContext context) {
    final texto = fondo.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: texto, fontSize: 11, fontWeight: FontWeight.w800)),
        Text('$n jug.', style: TextStyle(color: texto, fontSize: 10)),
      ]),
    );
  }
}

class _Mitad extends StatelessWidget {
  const _Mitad({required this.nombre, required this.goles, required this.fondo, required this.izquierda, required this.onTap, this.onLongPress});
  final VoidCallback? onLongPress;
  final String nombre;
  final int goles;
  final Color fondo;
  final bool izquierda;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final texto = fondo.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return Material(
      color: fondo,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          // El nombre y el número hacia el centro: en la pantalla redonda los bordes no se ven
          padding: EdgeInsets.only(left: izquierda ? 18 : 4, right: izquierda ? 4 : 18),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: texto, fontSize: 11, fontWeight: FontWeight.w700)),
            Text('$goles', style: TextStyle(color: texto, fontSize: 52, fontWeight: FontWeight.w900, height: 1.05)),
          ]),
        ),
      ),
    );
  }
}

class _BotonRedondo extends StatelessWidget {
  const _BotonRedondo({required this.icono, required this.onTap, this.color = const Color(0xCC000000)});
  final IconData icono;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
        color: onTap == null ? Colors.black26 : color,
        shape: const CircleBorder(side: BorderSide(color: Colors.white54)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(7), child: Icon(icono, size: 18, color: Colors.white)),
        ),
      );
}

/// Al finalizar: resumen sencillo (goles de cada uno con el minuto) para compartir.
class _Resumen extends StatelessWidget {
  const _Resumen({required this.texto, required this.error, required this.sesion});
  final String texto;
  final String? error;
  final SesionArbitro sesion;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListView(padding: _margen, children: [
          Icon(error == null ? Icons.check_circle : Icons.cloud_off, color: error == null ? Colors.greenAccent : Colors.orangeAccent, size: 26),
          Text(error == null ? 'Acta enviada' : 'Sin enviar',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          if (error != null)
            Text(error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: _colorError)),
          const SizedBox(height: 6),
          Text(texto.replaceAll('\nPachanga Fantasy', ''), style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () async {
              if (!await compartir(texto) && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Compártelo desde el móvil: partido → Modo árbitro → Compartir')));
              }
            },
            icon: const Icon(Icons.share, size: 18),
            label: const Text('Compartir'),
          ),
          if (error != null)
            TextButton(
              onPressed: () async {
                try {
                  await sesion.enviar();
                  vibrar(1);
                  if (context.mounted) Navigator.pop(context, true);
                } catch (_) {}
              },
              child: const Text('Reintentar envío'),
            ),
          TextButton(onPressed: () => Navigator.pop(context, error == null), child: const Text('Cerrar')),
        ]),
      );
}
