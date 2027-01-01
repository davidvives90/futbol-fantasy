import '../../core/idioma.dart';
import '../../core/cache.dart';
import '../../core/supabase.dart';
import '../models.dart';

/// Perfil, ligas, membresías, invitaciones y ajustes de liga.
class LigasRepo {
  // ---- Enlace público (0130) -----------------------------------------------

  static Future<void> enlacePublico(String ligaId, {bool? publico, String? nombres, bool? solicitudes}) => sb.rpc('liga_enlace_publico',
      params: {'p_liga': ligaId, 'p_publico': publico, 'p_nombres': nombres, 'p_solicitudes': solicitudes});

  static Future<void> solicitarPublica(String token) => sb.rpc('solicitar_unirse_publica', params: {'p_token': token});

  // ---- Perfil --------------------------------------------------------------

  static Future<Perfil?> miPerfil() async {
    final uid = uidActual;
    if (uid == null) return null;
    // 0121: el perfil propio, por función (el teléfono y la fecha no se leen de la tabla)
    final m = await sb.rpc('mi_perfil');
    return m == null ? null : Perfil.fromMap(Map<String, dynamic>.from(m as Map));
  }

  static Future<void> guardarPerfil(Perfil p) async {
    await sb.rpc('guardar_mi_perfil', params: {'p': p.toMap()});
  }

  // ---- Mis ligas -------------------------------------------------------------

  static Future<List<MiLiga>> misLigas() async {
    final uid = uidActual;
    if (uid == null) return [];
    final rows = await CacheLocal.filas('mis_ligas_$uid', () async => List<Map<String, dynamic>>.from(await sb
        .from('miembros')
        .select('${Miembro.select}, liga:ligas!miembros_liga_id_fkey(*)')
        .eq('perfil_id', uid)
        .eq('estado', 'activo')));
    return [
      for (final r in rows) MiLiga(Liga.fromMap(r['liga'] as Map<String, dynamic>), Miembro.fromMap(r)),
    ]..sort((a, b) => compararNombres(a.liga.nombre, b.liga.nombre));
  }

  /// Solicitudes enviadas desde el buscador que aún no se han aprobado.
  static Future<List<String>> misSolicitudesPendientes() async {
    final uid = uidActual;
    if (uid == null) return [];
    return List<String>.from(await sb.rpc('mis_solicitudes') as List);
  }

  // ---- Alta y búsqueda -----------------------------------------------------

  /// Devuelve el id de la liga creada.
  static Future<String> crearLiga(Map<String, dynamic> datos) async =>
      (await sb.rpc('crear_liga', params: {'p': datos})) as String;

  /// 0059: Fantasy sencillo (el servidor ajusta alineación libre, sin roles, ariete ni cesiones).
  static Future<void> fantasySencillo(String ligaId, bool activo) =>
      sb.rpc('fantasy_modo_sencillo', params: {'p_liga': ligaId, 'p_activo': activo});

  static Future<void> actualizarLiga(String ligaId, Map<String, dynamic> datos) async {
    await sb.from('ligas').update(datos).eq('id', ligaId);
  }

  /// Token personal o código general. Devuelve el id de la liga.
  static Future<String> unirse(String codigo) async =>
      (await sb.rpc('unirse', params: {'p_codigo': codigo.trim()})) as String;

  static Future<void> solicitarUnirse(String ligaId) async {
    await sb.rpc('solicitar_unirse', params: {'p_liga': ligaId});
  }

  // ---- Miembros y administración ------------------------------------------

  static Future<List<Miembro>> miembros(String ligaId) async {
    final rows = await CacheLocal.filas('miembros_$ligaId', () async => List<Map<String, dynamic>>.from(
        await sb.from('miembros').select(Miembro.select).eq('liga_id', ligaId).order('unido_en', ascending: true)));
    return [for (final r in rows) Miembro.fromMap(r)];
  }

  /// Devuelve filas {miembro_id, nombre, token}.
  static Future<List<Map<String, dynamic>>> precrearJugadores(String ligaId, List<String> nombres,
      {RangoMiembro rango = RangoMiembro.reserva}) async {
    final r = await sb.rpc('precrear_jugadores', params: {'p_liga': ligaId, 'p_nombres': nombres, 'p_rango': rango.name});
    final filas = [for (final x in r as List) Map<String, dynamic>.from(x as Map)];
    // 0084: el enlace que se envía es el del código corto (entra sin contraseña)
    try {
      final cods = {for (final c in await enlacesInvitacion(ligaId)) c['miembro_id']: c['token']};
      for (final f in filas) {
        final c = cods[f['miembro_id'] ?? f['id']];
        if (c != null) f['token'] = c;
      }
    } catch (_) {}
    return filas;
  }

  static Future<void> aprobarSolicitud(String miembroId, bool aceptar) async {
    await sb.rpc('aprobar_solicitud', params: {'p_miembro': miembroId, 'p_aceptar': aceptar});
  }

