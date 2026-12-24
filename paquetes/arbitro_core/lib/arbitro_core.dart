/// Modo árbitro (0095): la misma lógica para el móvil y para el reloj.
/// Lo apuntado se guarda primero en el dispositivo (funciona sin cobertura) y se sube cuando hay conexión.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class JugadorArbitro {
  JugadorArbitro(this.id, this.nombre, this.dorsal, this.equipo);
  final String id, nombre;
  final int? dorsal;
  final int equipo;

  /// «7 · Marc» o «Marc»
  String get etiqueta => dorsal == null ? nombre : '$dorsal · $nombre';
}

class EncuentroArbitro {
  EncuentroArbitro(this.n, this.local, this.visitante);
  final int n, local, visitante;
}

class EquipoArbitro {
  EquipoArbitro(this.num, this.nombre, this.color);
  final int num;
  final String nombre;

  /// ARGB
  final int color;
}

class EventoArbitro {
  EventoArbitro({
    required this.id,
    required this.n,
    required this.equipo,
    required this.tipo,
    this.jugada,
    this.valor = 1,
    this.autorId,
    this.asistenteId,
    this.minuto,
    this.borrado = false,
    this.subido = false,
    DateTime? creado,
  }) : creado = creado ?? DateTime.now();

  final String id;
  final int n, equipo;

  /// 'gol' (de un jugador de [equipo]) o 'autogol' (de un rival, cuenta para [equipo]).
  /// 0101, otros deportes: 'jugada' (una de la ficha; sin [jugada], un punto) o 'set' (set ganado por [equipo]).
  final String tipo;
  final String? jugada;
  /// Lo que suma al marcador (el servidor lo recalcula con la ficha del deporte).
  final int valor;
  final String? autorId, asistenteId;
  final int? minuto;
  bool borrado, subido;
  final DateTime creado;

  Map<String, dynamic> aServidor() => {
        'id': id,
        'n': n,
        'equipo': equipo,
        'tipo': tipo,
        'jugada': jugada,
        'valor': valor,
        'autor_id': autorId,
        'asistente_id': asistenteId,
        'minuto': minuto,
        'borrado': borrado,
        'creado': creado.toUtc().toIso8601String(),
      };

  Map<String, dynamic> aLocal() => {...aServidor(), 'subido': subido};

  factory EventoArbitro.de(Map<String, dynamic> m, {bool? subido}) => EventoArbitro(
        id: m['id'] as String,
        n: (m['n'] as num).toInt(),
        equipo: (m['equipo'] as num).toInt(),
        tipo: m['tipo'] as String,
        jugada: m['jugada'] as String?,
        valor: (m['valor'] as num?)?.toInt() ?? 1,
        autorId: m['autor_id'] as String?,
        asistenteId: m['asistente_id'] as String?,
        minuto: (m['minuto'] as num?)?.toInt(),
        borrado: m['borrado'] == true,
        subido: subido ?? m['subido'] == true,
        creado: DateTime.tryParse('${m['creado']}')?.toLocal(),
      );
}

class JugadaArbitro {
  const JugadaArbitro(this.id, this.nombre, this.valor);
  final String id, nombre;
  final int valor;
}

class DatosArbitro {
  DatosArbitro._(this.partidoId, this.liga, this.fecha, this.estado, this.oficial, this.equipos, this.encuentros,
      this.jugadores, this.deporte, this.reglas,
      {this.torneo = false, this.decide = false, this.previoLocal = 0, this.previoVisitante = 0, this.sancionados = const [], this.revisado = true});

  /// 0114: ya se ha revisado quién juega (en torneos se hace antes de cada partido).
  final bool revisado;

  /// 0113: partido de torneo (además de lo que puntúa se apuntan tarjetas, portero y MVP: jugadas con id «_…»).
  final bool torneo;
  /// Decide una eliminatoria: si acaba empatada (con lo que se trae de la ida), hay desempate.
  final bool decide;
  final int previoLocal, previoVisitante;
  /// Quién no puede jugar por sanción, con su equipo. No salen en [jugadores].
  final List<(String, int)> sancionados;

