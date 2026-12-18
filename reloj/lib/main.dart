// Pachanga Fantasy para el reloj (Wear OS): modo árbitro.
// 1) Vincular con el código que da el móvil · 2) Elegir el partido de hoy · 3) Marcador: un toque = gol.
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

Future<void> vibrar({bool largo = false}) async {
  try {
    await _sistema.invokeMethod('vibrar', largo);
  } catch (_) {
    HapticFeedback.heavyImpact();
  }
}

Future<void> pantallaEncendida(bool on) async {
  try {
    await _sistema.invokeMethod('pantallaEncendida', on);
  } catch (_) {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    anonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
  );
  runApp(const RelojApp());
}

const _rojo = Color(0xFFE2162A);

class RelojApp extends StatelessWidget {
  const RelojApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Pachanga',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: Colors.black,
          colorScheme: ColorScheme.fromSeed(seedColor: _rojo, brightness: Brightness.dark, surface: Colors.black),
          visualDensity: VisualDensity.compact,
        ),
        home: const Inicio(),
      );
}

/// Margen para la pantalla redonda: lo de las esquinas no se ve.
const _margen = EdgeInsets.symmetric(horizontal: 22, vertical: 30);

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
          const Icon(Icons.sports, color: _rojo, size: 28),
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
              child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Colors.orangeAccent)),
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
              const Text('Arbitrar', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              if (snap.connectionState != ConnectionState.done)
                const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
              else if (snap.hasError)
                const Text('Sin conexión', textAlign: TextAlign.center, style: TextStyle(color: Colors.orangeAccent))
              else if (lista!.isEmpty)
                const Text('No tienes partidos hoy para arbitrar (hacen falta los equipos hechos).',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.white70))
              else
                for (final p in lista)
                  Card(
                    color: const Color(0xFF1C1C1E),
                    child: ListTile(
                      dense: true,
                      title: Text(p.liga, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(_hora(p.fecha)),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => Marcador(partidoId: p.id)))
                          .then((_) => setState(() => _f = PartidoArbitrable.mios(sb))),
                    ),
                  ),
              TextButton.icon(
                onPressed: () => setState(() => _f = PartidoArbitrable.mios(sb)),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Actualizar'),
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

/// Lista a pantalla completa para elegir jugador. Devuelve el valor elegido o null.
Future<String?> _elegir(BuildContext context, String titulo, List<(String, String)> opciones) =>
    Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (c) => Scaffold(
              body: ListView(padding: _margen, children: [
                Text(titulo, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                for (final o in opciones)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Material(
                      color: o.$1.startsWith('_') ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E),
                      borderRadius: BorderRadius.circular(22),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () => Navigator.pop(c, o.$1),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          child: Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                        ),
                      ),
                    ),
                  ),
              ]),
            )));

// ---------------------------------------------------------------- Marcador

class Marcador extends StatefulWidget {
  const Marcador({super.key, required this.partidoId});
  final String partidoId;

  @override
  State<Marcador> createState() => _MarcadorState();
}

