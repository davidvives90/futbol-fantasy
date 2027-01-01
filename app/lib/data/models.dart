import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
// Los valores de los enums coinciden con los de Postgres (snake_case).
// ignore_for_file: constant_identifier_names

import '../core/idioma.dart';
import '../core/utils.dart';

// ---------------------------------------------------------------------------
// Enumeraciones (se guardan como texto en Postgres)
// ---------------------------------------------------------------------------

/// 0042: «pendiente» = fijo apuntado solo que aún no ha confirmado (ocupa plaza). «espera» = suplente.
enum EstadoInscripcion { confirmado, pendiente, duda, baja, espera }

extension EstadoInscripcionX on EstadoInscripcion {
  /// Ocupa plaza en la convocatoria (confirmado, fijo pendiente o en duda).
  bool get ocupaPlaza =>
      this == EstadoInscripcion.confirmado || this == EstadoInscripcion.pendiente || this == EstadoInscripcion.duda;
}

enum EstadoPartido { abierto, completo, equipos_hechos, jugado, post_partido, en_revision, cerrado, cancelado }

enum RolLiga { admin, jugador }

enum EstadoMiembro { pendiente_registro, solicitud, activo, expulsado, abandonado, rechazado }

/// Rango del jugador en la liga (v0.3). Los fijos entran solos en cada partido;
/// reservas e invitados se apuntan a la lista de espera. En el Fantasy, el invitado puntúa ×1,5.
enum RangoMiembro { fijo, reserva, invitado }

extension RangoMiembroX on RangoMiembro {
  String get etiqueta => tr(switch (this) {
        RangoMiembro.fijo => 'Fijo',
        RangoMiembro.reserva => 'Reserva',
        RangoMiembro.invitado => 'Invitado',
      });

  /// Inicial para mostrar junto al nombre (F / R / I).
  String get letra => switch (this) {
        RangoMiembro.fijo => 'F',
        RangoMiembro.reserva => 'R',
        RangoMiembro.invitado => 'I',
      };

  /// Prioridad en la lista de espera con `orden_espera = prioridad` (menor = antes).
  int get prioridad => index;
}

RangoMiembro? rangoDe(dynamic texto) => RangoMiembro.values.where((r) => r.name == texto).firstOrNull;

T _enum<T extends Enum>(List<T> valores, dynamic texto, T defecto) =>
    valores.where((v) => v.name == texto).firstOrNull ?? defecto;

extension EstadoPartidoX on EstadoPartido {
  String get etiqueta => tr(switch (this) {
        EstadoPartido.abierto => 'Convocatoria abierta',
        EstadoPartido.completo => 'Completo',
        EstadoPartido.equipos_hechos => 'Equipos hechos',
        EstadoPartido.jugado => 'Jugado',
        EstadoPartido.post_partido => 'Votación',
        EstadoPartido.en_revision => 'En revisión',
        EstadoPartido.cerrado => 'Cerrado',
        EstadoPartido.cancelado => 'Cancelado',
      });

  bool get antesDeJugar =>
      this == EstadoPartido.abierto || this == EstadoPartido.completo || this == EstadoPartido.equipos_hechos;

  /// 0128: ya se jugó y aún no se ha cerrado: el administrador puede corregir quién jugó.
  bool get sePuedeCorregir => this == EstadoPartido.post_partido || this == EstadoPartido.en_revision;
}

const posiciones = ['portero', 'defensa', 'medio', 'delantero'];

/// Posición preferida del jugador: solo informativa (desde 0.2 los puntos no dependen de ella).
String etiquetaPosicion(String? p) => tr(switch (p) {
      'portero' => 'Portero',
      'defensa' => 'Defensa',
      'medio' => 'Centrocampista',
      'delantero' => 'Delantero',
      _ => 'Sin posición',
    });

// ---------------------------------------------------------------------------
// Entidades
// ---------------------------------------------------------------------------

/// La porra no sale en la primera versión (dic 2026). Para volver a ponerla: true aquí, `config_app.porra_global`
/// en la base de datos, las condiciones de la web y el cuestionario de contenido de Google Play.
const hayPorra = false;

class Perfil {
  Perfil({
    required this.id,
    required this.nombre,
    this.apodo,
    this.avatarUrl,
    this.posicion,
    this.telefono,
    this.fechaNacimiento,
    this.dorsal,
    int? edad,
  }) : _edad = edad;
  final String id;
  final String nombre;
  final String? apodo, avatarUrl, posicion, telefono;
  final DateTime? fechaNacimiento;

  /// 0053: número de camiseta (1-99).
  final int? dorsal;

  /// 0121: de los demás solo llega la edad, no la fecha de nacimiento.
  final int? _edad;

  /// Edad en años cumplidos (null si no la ha indicado).
  int? get edad {
    final f = fechaNacimiento;
    if (f == null) return _edad;
    final hoy = DateTime.now();
    var e = hoy.year - f.year;
    if (hoy.month < f.month || (hoy.month == f.month && hoy.day < f.day)) e--;
    return e;
  }

  factory Perfil.fromMap(Map<String, dynamic> m) => Perfil(
        id: m['id'] as String,
        nombre: (m['nombre'] ?? '') as String,
        apodo: m['apodo'] as String?,
        avatarUrl: m['avatar_url'] as String?,
        posicion: m['posicion'] as String?,
        telefono: m['telefono'] as String?,
        fechaNacimiento: m['fecha_nacimiento'] == null ? null : DateTime.parse(m['fecha_nacimiento'] as String),
        dorsal: m['dorsal'] == null ? null : toInt(m['dorsal']),
        edad: m['edad'] == null ? null : toInt(m['edad']),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'nombre': nombre,
        'apodo': apodo,
        'avatar_url': avatarUrl,
        'posicion': posicion,
        'telefono': telefono,
        'dorsal': dorsal,
        'fecha_nacimiento': fechaNacimiento == null
            ? null
            : '${fechaNacimiento!.year.toString().padLeft(4, '0')}-${fechaNacimiento!.month.toString().padLeft(2, '0')}-${fechaNacimiento!.day.toString().padLeft(2, '0')}',
      };
}

class Liga {
  Liga({
    required this.id,
    required this.nombre,
    this.descripcion,
    this.ciudad,
    this.campoNombre,
    this.campoMapsUrl,
    this.precioEstimado,
    required this.jugadoresPorEquipo,
    required this.numEquipos,
    required this.plazas,
    required this.publica,
    required this.requiereAprobacion,
    required this.puntuarPorPosicion,
    required this.codigoInvitacion,
    this.fantasy = const ParamsFantasy(),
    this.ordenEspera = 'prioridad',
    this.modoCobro = 'por_partido',
    this.precioInvitado,
    this.tarifaPlana,
    this.campoLat,
    this.campoLon,
    this.revelarEquipos = true,
    this.tarjetasActivas = false,
    this.sancionRoja = 1,
    this.sinPublicidad = false,
    this.pistaImporte,
    this.pistaPeriodo = 'partido',
    this.luzImporte,
    this.cuotaMensual,
    this.redondeo = 0,
    this.multaBajaTarde = 0,
    this.plazasFijas,
    this.modoValoracion = 'rapida',
    this.soloMejor = false,
    this.puntosPodio = const [5, 3, 1],
    this.equipaciones = Equipacion.porDefecto,
    this.normas,
    this.modoConvocatoria = 'apertura',
    this.duracionPartidoMin = 60,
    this.horasAperturaConvocatoria = 2,
    this.aperturaAleatoria = true,
    this.espectadoresPermitidos = false,
    this.espectadoresMax = 10,
    this.espectadoresAprobacion = true,
    this.horasReservaFijos = 24,
    this.fantasyActivo = true,
    this.prediccionActiva = true,
    this.porraActiva = false,
    this.porraModo = 'puntos',
    this.porraMax,
    this.avisosHumor = true,
    this.valoracionAvanzada = false,
    this.modalidad = 'f7',
    this.deporte = 'futbol',
    this.nivelJuego,
    this.publico = false,
    this.tokenPublico,
    this.publicoNombres = 'inicial',
    this.publicoSolicitudes = true,
    this.reglasDeporte = const {},
    this.recordatorioDeudas = 'mensual',
    this.bizumTelefono,
    this.color,
    this.logoUrl,
    this.porraModulos = const {},
    this.modoEquipos = 'admin',
    this.capitanesPorEquipo = 1,
    this.nivel = 'avanzado',
    this.comprasDinero = true,
    this.horasTurno = 24,
    this.minimoJugadores,
    this.horasDecision = 24,
    this.quienRellena = 'arbitro',
    this.minutosVotacion = 60,
    this.abrirSolo = true,
    this.arbitroId,
  });

