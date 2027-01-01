import 'package:flutter_test/flutter_test.dart';
import 'package:futbol_fantasy/data/models_fantasy.dart';
import 'package:futbol_fantasy/features/fantasy/alineacion_logica.dart';
import 'package:futbol_fantasy/features/post_partido/post_partido_tab.dart';

void main() {
  const todos = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];
  MiAlineacion ordenar(MiAlineacion x, {bool tactica = false, Set<String>? con}) =>
      x.ordenada(alineables: con ?? todos.toSet(), porPuntos: todos, numSuplentes: 1, tactica: tactica);
  MiAlineacion con(List<String> ids) => ids.fold(const MiAlineacion(), (a, id) => a.alinear(id));

  test('alinear, cambiar por otro y quitar', () {
    var a = ordenar(con(['a', 'b', 'c']).conCapitan('b'));
    expect(a.titulares.keys, ['a', 'b', 'c']);
    expect(a.suplentes, ['d']); // el mejor de los que no están
    a = ordenar(a.alinear('d', porQuien: 'b'));
    expect(a.titulares.keys, ['a', 'd', 'c']); // ocupa su sitio
    expect(a.capitan, isNull); // el capitán salió
    expect(a.suplentes, ['b']);
    a = ordenar(a.quitar('a'));
    expect(a.titulares.keys, ['d', 'c']);
    a = ordenar(a.deSuplente('g'));
    expect(a.suplentes, ['g']);
    // Vendido: deja el hueco y no sale de suplente
    a = ordenar(a, con: {'a', 'b', 'c', 'd'});
    expect(a.titulares.keys, ['d', 'c']);
    expect(a.suplentes, ['a']);
  });

  test('táctica: siempre un portero y, con 4 o más, defensa y delantero', () {
    for (var n = 1; n <= 7; n++) {
      var a = ordenar(con(todos.take(n).toList()), tactica: true);
      for (final r in RolAlineacion.values) {
        a = ordenar(a.conRol('a', r), tactica: true);
        final v = a.titulares.values;
        expect(v.where((x) => x == RolAlineacion.POR).length, 1, reason: '$n $r');
        if (n >= 4) {
          expect(v.contains(RolAlineacion.DEF), isTrue, reason: '$n $r');
          expect(v.contains(RolAlineacion.DEL), isTrue, reason: '$n $r');
        }
      }
      a = ordenar(a.quitar('a'), tactica: true);
      if (n > 1) expect(a.titulares.values.where((x) => x == RolAlineacion.POR).length, 1);
    }
  });

  test('los tres mejores se tocan por orden y se quitan tocándolos', () {
    final p = <String?>[null, null, null];
    for (final x in ['a', 'b', 'c']) {
      tocarPodio(p, x, 3);
    }
    expect(p, ['a', 'b', 'c']);
    tocarPodio(p, 'a', 3);
    expect(p, ['b', 'c', null]);
    tocarPodio(p, 'd', 3);
    tocarPodio(p, 'e', 3);
    expect(p, ['b', 'c', 'e']);
    final uno = <String?>[null, null, null];
    tocarPodio(uno, 'a', 1);
    tocarPodio(uno, 'b', 1);
    expect(uno, ['b', null, null]);
  });
}