  /// 0101: deporte de la liga y sus reglas (la ficha con lo que la liga haya cambiado).
  final String deporte;
  final Map<String, dynamic> reglas;
  bool get esFutbol => deporte == 'futbol';
  /// Voleibol y similares: el marcador son los sets; los puntos de cada set, aparte.
  bool get porSets => reglas['marcador'] == 'sets';
  String get unidad => (reglas['unidad'] as String?) ?? 'goles';
  List<JugadaArbitro> get jugadas => [
        for (final j in (reglas['jugadas'] as List? ?? const []))
          if ((j as Map)['activa'] != false) JugadaArbitro(j['id'] as String, '${j['nombre']}', ((j['marcador'] as num?) ?? 0).toInt()),
      ];
  /// Las que suman al marcador (canasta, triple…), de menos a más.
  List<JugadaArbitro> get puntuan => jugadas.where((j) => j.valor > 0).toList()..sort((a, b) => a.valor.compareTo(b.valor));
  /// Las que no suman (rebote, falta…).
  List<JugadaArbitro> get otras => jugadas.where((j) => j.valor == 0).toList();
  JugadaArbitro? jugada(String? id) => id == null
      ? null
      : id == '_mvp'
          ? const JugadaArbitro('_mvp', 'MVP', 0)
          : jugadas.where((j) => j.id == id).firstOrNull ??
              (id == 'asistencia' ? const JugadaArbitro('asistencia', 'Asistencia', 0) : null);
  /// Sets: a cuántos puntos (y el último), y cuántos hay que ganar.
  int get puntosSet => ((reglas['sets'] as Map?)?['a'] as num?)?.toInt() ?? 25;
  int get puntosUltimoSet => ((reglas['sets'] as Map?)?['ultimo'] as num?)?.toInt() ?? 15;
  int get setsParaGanar => ((((reglas['sets'] as Map?)?['al_mejor_de'] as num?)?.toInt() ?? 5) ~/ 2) + 1;
  final String partidoId, liga, estado;
  final DateTime fecha;

  /// Admin o árbitro designado: lo que apunta queda fijado en el acta.
  final bool oficial;
  final Map<int, EquipoArbitro> equipos;
  final List<EncuentroArbitro> encuentros;
  final List<JugadorArbitro> jugadores;

  List<JugadorArbitro> de(int equipo) => jugadores.where((j) => j.equipo == equipo).toList();
  JugadorArbitro? jugador(String? id) => id == null
      ? null
      : jugadores.where((j) => j.id == id).firstOrNull ??
          // Torneo: alguien que no está en la liga se escribe a mano y su id es «n:Nombre»
          (id.startsWith('n:') ? JugadorArbitro(id, id.substring(2), null, 0) : null);
  EquipoArbitro equipo(int n) => equipos[n] ?? EquipoArbitro(n, 'Equipo $n', 0xFF607D8B);

  static int _color(String? hex, int n) {
    final h = (hex ?? '').replaceAll('#', '');
    final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
    return v ?? const [0xFFEEEEEE, 0xFF212121, 0xFF1E88E5, 0xFF43A047].elementAt((n - 1) % 4);
  }