  /// 0050: modo «turnos» (horas entre fijos → reservas → invitados) y modo «mínimo».
  final int horasTurno, horasDecision;
  final int? minimoJugadores;

  /// 0050: quién rellena el acta del post-partido: 'jugadores' | 'arbitro' | 'capitanes'.
  final String quienRellena;

  /// 0131: cuánto dura la votación desde que acaba el partido, y si se abre y se cierra sola.
  final int minutosVotacion;
  final bool abrirSolo;
  final String? arbitroId;

  /// En estos modos los fijos aparecen en la lista (pendientes) nada más crearse el partido.
  bool get fijosApuntadosSolos => modoConvocatoria == 'apertura' || modoConvocatoria == 'clasica';

  /// En la lista de espera, los fijos entran antes (salvo en «orden de llegada» y «mínimo»).
  bool get fijosPrimero => modoConvocatoria != 'libre' && modoConvocatoria != 'minimo';

  /// 0046: se puede conseguir dinero Fantasy con códigos o compras (lo decide el admin).
  final bool comprasDinero;

  /// 0045: 'basico' | 'medio' | 'avanzado'. Decide qué opciones se enseñan en Ajustes.
  final String nivel;
  bool get esAvanzada => nivel == 'avanzado';

  /// 0042: quién hace los equipos: 'admin' | 'automatico' | 'capitanes' (1 o 2 por equipo).
  final String modoEquipos;
  final int capitanesPorEquipo;
  bool get conCapitanes => modoEquipos == 'capitanes';

  /// 0036: 'nunca' | 'semanal' | 'mensual' | 'trimestral'.
  final String recordatorioDeudas;

  /// 0036: teléfono al que se hace Bizum (lo pone el admin).
  final String? bizumTelefono;

  /// 0061: color propio (#RRGGBB) y logotipo de la liga.
  final String? color, logoUrl;

  /// 0063: módulos de la porra que ha activado el admin (1x2, bote, goleador, mvp, combinadas, multiples, seguro).
  final Map<String, bool> porraModulos;
  bool porraModulo(String m) => porraModulos[m] ?? true;

