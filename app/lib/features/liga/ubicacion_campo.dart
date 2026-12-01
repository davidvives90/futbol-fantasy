import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/idioma.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import '../../core/supabase.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';

/// 0071: resultado de localizar el campo.
typedef Ubicacion = ({double lat, double lon, String? ciudad, String? nombre, String? url, bool aproximada});

/// Convierte un enlace de mapas (también los cortos de «Compartir» en Google Maps) o un nombre en coordenadas y ciudad.
Future<Ubicacion?> buscarUbicacion(String texto) async {
  final dynamic d;
  try {
    d = (await sb.functions.invoke('ubicacion', body: {'texto': texto.trim()})).data;
  } on FunctionException catch (e) {
    // 404/422 = no se ha encontrado el sitio (no es un fallo de la app)
    if (e.status == 404 || e.status == 422 || e.status == 400) return null;
    rethrow;
  }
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
        mostrarError(context, 'Lo copiado no es un enlace. En Google Maps: Compartir → Copiar enlace, y vuelve a pulsar «Pegar enlace de Maps»');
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
            texto: 'Pegar enlace de Maps',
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
