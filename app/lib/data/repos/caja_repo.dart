import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/analitica.dart';
import '../../core/supabase.dart';
import '../../core/utils.dart';
import '../models.dart';

/// Saldos, pagos y facturas.
class CajaRepo {
  static Future<List<Saldo>> saldos(String ligaId) async {
    final rows = await sb.from('v_saldos').select().eq('liga_id', ligaId);
    return [for (final r in rows) Saldo.fromMap(r)];
  }

  static Future<List<Movimiento>> movimientos(String miembroId) async {
    final rows =
        await sb.from('movimientos').select().eq('miembro_id', miembroId).order('fecha', ascending: false).limit(200);
    return [for (final r in rows) Movimiento.fromMap(r)];
  }

  /// Pago (importe > 0) o ajuste (con signo). Solo admins; los cargos los genera `marcar_jugado`.
  static Future<void> registrarMovimiento({
    required String miembroId,
    required String tipo, // 'pago' | 'ajuste'
    required double importe,
    String? concepto,
    String? partidoId,
  }) async {
    await sb.rpc('registrar_pago', params: {
      'p_miembro': miembroId,
      'p_importe': importe,
      'p_partido': partidoId,
      'p_concepto': concepto,
      'p_tipo': tipo,
    });
  }

  /// Avisa al admin de que he pagado (él lo confirma y queda apuntado en caja).
  static Future<void> avisarPago(String ligaId, double importe, String metodo, {String? nota}) async {
    await sb.rpc('avisar_pago', params: {'p_liga': ligaId, 'p_importe': importe, 'p_metodo': metodo, 'p_nota': nota});
    Analitica.evento('pagar_ok');
  }

  static Future<List<Map<String, dynamic>>> avisosPago(String ligaId, {bool soloPendientes = true}) async {
    var q = sb.from('avisos_pago').select().eq('liga_id', ligaId);
    if (soloPendientes) q = q.eq('estado', 'pendiente');
    return List<Map<String, dynamic>>.from(await q.order('creado_en', ascending: false).limit(50));
  }

  static Future<void> resolverAviso(String avisoId, bool aceptar) =>
      sb.rpc('resolver_aviso_pago', params: {'p_aviso': avisoId, 'p_aceptar': aceptar});

  /// Avisa ahora a todos los que deben (admin).
  static Future<int> recordarDeudas(String ligaId) async =>
      ((await sb.rpc('recordar_deudas', params: {'p_liga': ligaId})) as num).toInt();

  static Future<List<Factura>> facturas(String ligaId) async {
    final rows = await sb.from('facturas').select().eq('liga_id', ligaId).order('fecha', ascending: false);
    return [for (final r in rows) Factura.fromMap(r)];
  }