  /// El color propio como Color de Flutter (o null).
  Color? get colorPropio {
    final c = color;
    if (c == null || c.length != 7) return null;
    final v = int.tryParse(c.substring(1), radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }

  /// 0032: post-partido avanzado (destacados, más datos, valoración por aspectos, «no le vi»). Por defecto, simple.
  final bool valoracionAvanzada;

  /// 0032: 'f3' | 'sala' | 'f7' | 'f8' | 'f11' (decide qué reglas tiene el reglamento).
  final String modalidad;
  /// 0100: deporte de la liga (catálogo `deportes`) y lo que la liga cambia de su ficha.
  final String deporte;

  /// 0106: nivel de juego que se anuncia en «Buscar» (tranquilo · medio · alto).
  final String? nivelJuego;

  /// 0130: enlace público (/l/<token>): quién lo ve, cómo salen los nombres y si se puede pedir entrar.
  final bool publico, publicoSolicitudes;
  final String? tokenPublico;
  final String publicoNombres;
  final Map<String, dynamic> reglasDeporte;
  bool get esFutbol => deporte == 'futbol';
  String get nombreModalidad => tr(nombresModalidad[modalidad] ?? modalidad);

  /// 0026: 'apertura' (vacía hasta X h después del partido anterior; todos pulsan «Voy») | 'clasica'.
  final String modoConvocatoria;
  final int duracionPartidoMin, horasAperturaConvocatoria, horasReservaFijos;
  /// 0098: se abre a una hora al azar en las 3 horas siguientes al partido anterior.
  final bool aperturaAleatoria;
  /// 0102: espectadores (solo Fantasy).
  final bool espectadoresPermitidos, espectadoresAprobacion;
  final int espectadoresMax;
  bool get conApertura => modoConvocatoria == 'apertura' || modoConvocatoria == 'turnos';

  /// 0026: la liga puede usar solo convocatorias. 0028: resultado esperado (xG).
  final bool fantasyActivo, prediccionActiva;

  /// 0055/0057: porra del partido. [porraModo] 'puntos' | 'dinero'; [porraMax] null = 50 pts o una décima parte del valor base.
  final bool porraActiva;
  final String porraModo;
  final double? porraMax;
  /// 0056: avisos con humor (títulos con gracia). Cada jugador también puede quitarlos en su perfil.
  final bool avisosHumor;
  double get porraTope => porraMax ?? (porraModo == 'dinero' ? fantasy.valorBase / 10 : 50);

  /// Fin del partido anterior + X horas (null si no hay partido anterior). Igual que `_base_convocatoria` (0050).
  DateTime? _baseConvocatoria(Partido p, List<Partido> todos) {
    final anteriores = todos
        .where((a) => a.id != p.id && a.fechaHora.isBefore(p.fechaHora) && a.estado != EstadoPartido.cancelado)
        .map((a) => a.fechaHora)
        .toList();
    if (anteriores.isEmpty) return null;
    anteriores.sort();
    // 0098: con aleatoria, el FINAL de la ventana (la hora exacta solo la sabe el servidor; ver core/apertura.dart)
    if (aperturaAleatoria) return anteriores.last.add(Duration(minutes: duracionPartidoMin + 180));
    return anteriores.last.add(Duration(minutes: duracionPartidoMin, hours: horasAperturaConvocatoria));
  }

  /// Cuándo se abre la convocatoria de [p] para el primer grupo (null = ya abierta).
  DateTime? abreConvocatoria(Partido p, List<Partido> todos) {
    if (!conApertura) return null;
    final abre = _baseConvocatoria(p, todos);
    return abre != null && abre.isAfter(DateTime.now()) ? abre : null;
  }

  /// Cuándo puede apuntarse alguien de [rango] (null = ya puede). Igual que `convocatoria_abre_para` (0050).
  DateTime? abreConvocatoriaPara(Partido p, List<Partido> todos, RangoMiembro rango) {
    final base = _baseConvocatoria(p, todos);
    if (base == null) return null;
    final DateTime? abre = switch (modoConvocatoria) {
      'apertura' => rango == RangoMiembro.fijo ? null : base,
      'turnos' => base.add(Duration(hours: horasTurno * switch (rango) {
            RangoMiembro.fijo => 0,
            RangoMiembro.reserva => 1,
            RangoMiembro.invitado => 2,
          })),
      _ => null,
    };
    return abre != null && abre.isAfter(DateTime.now()) ? abre : null;
  }

  /// Hasta cuándo tienen los fijos su plaza guardada.
  DateTime finReservaFijos(Partido p) => p.fechaHora.subtract(Duration(hours: horasReservaFijos));

  /// Equipación de cada equipo (1, 2, 3, 4), elegida por el admin. Ver core/equipaciones.dart.
  final List<Equipacion> equipaciones;

  /// Normas acordadas en la liga (texto libre del admin, se muestra en la Guía).
  final String? normas;

  /// v0.3b: 'rapida' (una nota general por compañero) | 'detallada' (nota por aspecto).
  final String modoValoracion;
  final bool soloMejor;

  /// 0053: puntos de votación del podio (1.º, 2.º, 3.º) en modo 'podio'.
  final List<int> puntosPodio;
  bool get votaPodio => modoValoracion == 'podio';
  /// 0097: en modo podio, cada jugador vota solo al mejor del partido.
  bool get votaSoloMejor => votaPodio && soloMejor;
  bool get valoracionDetallada => valoracionAvanzada && modoValoracion == 'detallada';

  // ---- v0.3: convocatoria con fijos y cobro ----
  /// 'prioridad' (fijos que vuelven, reservas, invitados) | 'anotacion' (por orden de apuntarse).
  final String ordenEspera;

  /// 0068: 'por_partido' (reparto igual) | 'invitados_resto' | 'tarifa_plana' | 'cuota_mensual' | 'factura_mensual'.
  final String modoCobro;

  /// 0068: tarifa plana por partido, cuota mensual de los fijos, redondeo al alza (0 · 0,5 · 1) y multa por baja el mismo día.
  final double? tarifaPlana, cuotaMensual;

  /// 0071: coordenadas del campo (para el tiempo), revelar equipos con suspense y liga sin anuncios.
  final double? campoLat, campoLon;
  final bool revelarEquipos, sinPublicidad;
  /// 0092: tarjetas y sanciones (opción avanzada): partidos de sanción por cada roja.
  final bool tarjetasActivas;
  final int sancionRoja;

  /// 0074: lo que cobra el campo (por partido o al mes) y el suplemento de luz por partido.
  final double? pistaImporte, luzImporte;
  final String pistaPeriodo;
  final double redondeo, multaBajaTarde;

  /// Precio fijo por partido para reservas e invitados; null = variable (misma cuota que los fijos).
  final double? precioInvitado;
  final int? plazasFijas;

  bool get facturaMensual => modoCobro == 'factura_mensual';
  bool get esperaPorPrioridad => ordenEspera != 'anotacion';

  final String id, nombre, codigoInvitacion;

  /// Parámetros del mercado Fantasy (columnas de `ligas`, ver docs/mercado_fantasy.md §2).
  final ParamsFantasy fantasy;
  final String? descripcion, ciudad, campoNombre, campoMapsUrl;
  final double? precioEstimado;
  final int jugadoresPorEquipo, numEquipos, plazas;
  final bool publica, requiereAprobacion, puntuarPorPosicion;

  String get formato =>
      esFutbol ? modalidad == 'sala' ? trf('Fútbol sala {a} × {a} · {b} equipos', {'a': jugadoresPorEquipo, 'b': numEquipos}) : trf('Fútbol {a} · {b} equipos', {'a': jugadoresPorEquipo, 'b': numEquipos}) : trf('{a} × {a} · {b} equipos', {'a': jugadoresPorEquipo, 'b': numEquipos});

  factory Liga.fromMap(Map<String, dynamic> m) {
    final jpe = toInt(m['jugadores_por_equipo'], 5);
    final ne = toInt(m['num_equipos'], 2);
    return Liga(
      id: m['id'] as String,
      nombre: m['nombre'] as String,
      descripcion: m['descripcion'] as String?,
      ciudad: m['ciudad'] as String?,
      campoNombre: m['campo_nombre'] as String?,
      campoMapsUrl: m['campo_maps_url'] as String?,
      precioEstimado: toDouble(m['precio_estimado']),
      jugadoresPorEquipo: jpe,
      numEquipos: ne,
      plazas: toInt(m['plazas'], jpe * ne),
      publica: m['visibilidad'] == 'publica',
      requiereAprobacion: (m['requiere_aprobacion'] ?? true) as bool,
      puntuarPorPosicion: (m['puntuar_por_posicion'] ?? false) as bool,
      codigoInvitacion: (m['codigo_invitacion'] ?? '') as String,
      fantasy: ParamsFantasy.fromMap(m),
      ordenEspera: (m['orden_espera'] ?? 'prioridad') as String,
      modoCobro: (m['modo_cobro'] ?? 'por_partido') as String,
      precioInvitado: toDouble(m['precio_invitado']),
      tarifaPlana: toDouble(m['tarifa_plana']),
      campoLat: toDouble(m['campo_lat']),
      campoLon: toDouble(m['campo_lon']),
      revelarEquipos: (m['revelar_equipos'] as bool?) ?? true,
      tarjetasActivas: (m['tarjetas_activas'] as bool?) ?? false,
      sancionRoja: (m['sancion_roja'] as num?)?.toInt() ?? 1,
      sinPublicidad: (m['sin_publicidad'] as bool?) ?? false,
      pistaImporte: toDouble(m['pista_importe']),
      pistaPeriodo: (m['pista_periodo'] as String?) ?? 'partido',
      luzImporte: toDouble(m['luz_importe']),
      cuotaMensual: toDouble(m['cuota_mensual']),
      redondeo: toDouble(m['redondeo']) ?? 0,
      multaBajaTarde: toDouble(m['multa_baja_tarde']) ?? 0,
      plazasFijas: m['plazas_fijas'] == null ? null : toInt(m['plazas_fijas']),
      modoValoracion: (m['modo_valoracion'] ?? 'rapida') as String,
      soloMejor: (m['solo_mejor'] ?? false) as bool,
      puntosPodio: m['puntos_podio'] is List && (m['puntos_podio'] as List).length == 3
          ? [for (final x in m['puntos_podio'] as List) toInt(x)]
          : const [5, 3, 1],
      equipaciones: m['equipaciones'] is List
          ? [for (final e in m['equipaciones'] as List) Equipacion.fromMap((e as Map).cast<String, dynamic>())]
          : Equipacion.porDefecto,
      normas: m['normas'] as String?,
      modoConvocatoria: (m['modo_convocatoria'] ?? 'clasica') as String,
      duracionPartidoMin: toInt(m['duracion_partido_min'], 60),
      horasAperturaConvocatoria: toInt(m['horas_apertura_convocatoria'], 2),
      aperturaAleatoria: (m['apertura_aleatoria'] ?? true) as bool,
      espectadoresPermitidos: (m['espectadores_permitidos'] ?? false) as bool,
      espectadoresMax: toInt(m['espectadores_max'], 10),
      espectadoresAprobacion: (m['espectadores_aprobacion'] ?? true) as bool,
      horasReservaFijos: toInt(m['horas_reserva_fijos'], 24),
      fantasyActivo: (m['fantasy_activo'] ?? true) as bool,
      prediccionActiva: (m['prediccion_activa'] ?? true) as bool,
      porraActiva: hayPorra && (m['porra_activa'] ?? false) as bool,
      porraModo: (m['porra_modo'] ?? 'puntos') as String,
      porraMax: toDouble(m['porra_max']),
      avisosHumor: (m['avisos_humor'] ?? true) as bool,
      valoracionAvanzada: (m['valoracion_avanzada'] ?? false) as bool,
      modalidad: (m['modalidad'] ?? 'f7') as String,
      deporte: (m['deporte'] ?? 'futbol') as String,
      nivelJuego: m['nivel_juego'] as String?,
      publico: (m['publico'] ?? false) as bool,
      tokenPublico: m['token_publico'] as String?,
      publicoNombres: (m['publico_nombres'] ?? 'inicial') as String,
      publicoSolicitudes: (m['publico_solicitudes'] ?? true) as bool,
      reglasDeporte: Map<String, dynamic>.from((m['reglas_deporte'] as Map?) ?? const {}),
      recordatorioDeudas: (m['recordatorio_deudas'] ?? 'mensual') as String,
      bizumTelefono: m['bizum_telefono'] as String?,
      color: m['color'] as String?,
      logoUrl: m['logo_url'] as String?,
      porraModulos: {
        for (final e in ((m['porra_modulos'] as Map?) ?? const {}).entries) '${e.key}': e.value == true,
      },
      modoEquipos: (m['modo_equipos'] ?? 'admin') as String,
      capitanesPorEquipo: toInt(m['capitanes_por_equipo'], 1),
      nivel: (m['nivel'] ?? 'avanzado') as String,
      comprasDinero: (m['compras_dinero'] ?? true) as bool,
      horasTurno: toInt(m['horas_turno'], 24),
      minimoJugadores: m['minimo_jugadores'] == null ? null : toInt(m['minimo_jugadores']),
      horasDecision: toInt(m['horas_decision'], 24),
      quienRellena: (m['quien_rellena'] ?? 'jugadores') as String,
      minutosVotacion: toInt(m['minutos_votacion'], 60),
      abrirSolo: (m['abrir_solo'] ?? true) as bool,
      arbitroId: m['arbitro_id'] as String?,
    );
  }
}

/// Parámetros del mercado Fantasy de una liga. Los valores por defecto son los de la especificación.
class ParamsFantasy {
  const ParamsFantasy({
    this.precioMin = 15,
    this.precioMax = 155,
    this.maxPlantilla = 10,
    this.bonusNoHabitual = 1.5,
    this.horasCierreAlineacion = 2,
    this.ingresoPorPunto = 0.5,
    this.comisionVenta = 0.05,
    this.kEncuesta = 5,
    this.maxVariacion = 0.15,
    this.bonusRoles = true,
    this.copiasPorJugador = 2,
    this.costeSubidaClausula = 0.10,
    this.proteccionJornadas = 1,
    this.proteccionDias = 7,
    this.cesionPctMin = 0.05,
    this.cesionPctMax = 0.30,
    this.horasCaducidadOferta = 48,
    this.partidosMinRendimiento = 3,
    this.cesionesActivas = false,
    this.verCalidad = false,
    this.valorBase = 50,
    this.presupuestoFijo,
    this.presupuestoInicial,
    this.modoInicio = 'reparto',
    this.modoCopias = 'clasico',
    this.inflacionEscasez = false,
    this.clausulaPct = 1.5,
    this.modoAlineacion = 'tactico',
    this.suplentes = 1,
    this.sencillo = false,
    this.capitanActivo = true,
    this.arieteActivo = true,
    this.primaInversa = 0,
    this.subastaTipo = 'abierta',
    this.subastaLote = 1,
    this.subastaHoras = 24,
    this.subastaHora = '10:00',
    this.subastaPujaMin,
    this.autoFichaje = true,
    this.herenciaTemporada = 'ninguna',
  });