  factory DatosArbitro.de(Map<String, dynamic> m) {
    final eq = <int, EquipoArbitro>{};
    final equipaciones = (m['equipaciones'] as List?) ?? const [];
    for (var i = 0; i < equipaciones.length; i++) {
      final e = (equipaciones[i] as Map).cast<String, dynamic>();
      eq[i + 1] = EquipoArbitro(i + 1, (e['nombre'] as String?) ?? 'Equipo ${i + 1}', _color(e['color'] as String?, i + 1));
    }
    return DatosArbitro._(
      m['partido_id'] as String,
      (m['liga'] as String?) ?? '',
      DateTime.tryParse('${m['fecha']}')?.toLocal() ?? DateTime.now(),
      '${m['estado']}',
      m['oficial'] == true,
      eq,
      [
        for (final e in (m['encuentros'] as List? ?? const []))
          EncuentroArbitro(((e as Map)['n'] as num).toInt(), (e['local'] as num).toInt(), (e['visitante'] as num).toInt())
      ],
      [
        for (final j in (m['jugadores'] as List? ?? const []))
          JugadorArbitro((j as Map)['id'] as String, (j['nombre'] as String?) ?? '?', (j['dorsal'] as num?)?.toInt(),
              (j['equipo'] as num).toInt())
      ],
      (m['deporte'] as String?) ?? 'futbol',
      Map<String, dynamic>.from((m['reglas'] as Map?) ?? const {}),
      torneo: m['torneo'] == true,
      decide: m['decide'] == true,
      previoLocal: (m['previo_local'] as num?)?.toInt() ?? 0,
      previoVisitante: (m['previo_visitante'] as num?)?.toInt() ?? 0,
      revisado: m['revisado'] != false,
      sancionados: [
        for (final x in (m['sancionados'] as List? ?? const [])) ('${(x as Map)['nombre']}', (x['equipo'] as num).toInt()),
      ],
    );
  }
}

/// Un partido de hoy que puedo arbitrar (pantalla inicial del reloj).
class PartidoArbitrable {
  PartidoArbitrable(this.id, this.liga, this.fecha, this.estado);
  final String id, liga, estado;
  final DateTime fecha;

  static Future<List<PartidoArbitrable>> mios(SupabaseClient sb) async {
    final r = await sb.rpc('arbitro_mis_partidos');
    return [
      for (final x in (r as List? ?? const []))
        PartidoArbitrable((x as Map)['partido_id'] as String, (x['liga'] as String?) ?? '',
            DateTime.tryParse('${x['fecha']}')?.toLocal() ?? DateTime.now(), '${x['estado']}')
    ];
  }
}

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Estado del partido que se está arbitrando en este dispositivo.
class SesionArbitro extends ChangeNotifier {
  SesionArbitro(this.sb, this.prefs, this.partidoId);
  final SupabaseClient sb;
  final SharedPreferences prefs;
  final String partidoId;

  DatosArbitro? datos;
  Object? error;
  bool cargando = true, enviando = false, _cerrada = false;
  final List<EventoArbitro> eventos = [];

  /// Encuentro que se está jugando (n) y encuentros que ha seguido el árbitro.
  int encuentro = 1;
  final Set<int> seguidos = {};

  // Cronómetro: sigue contando aunque se cierre la app (se guarda la hora de inicio).
  DateTime? _inicio;
  Duration _acumulado = Duration.zero;
  int parte = 1;
  int minutosParte = 25;
  bool _avisada = false;

  /// Aviso de cambio de portero cada [minutosPortero] minutos de juego (0 = sin aviso).
  int minutosPortero = 0;
  int _avisosPortero = 0;

  /// ¿Ha empezado el partido? (se ha pulsado «Iniciar»)
  bool get iniciado => enMarcha || tiempo > Duration.zero;

  String get _clave => 'arbitro_$partidoId';
  bool get enMarcha => _inicio != null;
  Duration get tiempo => _acumulado + (_inicio == null ? Duration.zero : DateTime.now().difference(_inicio!));
  int get pendientes => eventos.where((e) => !e.subido).length;
  bool get variosEncuentros => (datos?.encuentros.length ?? 0) > 1;

  EncuentroArbitro? get actual {
    final d = datos;
    if (d == null || d.encuentros.isEmpty) return null;
    return d.encuentros.where((e) => e.n == encuentro).firstOrNull ?? d.encuentros.first;
  }