  /// Sube el archivo a Storage (`<liga_id>/<uuid>.<ext>`) y crea la fila.
  static Future<void> subirFactura({
    required String ligaId,
    required Uint8List bytes,
    required String extension,
    required String nombreArchivo,
    double? importe,
    String? notas,
    String? partidoId,
    DateTime? periodoDesde,
    DateTime? periodoHasta,
    required String subidaPor,
  }) async {
    final id = const Uuid().v4();
    final ext = extension.toLowerCase();
    final path = '$ligaId/$id.$ext';
    await sb.storage.from(Env.bucketFacturas).uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: _mime(ext), upsert: false),
        );
    await sb.from('facturas').insert({
      'id': id,
      'liga_id': ligaId,
      'partido_id': partidoId,
      'archivo_path': path,
      'nombre_archivo': nombreArchivo,
      'importe': importe,
      'notas': notas,
      'subida_por': subidaPor,
      if (periodoDesde != null) 'periodo_desde': fechaSql(periodoDesde),
      if (periodoHasta != null) 'periodo_hasta': fechaSql(periodoHasta),
    });
  }

  /// v0.3, modo factura mensual: cálculo sin escribir nada (para mostrar antes de confirmar).
  static Future<LiquidacionFactura> simularFactura(String facturaId) async {
    final r = await sb.rpc('simular_factura', params: {'p_factura': facturaId});
    return LiquidacionFactura.fromMap(Map<String, dynamic>.from(r as Map));
  }

  /// Genera los cargos a los fijos. Falla si la factura ya está liquidada.
  static Future<LiquidacionFactura> liquidarFactura(String facturaId) async {
    final r = await sb.rpc('liquidar_factura', params: {'p_factura': facturaId});
    return LiquidacionFactura.fromMap(Map<String, dynamic>.from(r as Map));
  }

  /// URL temporal (1 h) para ver una factura del bucket privado.
  static Future<String> urlFactura(String path) =>
      sb.storage.from(Env.bucketFacturas).createSignedUrl(path, 3600);

  static String _mime(String ext) => switch (ext) {
        'pdf' => 'application/pdf',
        'png' => 'image/png',
        'jpg' || 'jpeg' => 'image/jpeg',
        'webp' => 'image/webp',
        _ => 'application/octet-stream',
      };

  // ───────── 0068: Bote del equipo y cuota mensual
  static Future<Map<String, dynamic>> boteResumen(String ligaId) async =>
      Map<String, dynamic>.from(await sb.rpc('bote_resumen', params: {'p_liga': ligaId}) as Map);

  static Future<void> crearObjetivo(String ligaId, String nombre, double meta) =>
      sb.rpc('bote_crear_objetivo', params: {'p_liga': ligaId, 'p_nombre': nombre, 'p_meta': meta});

  static Future<void> borrarObjetivo(String objetivoId) => sb.rpc('bote_borrar_objetivo', params: {'p_objetivo': objetivoId});

  /// Importe positivo = aportación; negativo = gasto.
  static Future<void> moverBote(String ligaId, double importe, String concepto, {bool permitirNegativo = false}) =>
      sb.rpc('bote_aportar', params: {
        'p_liga': ligaId,
        'p_importe': importe,
        'p_concepto': concepto,
        if (permitirNegativo) 'p_permitir_negativo': true,
      });

  static Future<void> conseguirObjetivo(String objetivoId, double gastado, {bool permitirNegativo = false}) =>
      sb.rpc('bote_conseguir', params: {
        'p_objetivo': objetivoId,
        'p_gastado': gastado,
        if (permitirNegativo) 'p_permitir_negativo': true,
      });

  static Future<Map<String, dynamic>> cobrarCuotaMensual(String ligaId) async =>
      Map<String, dynamic>.from(await sb.rpc('cobrar_cuota_mensual', params: {'p_liga': ligaId}) as Map);

  // ───────── 0080: la caja mes a mes
  static Future<List<Map<String, dynamic>>> meses(String ligaId) async => [
        for (final x in (await sb.rpc('caja_meses_lista', params: {'p_liga': ligaId}) as List))
          Map<String, dynamic>.from(x as Map),
      ];

  static Future<Map<String, dynamic>> mes(String ligaId, DateTime mes) async =>
      Map<String, dynamic>.from(await sb.rpc('caja_mes', params: {'p_liga': ligaId, 'p_mes': fechaSql(mes)}) as Map);

  static Future<void> configMes(String ligaId, DateTime mes,
          {required String reparto, double? costeReal, String? nota, bool? cubrirFaltante}) =>
      sb.rpc('caja_config_mes', params: {
        'p_liga': ligaId,
        'p_mes': fechaSql(mes),
        'p_reparto': reparto,
        'p_coste_real': costeReal,
        'p_nota': nota,
        if (cubrirFaltante != null) 'p_cubrir_faltante': cubrirFaltante,
      });

  /// 0087: reparto habitual de la liga (el de los meses «Como siempre»).
  static Future<void> repartoLiga(String ligaId, String reparto) =>
      sb.rpc('caja_reparto_liga', params: {'p_liga': ligaId, 'p_reparto': reparto});

  static Future<void> asistencia(String ligaId, String partido, String miembroId, bool presente) => sb.rpc('caja_asistencia',
      params: {'p_liga': ligaId, 'p_partido': partido, 'p_miembro': miembroId, 'p_presente': presente});

  static Future<void> costePartido(String partido, double coste) =>
      sb.rpc('caja_coste_partido', params: {'p_partido': partido, 'p_coste': coste});

  static Future<void> partidoExtra(String ligaId, DateTime fecha, double coste, List<String> asistentes, {String? id}) =>
      sb.rpc('caja_partido_extra', params: {
        'p_liga': ligaId,
        'p_fecha': fechaSql(fecha),
        'p_coste': coste,
        'p_asistentes': asistentes,
        'p_id': id,
      });

  static Future<void> borrarPartidoExtra(String id) => sb.rpc('caja_borrar_partido_extra', params: {'p_id': id});

  static Future<void> extra(String ligaId, DateTime mes, String concepto, double importe, String reparto, {String? id}) =>
      sb.rpc('caja_extra', params: {
        'p_liga': ligaId,
        'p_mes': fechaSql(mes),
        'p_concepto': concepto,
        'p_importe': importe,
        'p_reparto': reparto,
        'p_id': id,
      });

  static Future<void> borrarExtra(String id) => sb.rpc('caja_borrar_extra', params: {'p_id': id});

  /// Total del mes de un jugador a mano (null = volver al calculado).
  static Future<void> ajuste(String ligaId, DateTime mes, String miembroId, double? importe) => sb.rpc('caja_ajuste',
      params: {'p_liga': ligaId, 'p_mes': fechaSql(mes), 'p_miembro': miembroId, 'p_importe': importe});

  static Future<Map<String, dynamic>> aplicarMes(String ligaId, DateTime mes, {bool permitirNegativo = false}) async =>
      Map<String, dynamic>.from(await sb.rpc('caja_aplicar_mes', params: {
        'p_liga': ligaId,
        'p_mes': fechaSql(mes),
        if (permitirNegativo) 'p_permitir_negativo': true,
      }) as Map);
}