  // ---- Fase 2 (0054) ----
  /// Valor de un jugador medio (M). Presupuesto por defecto = jugadores por equipo × base + base / 5.
  final double valorBase;
  final double? presupuestoFijo, presupuestoInicial, subastaPujaMin;

  /// 'reparto' | 'mercado' | 'subasta' | 'draft'
  final String modoInicio;

  /// 'clasico' | 'rareza'
  final String modoCopias;
  final bool inflacionEscasez, capitanActivo, arieteActivo, autoFichaje;

  /// Cláusula al fichar = precio pagado × clausulaPct.
  final double clausulaPct, primaInversa;

  /// 'tactico' | 'libre'
  final String modoAlineacion;
  final int suplentes, subastaLote, subastaHoras;

  /// 'abierta' | 'ciega'
  final String subastaTipo;
  final String subastaHora;

  /// 'ninguna' | 'reinicio' | 'valor' | 'bonus'
  final String herenciaTemporada;
  // 0060: sin puntos por rol no hay posiciones (alineación libre aunque la liga diga táctica)
  bool get tactica => modoAlineacion == 'tactico' && bonusRoles;
  /// 0059: modo sencillo (sin roles, ariete ni cesiones; alineación en lista).
  final bool sencillo;

  final double precioMin, precioMax, bonusNoHabitual, horasCierreAlineacion, ingresoPorPunto, comisionVenta;
  final double kEncuesta, maxVariacion;
  final int maxPlantilla;

  // ---- Ampliación 0.2 (migraciones 0010–0014) ----
  /// Si el rol en la alineación (POR/DEF/MED/DEL) da bonus; si no, es solo estético.
  final bool bonusRoles;

  /// Fichas de cada jugador (las calcula el backend; solo lectura).
  final int copiasPorJugador;

  /// Fracción de la subida de cláusula que se paga al subirla (0,10 = 10 %).
  final double costeSubidaClausula;
  final int proteccionJornadas;

  /// Días que un fichaje no se puede clausular (0027).
  final int proteccionDias;

  /// % de cesión permitido, como fracción 0–1.
  final double cesionPctMin, cesionPctMax;
  final int horasCaducidadOferta, partidosMinRendimiento;

  /// Cesiones de jugadores entre mánagers (0039): opcional, desactivadas por defecto.
  final bool cesionesActivas;
  /// 0090: la sección «Calidad» de la ficha solo se ve si la liga la activa.
  final bool verCalidad;

  /// Coste de subir una cláusula de [actual] a [nueva] (bajarla es gratis).
  double costeSubida(double actual, double nueva) => nueva > actual ? (nueva - actual) * costeSubidaClausula : 0;

  /// Momento en que se cierra la alineación (y el mercado) para un partido.
  DateTime cierre(DateTime fechaHoraPartido) =>
      fechaHoraPartido.subtract(Duration(minutes: (horasCierreAlineacion * 60).round()));

  /// Lo que se recibe al vender a [precio].
  double precioVenta(double precio) => precio * (1 - comisionVenta);

  factory ParamsFantasy.fromMap(Map<String, dynamic> m) => ParamsFantasy(
        precioMin: toDouble(m['precio_min']) ?? 1,
        precioMax: toDouble(m['precio_max']) ?? 12,
        maxPlantilla: toInt(m['max_plantilla'], 10),
        bonusNoHabitual: toDouble(m['bonus_no_habitual']) ?? 1.5,
        horasCierreAlineacion: toDouble(m['horas_cierre_alineacion']) ?? 2,
        ingresoPorPunto: toDouble(m['ingreso_por_punto']) ?? 0.10,
        comisionVenta: toDouble(m['comision_venta']) ?? 0.05,
        kEncuesta: toDouble(m['k_encuesta']) ?? 5,
        maxVariacion: toDouble(m['max_variacion']) ?? 0.15,
        bonusRoles: (m['bonus_roles'] ?? true) as bool,
        copiasPorJugador: toInt(m['copias_por_jugador'], 2),
        costeSubidaClausula: toDouble(m['coste_subida_clausula']) ?? 0.10,
        proteccionJornadas: toInt(m['proteccion_jornadas'], 1),
        proteccionDias: toInt(m['proteccion_dias'], 7),
        cesionPctMin: toDouble(m['cesion_pct_min']) ?? 0.05,
        cesionPctMax: toDouble(m['cesion_pct_max']) ?? 0.30,
        horasCaducidadOferta: toInt(m['horas_caducidad_oferta'], 48),
        partidosMinRendimiento: toInt(m['partidos_min_rendimiento'], 3),
        cesionesActivas: (m['cesiones_activas'] ?? false) as bool,
        verCalidad: (m['fantasy_ver_calidad'] ?? false) as bool,
        valorBase: toDouble(m['valor_base']) ?? 50,
        presupuestoFijo: toDouble(m['presupuesto_fijo']),
        presupuestoInicial: toDouble(m['presupuesto_inicial']),
        modoInicio: (m['modo_inicio'] ?? 'reparto') as String,
        modoCopias: (m['modo_copias'] ?? 'clasico') as String,
        inflacionEscasez: (m['inflacion_escasez'] ?? false) as bool,
        clausulaPct: toDouble(m['clausula_pct']) ?? 1.5,
        modoAlineacion: (m['modo_alineacion'] ?? 'tactico') as String,
        suplentes: toInt(m['suplentes'], 1),
        sencillo: (m['fantasy_sencillo'] ?? false) as bool,
        capitanActivo: (m['capitan_activo'] ?? true) as bool,
        arieteActivo: (m['ariete_activo'] ?? true) as bool,
        primaInversa: toDouble(m['prima_inversa']) ?? 0,
        subastaTipo: (m['subasta_tipo'] ?? 'abierta') as String,
        subastaLote: toInt(m['subasta_lote'], 1),
        subastaHoras: toInt(m['subasta_horas'], 24),
        subastaHora: ((m['subasta_hora'] ?? '10:00') as String).substring(0, 5),
        subastaPujaMin: toDouble(m['subasta_puja_min']),
        autoFichaje: (m['auto_fichaje'] ?? true) as bool,
        herenciaTemporada: (m['herencia_temporada'] ?? 'ninguna') as String,
      );

