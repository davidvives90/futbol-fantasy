import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analitica.dart';
import 'idioma.dart';

/// Guía táctil (0095): oscurece la pantalla, enfoca un botón con un círculo, una flecha y un texto corto.
/// Cada recorrido sale una sola vez por móvil, la primera vez que se ve su pantalla.
class PasoGuia {
  const PasoGuia(this.objetivo, this.texto, {this.titulo, this.accion = false, this.boton, this.alPulsar});

  /// Id de un [GuiaObjetivo]; null = mensaje centrado, sin foco. Si el objetivo no está en pantalla, el paso se salta.
  final String? objetivo;
  final String? titulo;
  final String texto;

  /// true = hay que tocar el botón señalado para seguir (p. ej. «Marca Voy»).
  final bool accion;

  /// Texto del botón principal en lugar de «Siguiente» (último paso: «Probar», «Ir al inicio»…).
  final String? boton;

  /// Qué hacer al pulsar [boton] (la guía ya se ha cerrado).
  final VoidCallback? alPulsar;
}

/// Marca un widget como objetivo de la guía.
class GuiaObjetivo extends StatefulWidget {
  const GuiaObjetivo({super.key, required this.id, required this.child});
  final String? id;
  final Widget child;

  @override
  State<GuiaObjetivo> createState() => _GuiaObjetivoState();
}

class _GuiaObjetivoState extends State<GuiaObjetivo> {
  static final Map<String, Set<_GuiaObjetivoState>> registro = {};

  void _alta(String? id) {
    if (id != null) registro.putIfAbsent(id, () => <_GuiaObjetivoState>{}).add(this);
  }

  void _baja(String? id) {
    if (id != null) registro[id]?.remove(this);
  }

  @override
  void initState() {
    super.initState();
    _alta(widget.id);
  }

  @override
  void didUpdateWidget(GuiaObjetivo old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      _baja(old.id);
      _alta(widget.id);
    }
  }

  @override
  void dispose() {
    _baja(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;

  /// Está en la pantalla que se ve ahora (no en una pestaña oculta ni debajo de otra ruta).
  bool get visible {
    if (!mounted) return false;
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) return false;
    var ok = true;
    context.visitAncestorElements((e) {
      final w = e.widget;
      if ((w is TickerMode && !w.enabled) || (w is Offstage && w.offstage)) {
        ok = false;
        return false;
      }
      return true;
    });
    if (!ok) return false;
    final ruta = ModalRoute.of(context);
    return ruta == null || ruta.isCurrent;
  }

  Rect? get rect {
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    return ro.localToGlobal(Offset.zero) & ro.size;
  }
}

class GuiaTactil {
  GuiaTactil._();

  static bool _activa = false;

  /// Avisa a los disparadores de que se ha pedido ver la guía otra vez.
  static final reinicios = ValueNotifier<int>(0);

  static String _clave(String id) => 'guia_tactil_$id';
  static const _claveNuevo = 'guia_tactil_nuevo';

  /// Móviles que ya usaban la app antes de la guía: no se les enseña sola (la tienen en el perfil).
  static void marcarMovilNuevo(SharedPreferences p) => p.setBool(_claveNuevo, true);

  static bool toca(SharedPreferences p, String id) =>
      (p.getBool(_claveNuevo) ?? false) && !(p.getBool(_clave(id)) ?? false);

  static Future<void> reiniciar(SharedPreferences p) async {
    for (final k in p.getKeys().where((k) => k.startsWith('guia_tactil_')).toList()) {
      await p.remove(k);
    }
    await p.setBool(_claveNuevo, true);
    reinicios.value++;
  }

  static _GuiaObjetivoState? buscar(String id) =>
      _GuiaObjetivoState.registro[id]?.where((s) => s.visible).firstOrNull;

  static bool hayVisible(String id) => buscar(id) != null;

  /// Enseña un recorrido ahora mismo. [alAcabar] recibe true si se ha completado.
  static void mostrar(BuildContext context, List<PasoGuia> pasos, {void Function(bool completada)? alAcabar, String? nombre}) {
    if (_activa || pasos.isEmpty) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _activa = true;
    late OverlayEntry entrada;
    entrada = OverlayEntry(
      builder: (_) => _CapaGuia(
        pasos: pasos,
        alCerrar: (completada, accion) {
          entrada.remove();
          _activa = false;
          if (nombre != null) Analitica.evento(completada ? 'guia_${nombre}_fin' : 'guia_${nombre}_saltada');
          alAcabar?.call(completada);
          accion?.call();
        },
      ),
    );
    overlay.insert(entrada);
  }
}

/// Lanza un recorrido la primera vez que su [ancla] se ve en pantalla (una sola vez por móvil).
class DisparadorGuia extends StatefulWidget {
  const DisparadorGuia({super.key, required this.id, required this.ancla, required this.pasos, required this.prefs, required this.child});
  final String id, ancla;
  final List<PasoGuia> Function() pasos;
  final SharedPreferences prefs;
  final Widget child;