  /// Marcador de [equipo]: goles en fútbol; en otros deportes, la suma del valor de sus jugadas (o los sets ganados).
  int goles(int equipo, {int? n}) {
    final l = eventos.where((e) => !e.borrado && e.n == (n ?? encuentro) && e.equipo == equipo);
    if (datos?.porSets ?? false) return l.where((e) => e.tipo == 'set').length;
    return l.where((e) => e.tipo != 'set').fold(0, (s, e) => s + e.valor);
  }

  /// Deportes por sets: puntos de [equipo] en el set que se está jugando.
  int puntosSet(int equipo, {int? n}) {
    final del = eventos.where((e) => !e.borrado && e.n == (n ?? encuentro)).toList()
      ..sort((a, b) => a.creado.compareTo(b.creado));
    final i = del.lastIndexWhere((e) => e.tipo == 'set');
    return del.skip(i + 1).where((e) => e.tipo == 'jugada' && e.equipo == equipo).fold(0, (s, e) => s + e.valor);
  }

  /// Sets ya jugados del encuentro: [(local, visitante)] con los puntos de cada uno.
  List<(int, int)> setsJugados({int? n}) {
    final a = actual;
    if (a == null) return const [];
    final del = eventos.where((e) => !e.borrado && e.n == (n ?? encuentro)).toList()
      ..sort((a, b) => a.creado.compareTo(b.creado));
    final r = <(int, int)>[];
    var l = 0, v = 0;
    for (final e in del) {
      if (e.tipo == 'set') {
        r.add((l, v));
        l = 0;
        v = 0;
      } else if (e.tipo == 'jugada') {
        if (e.equipo == a.local) l += e.valor;
        if (e.equipo == a.visitante) v += e.valor;
      }
    }
    return r;
  }

  /// ¿Se ha acabado el set? Devuelve el equipo que lo gana (a [puntosSet] con 2 de ventaja; el último, a menos).
  int? ganadorSet() {
    final d = datos, a = actual;
    if (d == null || a == null || !d.porSets) return null;
    final jugados = goles(a.local) + goles(a.visitante);
    final ultimo = jugados + 1 >= d.setsParaGanar * 2 - 1;
    final objetivo = ultimo ? d.puntosUltimoSet : d.puntosSet;
    final pl = puntosSet(a.local), pv = puntosSet(a.visitante);
    if (pl >= objetivo && pl - pv >= 2) return a.local;
    if (pv >= objetivo && pv - pl >= 2) return a.visitante;
    return null;
  }

  List<EventoArbitro> get delEncuentro =>
      eventos.where((e) => !e.borrado && e.n == encuentro).toList()..sort((a, b) => b.creado.compareTo(a.creado));

  EventoArbitro? get ultimo => delEncuentro.firstOrNull;

  /// 0113: MVP elegido (torneos). Uno por partido: elegir otro sustituye al anterior.
  EventoArbitro? get mvp => eventos.where((e) => !e.borrado && e.jugada == '_mvp').firstOrNull;
  void elegirMvp(int equipo, String autorId) {
    for (final e in eventos.where((e) => !e.borrado && e.jugada == '_mvp').toList()) {
      e
        ..borrado = true
        ..subido = false;
    }
    anotarJugada(equipo: equipo, jugada: '_mvp', autorId: autorId);
  }

  /// 0113: ¿la eliminatoria acaba empatada y hay que decir quién gana el desempate?
  bool get hayQueDesempatar {
    final d = datos, a = actual;
    if (d == null || a == null || !d.decide) return false;
    return goles(a.local) + d.previoLocal == goles(a.visitante) + d.previoVisitante;
  }

  /// Jugadores ya expulsados en este partido (roja, o dos amarillas).
  Set<String> get expulsados {
    final r = <String>{}, una = <String>{};
    for (final e in eventos.where((e) => !e.borrado && e.autorId != null)) {
      if (e.jugada == '_roja' || (e.jugada == '_amarilla' && !una.add(e.autorId!))) r.add(e.autorId!);
    }
    return r;
  }