  Map<String, dynamic> toMap() => {
        'precio_min': precioMin,
        'precio_max': precioMax,
        'max_plantilla': maxPlantilla,
        'bonus_no_habitual': bonusNoHabitual,
        'horas_cierre_alineacion': horasCierreAlineacion,
        'ingreso_por_punto': ingresoPorPunto,
        'comision_venta': comisionVenta,
        'bonus_roles': bonusRoles,
        'cesiones_activas': cesionesActivas,
        'fantasy_ver_calidad': verCalidad,
        'coste_subida_clausula': costeSubidaClausula,
        'proteccion_jornadas': proteccionJornadas,
        'proteccion_dias': proteccionDias,
        'cesion_pct_min': cesionPctMin,
        'cesion_pct_max': cesionPctMax,
        'horas_caducidad_oferta': horasCaducidadOferta,
        'partidos_min_rendimiento': partidosMinRendimiento,
      };
}

class Miembro {
  Miembro({
    required this.id,
    required this.ligaId,
    this.perfilId,
    this.nombreProvisional,
    this.posicionLiga,
    required this.rol,
    required this.estado,
    this.perfil,
    this.rango = RangoMiembro.reserva,
    this.espectador = false,
    this.posiciones = const [],
  });

  /// 0102: juega al Fantasy de la liga pero no los partidos.
  final bool espectador;

  /// 0105: posiciones del deporte de la liga (una o dos). En fútbol se usa [posicion].
  final List<String> posiciones;

  /// Rango en la liga (v0.3): fijo, reserva o invitado.
  final RangoMiembro rango;

  final String id, ligaId;
  final String? perfilId, nombreProvisional;

  /// Posición propia en esta liga (si es nula se usa la del perfil), como `posicion_de()` en SQL.
  final String? posicionLiga;
  final RolLiga rol;
  final EstadoMiembro estado;
  final Perfil? perfil;

  bool get esAdmin => rol == RolLiga.admin;
  bool get registrado => perfilId != null;
  String? get posicion => posicionLiga ?? perfil?.posicion;
  bool get esPortero => posicion == 'portero';

  String get nombre {
    final p = perfil;
    if (p != null) return (p.apodo?.isNotEmpty ?? false) ? p.apodo! : p.nombre;
    return nombreProvisional ?? '—';
  }

  String get inicial => nombre.isEmpty ? '?' : String.fromCharCode(nombre.runes.first).toUpperCase();

  /// Select con el perfil embebido (FK miembros.perfil_id → perfiles.id).
  /// Columnas explícitas: `token_invitacion` y `contacto` no son legibles (ver `enlaces_invitacion`).
  static const select = 'id, liga_id, perfil_id, nombre_provisional, posicion, rol, estado, rango, espectador, posiciones, invitado_por, unido_en, '
      'perfil:perfiles!miembros_perfil_id_fkey(id, nombre, apodo, avatar_url, posicion, edad, dorsal)';

  factory Miembro.fromMap(Map<String, dynamic> m) => Miembro(
        id: m['id'] as String,
        ligaId: m['liga_id'] as String,
        perfilId: m['perfil_id'] as String?,
        nombreProvisional: m['nombre_provisional'] as String?,
        posicionLiga: m['posicion'] as String?,
        rol: _enum(RolLiga.values, m['rol'], RolLiga.jugador),
        estado: _enum(EstadoMiembro.values, m['estado'], EstadoMiembro.activo),
        perfil: m['perfil'] == null ? null : Perfil.fromMap(m['perfil'] as Map<String, dynamic>),
        rango: rangoDe(m['rango']) ?? RangoMiembro.reserva,
        espectador: (m['espectador'] ?? false) as bool,
        posiciones: [for (final x in (m['posiciones'] as List? ?? const [])) x as String],
      );
}

/// Liga a la que pertenece el usuario + su ficha de miembro en ella.
class MiLiga {
  MiLiga(this.liga, this.yo);
  final Liga liga;
  final Miembro yo;
  bool get soyAdmin => yo.esAdmin;
}

class Partido {
  /// 0106: plazas abiertas a gente de fuera (solo este partido).
  final int plazasPublicas;
  final DateTime? publicoHasta;
  final bool publicoAprobar;
  final String? publicoNivel;
  final double? publicoPrecio;

  Partido({
    this.plazasPublicas = 0,
    this.publicoHasta,
    this.publicoAprobar = true,
    this.publicoNivel,
    this.publicoPrecio,
    required this.id,
    required this.ligaId,
    required this.fechaHora,
    required this.horaConfirmada,
    this.campoMapsUrl,
    required this.plazas,
    required this.numEquipos,
    required this.costeTotal,
    required this.estado,
    this.votacionCierra,
    this.faltaActa = false,
    this.equiposPor,
    this.equiposEn,
    this.temporadaId,
    this.arbitroId,
    this.eventoEspecial,
    this.desgloseCobro,
    this.conLuz = false,
    this.costeExtra = 0,
    this.costeNota,
    this.costeAuto = true,
  });

  /// 0074: el partido lleva luz, un extra (con nota) y si su coste sigue a la estimación de la liga.
  final bool conLuz, costeAuto;
  final double costeExtra;
  final String? costeNota;

  final String id, ligaId;
  final String? temporadaId;

  /// 0068: cuentas del partido (coste, invitados, cuota, redondeo y lo que fue al bote).
  final Map<String, dynamic>? desgloseCobro;
  /// 0050: árbitro de este partido (si no, el de la liga).
  final String? arbitroId;

  /// 0054: 'doble_puntos' | 'goles_dobles' | null.
  final String? eventoEspecial;
  final DateTime fechaHora;
  final bool horaConfirmada;
  final String? campoMapsUrl;
  final int plazas, numEquipos;
  final double costeTotal;
  final EstadoPartido estado;
  final DateTime? votacionCierra;

  /// 0131: la votación cerró sin acta: los puntos esperan a que alguien ponga el resultado.
  final bool faltaActa;

  /// 0062: qué admin (o capitán) confirmó los equipos y cuándo.
  final String? equiposPor;
  final DateTime? equiposEn;

  factory Partido.fromMap(Map<String, dynamic> m) => Partido(
        id: m['id'] as String,
        ligaId: m['liga_id'] as String,
        fechaHora: DateTime.parse(m['fecha_hora'] as String),
        horaConfirmada: (m['hora_confirmada'] ?? false) as bool,
        campoMapsUrl: m['campo_maps_url'] as String?,
        plazas: toInt(m['plazas'], 10),
        numEquipos: toInt(m['num_equipos'], 2),
        costeTotal: toDouble(m['coste_total']) ?? 0,
        estado: _enum(EstadoPartido.values, m['estado'], EstadoPartido.abierto),
        votacionCierra: m['votacion_cierra'] == null ? null : DateTime.parse(m['votacion_cierra'] as String),
        faltaActa: (m['falta_acta'] as bool?) ?? false,
        equiposPor: m['equipos_por'] as String?,
        equiposEn: m['equipos_en'] == null ? null : DateTime.parse(m['equipos_en'] as String),
        temporadaId: m['temporada_id'] as String?,
        arbitroId: m['arbitro_id'] as String?,
        eventoEspecial: m['evento_especial'] as String?,
        desgloseCobro: m['desglose_cobro'] == null ? null : Map<String, dynamic>.from(m['desglose_cobro'] as Map),
        conLuz: (m['con_luz'] as bool?) ?? false,
        costeExtra: toDouble(m['coste_extra']) ?? 0,
        costeNota: m['coste_nota'] as String?,
        costeAuto: (m['coste_auto'] as bool?) ?? true,
        plazasPublicas: toInt(m['plazas_publicas'], 0),
        publicoHasta: m['publico_hasta'] == null ? null : DateTime.parse(m['publico_hasta'] as String),
        publicoAprobar: (m['publico_aprobar'] as bool?) ?? true,
        publicoNivel: m['publico_nivel'] as String?,
        publicoPrecio: toDouble(m['publico_precio']),
      );
}

/// 0068: modos de cobro (id, título, explicación corta).
const modosCobro = <(String, String, String)>[
  ('por_partido', 'Reparto igual', 'Se divide entre todos los que juegan.'),
  ('invitados_resto', 'Invitados con tarifa y fijos el resto', 'Los de fuera pagan su tarifa; lo que falta, los fijos.'),
  ('tarifa_plana', 'Tarifa plana para todos', 'Todos pagan lo mismo. Lo que sobra o falta, al bote.'),
  ('cuota_mensual', 'Cuota mensual de los fijos', 'Los fijos pagan al mes. Lo de los demás va al bote.'),
  ('factura_mensual', 'Factura mensual del campo', 'A fin de mes, cada fijo paga según lo que jugó.'),
];

class Inscripcion {
  Inscripcion({required this.miembroId, required this.estado, required this.inscritoEn, this.equipo, this.rango,
      this.capitan = false});
  final String miembroId;