  @override
  State<DisparadorGuia> createState() => _DisparadorGuiaState();
}

class _DisparadorGuiaState extends State<DisparadorGuia> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    GuiaTactil.reinicios.addListener(_vigilar);
    _vigilar();
  }

  void _vigilar() {
    _t?.cancel();
    if (!GuiaTactil.toca(widget.prefs, widget.id)) return;
    var vista = 0;
    _t = Timer.periodic(const Duration(milliseconds: 700), (t) {
      if (!mounted || !GuiaTactil.toca(widget.prefs, widget.id)) {
        t.cancel();
        return;
      }
      if (GuiaTactil._activa) return;
      final a = GuiaTactil.buscar(widget.ancla);
      final r = a?.rect;
      final pantalla = Offset.zero & MediaQuery.sizeOf(context);
      // Dos comprobaciones seguidas: que la pantalla esté quieta (sin animación de entrada)
      if (r == null || !pantalla.overlaps(r)) {
        vista = 0;
        return;
      }
      if (++vista < 2) return;
      t.cancel();
      GuiaTactil.mostrar(context, widget.pasos(),
          nombre: widget.id, alAcabar: (_) => widget.prefs.setBool(GuiaTactil._clave(widget.id), true));
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    GuiaTactil.reinicios.removeListener(_vigilar);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _CapaGuia extends StatefulWidget {
  const _CapaGuia({required this.pasos, required this.alCerrar});
  final List<PasoGuia> pasos;
  final void Function(bool completada, VoidCallback? accion) alCerrar;

  @override
  State<_CapaGuia> createState() => _CapaGuiaState();
}

class _CapaGuiaState extends State<_CapaGuia> with SingleTickerProviderStateMixin {
  late final _pulso = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  int _i = -1;
  bool _cerrada = false, _avanzando = false;
  Rect? _hueco;

  PasoGuia get _paso => widget.pasos[_i];

  @override
  void initState() {
    super.initState();
    _irA(0);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_toque);
    _pulso.dispose();
    super.dispose();
  }

  Future<void> _irA(int i) async {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_toque);
    while (i < widget.pasos.length) {
      final id = widget.pasos[i].objetivo;
      if (id == null) break;
      final s = GuiaTactil.buscar(id);
      if (s != null) {
        try {
          await Scrollable.ensureVisible(s.context, alignment: 0.35, duration: const Duration(milliseconds: 250));
        } catch (_) {}
        break;
      }
      i++; // ese botón no está en esta pantalla: siguiente paso
    }
    if (!mounted || _cerrada) return;
    if (i >= widget.pasos.length) return _cerrar(true);
    setState(() {
      _i = i;
      _avanzando = false;
    });
    if (widget.pasos[i].accion) GestureBinding.instance.pointerRouter.addGlobalRoute(_toque);
  }

  /// Paso de acción: el toque pasa al botón de debajo; cuando se suelta dentro del foco, seguimos.
  void _toque(PointerEvent e) {
    if (e is! PointerUpEvent || _avanzando) return;
    final h = _hueco;
    if (h == null || !h.contains(e.position)) return;
    _avanzando = true;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_toque);
    Future.delayed(const Duration(milliseconds: 650), () {
      if (mounted && !_cerrada) _irA(_i + 1);
    });
  }

  void _siguiente() {
    if (_i == widget.pasos.length - 1) return _cerrar(true, _paso.alPulsar);
    _irA(_i + 1);
  }

  void _cerrar(bool completada, [VoidCallback? accion]) {
    if (_cerrada) return;
    _cerrada = true;
    widget.alCerrar(completada, accion);
  }

  /// Hueco del foco: círculo para botones, rectángulo redondeado para tarjetas.
  Rect? _medir() {
    final id = _i < 0 ? null : _paso.objetivo;
    if (id == null) return null;
    final r = GuiaTactil.buscar(id)?.rect;
    if (r == null) return null;
    if (r.width / r.height > 1.6 || r.height / r.width > 1.6) return r.inflate(8);
    final radio = math.max(r.width, r.height) / 2 + 12;
    return Rect.fromCircle(center: r.center, radius: radio);
  }

  @override
  Widget build(BuildContext context) {
    if (_i < 0) return const SizedBox.shrink();
    final size = MediaQuery.sizeOf(context);
    return BackButtonListener(
      onBackButtonPressed: () async {
        _cerrar(false);
        return true;
      },
      child: AnimatedBuilder(
        animation: _pulso,
        builder: (context, _) {
          _hueco = _medir();
          final hueco = _hueco;
          final circulo = hueco != null && (hueco.width - hueco.height).abs() < 1;
          return Stack(children: [
            Positioned.fill(
              child: _Agujero(
                hueco: hueco,
                pasa: _paso.accion,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) {
                    if (!_paso.accion && hueco != null && hueco.contains(d.globalPosition)) _siguiente();
                  },
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _Pintor(hueco: hueco, circulo: circulo, t: _pulso.value, globo: _lado(hueco, size)),
                  ),
                ),
              ),
            ),
            _globo(context, hueco, size),
          ]);
        },
      ),
    );
  }

  /// true = globo debajo del foco; false = encima; null = centrado.
  bool? _lado(Rect? h, Size s) {
    if (h == null) return null;
    final abajo = s.height - h.bottom, arriba = h.top;
    if (abajo < 170 && arriba < 170) return null;
    return abajo >= arriba;
  }

  Widget _globo(BuildContext context, Rect? h, Size s) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final ancho = math.min(s.width - 32, 380.0);
    final ultimo = _i == widget.pasos.length - 1;
    final p = _paso;
    final tarjeta = Material(
      color: cs.surface,
      elevation: 8,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 10, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (p.titulo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6, right: 8),
              child: Text(tr(p.titulo!), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(tr(p.texto), style: t.bodyLarge),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Text('${_i + 1}/${widget.pasos.length}', style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
            const Spacer(),
            if (!ultimo) TextButton(onPressed: () => _cerrar(false), child: Text(tr('Saltar guía'))),
            if (p.accion)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.touch_app, size: 18, color: cs.primary),
                  const SizedBox(width: 4),
                  Text(tr('Tócalo'), style: t.labelLarge?.copyWith(color: cs.primary)),
                ]),
              )
            else
              FilledButton(onPressed: _siguiente, child: Text(tr(p.boton ?? (ultimo ? 'Entendido' : 'Siguiente')))),
          ]),
        ]),
      ),
    );
    final lado = _lado(h, s);
    final left = h == null ? (s.width - ancho) / 2 : (h.center.dx - ancho / 2).clamp(16.0, s.width - 16 - ancho);
    if (lado == null) {
      return Positioned(left: (s.width - ancho) / 2, width: ancho, bottom: h == null ? null : 32, top: h == null ? s.height * 0.32 : null, child: tarjeta);
    }
    return lado
        ? Positioned(left: left, width: ancho, top: h!.bottom + _Pintor.separacion, child: tarjeta)
        : Positioned(left: left, width: ancho, bottom: s.height - h!.top + _Pintor.separacion, child: tarjeta);
  }
}