class _MarcadorState extends State<Marcador> {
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
      if (s.finDeParte()) {
        vibrar(largo: true);
        _mostrar('¡Fin de la ${s.parte}ª parte!');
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

  void _mostrar(String texto) {
    _tAviso?.cancel();
    setState(() => _aviso = texto);
    _tAviso = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _aviso = null);
    });
  }

  static String _mmss(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> _gol(int equipo) async {
    final d = s.datos!;
    final e = s.actual!;
    final rival = e.local == equipo ? e.visitante : e.local;
    vibrar();
    final r = await _elegir(context, '¿Quién marcó? (${d.equipo(equipo).nombre})', [
      for (final j in d.de(equipo)) (j.id, j.etiqueta),
      ('_nose', 'No sé quién'),
      ('_autogol', 'Autogol de un rival'),
    ]);
    if (r == null || !mounted) return;
    var tipo = 'gol';
    String? autor;
    if (r == '_autogol') {
      final a = await _elegir(context, 'Autogol: ¿de quién?', [
        for (final j in d.de(rival)) (j.id, j.etiqueta),
        ('_nose', 'No sé quién'),
      ]);
      if (a == null || !mounted) return;
      tipo = 'autogol';
      autor = a == '_nose' ? null : a;
    } else {
      autor = r == '_nose' ? null : r;
    }
    String? asis;
    if (tipo == 'gol') {
      final a = await _elegir(context, '¿Asistencia?', [
        ('_sin', 'Sin asistencia'),
        for (final j in d.de(equipo).where((j) => j.id != autor)) (j.id, j.etiqueta),
      ]);
      asis = (a == null || a == '_sin') ? null : a;
    }
    final ev = s.anotar(equipo: equipo, tipo: tipo, autorId: autor, asistenteId: asis);
    vibrar();
    _mostrar(s.describir(ev));
  }

  Future<void> _menu() async {
    final d = s.datos!;
    final r = await _elegir(context, 'Menú', [
      if (s.variosEncuentros)
        for (final e in d.encuentros)
          ('enc${e.n}', '${e.n == s.encuentro ? '● ' : ''}${d.equipo(e.local).nombre} – ${d.equipo(e.visitante).nombre}'),
      ('_parte', 'Empezar ${s.parte + 1}ª parte'),
      ('_min', 'Parte de ${s.minutosParte} min (cambiar)'),
      ('_enviar', '✔ Terminar y enviar acta'),
      ('_volver', 'Volver'),
    ]);
    if (r == null || !mounted) return;
    if (r.startsWith('enc')) {
      s.elegirEncuentro(int.parse(r.substring(3)));
    } else if (r == '_parte') {
      s.siguienteParte();
    } else if (r == '_min') {
      final m = await _elegir(context, 'Minutos por parte', [
        for (final x in const [10, 15, 20, 25, 30, 35, 40, 45]) ('$x', '$x min'),
      ]);
      if (m != null) s.cambiarMinutosParte(int.parse(m));
    } else if (r == '_enviar') {
      await _enviar();
    }
  }

  Future<void> _enviar() async {
    final d = s.datos!;
    final e = s.actual!;
    final marcador = '${d.equipo(e.local).nombre} ${s.goles(e.local)} – ${s.goles(e.visitante)} ${d.equipo(e.visitante).nombre}';
    if (!await _seguro(context, '¿Enviar el acta?\n$marcador', si: 'Enviar')) return;
    try {
      await s.enviar();
      vibrar(largo: true);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (c) => Scaffold(
                body: Center(
                  child: Padding(
                    padding: _margen,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.check_circle, color: Colors.greenAccent, size: 40),
                      const SizedBox(height: 6),
                      const Text('Acta enviada', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      const Text('Ahora cada uno vota en el móvil', textAlign: TextAlign.center, style: TextStyle(fontSize: 11)),
                      TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
                    ]),
                  ),
                ),
              )));
      if (mounted) Navigator.of(context).pop();
    } catch (err) {
      if (mounted) _mostrar(SesionArbitro.mensaje(err));
    }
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
              TextButton(onPressed: s.cargar, child: const Text('Reintentar')),
            ]),
          ),
        ),
      );
    }
    final ultimo = s.ultimo;
    return Scaffold(
      body: Stack(children: [
        Column(children: [
          const SizedBox(height: 14),
          // Cronómetro: toque = empezar/parar
          GestureDetector(
            onTap: () {
              vibrar();
              s.arrancarOParar();
            },
            child: Column(children: [
              Text(_mmss(s.tiempo),
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: s.enMarcha ? Colors.white : Colors.white54,
                      fontFeatures: const [FontFeature.tabularFigures()])),
              Text(s.enMarcha ? '${s.parte}ª parte' : (s.tiempo == Duration.zero ? 'toca para empezar' : 'pausa'),
                  style: const TextStyle(fontSize: 10, color: Colors.white54)),
            ]),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                Expanded(child: _Mitad(equipo: d.equipo(e.local), goles: s.goles(e.local), onTap: () => _gol(e.local))),
                const SizedBox(width: 6),
                Expanded(child: _Mitad(equipo: d.equipo(e.visitante), goles: s.goles(e.visitante), onTap: () => _gol(e.visitante))),
              ]),
            ),
          ),
          SizedBox(
            height: 52,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                tooltip: 'Deshacer',
                onPressed: ultimo == null
                    ? null
                    : () async {
                        if (await _seguro(context, '¿Borrar?\n${s.describir(ultimo)}')) {
                          s.deshacer();
                          vibrar();
                        }
                      },
                icon: const Icon(Icons.undo),
              ),
              if (s.pendientes > 0) const Icon(Icons.cloud_off, size: 16, color: Colors.orangeAccent),
              IconButton(tooltip: 'Menú', onPressed: _menu, icon: const Icon(Icons.more_horiz)),
            ]),
          ),
          const SizedBox(height: 6),
        ]),
        if (_aviso != null || s.enviando)
          Center(
            child: Container(
              margin: const EdgeInsets.all(28),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xEE202022), borderRadius: BorderRadius.circular(16)),
              child: s.enviando
                  ? const CircularProgressIndicator()
                  : Text(_aviso!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
          ),
      ]),
    );
  }
}

class _Mitad extends StatelessWidget {
  const _Mitad({required this.equipo, required this.goles, required this.onTap});
  final EquipoArbitro equipo;
  final int goles;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fondo = Color(equipo.color);
    final texto = fondo.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return Material(
      color: fondo,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(equipo.nombre,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: texto, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
          Text('$goles', style: TextStyle(color: texto, fontSize: 40, fontWeight: FontWeight.w900, height: 1.05)),
          Text('+ gol', style: TextStyle(color: texto.withValues(alpha: 0.7), fontSize: 10)),
        ]),
      ),
    );
  }
}