  /// 0042: capitán de su equipo en este partido (forma los equipos).
  final bool capitan;
  final EstadoInscripcion estado;
  final DateTime inscritoEn;
  final int? equipo;

  /// Rango del miembro en el momento de inscribirse/jugar (`convocatorias.rango`, v0.3).
  /// Nulo en partidos anteriores: usar el rango actual del miembro.
  final RangoMiembro? rango;

  factory Inscripcion.fromMap(Map<String, dynamic> m) => Inscripcion(
        miembroId: m['miembro_id'] as String,
        estado: _enum(EstadoInscripcion.values, m['estado'], EstadoInscripcion.duda),
        inscritoEn: DateTime.parse(m['inscrito_en'] as String),
        equipo: m['equipo'] == null ? null : toInt(m['equipo']),
        rango: rangoDe(m['rango']),
        capitan: (m['capitan'] ?? false) as bool,
      );
}

/// Orden real de la lista de espera según la regla de la liga (v0.3, igual que `promover_espera`):
/// - prioridad: fijos que vuelven, luego reservas, luego invitados; dentro de cada grupo por `inscrito_en`.
/// - anotacion: solo por `inscrito_en`.
List<Inscripcion> ordenarEspera(
  List<Inscripcion> espera,
  Map<String, Miembro> miembros, {
  required bool porPrioridad,
}) {
  // 0042 (como `rellenar_plazas`): primero un fijo que esperaba; luego, por orden de apuntarse.
  RangoMiembro rango(Inscripcion i) => i.rango ?? miembros[i.miembroId]?.rango ?? RangoMiembro.reserva;
  final lista = [...espera];
  lista.sort((a, b) {
    // 0050: en «orden de llegada» y «mínimo» no hay prioridad para los fijos
    final fa = porPrioridad && rango(a) == RangoMiembro.fijo ? 0 : 1,
        fb = porPrioridad && rango(b) == RangoMiembro.fijo ? 0 : 1;
    if (fa != fb) return fa.compareTo(fb);
    return a.inscritoEn.compareTo(b.inscritoEn);
  });
  return lista;
}

/// Temporada: partidos recurrentes entre dos fechas (v0.3, tabla `temporadas`).
class Temporada {
  Temporada({
    required this.id,
    this.nombre,
    required this.desde,
    required this.hasta,
    required this.diasSemana,
    required this.hora,
    required this.horaFija,
    this.costePartido = 0,
  });
  final String id;
  final String? nombre;
  final DateTime desde, hasta;

  /// 1 = lunes … 7 = domingo.
  final List<int> diasSemana;

  /// 'HH:MM[:SS]'.
  final String hora;
  final bool horaFija;
  final double costePartido;

  factory Temporada.fromMap(Map<String, dynamic> m) => Temporada(
        id: m['id'] as String,
        nombre: m['nombre'] as String?,
        desde: DateTime.parse(m['desde'] as String),
        hasta: DateTime.parse(m['hasta'] as String),
        diasSemana: [for (final d in (m['dias_semana'] as List? ?? const [])) toInt(d)],
        hora: (m['hora'] ?? '') as String,
        horaFija: (m['hora_fija'] ?? true) as bool,
        costePartido: toDouble(m['coste_partido']) ?? 0,
      );
}

/// Días de lunes a domingo en el idioma elegido: la inicial y el nombre (en español, «los sábados»).
List<String> get nombresDiasCortos => idiomaActual == 'es' ? const ['L', 'M', 'X', 'J', 'V', 'S', 'D'] : _dias('EEEEE');
List<String> get nombresDias =>
    idiomaActual == 'es' ? const ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábados', 'domingos'] : _dias('EEEE');
List<String> _dias(String formato) =>
    [for (var d = 1; d <= 7; d++) DateFormat(formato, idiomaActual).format(DateTime(2024, 1, d))]; // el 1-1-2024 fue lunes

class Encuentro {
  Encuentro({
    required this.n,
    required this.equipoLocal,
    required this.equipoVisitante,
    required this.golesLocal,
    required this.golesVisitante,
    this.confianza,
    this.enDisputa = false,
    this.conResultado = true,
  });
  /// false: aún no hay resultado cerrado (los goles valen 0 solo de relleno).
  final bool conResultado;
  final int n, equipoLocal, equipoVisitante, golesLocal, golesVisitante;
  final double? confianza;
  final bool enDisputa;

  factory Encuentro.fromMap(Map<String, dynamic> m) => Encuentro(
        n: toInt(m['n'], 1),
        equipoLocal: toInt(m['equipo_local'], 1),
        equipoVisitante: toInt(m['equipo_visitante'], 2),
        golesLocal: toInt(m['goles_local']),
        golesVisitante: toInt(m['goles_visitante']),
        confianza: toDouble(m['confianza']),
        enDisputa: (m['en_disputa'] ?? false) as bool,
        conResultado: m['goles_local'] != null && m['goles_visitante'] != null,
      );
}

class Aspecto {
  Aspecto({required this.clave, required this.nombre, required this.orden, required this.activo, this.aplicaA = 'todos'});
  final String clave, nombre;
  final int orden;
  final bool activo;

  /// 'todos' | 'porteros' | 'campo' (el backend rechaza valoraciones que no apliquen).
  final String aplicaA;

  bool aplicaAJugador({required bool portero}) =>
      aplicaA == 'todos' || (aplicaA == 'porteros' ? portero : !portero);

  factory Aspecto.fromMap(Map<String, dynamic> m) => Aspecto(
        clave: m['clave'] as String,
        nombre: (m['nombre'] ?? m['clave']) as String,
        orden: toInt(m['orden']),
        activo: (m['activo'] ?? true) as bool,
        aplicaA: (m['aplica_a'] ?? 'todos') as String,
      );
}

class Disputa {
  Disputa({
    required this.id,
    required this.tipo,
    this.sujetoId,
    this.campo,
    this.n,
    required this.valores,
    required this.resuelta,
    this.valorFinal,
    this.valorPropuesto,
  });

  /// 0047: lo que propone la app (lo más probable ponderando los partes).
  final int? valorPropuesto;

  final String id, tipo;
  final String? sujetoId, campo;
  final int? n;

  /// Valor reportado → número de jugadores que lo reportaron.
  final Map<String, int> valores;
  final bool resuelta;
  final num? valorFinal;

  factory Disputa.fromMap(Map<String, dynamic> m) {
    final raw = (m['valores'] as Map?) ?? const {};
    return Disputa(
      id: m['id'].toString(),
      tipo: (m['tipo'] ?? 'jugador') as String,
      sujetoId: m['sujeto_id'] as String?,
      campo: m['campo'] as String?,
      n: m['n'] == null ? null : toInt(m['n']),
      valores: {for (final e in raw.entries) e.key.toString(): toInt(e.value)},
      resuelta: (m['resuelta'] ?? false) as bool,
      valorFinal: m['valor_final'] as num?,
      valorPropuesto: m['valor_propuesto'] == null ? null : toInt(m['valor_propuesto']),
    );
  }
}

class PuntosFantasy {
  PuntosFantasy({
    required this.miembroId,
    required this.total,
    required this.desglose,
    this.notaMedia,
    required this.esMvp,
    this.partidoId,
    this.fecha,
    this.puesto,
  });
  final String miembroId;
  final String? partidoId;
  final double total;
  final Map<String, dynamic> desglose;
  final double? notaMedia;
  final bool esMvp;
  final DateTime? fecha;

