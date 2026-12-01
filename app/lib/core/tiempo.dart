import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'idioma.dart';
import 'supabase.dart';

/// 0071: previsión del tiempo para la hora del partido (Open-Meteo: gratis y sin clave). Solo hasta 15 días vista.
class Tiempo {
  const Tiempo({required this.temperatura, required this.probLluvia, required this.codigo});
  final double temperatura;
  final int probLluvia;

  /// Código WMO (0 despejado … 95 tormenta).
  final int codigo;

  bool get puedeLlover => probLluvia >= 60 || codigo >= 61;

  IconData get icono => switch (codigo) {
        0 || 1 => Icons.wb_sunny_outlined,
        2 => Icons.wb_cloudy_outlined,
        3 || 45 || 48 => Icons.cloud_outlined,
        >= 95 => Icons.thunderstorm_outlined,
        >= 71 && <= 77 || 85 || 86 => Icons.ac_unit,
        >= 51 => Icons.umbrella_outlined,
        _ => Icons.wb_cloudy_outlined,
      };

  String get texto => switch (codigo) {
        0 || 1 => tr('Despejado'),
        2 => tr('Nubes y claros'),
        3 => tr('Nublado'),
        45 || 48 => tr('Niebla'),
        >= 95 => tr('Tormenta'),
        >= 71 && <= 77 || 85 || 86 => tr('Nieve'),
        >= 51 => tr('Lluvia'),
        _ => tr('Variable'),
      };
}

typedef ConsultaTiempo = ({double lat, double lon, DateTime fecha});

final tiempoProvider = FutureProvider.autoDispose.family<Tiempo?, ConsultaTiempo>((ref, q) async {
  final ahora = DateTime.now();
  if (q.fecha.isBefore(ahora.subtract(const Duration(hours: 2))) || q.fecha.difference(ahora).inDays > 14) return null;
  ref.keepAlive(); // no repetir la consulta en cada pantalla
  final dia = '${q.fecha.year.toString().padLeft(4, '0')}-${q.fecha.month.toString().padLeft(2, '0')}-${q.fecha.day.toString().padLeft(2, '0')}';
  final url = Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=${q.lat}&longitude=${q.lon}'
      '&hourly=temperature_2m,precipitation_probability,weather_code&timezone=auto&start_date=$dia&end_date=$dia');
  try {
    final r = await http.get(url).timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final h = j['hourly'] as Map<String, dynamic>;
    final horas = (h['time'] as List).cast<String>();
    // Hora local del campo (timezone=auto); el partido se guarda en la hora del móvil, normalmente la misma
    final i = horas.indexWhere((x) => DateTime.parse(x).hour == q.fecha.hour);
    if (i < 0) return null;
    return Tiempo(
      temperatura: ((h['temperature_2m'] as List)[i] as num?)?.toDouble() ?? 0,
      probLluvia: ((h['precipitation_probability'] as List)[i] as num?)?.toInt() ?? 0,
      codigo: ((h['weather_code'] as List)[i] as num?)?.toInt() ?? 0,
    );
  } catch (_) {
    return null;
  }
});

/// Plan B si la liga aún no tiene el campo localizado: el centro de su ciudad (Open-Meteo, mismo servicio que el tiempo).
final coordsCiudadProvider = FutureProvider.family<({double lat, double lon})?, String>((ref, ciudad) async {
  final nombre = ciudad.split(',').first.trim();
  if (nombre.length < 2) return null;
  try {
    final r = await http
        .get(Uri.https('geocoding-api.open-meteo.com', '/v1/search', {'count': '1', 'language': 'es', 'name': nombre}))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return null;
    final res = (jsonDecode(r.body) as Map)['results'] as List?;
    if (res == null || res.isEmpty) return null;
    final f = res.first as Map;
    return (lat: (f['latitude'] as num).toDouble(), lon: (f['longitude'] as num).toDouble());
  } catch (_) {
    return null;
  }
});

/// Votos de «¿Se juega?» de un partido: (sí, no, mi voto).
final seJuegaProvider = FutureProvider.autoDispose.family<({int si, int no, bool? mio}), ({String partido, String yo})>(
  (ref, q) async {
    final filas = await sb.from('partido_se_juega').select('miembro_id, juega').eq('partido_id', q.partido);
    var si = 0, no = 0;
    bool? mio;
    for (final f in filas as List) {
      final j = f['juega'] as bool;
      j ? si++ : no++;
      if (f['miembro_id'] == q.yo) mio = j;
    }
    return (si: si, no: no, mio: mio);
  },
);