  /// «Gol de Marc (asist. Pau)» / «Autogol de Jordi» / «Gol (sin saber de quién)»
  String describir(EventoArbitro e) {
    final d = datos;
    final autor = d?.jugador(e.autorId)?.nombre;
    final asis = d?.jugador(e.asistenteId)?.nombre;
    if (e.tipo == 'set') return 'Set para ${d?.equipo(e.equipo).nombre ?? 'Equipo ${e.equipo}'}';
    if (e.tipo == 'jugada') {
      final j = d?.jugada(e.jugada)?.nombre ?? 'Punto';
      if (e.jugada?.startsWith('_') ?? false) return '$j: ${autor ?? d?.equipo(e.equipo).nombre ?? ''}';
      final base = autor == null ? '$j (${d?.equipo(e.equipo).nombre ?? ''})' : '$j de $autor';
      return asis == null ? base : '$base (asist. $asis)';
    }
    // Puntos de un acta guardada de una vez (sin saber cada canasta)
    if (e.tipo == 'gol' && d != null && !d.esFutbol) {
      return '${e.valor} ${d.unidad}${autor == null ? '' : ' de $autor'} (${d.equipo(e.equipo).nombre})';
    }
    if (e.tipo == 'autogol') return autor == null ? 'Autogol' : 'Autogol de $autor';
    final base = autor == null ? 'Gol' : 'Gol de $autor';
    return asis == null ? base : '$base (asist. $asis)';
  }

  // ---------- Carga y guardado ----------

  Future<void> cargar() async {
    _leerLocal();
    cargando = datos == null;
    notifyListeners();
    try {
      final r = await sb.rpc('arbitro_datos', params: {'p_partido': partidoId});
      final m = (r as Map).cast<String, dynamic>();
      datos = DatosArbitro.de(m);
      _datosCrudos = null;
      // Sin nada guardado de este partido, la parte dura lo que diga el deporte (un cuarto de baloncesto, 10 min)
      if (!prefs.containsKey(_clave)) minutosParte = (datos!.reglas['min_periodo'] as num?)?.toInt() ?? minutosParte;
      // Lo que ya está en el servidor (de este u otro árbitro) y no tengo aquí
      for (final x in (m['eventos'] as List? ?? const [])) {
        final e = EventoArbitro.de((x as Map).cast<String, dynamic>(), subido: true);
        final i = eventos.indexWhere((y) => y.id == e.id);
        if (i < 0) {
          eventos.add(e);
        } else if (eventos[i].subido) {
          eventos[i] = e;
        }
      }
      if (datos!.encuentros.isNotEmpty && !datos!.encuentros.any((e) => e.n == encuentro)) {
        encuentro = datos!.encuentros.first.n;
      }
      if (!variosEncuentros && datos!.encuentros.isNotEmpty) seguidos.add(datos!.encuentros.first.n);
      error = null;
      _guardar();
    } catch (e) {
      if (datos == null) error = e;
    }
    cargando = false;
    notifyListeners();
    unawaited(sincronizar());
  }

  void _leerLocal() {
    final s = prefs.getString(_clave);
    if (s == null) return;
    try {
      final m = jsonDecode(s) as Map<String, dynamic>;
      if (m['datos'] is Map) datos = DatosArbitro.de((m['datos'] as Map).cast<String, dynamic>());
      eventos
        ..clear()
        ..addAll([for (final e in (m['eventos'] as List? ?? const [])) EventoArbitro.de((e as Map).cast<String, dynamic>())]);
      encuentro = (m['encuentro'] as num?)?.toInt() ?? 1;
      seguidos
        ..clear()
        ..addAll([for (final n in (m['seguidos'] as List? ?? const [])) (n as num).toInt()]);
      _inicio = DateTime.tryParse('${m['inicio']}');
      _acumulado = Duration(milliseconds: (m['acumulado'] as num?)?.toInt() ?? 0);
      parte = (m['parte'] as num?)?.toInt() ?? 1;
      minutosParte = (m['minutos_parte'] as num?)?.toInt() ?? 25;
      minutosPortero = (m['minutos_portero'] as num?)?.toInt() ?? (prefs.getInt('arbitro_minutos_portero') ?? 0);
      _avisosPortero = (m['avisos_portero'] as num?)?.toInt() ?? 0;
      _datosCrudos = m['datos'] as Map<String, dynamic>?;
    } catch (_) {}
  }

