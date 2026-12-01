import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/idioma.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import '../../core/supabase.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';

/// 0071: resultado de localizar el campo.
typedef Ubicacion = ({double lat, double lon, String? ciudad, String? nombre, String? url, bool aproximada});

/// Busca un sitio en OpenStreetMap desde el propio móvil o navegador. Los buscadores gratuitos (Nominatim, Photon)
/// bloquean las peticiones que salen de los servidores, así que esta parte se hace aquí y no en la función «ubicacion».
Future<Ubicacion?> _geocodificar(String q, {bool aproximada = false}) async {
  if (q.trim().length < 3) return null;
  final cabeceras = kIsWeb ? const <String, String>{} : const {'User-Agent': 'PachangaFantasy/1.0 (https://www.pachangafantasy.com)'};
  String? ciudadDe(Map a) => (a['city'] ?? a['town'] ?? a['village'] ?? a['municipality'] ?? a['county']) as String?;
  try {
    final r = await http
        .get(
            Uri.https('nominatim.openstreetmap.org', '/search',
                {'format': 'jsonv2', 'limit': '1', 'addressdetails': '1', 'accept-language': 'es', 'q': q}),
            headers: cabeceras)
        .timeout(const Duration(seconds: 8));
    if (r.statusCode == 200) {
      final j = jsonDecode(r.body);
      if (j is List && j.isNotEmpty) {
        final f = j.first as Map;
        return (
          lat: double.parse('${f['lat']}'),
          lon: double.parse('${f['lon']}'),
          ciudad: ciudadDe((f['address'] ?? const {}) as Map),
          nombre: (f['name'] as String?)?.isNotEmpty == true ? f['name'] as String : q.split(',').first.trim(),
          url: null,
          aproximada: aproximada,
        );
      }
    }
  } catch (_) {}
  try {
    final r = await http
        .get(Uri.https('photon.komoot.io', '/api/', {'limit': '1', 'q': q}), headers: cabeceras)
        .timeout(const Duration(seconds: 8));
    if (r.statusCode == 200) {
      final f = ((jsonDecode(r.body) as Map)['features'] as List?)?.firstOrNull as Map?;
      final co = (f?['geometry'] as Map?)?['coordinates'] as List?;
      if (f != null && co != null && co.length >= 2) {
        final pr = (f['properties'] ?? const {}) as Map;
        return (
          lat: (co[1] as num).toDouble(),
          lon: (co[0] as num).toDouble(),
          ciudad: ciudadDe(pr),
          nombre: (pr['name'] as String?) ?? q.split(',').first.trim(),
          url: null,
          aproximada: aproximada,
        );
      }
    }
  } catch (_) {}
  return null;
}

Ubicacion? _deMapa(dynamic d) {
  if (d is! Map || d['lat'] == null) return null;
  return (
    lat: (d['lat'] as num).toDouble(),
    lon: (d['lon'] as num).toDouble(),
    ciudad: d['ciudad'] as String?,
    nombre: d['nombre'] as String?,
    url: d['url'] as String?,
    aproximada: d['aproximada'] == true,
  );
}

/// Convierte un enlace de mapas (también los cortos de «Compartir» en Google Maps) o un nombre en coordenadas y ciudad.
/// 1) El servidor abre el enlace (Google ya casi nunca pone las coordenadas en él, pero sí el nombre y la dirección).
/// 2) Con ese nombre y dirección (o con lo escrito) se busca el sitio desde el móvil.
/// 3) Si no aparece, al menos el centro de la ciudad, para que salga el tiempo.
Future<Ubicacion?> buscarUbicacion(String texto) async {
  final q = texto.trim();
  final esEnlace = RegExp(r'https?://|goo\.gl/', caseSensitive: false).hasMatch(q);

  if (!esEnlace) {
    final partes = q.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    final ciudad = partes.skip(1).join(', ');
    for (final intento in {
      q,
      if (ciudad.isNotEmpty) ...['Polideportivo ${partes.first}, $ciudad', 'Colegio ${partes.first}, $ciudad'],
    }) {
      final u = await _geocodificar(intento);
      if (u != null) return u;
    }
  }

  dynamic d;
  try {
    d = (await sb.functions.invoke('ubicacion', body: {'texto': q})).data;
  } on FunctionException catch (e) {
    // 404/422 = el servidor no ha sacado las coordenadas (no es un fallo): puede traer el nombre del sitio
    if (e.status != 404 && e.status != 422 && e.status != 400) rethrow;
    d = e.details;
    if (d is String) {
      try {
        d = jsonDecode(d);
      } catch (_) {}
    }
  }
  final delServidor = _deMapa(d);
  if (delServidor != null && !delServidor.aproximada) return delServidor;

  // «Polideportivo La Salle Palma, Camí de Son Rapinya, 29, Ponent, 07013 Palma, Illes Balears»
  final nombre = d is Map ? d['nombre'] as String? : null;
  final url = d is Map ? d['url'] as String? : null;
  if (nombre != null && nombre.trim().isNotEmpty) {
    final trozos = nombre.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    final sitio = trozos.first;
    final direccion = trozos.skip(1).toList();
    // El código postal y la población suelen ir juntos al final («07013 Palma»)
    final cp = direccion.where((x) => RegExp(r'^\d{5}\b').hasMatch(x)).firstOrNull;
    final intentos = <String>{
      nombre,
      if (direccion.length >= 2) [direccion[0], direccion[1], if (cp != null) cp].join(', '),
      if (direccion.isNotEmpty) direccion.join(', '),
      if (cp != null) '$sitio, $cp',
    };
    for (final intento in intentos) {
      final u = await _geocodificar(intento);
      if (u != null) return (lat: u.lat, lon: u.lon, ciudad: u.ciudad, nombre: sitio, url: url, aproximada: false);
    }
    if (cp != null) {
      final u = await _geocodificar(cp, aproximada: true);
      if (u != null) return (lat: u.lat, lon: u.lon, ciudad: u.ciudad, nombre: sitio, url: url, aproximada: true);
    }
  }
  return delServidor;
}