  static Future<void> cambiarRol(String miembroId, RolLiga rol) async {
    await sb.rpc('cambiar_rol', params: {'p_miembro': miembroId, 'p_rol': rol.name});
  }

  /// v0.3: fijo / reserva / invitado. Al pasar a fijo, el backend lo inscribe en los partidos futuros abiertos.
  /// 0102: entrar como espectador (solo Fantasy). Devuelve la liga y si queda pendiente de aprobar.
  static Future<({String ligaId, bool pendiente})> unirseEspectador(String codigo) async {
    final r = Map<String, dynamic>.from(await sb.rpc('unirse_espectador', params: {'p_codigo': codigo}) as Map);
    return (ligaId: r['liga_id'] as String, pendiente: r['estado'] == 'solicitud');
  }

  static Future<void> cambiarEspectador(String miembroId, bool espectador) =>
      sb.rpc('cambiar_espectador', params: {'p_miembro': miembroId, 'p_espectador': espectador});

  static Future<void> cambiarRango(String miembroId, RangoMiembro rango) async {
    await sb.rpc('cambiar_rango', params: {'p_miembro': miembroId, 'p_rango': rango.name});
  }

  static Future<void> expulsar(String miembroId) async {
    await sb.rpc('expulsar', params: {'p_miembro': miembroId});
  }

  /// 0088: vuelve a la liga con su ficha, su historial y sus cuentas.
  static Future<void> readmitir(String miembroId) async {
    await sb.rpc('readmitir', params: {'p_miembro': miembroId});
  }

  static Future<void> abandonar(String ligaId) async {
    await sb.rpc('abandonar_liga', params: {'p_liga': ligaId});
  }

  /// 0086: lo que se perdería al eliminar la liga (solo admins).
  static Future<Map<String, dynamic>> resumenEliminar(String ligaId) async =>
      Map<String, dynamic>.from(await sb.rpc('resumen_eliminar_liga', params: {'p_liga': ligaId}) as Map);

  /// 0086: elimina la liga para siempre. Hay que escribir su nombre exacto.
  static Future<void> eliminar(String ligaId, String nombre) async {
    await sb.rpc('eliminar_liga', params: {'p_liga': ligaId, 'p_nombre': nombre});
  }

  /// 0084: enlaces para entrar sin contraseña de los jugadores sin cuenta propia (solo admins):
  /// filas {miembro_id, nombre, token (código corto), pendiente}.
  static Future<List<Map<String, dynamic>>> enlacesInvitacion(String ligaId) async {
    final r = await sb.rpc('enlaces_acceso', params: {'p_liga': ligaId});
    return [
      for (final x in r as List) {...Map<String, dynamic>.from(x as Map), 'token': x['codigo']},
    ];
  }

  /// Mi código para entrar (para guardarlo o abrirlo en otro móvil).
  static Future<String?> miEnlace(String ligaId) async => await sb.rpc('mi_enlace_acceso', params: {'p_liga': ligaId}) as String?;

  /// ¿Mi cuenta es de enlace (sin correo)?
  static Future<bool> miCuentaEsDeEnlace() async => (await sb.rpc('mi_cuenta_enlace')) == true;

  static Future<String> regenerarCodigo(String ligaId) async =>
      (await sb.rpc('regenerar_codigo', params: {'p_liga': ligaId})).toString();

  // ---- Reglas y aspectos ---------------------------------------------------

  static Future<List<Regla>> reglas(String ligaId) async {
    final rows = await sb.from('reglas_puntuacion').select().eq('liga_id', ligaId);
    final lista = [for (final r in rows) Regla.fromMap(r)];
    final orden = nombresReglas.keys.toList();
    int idx(String c) => orden.contains(c) ? orden.indexOf(c) : 999;
    lista.sort((a, b) => idx(a.clave).compareTo(idx(b.clave)));
    return lista;
  }

  static Future<void> guardarRegla(String ligaId, String clave, double puntos) async {
    await sb
        .from('reglas_puntuacion')
        .update({'puntos': puntos})
        .eq('liga_id', ligaId)
        .eq('clave', clave)
        .isFilter('posicion', null); // solo la regla general; las de posición se editan aparte
  }

  static Future<List<Aspecto>> aspectos(String ligaId, {bool soloActivos = false}) async {
    var q = sb.from('aspectos_valoracion').select().eq('liga_id', ligaId);
    if (soloActivos) q = q.eq('activo', true);
    final rows = await q.order('orden', ascending: true);
    return [for (final r in rows) Aspecto.fromMap(r)];
  }

  static Future<void> guardarAspecto(String ligaId, Aspecto a) async {
    await sb.from('aspectos_valoracion').upsert({
      'liga_id': ligaId,
      'clave': a.clave,
      'nombre': a.nombre,
      'orden': a.orden,
      'activo': a.activo,
      'aplica_a': a.aplicaA,
    }, onConflict: 'liga_id,clave');
  }
}