  Map<String, dynamic>? _datosCrudos;

  void _guardar() {
    if (_cerrada) return;
    prefs.setString(
        _clave,
        jsonEncode({
          'datos': _datosCrudos ?? _crudo(datos),
          'eventos': [for (final e in eventos) e.aLocal()],
          'encuentro': encuentro,
          'seguidos': seguidos.toList(),
          'inicio': _inicio?.toIso8601String(),
          'acumulado': _acumulado.inMilliseconds,
          'parte': parte,
          'minutos_parte': minutosParte,
          'minutos_portero': minutosPortero,
          'avisos_portero': _avisosPortero,
        }));
  }

  /// Copia mínima de los datos para poder arbitrar sin conexión si se reabre la app.
  Map<String, dynamic>? _crudo(DatosArbitro? d) => d == null
      ? null
      : {
          'partido_id': d.partidoId,
          'liga': d.liga,
          'fecha': d.fecha.toUtc().toIso8601String(),
          'estado': d.estado,
          'oficial': d.oficial,
          'deporte': d.deporte,
          'reglas': d.reglas,
          'torneo': d.torneo,
          'revisado': d.revisado,
          'decide': d.decide,
          'previo_local': d.previoLocal,
          'previo_visitante': d.previoVisitante,
          'sancionados': [for (final x in d.sancionados) {'nombre': x.$1, 'equipo': x.$2}],
          'equipaciones': [
            for (var i = 1; i <= d.equipos.length; i++)
              {'nombre': d.equipo(i).nombre, 'color': '#${(d.equipo(i).color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}'}
          ],
          'encuentros': [for (final e in d.encuentros) {'n': e.n, 'local': e.local, 'visitante': e.visitante}],
          'jugadores': [
            for (final j in d.jugadores) {'id': j.id, 'nombre': j.nombre, 'dorsal': j.dorsal, 'equipo': j.equipo}
          ],
        };

  // ---------- Lo que hace el árbitro ----------

  void elegirEncuentro(int n) {
    encuentro = n;
    seguidos.add(n);
    _guardar();
    notifyListeners();
  }

  /// Apunta un gol para [equipo]. [tipo] 'autogol' = lo marcó un rival en su portería.
  EventoArbitro anotar({required int equipo, String tipo = 'gol', String? autorId, String? asistenteId}) {
    final e = EventoArbitro(
      id: _uuid(),
      n: actual?.n ?? encuentro,
      equipo: equipo,
      tipo: tipo,
      autorId: autorId,
      asistenteId: tipo == 'gol' ? asistenteId : null,
      minuto: enMarcha || tiempo > Duration.zero ? tiempo.inMinutes + 1 : null,
    );
    eventos.add(e);
    seguidos.add(e.n);
    _guardar();
    notifyListeners();
    unawaited(sincronizar());
    return e;
  }

  /// 0101: apunta una jugada de la ficha (o un punto, sin [jugada]) para [equipo].
  EventoArbitro anotarJugada({required int equipo, String? jugada, String? autorId, String? asistenteId}) {
    final valor = jugada == null ? 1 : (datos?.jugada(jugada)?.valor ?? 0);
    final e = EventoArbitro(
      id: _uuid(),
      n: actual?.n ?? encuentro,
      equipo: equipo,
      tipo: 'jugada',
      jugada: jugada,
      valor: valor,
      autorId: autorId,
      asistenteId: valor > 0 ? asistenteId : null,
      minuto: enMarcha || tiempo > Duration.zero ? tiempo.inMinutes + 1 : null,
    );
    eventos.add(e);
    seguidos.add(e.n);
    _guardar();
    notifyListeners();
    unawaited(sincronizar());
    return e;
  }

