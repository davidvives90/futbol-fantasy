import 'package:web/web.dart' as web;

/// En Safari de iPhone/iPad, si aún no se ha añadido a la pantalla de inicio.
bool get sugerirInstalarIphone {
  final ua = web.window.navigator.userAgent;
  final ios = RegExp(r'iPhone|iPad|iPod').hasMatch(ua);
  final instalada = web.window.matchMedia('(display-mode: standalone)').matches;
  return ios && !instalada;
}