/// Deja pasar los toques por el foco en los pasos de acción.
class _Agujero extends SingleChildRenderObjectWidget {
  const _Agujero({required this.hueco, required this.pasa, super.child});
  final Rect? hueco;
  final bool pasa;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderAgujero(hueco, pasa);

  @override
  void updateRenderObject(BuildContext context, _RenderAgujero r) {
    r
      ..hueco = hueco
      ..pasa = pasa;
  }
}

class _RenderAgujero extends RenderProxyBox {
  _RenderAgujero(this.hueco, this.pasa);
  Rect? hueco;
  bool pasa;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final h = hueco;
    if (pasa && h != null && h.contains(position)) return false;
    return super.hitTest(result, position: position);
  }
}

class _Pintor extends CustomPainter {
  _Pintor({required this.hueco, required this.circulo, required this.t, required this.globo});
  final Rect? hueco;
  final bool circulo;
  final double t;
  final bool? globo;

  /// Separación entre el foco y el globo (ahí va la flecha).
  static const separacion = 52.0;

  RRect _forma(Rect r) => RRect.fromRectAndRadius(r, Radius.circular(circulo ? r.width / 2 : 16));

  @override
  void paint(Canvas canvas, Size size) {
    final fondo = Path()..addRect(Offset.zero & size);
    final h = this.hueco;
    if (h == null) {
      canvas.drawPath(fondo, Paint()..color = Colors.black.withValues(alpha: 0.75));
      return;
    }
    final agujero = Path()..addRRect(_forma(h));
    canvas.drawPath(Path.combine(PathOperation.difference, fondo, agujero), Paint()..color = Colors.black.withValues(alpha: 0.75));
    // Aro fijo + aro que late
    canvas.drawRRect(_forma(h), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white);
    canvas.drawRRect(_forma(h.inflate(4 + 12 * t)), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.white.withValues(alpha: (1 - t) * 0.8));
    // Flecha del globo al foco
    final lado = globo;
    if (lado == null) return;
    final x = h.center.dx.clamp(32.0, size.width - 32);
    final desde = Offset(x, lado ? h.bottom + separacion - 6 : h.top - separacion + 6);
    final hasta = Offset(x, lado ? h.bottom + 10 + 4 * t : h.top - 10 - 4 * t);
    final pincel = Paint()
      ..color = Colors.white
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(desde, hasta, pincel);
    final d = lado ? -1.0 : 1.0; // la punta mira hacia el foco
    canvas.drawPath(
        Path()
          ..moveTo(hasta.dx - 8, hasta.dy - 9 * d)
          ..lineTo(hasta.dx, hasta.dy)
          ..lineTo(hasta.dx + 8, hasta.dy - 9 * d),
        pincel);
  }

  @override
  bool shouldRepaint(_Pintor o) => o.hueco != hueco || o.t != t || o.globo != globo || o.circulo != circulo;
}
