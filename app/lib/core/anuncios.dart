import 'package:shared_preferences/shared_preferences.dart';

/// Sin anuncios: no hace nada. Se conservan los puntos donde irían (ver `hayAnuncios` en ventajas.dart).
class Anuncios {
  Anuncios._();
  static final instancia = Anuncios._();

  Future<void> iniciar(SharedPreferences prefs) async {}
  void pausaNatural() {}
}
