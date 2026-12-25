import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:futbol_fantasy/core/idioma.dart';
import 'package:futbol_fantasy/core/theme.dart';
import 'package:futbol_fantasy/features/fantasy/widgets_fantasy.dart';

void main() {
  test('los nombres con tilde van con su letra', () {
    final l = ['Toni', 'Óscar', 'Àlex', 'Biel', 'Nil', 'àngel', 'Marc']..sort(compararNombres);
    expect(l, ['Àlex', 'àngel', 'Biel', 'Marc', 'Nil', 'Óscar', 'Toni']);
  });

  test('decimales y plurales según el idioma', () {
    expect(decimal(9.34), '9,3');
    expect(decimal(70, 2), '70,00');
    expect(plural(1, '{n} jugador', '{n} jugadores'), '1 jugador');
    expect(plural(0, '{n} jugador', '{n} jugadores'), '0 jugadores');
    idiomaActual = 'en';
    addTearDown(() => idiomaActual = 'es');
    expect(decimal(9.34), '9.3');
    expect(plural(1, '{n} jugador', '{n} jugadores'), '1 player');
  });

  testWidgets('«No voy» y las bajadas de precio se leen de día y de noche, sin rojo', (t) async {
    for (final oscuro in [false, true]) {
      late BuildContext c;
      final tema = oscuro ? AppTheme.oscuro(const Color(0xFF17204A)) : AppTheme.claro(const Color(0xFF17204A));
      await t.pumpWidget(MaterialApp(key: ValueKey(oscuro), theme: tema, home: Builder(builder: (x) {
        c = x;
        return const SizedBox();
      })));
      final fondo = tema.colorScheme.surface.computeLuminance();
      for (final color in [noVoySinElegir(c), colorVariacion(c, -1)]) {
        final l = color.computeLuminance();
        final contraste = l > fondo ? (l + .05) / (fondo + .05) : (fondo + .05) / (l + .05);
        expect(contraste, greaterThan(4.2), reason: 'oscuro: $oscuro');
        expect(HSVColor.fromColor(color).hue, inInclusiveRange(30, 60)); // ámbar
      }
    }
  });
}
