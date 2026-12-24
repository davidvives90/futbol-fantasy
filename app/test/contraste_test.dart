import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:futbol_fantasy/core/theme.dart';

double _contraste(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// Con cualquier color de liga, el texto de chips, pestañas y botones se lee (WCAG AA: 4,5).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('el color de la liga no deja textos ilegibles', (t) async {
    for (final c in [
      0xFF17204A, 0xFF212121, 0xFFC8102E, 0xFFE65100, 0xFFF2A229, 0xFF2E7D32, 0xFF00838F, 0xFF1565C0, 0xFF283593, //
      0xFF6A1B9A, 0xFFAD1457, 0xFF5D4037, 0xFF455A64, 0xFF7CB342, 0xFFFFFFFF, 0xFFFFEB3B, 0xFF000000,
    ]) {
      for (final tema in [AppTheme.claro(Color(c)), AppTheme.oscuro(Color(c))]) {
        final cs = tema.colorScheme;
        final n = '${c.toRadixString(16)} ${tema.brightness.name}';
        expect(_contraste(cs.primaryContainer, cs.onPrimaryContainer), greaterThan(4.5), reason: 'fondo suave $n');
        expect(_contraste(cs.primary, cs.onPrimary), greaterThan(4.5), reason: 'botón $n');
        expect(_contraste(cs.primaryContainer, cs.onSurface), greaterThan(4.5), reason: 'texto normal sobre fondo suave $n');
      }
    }
  });
}