  /// 0053: 1 (MVP), 2 o 3 si quedó en el podio del partido.
  final int? puesto;

  factory PuntosFantasy.fromMap(Map<String, dynamic> m) => PuntosFantasy(
        miembroId: m['miembro_id'] as String,
        partidoId: m['partido_id'] as String?,
        total: toDouble(m['total']) ?? 0,
        desglose: (m['desglose'] as Map?)?.cast<String, dynamic>() ?? const {},
        notaMedia: toDouble(m['nota_media']),
        esMvp: (m['es_mvp'] ?? false) as bool,
        puesto: m['puesto'] == null ? null : toInt(m['puesto']),
        fecha: (m['partido'] is Map && m['partido']['fecha_hora'] != null)
            ? DateTime.parse(m['partido']['fecha_hora'] as String)
            : null,
      );
}

class Rendimiento {
  Rendimiento({
    required this.miembroId,
    required this.partidos,
    required this.puntosTotal,
    required this.puntosMedia,
    required this.goles,
    required this.golesPartido,
    required this.asistencias,
    this.notaMedia,
    required this.mvps,
    this.pctVictorias,
  });

  final String miembroId;
  final int partidos, goles, asistencias, mvps;
  final double puntosTotal, puntosMedia, golesPartido;
  final double? notaMedia, pctVictorias;

  factory Rendimiento.fromMap(Map<String, dynamic> m) => Rendimiento(
        miembroId: m['miembro_id'] as String,
        partidos: toInt(m['partidos']),
        puntosTotal: toDouble(m['puntos_total']) ?? 0,
        puntosMedia: toDouble(m['puntos_media']) ?? 0,
        goles: toInt(m['goles']),
        golesPartido: toDouble(m['goles_partido']) ?? 0,
        asistencias: toInt(m['asistencias']),
        notaMedia: toDouble(m['nota_media']),
        mvps: toInt(m['mvps']),
        pctVictorias: toDouble(m['pct_victorias']),
      );
}

class Saldo {
  Saldo({required this.miembroId, required this.saldo});
  final String miembroId;
  final double saldo;
  factory Saldo.fromMap(Map<String, dynamic> m) =>
      Saldo(miembroId: m['miembro_id'] as String, saldo: toDouble(m['saldo']) ?? 0);
}

class Movimiento {
  Movimiento({required this.id, required this.miembroId, required this.tipo, required this.importe, this.concepto, required this.fecha});
  final String id, miembroId, tipo;
  final double importe;
  final String? concepto;
  final DateTime fecha;

  factory Movimiento.fromMap(Map<String, dynamic> m) => Movimiento(
        id: m['id'] as String,
        miembroId: m['miembro_id'] as String,
        tipo: m['tipo'] as String,
        importe: toDouble(m['importe']) ?? 0,
        concepto: m['concepto'] as String?,
        fecha: DateTime.parse(m['fecha'] as String),
      );
}

class Factura {
  Factura({
    required this.id,
    required this.archivoPath,
    this.nombreArchivo,
    this.importe,
    required this.fecha,
    this.notas,
    this.partidoId,
    this.periodoDesde,
    this.periodoHasta,
    this.liquidada = false,
  });
  final String id, archivoPath;
  final String? nombreArchivo, notas, partidoId;
  final double? importe;
  final DateTime fecha;

  /// Periodo que cubre una factura mensual (v0.3). Nulo = factura de un partido o sin periodo.
  final DateTime? periodoDesde, periodoHasta;
  final bool liquidada;

  bool get esMensual => periodoDesde != null && periodoHasta != null;

  factory Factura.fromMap(Map<String, dynamic> m) => Factura(
        id: m['id'] as String,
        archivoPath: m['archivo_path'] as String,
        nombreArchivo: m['nombre_archivo'] as String?,
        importe: toDouble(m['importe']),
        fecha: DateTime.parse(m['fecha'] as String),
        notas: m['notas'] as String?,
        partidoId: m['partido_id'] as String?,
        periodoDesde: m['periodo_desde'] == null ? null : DateTime.parse(m['periodo_desde'] as String),
        periodoHasta: m['periodo_hasta'] == null ? null : DateTime.parse(m['periodo_hasta'] as String),
        liquidada: (m['liquidada'] ?? false) as bool,
      );
}

/// Desglose de `simular_factura` / `liquidar_factura` (v0.3).
class LiquidacionFactura {
  LiquidacionFactura({
    required this.importe,
    required this.pagadoInvitados,
    required this.resto,
    required this.partidos,
    required this.cuota,
    required this.cargos,
  });
  final double importe, pagadoInvitados, resto, cuota;

  /// Nº total de asistencias que se reparten la factura (fijos; + no fijos si el precio es variable).
  final int partidos;

  /// Filas {miembro_id, partidos, importe}.
  final List<({String miembroId, int partidos, double importe})> cargos;

  factory LiquidacionFactura.fromMap(Map<String, dynamic> m) => LiquidacionFactura(
        importe: toDouble(m['importe']) ?? 0,
        pagadoInvitados: toDouble(m['pagado_invitados']) ?? 0,
        resto: toDouble(m['resto']) ?? 0,
        partidos: toInt(m['partidos']),
        cuota: toDouble(m['cuota']) ?? 0,
        cargos: [
          for (final c in (m['cargos'] as List? ?? const []))
            (
              miembroId: (c as Map)['miembro_id'] as String,
              partidos: toInt(c['partidos']),
              importe: toDouble(c['importe']) ?? 0,
            ),
        ],
      );
}

class Regla {
  Regla({required this.clave, this.posicion, required this.puntos});
  final String clave;
  final String? posicion;
  final double puntos;

  factory Regla.fromMap(Map<String, dynamic> m) => Regla(
        clave: m['clave'] as String,
        posicion: m['posicion'] as String?,
        puntos: toDouble(m['puntos']) ?? 0,
      );
}

/// Nombres legibles de las reglas de puntuación.
/// Nombres legibles de las reglas (0.2: puntos iguales para todos; la posición solo da bonus de rol
/// en la alineación Fantasy).
const nombresReglas = <String, String>{
  'jugado': 'Partido jugado',
  'victoria': 'Victoria (por encuentro)',
  'empate': 'Empate (por encuentro)',
  'gol': 'Gol',
  'asistencia': 'Asistencia',
  'parada_clave_2': 'Cada 2 paradas clave',
  'penalti_parado': 'Penalti parado',
  'penalti_fallado': 'Penalti fallado',
  'autogol': 'Autogol',
  'valoracion_max': 'Valoración de compañeros (máximo)',
  'mvp': 'MVP del partido',
  'rol_por_porteria_cero': 'Portero: su equipo no encaja',
  'rol_por_menos_goleado': 'Portero: su equipo, el menos goleado',
  'rol_por_encajados_3': 'Portero: cada 3 goles encajados',
  'rol_def_menos_goleado': 'Defensa: su equipo, el menos goleado',
  'rol_med_asistencia': 'Medio: extra por asistencia',
  'rol_del_gol': 'Delantero: extra por gol',
};

/// Claves de 0.1 que ya no se usan desde 0.2 (puntuación por posición fija).
bool reglaObsoleta(String clave) =>
    clave.startsWith('gol_') || clave.startsWith('porteria_cero_') || clave == 'goles_encajados_3';

String nombreRegla(String clave) => tr(nombresReglas[clave] ?? clave);

/// Nombres por defecto de los aspectos de valoración.
const nombresAspectos = <String, String>{
  'ataque': 'Ataque',
  'defensa': 'Defensa',
  'pase_vision': 'Pase y visión',
  'esfuerzo': 'Esfuerzo',
  'juego_limpio': 'Juego limpio',
  'porteria': 'Portería',
};

/// Equipación de un equipo: nombre («Blanco», «Petos»…) y color en hex (#RRGGBB); null = «de color» sin especificar.
class Equipacion {
  const Equipacion(this.nombre, [this.colorHex]);
  final String nombre;
  final String? colorHex;

