import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/equipaciones.dart';
import '../../core/idioma.dart';

/// 0071: al confirmarse los equipos, se revelan con un poco de suspense: los jugadores aparecen uno a uno,
/// alternando equipos, en unos pocos segundos. Una vez por partido y móvil. Se puede saltar con un toque.
Future<void> revelarEquiposUnaVez(BuildContext context, String partidoId, List<List<String>> equipos) async {
  final p = await SharedPreferences.getInstance();
  final k = 'revelado_$partidoId';
  if (p.getBool(k) ?? false) return;
  await p.setBool(k, true);
  if (!context.mounted || MediaQuery.of(context).disableAnimations) return;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Cerrar'),
    barrierColor: Colors.black87,
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (c, _, __) => _Revelado(equipos: equipos),
  );
}

class _Revelado extends StatefulWidget {
  const _Revelado({required this.equipos});
  final List<List<String>> equipos;

  @override
  State<_Revelado> createState() => _ReveladoState();
}

class _ReveladoState extends State<_Revelado> {
  int _vistos = 0;
  Timer? _t;
  late final List<(int, int)> _orden = () {
    // Alterna equipos: 1.º de A, 1.º de B, 2.º de A…
    final o = <(int, int)>[];
    final maxLen = widget.equipos.fold<int>(0, (a, e) => e.length > a ? e.length : a);
    for (var i = 0; i < maxLen; i++) {
      for (var e = 0; e < widget.equipos.length; e++) {
        if (i < widget.equipos[e].length) o.add((e, i));
      }
    }
    return o;
  }();

  @override
  void initState() {
    super.initState();
    // Rápido: el revelado entero dura unos 3 segundos aunque seáis 14
    final paso = Duration(milliseconds: (2600 / (_orden.isEmpty ? 1 : _orden.length)).clamp(120, 380).round());
    _t = Timer.periodic(paso, (t) {
      if (_vistos >= _orden.length) {
        t.cancel();
        HapticFeedback.heavyImpact();
        Future.delayed(const Duration(milliseconds: 1400), () {
          if (mounted) Navigator.of(context).maybePop();
        });
        return;
      }
      HapticFeedback.selectionClick();
      setState(() => _vistos++);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  bool _visible(int e, int i) => _orden.indexOf((e, i)) < _vistos;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final fin = _vistos >= _orden.length;
    return GestureDetector(
      onTap: () => Navigator.of(context).maybePop(),
      child: Material(
        color: Colors.transparent,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              const SizedBox(height: 12),
              Text(tr(fin ? '¡Equipos listos!' : 'Revelando los equipos…'),
                  style: t.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w900)),
              const SizedBox(height: 16),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var e = 0; e < widget.equipos.length; e++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(color: colorEquipo(context, e + 1), borderRadius: BorderRadius.circular(12)),
                            child: Text(nombreEquipo(context, e + 1),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                          ),
                          const SizedBox(height: 8),
                          for (var i = 0; i < widget.equipos[e].length; i++)
                            AnimatedOpacity(
                              opacity: _visible(e, i) ? 1 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: AnimatedSlide(
                                offset: _visible(e, i) ? Offset.zero : const Offset(0, 0.6),
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutBack,
                                child: Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.symmetric(vertical: 3),
                                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                                  child: Text(widget.equipos[e][i],
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Color(0xFF1C1A17), fontWeight: FontWeight.w700)),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    ),
                ]),
              ),
              Text(tr('Toca para saltar'), style: t.bodySmall?.copyWith(color: Colors.white70)),
            ]),
          ),
        ),
      ),
    );
  }
}