  /// 0101: set ganado por [equipo] (deportes por sets).
  EventoArbitro ganarSet(int equipo) {
    final e = EventoArbitro(id: _uuid(), n: actual?.n ?? encuentro, equipo: equipo, tipo: 'set');
    eventos.add(e);
    seguidos.add(e.n);
    _guardar();
    notifyListeners();
    unawaited(sincronizar());
    return e;
  }

  void borrar(EventoArbitro e) {
    e
      ..borrado = true
      ..subido = false;
    _guardar();
    notifyListeners();
    unawaited(sincronizar());
  }

  /// 0114: borra todo lo apuntado a un jugador (goles, asistencias, tarjetas…).
  void quitarDe(String jugadorId) {
    for (final e in eventos.where((e) => !e.borrado && (e.autorId == jugadorId || e.asistenteId == jugadorId)).toList()) {
      e
        ..borrado = true
        ..subido = false;
    }
    _guardar();
    notifyListeners();
    unawaited(sincronizar());
  }

  void deshacer() {
    final u = ultimo;
    if (u != null) borrar(u);
  }

  void arrancarOParar() {
    if (_inicio == null) {
      _inicio = DateTime.now();
    } else {
      _acumulado += DateTime.now().difference(_inicio!);
      _inicio = null;
    }
    _guardar();
    notifyListeners();
  }

  /// Empieza la parte siguiente: el cronómetro vuelve a 0 y queda parado.
  void siguienteParte() {
    parte++;
    _inicio = null;
    _acumulado = Duration.zero;
    _avisada = false;
    _guardar();
    notifyListeners();
  }

  void cambiarMinutosParte(int m) {
    minutosParte = m.clamp(1, 90);
    _avisada = false;
    _guardar();
    notifyListeners();
  }

  void cambiarMinutosPortero(int m) {
    minutosPortero = m.clamp(0, 60);
    _avisosPortero = minutosPortero == 0 ? 0 : tiempo.inMinutes ~/ minutosPortero;
    prefs.setInt('arbitro_minutos_portero', minutosPortero); // el siguiente partido empieza con el mismo
    _guardar();
    notifyListeners();
  }

  /// true una vez cada [minutosPortero] minutos de juego (para vibrar: «cambio de portero»).
  bool tocaCambioPortero() {
    if (!enMarcha || minutosPortero <= 0) return false;
    final k = tiempo.inMinutes ~/ minutosPortero;
    if (k <= _avisosPortero) return false;
    _avisosPortero = k;
    _guardar();
    return true;
  }

  /// Resumen para compartir: marcador y goles con su minuto.
  String resumen() {
    final d = datos;
    if (d == null) return '';
    final b = StringBuffer();
    final encuentros = d.encuentros
        .where((e) => !variosEncuentros || seguidos.contains(e.n) || eventos.any((x) => !x.borrado && x.n == e.n))
        .toList();
    for (final e in encuentros) {
      if (b.isNotEmpty) b.writeln();
      b.writeln('${d.esFutbol ? '⚽ ' : ''}${d.equipo(e.local).nombre} ${goles(e.local, n: e.n)} – ${goles(e.visitante, n: e.n)} ${d.equipo(e.visitante).nombre}');
      if (!d.esFutbol) {
        if (d.porSets) {
          final s = setsJugados(n: e.n);
          if (s.isNotEmpty) b.writeln('Sets: ${s.map((x) => '${x.$1}-${x.$2}').join(' · ')}');
        }
        // Por jugador: lo que sumó al marcador
        final pj = <String, int>{};
        for (final x in eventos.where((x) => !x.borrado && x.n == e.n && x.tipo != 'set' && x.autorId != null && x.valor > 0)) {
          pj[x.autorId!] = (pj[x.autorId!] ?? 0) + x.valor;
        }
        final orden = pj.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        for (final x in orden) {
          b.writeln('${d.jugador(x.key)?.nombre ?? '?'}: ${x.value} ${d.unidad}');
        }
        _resumenTorneo(b, d);
        continue;
      }
      final lista = eventos.where((x) => !x.borrado && x.n == e.n && x.tipo != 'jugada').toList()
        ..sort((a, b) => (a.minuto ?? 999).compareTo(b.minuto ?? 999) != 0
            ? (a.minuto ?? 999).compareTo(b.minuto ?? 999)
            : a.creado.compareTo(b.creado));
      for (final x in lista) {
        final min = x.minuto == null ? '' : "${x.minuto}' ";
        final autor = d.jugador(x.autorId)?.nombre;
        final asis = d.jugador(x.asistenteId)?.nombre;
        final equipo = d.equipo(x.equipo).nombre;
        if (x.tipo == 'autogol') {
          b.writeln('$min${autor == null ? 'Autogol' : 'Autogol de $autor'} ($equipo)');
        } else {
          b.writeln('$min${autor ?? 'Gol'}${asis == null ? '' : ' (asist. $asis)'} · $equipo');
        }
      }
      _resumenTorneo(b, d);
    }
    b.write('\nPachanga Fantasy');
    return b.toString();
  }