  static const porDefecto = [
    Equipacion('Blanco', '#F4F4F2'),
    Equipacion('Color'),
    Equipacion('Negro', '#1E1E1E'),
    Equipacion('Petos', '#E8C21A'),
  ];

  factory Equipacion.fromMap(Map<String, dynamic> m) =>
      Equipacion((m['nombre'] ?? 'Equipo') as String, m['color'] as String?);

  Map<String, dynamic> toMap() => {'nombre': nombre, 'color': colorHex};
}

const nombresModalidad = <String, String>{
  'f3': 'Fútbol 3',
  'sala': 'Fútbol sala',
  'f7': 'Fútbol 7',
  'f8': 'Fútbol 8',
  'f11': 'Fútbol 11',
};


/// Niveles de liga (0045): qué se activa con cada uno. El avanzado parte del medio y se ajusta a mano.
const nivelesLiga = <(String, IconData, String, String)>[
  ('basico', Icons.directions_walk, 'Básico · Pachanga rápida',
      'Lo justo para organizar el partido y cobrar. Listo en 1 minuto.'),
  ('medio', Icons.directions_run, 'Medio · Liga entre amigos',
      hayPorra ? 'Lo básico más el Fantasy y una porra sencilla.' : 'Lo básico más un Fantasy sencillo.'),
  ('avanzado', Icons.bolt, 'Avanzado · Mánager Pro',
      'Todos los extras y personalización total de cada regla.'),
];

/// Nombre corto del nivel (para botones): Básico, Medio, Avanzado.
String nombreCortoNivel(String id) => switch (id) { 'basico' => 'Básico', 'avanzado' => 'Avanzado', _ => 'Medio' };

/// 0067: qué incluye cada modo, para compararlos de un vistazo (lo que no incluye sale tachado).
/// (icono, texto, básico, medio, avanzado)
const funcionesNivel = <(IconData, String, bool, bool, bool)>[
  (Icons.how_to_reg_outlined, 'Convocatoria: quién va y lista de espera', true, true, true),
  (Icons.balance, 'Equipos nivelados automáticos', true, true, true),
  (Icons.payments_outlined, 'Pagos y cobros', true, true, true),
  (Icons.emoji_events_outlined, 'Votación del Top 3 tras el partido', true, true, true),
  (Icons.leaderboard_outlined, 'Clasificación y estadísticas', true, true, true),
  (Icons.shield_outlined, 'Fantasy: fichar, alinear y sumar puntos', false, true, true),
  if (hayPorra) (Icons.casino_outlined, 'Porra: 1-X-2 y resultado exacto', false, true, true),
  (Icons.insights_outlined, 'Pronóstico del partido', false, true, true),
  (Icons.star_half_outlined, 'Valoración detallada por aspectos', false, false, true),
  (Icons.gavel, 'Subastas, cláusulas y cesiones', false, false, true),
  (Icons.sports_soccer, 'Capitán, ariete y alineación táctica', false, false, true),
  if (hayPorra) (Icons.layers_outlined, 'Porra completa: goleador, MVP y combinadas', false, false, true),
  (Icons.tune, 'Personalización total de cada regla', false, false, true),
];

/// Valores de cada nivel. [extra] sobrescribe (lo que el admin elige en el asistente).
Map<String, dynamic> ajustesNivel(String nivel, [Map<String, dynamic> extra = const {}]) => {
      'nivel': nivel,
      ...switch (nivel) {
        'basico' => {
            'fantasy_activo': false,
            'porra_activa': false,
            'prediccion_activa': false,
            'valoracion_avanzada': false,
            'modo_valoracion': 'podio',
            'solo_mejor': false,
            'quien_rellena': 'arbitro',
            'cesiones_activas': false,
            'modo_equipos': 'automatico',
          },
        'avanzado' => {
            'fantasy_activo': true,
            'fantasy_sencillo': false,
            'prediccion_activa': true,
            'valoracion_avanzada': true,
            'quien_rellena': 'arbitro',
            'modo_valoracion': 'detallada',
            'solo_mejor': false,
            'cesiones_activas': true,
            'modo_equipos': 'admin',
            'modo_copias': 'rareza',
            'modo_inicio': 'subasta',
            'ariete_activo': true,
            'capitan_activo': true,
            'bonus_roles': true,
            'modo_alineacion': 'tactico',
            'suplentes': 1,
            'porra_activa': hayPorra,
            'porra_modo': 'dinero',
            'porra_modulos': {'1x2': true, 'bote': true, 'goleador': true, 'mvp': true, 'combinadas': true, 'multiples': true, 'seguro': true},
          },
        _ => {
            'fantasy_activo': true,
            'fantasy_sencillo': true,
            'prediccion_activa': true,
            'valoracion_avanzada': false,
            // 0131: el acta la rellena el árbitro o el admin y los demás eligen a los tres mejores
            'modo_valoracion': 'podio',
            'solo_mejor': false,
            'quien_rellena': 'arbitro',
            'cesiones_activas': false,
            'modo_equipos': 'automatico',
            'modo_copias': 'clasico',
            'modo_inicio': 'mercado',
            'ariete_activo': false,
            'bonus_roles': false,
            'modo_alineacion': 'libre',
            'suplentes': 1,
            'porra_activa': hayPorra,
            'porra_modo': 'dinero',
            'porra_modulos': {'1x2': true, 'bote': true, 'goleador': false, 'mvp': false, 'combinadas': false, 'multiples': false, 'seguro': false},
          },
      },
      ...extra,
    };

/// 0063: al cambiar de modo una liga ya en marcha no se tocan el mercado ni la porra (se cambian en sus ajustes):
/// cambiar el tipo de mercado o las copias a mitad de temporada rompería las plantillas.
Map<String, dynamic> ajustesNivelEnMarcha(String nivel) => {
      for (final e in ajustesNivel(nivel).entries)
        if (!const {'modo_inicio', 'modo_copias', 'porra_activa', 'porra_modo', 'porra_modulos', 'fantasy_sencillo', 'quien_rellena'}.contains(e.key))
          e.key: e.value,
    };

/// 0063: cómo se reparten los jugadores al empezar el Fantasy (valor, nombre, explicación de 2 líneas).
const tiposMercado = <(String, IconData, String, String)>[
  ('mercado', Icons.storefront_outlined, 'Mercado libre',
      'Cada uno ficha a quien quiera con su presupuesto.\nEl más rápido y el más sencillo.'),
  ('subasta', Icons.gavel, 'Subasta diaria',
      'Cada día salen jugadores a subasta y gana la puja más alta.\nMás emoción, pero hay que estar atento.'),
  ('draft', Icons.format_list_numbered, 'Draft',
      'Por turnos, cada mánager elige un jugador hasta completar la plantilla.\nComo en la NBA: todos empiezan igual.'),
];

/// 0050: los cinco modos de convocatoria que puede elegir cada liga (valor, nombre, explicación).
const modosConvocatoria = <(String, String, String)>[
  ('apertura', 'Con apertura',
      'Los fijos ya están. El resto, cuando acaba el partido anterior.'),
  ('clasica', 'Clásica',
      'Los fijos ya están. El resto, desde el primer día.'),
  ('libre', 'Por orden de llegada',
      'Entra quien antes se apunta, sea fijo o no.'),
  ('turnos', 'Por turnos',
      'Primero los fijos, luego reservas y al final invitados.'),
  ('minimo', 'Con mínimo de jugadores',
      'Si no se llega, el partido se cancela solo y se avisa a todos.'),
];

/// 0050: quién rellena el acta del post-partido (resultado, goles y asistencias).
const modosActa = <(String, String, String)>[
  ('arbitro', 'Árbitro o administrador', 'El administrador o quien elijas (también quien lleve el reloj). El resto solo vota.'),
  ('jugadores', 'Todos los que jugaron', 'Cada uno pone lo que vio y la app lo junta.'),
  ('capitanes', 'Los capitanes', 'El capitán de cada equipo rellena el acta. Los demás solo ponen notas.'),
];
