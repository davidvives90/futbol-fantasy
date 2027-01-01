import 'dart:math';

import 'package:flutter/material.dart';

/// Menú lateral (80) + una columna cómoda de leer.
const anchoMaximoApp = 760.0;

/// 0130: en ordenador y tableta la app no se estira: se queda en una columna centrada. Va por fuera del navegador,
/// así que vale para todas las pantallas, hojas y diálogos, y [MediaQuery] dice el ancho de verdad.
class AnchoMaximo extends StatelessWidget {
  const AnchoMaximo({super.key, required this.child, this.maximo = anchoMaximoApp});
  final Widget child;
  final double maximo;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final cs = Theme.of(context).colorScheme;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: LayoutBuilder(builder: (context, c) {
        final w = min(c.maxWidth, maximo);
        final sobra = c.maxWidth - w;
        return Center(
          child: Container(
            width: w,
            // Con sitio a los lados, una línea fina marca la columna
            foregroundDecoration: sobra > 40
                ? BoxDecoration(border: Border.symmetric(vertical: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6))))
                : null,
            child: MediaQuery(data: mq.copyWith(size: Size(w, mq.size.height)), child: child),
          ),
        );
      }),
    );
  }
}