  /// 0113: tarjetas y MVP de un partido de torneo.
  void _resumenTorneo(StringBuffer b, DatosArbitro d) {
    for (final x in eventos.where((x) => !x.borrado && const {'_amarilla', '_roja'}.contains(x.jugada))) {
      b.writeln('${x.jugada == '_amarilla' ? '🟨' : '🟥'} ${d.jugador(x.autorId)?.nombre ?? '?'} · ${d.equipo(x.equipo).nombre}');
    }
    final m = mvp;
    if (m != null) b.writeln('⭐ MVP: ${d.jugador(m.autorId)?.nombre ?? '?'}');
  }

  /// true una sola vez, cuando se cumple el tiempo de la parte (para vibrar).
  bool finDeParte() {
    if (_avisada || !enMarcha || tiempo < Duration(minutes: minutosParte)) return false;
    _avisada = true;
    return true;
  }

  // ---------- Servidor ----------

  bool _subiendo = false;

  Future<void> sincronizar() async {
    if (_subiendo) return;
    final lista = eventos.where((e) => !e.subido).toList();
    if (lista.isEmpty) return;
    _subiendo = true;
    try {
      await sb.rpc('arbitro_anotar', params: {
        'p_partido': partidoId,
        'p_eventos': [for (final e in lista) e.aServidor()],
      });
      for (final e in lista) {
        e.subido = true;
      }
      _guardar();
      notifyListeners();
    } catch (_) {
      // Sin conexión: se reintenta en el siguiente cambio o al enviar el acta
    } finally {
      _subiendo = false;
    }
  }

  /// Termina el partido y envía el acta. Devuelve los resultados enviados.
  /// [penaltis]: (local, visitante), si una eliminatoria acaba empatada (torneos).
  Future<Map<String, dynamic>> enviar({(int, int)? penaltis}) async {
    enviando = true;
    notifyListeners();
    try {
      await sincronizar();
      if (pendientes > 0) throw Exception('Sin conexión: no se han podido subir los goles. Prueba otra vez con cobertura.');
      final r = await sb.rpc('arbitro_enviar', params: {
        'p_partido': partidoId,
        'p_encuentros': (seguidos.isEmpty ? {encuentro} : seguidos).toList(),
        if (penaltis != null) 'p_extra': {'penaltis_local': penaltis.$1, 'penaltis_visitante': penaltis.$2},
      });
      _cerrada = true;
      await prefs.remove(_clave);
      return (r as Map).cast<String, dynamic>();
    } finally {
      enviando = false;
      notifyListeners();
    }
  }

  /// Mensaje corto para un error de Supabase (sin el «PostgrestException(...)»).
  static String mensaje(Object e) {
    if (e is PostgrestException) return e.message;
    final s = e.toString();
    return s.startsWith('Exception: ') ? s.substring(11) : s;
  }
}