/// Bloque «Dónde se juega»: pegar el enlace desde el móvil (o escribir el nombre) y la app saca ciudad y ubicación.
class UbicacionCampo extends StatefulWidget {
  const UbicacionCampo({
    super.key,
    required this.maps,
    required this.campo,
    required this.ciudad,
    required this.lat,
    required this.lon,
    required this.alCambiar,
  });
  final TextEditingController maps, campo, ciudad;
  final double? lat, lon;
  final void Function(double lat, double lon) alCambiar;

  @override
  State<UbicacionCampo> createState() => _UbicacionCampoState();
}

class _UbicacionCampoState extends State<UbicacionCampo> {
  bool _buscando = false;
  String _ultimoEnlace = '';
  Timer? _espera;

  @override
  void initState() {
    super.initState();
    _ultimoEnlace = widget.maps.text.trim();
    widget.maps.addListener(_enlaceCambiado);
  }

  @override
  void dispose() {
    _espera?.cancel();
    widget.maps.removeListener(_enlaceCambiado);
    super.dispose();
  }

  /// Si se escribe o pega a mano un enlace en el campo, se localiza solo (sin pulsar nada)
  void _enlaceCambiado() {
    final t = widget.maps.text.trim();
    if (t == _ultimoEnlace || !RegExp(r'^https?://\S+$').hasMatch(t)) return;
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 900), () {
      if (!mounted || _buscando) return;
      _ultimoEnlace = t;
      _localizar(t);
    });
  }

  /// Solo se usa el enlace que haya en lo copiado (Maps suele copiar «Nombre del sitio https://maps.app.goo.gl/…»).
  /// Si lo copiado no lleva enlace, no se toca nada: así nunca acaba en el campo un texto que no toca.
  Future<void> _pegar() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final enlace = RegExp(r'https?://\S+').firstMatch(d?.text ?? '')?.group(0);
    if (enlace == null) {
      if (mounted) {
        mostrarError(context, 'Lo copiado no es un enlace. En Google Maps: Compartir → Copiar enlace, y vuelve a pulsar «Pegar enlace»');
      }
      return;
    }
    _ultimoEnlace = enlace;
    widget.maps.text = enlace;
    await _localizar(enlace);
  }

  Future<void> _localizar([String? texto]) async {
    // «Buscar por nombre» busca por el nombre del campo y la ciudad (nunca por lo que haya en el enlace)
    final q = (texto ?? [widget.campo.text, widget.ciudad.text].where((x) => x.trim().isNotEmpty).join(', ')).trim();
    if (q.isEmpty) {
      mostrarError(context, 'Escribe el nombre del campo y la ciudad, o pega el enlace de Maps');
      return;
    }
    setState(() => _buscando = true);
    try {
      final u = await buscarUbicacion(q);
      if (!mounted) return;
      if (u == null) {
        mostrarError(context, 'No hemos encontrado ese sitio. Prueba con el enlace de «Compartir» de Google Maps.');
        return;
      }
      if (u.ciudad != null && widget.ciudad.text.trim().isEmpty) widget.ciudad.text = u.ciudad!;
      if (u.nombre != null && !u.aproximada && widget.campo.text.trim().isEmpty) widget.campo.text = u.nombre!;
      if (u.url != null && widget.maps.text.trim().isEmpty) widget.maps.text = u.url!;
      widget.alCambiar(u.lat, u.lon);
      if (u.aproximada) {
        mostrarOk(context, 'No hemos encontrado el campo exacto: usamos el centro de la ciudad para el tiempo. Para afinar, pega el enlace de Maps.');
        return;
      }
      mostrarOk(context, u.ciudad == null ? 'Ubicación encontrada' : trf('Ubicación encontrada: {c}', {'c': u.ciudad!}));
    } catch (e) {
      if (mounted) mostrarError(context, e);
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final ok = widget.lat != null && widget.lon != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: BotonSecundario(
            icono: Icons.content_paste,
            texto: 'Pegar enlace',
            onPressed: _buscando ? null : _pegar,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: BotonSecundario(
            icono: Icons.travel_explore,
            texto: 'Buscar por nombre',
            onPressed: _buscando ? null : () => _localizar(),
          ),
        ),
      ]),
      const SizedBox(height: 6),
      if (_buscando)
        const LinearProgressIndicator()
      else
        Row(children: [
          Icon(ok ? Icons.place : Icons.location_off_outlined, size: 18, color: ok ? cs.primary : cs.outline),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              ok
                  ? trf('Ubicación guardada ({lat}, {lon}). Se usa para el tiempo del partido.',
                      {'lat': widget.lat!.toStringAsFixed(3), 'lon': widget.lon!.toStringAsFixed(3)})
                  : tr('Sin ubicación: no se podrá mostrar el tiempo del partido.'),
              style: t.bodySmall,
            ),
          ),
        ]),
    ]);
  }
}
